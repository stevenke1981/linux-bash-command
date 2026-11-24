#!/usr/bin/env bash
# Verify a Linux or macOS package without agentcmd.
#
# Usage: scripts/verify-package.sh PACKAGE [EXPECTED_LIST] [REPORT]
#
#   PACKAGE        .tar.gz produced by package.sh, or an extracted directory
#   EXPECTED_LIST  optional registry list (one name per line, e.g. from
#                  `agentcmd --list` at build time); COMMANDS.txt must match it
#   REPORT         optional Markdown report path
#
# Every tool runs by its explicit path, with PATH limited to the package (or to
# a directory that holds only that tool), inside a new temporary directory whose
# path contains spaces and Chinese characters, so no other same-named program
# can produce a false pass. Nothing outside that directory is written and no
# shell profile or global PATH is touched. Results are PASS, FAIL or NOT_RUN.
# Set KEEP_WORK_DIRECTORY=1 to keep the temporary directory.
# The script also runs under Git Bash against an extracted Windows package.
set -uo pipefail

[[ $# -ge 1 && $# -le 3 ]] || { echo 'usage: verify-package.sh PACKAGE [EXPECTED_LIST] [REPORT]' >&2; exit 2; }
package=$1 expected=${2-} report=${3-}
zh=$'\xe4\xb8\xad\xe6\x96\x87'   # "Chinese"
zt=$'\xe6\xb8\xac\xe8\xa9\xa6'   # "test"
original_path=$PATH
nl=$'\n'

root=$(mktemp -d "${TMPDIR:-/tmp}/agent-commands-verify.XXXXXX") || exit 2
pkg="$root/$zh pkg" sandbox="$root/$zt work" solo="$root/solo" io="$root/io"
mkdir -p -- "$pkg" "$sandbox" "$solo" "$io"
if [[ -d $package ]]; then
    cp -R -- "$package/." "$pkg/"
    source_desc="directory $package"
else
    tar -xzf "$package" -C "$pkg" || { echo "cannot extract $package" >&2; exit 2; }
    source_desc="archive $package"
fi
echo "Verifying $source_desc"
echo "Work directory: $root"

pass=0 failed=0 notrun=0 rows=()
result() {
    local status=$1 name=$2 detail=${3-}
    case $status in PASS) pass=$((pass + 1)) ;; FAIL) failed=$((failed + 1)) ;; *) notrun=$((notrun + 1)) ;; esac
    if [[ -n $detail ]]; then printf '%-8s %s - %s\n' "$status" "$name" "$detail"; else printf '%-8s %s\n' "$status" "$name"; fi
    detail=${detail//|/\\|}
    rows+=("| $status | $name | ${detail//"$nl"/ } |")
}
# t NAME FUNCTION: the function sets `why` to a failure description.
t() { local name=$1; why=; "$2"; if [[ -n $why ]]; then result FAIL "$name" "$why"; else result PASS "$name"; fi; }
# run [-i STDIN] [-d DIR] [-p PATH] PROGRAM ARGS... sets code, out and err.
run() {
    local stdin= dir=$sandbox path_value=$pkg
    while :; do
        case $1 in
            -i) stdin=$2; shift 2 ;;
            -d) dir=$2; shift 2 ;;
            -p) path_value=$2; shift 2 ;;
            *) break ;;
        esac
    done
    printf '%s' "$stdin" >"$io/in"
    (builtin cd -- "$dir" && PATH=$path_value exec "$@" <"$io/in" >"$io/out" 2>"$io/err")
    code=$?
    out=$(cat "$io/out"; printf x) out=${out%x}
    err=$(cat "$io/err"; printf x) err=${err%x}
}
show() { printf 'exit=%s stdout=[%s] stderr=[%s]' "$code" "$out" "$err"; }
tool() { printf '%s/%s' "$pkg" "$(awk -F '\t' -v n="$1" '$1 == n { print $2 }' "$pkg/COMMANDS.txt")"; }
real() { (builtin cd -- "$1" 2>/dev/null && pwd -P); }

