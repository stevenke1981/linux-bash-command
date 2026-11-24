#!/usr/bin/env bash
# Stage and archive the Linux or macOS portable package.
#
# Usage: scripts/package.sh BINARY_DIR STAGE_DIR OUTPUT_DIR PLATFORM [COMMAND_LIST]
#
#   BINARY_DIR    release build directory (target/release or target/<triple>/release)
#   STAGE_DIR     new or empty directory that receives the package contents
#   OUTPUT_DIR    directory for agent-commands-<version>-<PLATFORM>.tar.gz and
#                 SHA256SUMS.txt (must not be STAGE_DIR or inside it)
#   PLATFORM      archive suffix, for example linux-x86_64 or macos-aarch64
#   COMMAND_LIST  optional file with one registry name per line. When omitted the
#                 list is read from BINARY_DIR/agentcmd --list; pass it when the
#                 binaries cannot run on the packaging host (cross builds).
#
# Layout: every command is a standalone executable in the package root. `[` is
# a regular copy of `test` (not a symlink), so each file can be copied alone.
# compat/agentcmd is the optional legacy multi-call interface; no command needs
# it at run time. COMMANDS.txt lists "<name><TAB><relative path>".
# The script builds, installs and publishes nothing, and never overwrites files.
set -euo pipefail

die() { printf 'package.sh: %s\n' "$*" >&2; exit 1; }
[[ $# -eq 4 || $# -eq 5 ]] || die "usage: package.sh BINARY_DIR STAGE_DIR OUTPUT_DIR PLATFORM [COMMAND_LIST]"
binaries=$1 stage=${2%/} output=$3 platform=$4 list=${5-}
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

[[ $platform =~ ^[a-z0-9_.-]+$ ]] || die "invalid platform name: $platform"
[[ -d $binaries ]] || die "binary directory does not exist: $binaries"
[[ -n $stage && $stage != / ]] || die "stage directory must not be a filesystem root"
if [[ -e $stage ]]; then
    [[ -d $stage ]] || die "stage path is not a directory: $stage"
    [[ -z $(ls -A -- "$stage") ]] || die "stage directory must be empty; existing files are preserved: $stage"
fi
mkdir -p -- "$stage" "$output"
stage=$(cd -- "$stage" && pwd) output=$(cd -- "$output" && pwd)
[[ $output != "$stage" && $output != "$stage"/* ]] || die "output directory must not be the stage directory or inside it"

version=$(sed -n 's/^version = "\(.*\)"/\1/p' "$repo/Cargo.toml" | head -n 1)
[[ -n $version ]] || die "could not read package version from Cargo.toml"
archive="$output/agent-commands-$version-$platform.tar.gz"
checksums="$output/SHA256SUMS.txt"
for path in "$archive" "$checksums"; do
    [[ ! -e $path ]] || die "output already exists and will not be overwritten: $path"
done

agent="$binaries/agentcmd"
[[ -f $agent ]] || die "missing binary: $agent"
names=()
if [[ -n $list ]]; then
    [[ -f $list ]] || die "command list does not exist: $list"
    cr=$'\r'
    while IFS= read -r name || [[ -n $name ]]; do names+=("${name%"$cr"}"); done <"$list"
else
    reported=$("$agent" --version) || die "agentcmd --version failed"
    [[ $reported == "agentcmd $version (multi-call binary)" ]] ||
        die "the agentcmd executable does not match Cargo.toml version $version"
    while IFS= read -r name; do names+=("$name"); done < <("$agent" --list)
fi
[[ ${#names[@]} -gt 0 ]] || die "the command list is empty"

# Bash 3.2 (macOS) has no associative arrays; names never contain spaces.
seen=' '
commands=()
for name in "${names[@]}"; do
    [[ $name == "[" || $name =~ ^[A-Za-z0-9_.+-]+$ ]] || die "invalid registry name: $name"
    [[ $seen != *" $name "* ]] || die "duplicate registry name: $name"
    seen+="$name "
    source="$binaries/$name"
    [[ $name == "[" ]] && source="$binaries/test"
    [[ -f $source ]] || die "missing binary: $source"
    cp -- "$source" "$stage/$name"
    chmod 0755 -- "$stage/$name"
    commands+=("$name")
done
[[ $seen == *' [ '* && $seen == *' test '* ]] || die "registry must include both [ and test"

mkdir -- "$stage/compat" "$stage/shell"
cp -- "$agent" "$stage/compat/agentcmd"
chmod 0755 -- "$stage/compat/agentcmd"
for doc in README.md LICENSE NOTICE.md; do
    [[ -f $repo/$doc ]] || die "missing documentation: $repo/$doc"
    cp -- "$repo/$doc" "$stage/$doc"
done
cp -- "$repo/packaging/linux-quickstart.txt" "$stage/QuickStart.txt"
cp -- "$repo"/shell/* "$stage/shell/"
for name in "${commands[@]}"; do printf '%s\t%s\n' "$name" "$name"; done >"$stage/COMMANDS.txt"

# Every listed command must be a regular executable file at its path.
for name in "${commands[@]}"; do
    [[ -f $stage/$name && ! -L $stage/$name ]] || die "staged command is missing or not a regular file: $name"
done

data=(COMMANDS.txt LICENSE NOTICE.md QuickStart.txt README.md)
for file in "$repo"/shell/*; do data+=("shell/${file##*/}"); done
executables=("${commands[@]}" compat/agentcmd)
temporary="$output/.agent-commands-$platform-$$.tar"
trap 'rm -f -- "$temporary"' EXIT
if tar --version 2>/dev/null | grep -q 'GNU tar'; then
    # Record portable modes and owners even when the host filesystem cannot
    # (for example when packaging cross-built binaries on Windows).
    common=(--format=gnu --owner=0 --group=0 --numeric-owner)
    tar -cf "$temporary" -C "$stage" "${common[@]}" --mode=0644 -- "${data[@]}"
    tar -rf "$temporary" -C "$stage" "${common[@]}" --mode=0755 -- "${executables[@]}"
else
    tar -cf "$temporary" -C "$stage" -- "${data[@]}" "${executables[@]}"
fi
gzip -n -9 <"$temporary" >"$archive"
rm -f -- "$temporary"
trap - EXIT

if command -v sha256sum >/dev/null 2>&1; then
    hash=$(sha256sum -- "$archive")
else
    hash=$(shasum -a 256 -- "$archive")
fi
printf '%s  %s\n' "${hash%% *}" "${archive##*/}" >"$checksums"
printf 'Staged %d commands in %s\n' "${#commands[@]}" "$stage"
printf 'Archive: %s\n' "$archive"
printf 'Checksums: %s\n' "$checksums"
