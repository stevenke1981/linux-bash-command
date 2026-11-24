# Optional Bash integration: makes `cd` in the current shell use the bundled
# `cd` executable (which only validates and prints a directory) and then change
# the shell's own directory. No PATH change is required:
#     source /path/to/agent-commands/shell/cd.bash
# It falls back to the first `cd` executable on PATH when the package's `cd`
# is not next to this directory. Undo in the same shell (or open a new shell):
#     unset -f cd; unset __agent_commands_cd
__agent_commands_cd=${BASH_SOURCE[0]%/*}
[[ $__agent_commands_cd == "${BASH_SOURCE[0]}" ]] && __agent_commands_cd=.
__agent_commands_cd="$(builtin cd -- "$__agent_commands_cd/.." 2>/dev/null && pwd)/cd"
cd() {
    local executable resolved
    if [[ -f $__agent_commands_cd && -x $__agent_commands_cd ]]; then
        executable=$__agent_commands_cd
    else
        executable=$(type -P cd) || { printf '%s\n' 'cd: executable not found in PATH' >&2; return 1; }
    fi
    resolved=$(OLDPWD="${OLDPWD-}" "$executable" "$@") || return $?
    builtin cd -- "$resolved"
}