# --- A. Package integrity -------------------------------------------------
names=()
a1() {
    [[ -f $pkg/COMMANDS.txt ]] || { why='COMMANDS.txt is missing'; return; }
    local line name path seen=' '
    while IFS= read -r line || [[ -n $line ]]; do
        name=${line%%$'\t'*} path=${line#*$'\t'}
        [[ $line == *$'\t'* && -n $name && -n $path ]] || { why="malformed line: $line"; return; }
        [[ $seen != *" $name "* ]] || { why="duplicate name: $name"; return; }
        seen+="$name " names+=("$name")
    done <"$pkg/COMMANDS.txt"
    [[ ${#names[@]} -gt 0 ]] || why='COMMANDS.txt is empty'
}
t 'A1 COMMANDS.txt lists every command with a path' a1
[[ ${#names[@]} -gt 0 ]] || { echo 'cannot continue without COMMANDS.txt' >&2; exit 1; }
exe=
[[ $(tool grep) == *.exe ]] && exe=.exe
a2() {
    local want have
    want=$(tr -d '\r' <"$expected" | awk 'NF')
    have=$(printf '%s\n' "${names[@]}")
    [[ $want == "$have" ]] || why="differs from the registry: $(diff <(printf '%s\n' "$want") <(printf '%s\n' "$have") | tr '\n' ' ')"
}
if [[ -n $expected ]]; then t 'A2 COMMANDS.txt matches the registry list' a2
else result NOT_RUN 'A2 COMMANDS.txt matches the registry list' 'no EXPECTED_LIST given'; fi
a3() {
    local name missing=
    for name in "${names[@]}"; do [[ -f $(tool "$name") && -x $(tool "$name") ]] || missing+=" $name"; done
    [[ -z $missing ]] || why="missing or not executable:$missing"
}
t 'A3 every listed command is an executable file' a3
a4() {
    [[ -f $pkg/[$exe && ! -L $pkg/[$exe ]] || why='[ is not a regular file (single-file copies would break)'
    [[ ! -e $pkg/agentcmd$exe ]] || why='agentcmd is in the package root'
    [[ -f $pkg/compat/agentcmd$exe ]] || why='compat/agentcmd is missing'
}
t 'A4 [ is a real file; agentcmd only under compat/' a4
a5() {
    local file base listed extra=
    listed=$(awk -F '\t' '{ print $2 }' "$pkg/COMMANDS.txt")
    for file in "$pkg"/*; do
        base=${file##*/}
        [[ -f $file && -x $file ]] || continue
        case $base in *.md | *.txt | LICENSE | *.cmd) continue ;; esac
        grep -qxF -- "$base" <<<"$listed" || extra+=" $base"
    done
    [[ -z $extra ]] || why="unlisted executables:$extra"
}
t 'A5 the package root holds only listed executables' a5
a6() {
    local file missing=
    for file in README.md LICENSE NOTICE.md QuickStart.txt COMMANDS.txt shell/cd.bash shell/cd.ps1; do
        [[ -f $pkg/$file ]] || missing+=" $file"
    done
    [[ -z $missing ]] || why="missing:$missing"
}
t 'A6 documentation and shell integrations are included' a6
if command -v ldd >/dev/null 2>&1 && [[ -z $exe ]]; then
    a7() {
        local name libs missing=
        for name in "${names[@]}"; do
            libs=$(ldd "$(tool "$name")" 2>&1) || true
            [[ $libs != *'not found'* ]] || missing+=" $name"
        done
        [[ -z $missing ]] || why="unresolved shared libraries:$missing"
    }
    t 'A7 all shared libraries resolve' a7
    libs=$(ldd "$(tool grep)" | awk '{ print $1 }' | tr '\n' ' ')
    glibc=
    if command -v objdump >/dev/null 2>&1; then
        glibc=$(objdump -T "$(tool grep)" | grep -o 'GLIBC_[0-9.]*' | sort -t . -k 2,2n -k 3,3n | tail -n 1)
    fi
    result PASS 'A8 runtime libraries reported' "grep links: ${libs}${glibc:+; highest symbol version $glibc}"
elif command -v otool >/dev/null 2>&1 && [[ -z $exe ]]; then
    result PASS 'A7 runtime libraries reported' "grep links: $(otool -L "$(tool grep)" | tail -n +2 | awk '{ print $1 }' | tr '\n' ' ')"
else
    result NOT_RUN 'A7 shared library check' 'no ldd/otool on this host (Windows imports are checked by verify-package.ps1)'
fi

# --- B. Every command alone ----------------------------------------------
b1() {
    local name index=0 dir file ok failures=
    for name in "${names[@]}"; do
        dir="$solo/$index" index=$((index + 1))
        mkdir -p -- "$dir"
        file="$dir/$(basename -- "$(tool "$name")")"
        cp -p -- "$(tool "$name")" "$file"
        run -d "$dir" -p "$dir" "$file" --version
        case $name in
            test) [[ $code -eq 0 && -z $out ]] && ok=1 || ok= ;;           # one non-empty argument is true
            false) [[ $code -eq 1 && $out == 'false '* ]] && ok=1 || ok= ;;
            egrep | fgrep) [[ $code -eq 0 && $out == 'grep '* ]] && ok=1 || ok= ;;   # GNU-style grep variants
            *) [[ $code -eq 0 && $out == "$name "* ]] && ok=1 || ok= ;;
        esac
        [[ -n $ok && -z $err ]] || failures+="$name $(show); "
    done
    [[ -z $failures ]] || why=$failures
}
t "B1 each of the ${#names[@]} commands runs alone in an empty directory" b1

# --- C. Direct use, arguments, streams, exit codes ------------------------
printf 'first line\nTODO: %s %s\nlast line\n' "$zh" "$zt" >"$sandbox/notes.txt"
mkdir -p -- "$sandbox/$zh dir"
printf '%s content\n' "$zh" >"$sandbox/$zh dir/$zt file.txt"
subdir="$sandbox/$zh dir"

c1() { run "$(tool grep)" -n TODO notes.txt; [[ $code -eq 0 && $out == "2:TODO: $zh $zt$nl" && -z $err ]] || why=$(show); }
t 'C1 grep -n "TODO" notes.txt' c1
c2() {
    run "$(tool grep)" NOPE notes.txt; [[ $code -eq 1 && -z $out ]] || why=$(show)
    run "$(tool grep)" --no-such-option x notes.txt; [[ $code -eq 2 && -n $err && -z $out ]] || why+=$(show)
}
t 'C2 grep exit 1 on no match, 2 on a bad option' c2
c3() { run "$(tool ls)" -lah; [[ $code -eq 0 && $out == *notes.txt* && -z $err ]] || why=$(show); }
t 'C3 ls -lah' c3
c4() {
    run "$(tool wc)" -l notes.txt; [[ $code -eq 0 && $out == "3 notes.txt$nl" ]] || why=$(show)
    run -i $'a\nb\n' "$(tool wc)" -l; [[ $code -eq 0 && $out == "2$nl" ]] || why+=$(show)
}
t 'C4 wc -l notes.txt and wc -l from stdin' c4
c5() {
    out=$(builtin cd -- "$sandbox" && PATH=$pkg "$(tool cat)" notes.txt | PATH=$pkg "$(tool sort)" -r | PATH=$pkg "$(tool head)" -n 1)
    code=$?
    [[ $code -eq 0 && $out == 'last line' ]] || why="exit=$code stdout=[$out]"
}
t 'C5 OS pipe cat | sort -r | head' c5
c6() {
    run "$(tool cat)" "$zh dir/$zt file.txt"; [[ $code -eq 0 && $out == "$zh content$nl" ]] || why=$(show)
    run "$(tool grep)" -rl "$zh" .
    local got want
    got=$(printf '%s' "$out" | sort) want=$(printf '%s\n' ./notes.txt "./$zh dir/$zt file.txt" | sort)
    [[ $code -eq 0 && $got == "$want" ]] || why+=$(show)
}
t 'C6 Chinese and space paths (file, directory, recursive grep)' c6
c7() { run "$(tool cat)" missing.txt; [[ $code -eq 1 && -z $out && $err == *missing.txt* ]] || why=$(show); }
t 'C7 errors go to stderr with exit 1' c7
c8() {
    run "$(tool echo)" -n "a  b $zh"; [[ $code -eq 0 && $out == "a  b $zh" ]] || why=$(show)
    run "$(tool printf)" '%s|%d\n' 'x y' 42; [[ $code -eq 0 && $out == "x y|42$nl" ]] || why+=$(show)
}
t 'C8 echo and printf arguments' c8
c9() {
    local b
    b=$(tool '[')
    run "$b" 1 = 1 ']'; [[ $code -eq 0 ]] || why+="true: $(show); "
    run "$b" 1 = 2 ']'; [[ $code -eq 1 ]] || why+="false: $(show); "
    run "$b" 1 = 1; [[ $code -eq 2 && -n $err ]] || why+="missing ]: $(show); "
    run "$b" --help; [[ $code -eq 0 && $out == 'Usage: ['* ]] || why+="[ --help: $(show); "
    run "$(tool test)" --help; [[ $code -eq 0 && -z $out ]] || why+="test --help: $(show); "
    run "$(tool test)" -f notes.txt; [[ $code -eq 0 ]] || why+="test -f: $(show); "
}
t 'C9 [ and test keep their argument and help rules' c9
c10() {
    run "$(tool cd)" "$zh dir"
    [[ $code -eq 0 && $(real "${out%$nl}") == "$(real "$subdir")" ]] || why=$(show)
    run "$(tool cd)" no-such-dir; [[ $code -eq 1 && -n $err ]] || why+=$(show)
}
t 'C10 cd validates and prints a directory only' c10
c11() {
    printf 'one\n' >"$sandbox/a.txt"
    run "$(tool link)" a.txt b.txt
    printf 'two\n' >>"$sandbox/a.txt"
    [[ $code -eq 0 && $(cat "$sandbox/b.txt") == $'one\ntwo' ]] || why="$(show) b.txt=[$(cat "$sandbox/b.txt" 2>&1)]"
}
t "C11 link creates a hard link ($(awk -F '\t' '$1 == "link" { print $2 }' "$pkg/COMMANDS.txt"))" c11
c12() { run "$(tool env)" 'FOO=bar baz' printenv FOO; [[ $code -eq 0 && $out == "bar baz$nl" ]] || why=$(show); }
t 'C12 env runs a package program from PATH' c12
c13() { run -i $'a\nb\n' "$(tool xargs)" echo; [[ $code -eq 0 && $out == "a b$nl" ]] || why=$(show); }
t 'C13 xargs runs echo from PATH' c13
c14() { run "$(tool find)" . -name notes.txt -exec wc -l '{}' ';'; [[ $code -eq 0 && $out == "3 ./notes.txt$nl" ]] || why=$(show); }
t 'C14 find -exec runs a package program' c14
c15() {
    run "$(tool timeout)" 10 sleep 0.1; [[ $code -eq 0 ]] || why=$(show)
    local start=$SECONDS
    run "$(tool timeout)" 0.5 sleep 10; [[ $code -eq 124 && $((SECONDS - start)) -lt 8 ]] || why+="$(show) after $((SECONDS - start))s"
}
t 'C15 timeout exit 0 for a finished child and 124 on expiry' c15
c16() {
    local codes=
    run "$(tool mkdir)" -p "$zh tree/a b"; codes+=$code
    run "$(tool touch)" "$zh tree/a b/x.txt"; codes+=$code
    run "$(tool cp)" "$zh tree/a b/x.txt" "$zh tree/y.txt"; codes+=$code
    run "$(tool mv)" "$zh tree/y.txt" "$zh tree/z.txt"; codes+=$code
    [[ -f "$sandbox/$zh tree/z.txt" ]] || why='mv result missing; '
    run "$(tool rm)" -r "$zh tree"; codes+=$code
    [[ $codes == 00000 && ! -e "$sandbox/$zh tree" ]] || why+="codes=$codes $(show)"
}
t 'C16 mkdir, touch, cp, mv and rm inside the sandbox' c16
c17() {
    run "$(tool sed)" -n 2p notes.txt; [[ $out == "TODO: $zh $zt$nl" ]] || why=$(show)
    run -i abc "$(tool sha256sum)"
    [[ $out == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  -$nl" ]] || why+=$(show)
    run -i "$zh" "$(tool base64)"; [[ $out == "5Lit5paH$nl" ]] || why+=$(show)
}
t 'C17 sed, sha256sum and base64 on stdin' c17

# --- D. Bash builtins, PATH and the optional cd integration --------------
d1() {
    local lines
    lines=$(builtin cd -- "$sandbox" && PATH="$pkg:$original_path" bash --noprofile --norc -c '
        type -t echo; type -t [; type -P echo; command -v grep; env echo -n x; echo; hash -r' 2>&1)
    local want="builtin${nl}builtin${nl}$pkg/echo${nl}$pkg/grep${nl}x"
    [[ ${lines//.exe/} == "$want" ]] || why="got [$lines] want [$want]"
}
t 'D1 Bash builtins stay builtins; PATH-first and env select package tools' d1
d2() {
    local lines
    lines=$(PATH=$original_path bash --noprofile --norc -c '
        source "$1/shell/cd.bash"; builtin cd -- "$2"; cd "$3"; pwd -P
        cd no-such-dir 2>/dev/null; pwd -P
        unset -f cd; unset __agent_commands_cd; type -t cd' _ "$pkg" "$sandbox" "$zh dir" 2>&1)
    local want="$(real "$subdir")${nl}$(real "$subdir")${nl}builtin"
    [[ $lines == "$want" ]] || why="got [$lines] want [$want]"
}
t 'D2 shell/cd.bash changes the shell directory without PATH and can be undone' d2
d3() { [[ $PATH == "$original_path" ]] || why='PATH changed'; }
t 'D3 the verifier left PATH unchanged' d3
result NOT_RUN 'D4 persistent PATH in shell profiles' 'never modified by the package; documented as a manual, reversible step'

# --- Summary --------------------------------------------------------------
summary="PASS=$pass FAIL=$failed NOT_RUN=$notrun"
echo "Summary: $summary"
if [[ -n $report ]]; then
    {
        printf '# %s package verification\n\n' "$(uname -s)"
        printf -- '- Source: %s\n- Date: %s UTC\n- Host: %s, Bash %s\n- Summary: %s\n\n' \
            "$source_desc" "$(date -u '+%Y-%m-%d %H:%M')" "$(uname -srm)" "$BASH_VERSION" "$summary"
        printf '| Result | Check | Detail |\n|---|---|---|\n'
        printf '%s\n' "${rows[@]}"
    } >"$report"
fi
[[ -n ${KEEP_WORK_DIRECTORY-} ]] || rm -rf -- "$root"
[[ $failed -eq 0 ]]
