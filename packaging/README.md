# Building, staging and verifying packages

The packages deliver standalone native executables. Each command is its own
file and runs by its name or path. None of them needs `agentcmd`, PATH
changes, an installer, a shortcut or any runtime beyond the operating system.

## Single command list

The command registry (`src/registry.rs`) is the only command list. At
packaging time the scripts read it with `agentcmd --list`. This is a build-time
use; `agentcmd` is not needed at run time. Each script writes `COMMANDS.txt`
(`<name><TAB><relative path>`, one line per registry name, in registry order)
into the package and checks that every listed file exists and that the package
root holds no unlisted executables. The verification scripts compare
`COMMANDS.txt` with the registry list again after extraction. A Rust test
(`tests/option_coverage.rs`) checks that every registry name except `[` has
its own `src/bin/<name>.rs` executable.

## Layout

| Path | Windows ZIP | Linux / macOS tar.gz |
|---|---|---|
| every command | `<name>.exe` | `<name>` (mode 0755) |
| `[` | `[.exe`, a copy of `test.exe` | `[`, a regular copy of `test` (not a symlink) |
| `link` | `extras\link.exe`, outside the PATH folder; the MSVC linker is also `link.exe` | `link` |
| legacy multi-call | `compat\agentcmd.exe` | `compat/agentcmd` |
| docs | `COMMANDS.txt`, `QuickStart.txt` (from `QuickStart.txt`), `README.md`, `LICENSE`, `NOTICE.md` | the same; `QuickStart.txt` comes from `linux-quickstart.txt` |
| optional shell integration | `shell\cd.ps1`, `shell\cd.bash` | the same |
| optional launcher | `Agent Commands.cmd` | — |

Archive entries sit at the archive root, without a top-level folder.

## Windows portable ZIP

```powershell
cargo build --release --bins --locked
.\target\release\agentcmd.exe --list > dist\commands-expected.txt
.\scripts\package.ps1 `
  -BinaryDirectory .\target\release `
  -StageDirectory .\dist\windows-x86_64 `
  -OutputDirectory .\dist\portable
.\scripts\verify-package.ps1 `
  -Package .\dist\portable\agent-commands-0.2.0-windows-x86_64.zip `
  -ExpectedList .\dist\commands-expected.txt -Report .\dist\windows-verification.md
```

`package.ps1` creates `agent-commands-<version>-windows-x86_64.zip` and
`SHA256SUMS.txt`. It checks that the binary version matches `Cargo.toml`,
requires an empty staging directory, and never overwrites outputs. It does not
build, install, publish or change PATH.

## Linux and macOS tar.gz

```sh
cargo build --release --bins --locked
target/release/agentcmd --list > dist/commands-expected.txt
scripts/package.sh target/release dist/linux-x86_64 dist/portable linux-x86_64
scripts/verify-package.sh dist/portable/agent-commands-0.2.0-linux-x86_64.tar.gz \
  dist/commands-expected.txt dist/linux-verification.md
```

Use `macos-aarch64` as the platform name on Apple silicon. When the binaries
cannot run on the packaging host (a cross build), pass the registry list as a
fifth argument, for example
`scripts/package.sh target/x86_64-unknown-linux-gnu/release dist/stage dist/out linux-x86_64 dist/commands-expected.txt`.
With GNU tar, the archive records mode 0755 for executables, 0644 for other
files and owner 0:0.

## Verification

Both verification scripts extract the package into a new temporary directory
whose path contains spaces and Chinese characters, and they never use
`agentcmd`. Every tool is called by its explicit path, with PATH limited to the
package folder, so other programs with the same names cannot produce a false
pass. They write only inside that directory, leave PATH and shell profiles
unchanged, and print `PASS`, `FAIL` or `NOT_RUN` for each check:

- **Package integrity:** `COMMANDS.txt` against the registry list, every listed
  file present, no unlisted executables in the root, `link`/`agentcmd`
  placement, `[` being a real file, docs and shell files present. Windows also
  checks that no executable imports `VCRUNTIME*`/`MSVCP*`. Linux reports
  `ldd` results and the highest glibc symbol version.
- **Each command alone:** every executable is copied by itself into an
  empty directory and run with `--version`, with PATH set to that directory.
- **Direct use:** `grep -n`, `ls -lah`, `wc -l`, stdin, pipelines, Chinese and
  space paths, stderr and exit codes, `echo`/`printf` arguments, `[`/`test`
  rules, `cd`, `link`, `env`, `xargs`, `find -exec`, `timeout` (exit 124), and
  write operations (`mkdir touch cp mv rm`) inside the sandbox.
- **Shells:** CMD runs `echo.exe`/`cd.exe` instead of its builtins. In
  PowerShell, aliases stay aliases while `ls.exe`, `sort.exe` and `[.exe`
  select the package tools. Bash builtins stay builtins while `env echo` and
  PATH-first lookups select the package tools. `shell/cd.ps1` and
  `shell/cd.bash` work without PATH changes and can be undone. A session PATH
  change is undone when the session ends.

Changing the persistent user PATH and running the installer would change the
real user environment, so the local verifiers report those checks as
`NOT_RUN`. The release workflow runs the installer on a disposable CI runner.

## Windows installer (Inno Setup)

The installer uses [Inno Setup 6](https://jrsoftware.org/isinfo.php). Stage
the package into `dist\windows-x86_64` as shown above, then run from the
repository root:

```powershell
iscc /DAppVersion=0.2.0 packaging\agent-commands.iss
```

The output is `dist/Agent-Commands-0.2.0-Windows-Setup.exe`. It installs the
whole staged package for the current user (default
`%LOCALAPPDATA%\Programs\Agent Commands`). The optional *Add the install
directory to my user PATH* task is unchecked by default. When selected, it
appends the folder to the user PATH, so System32 programs keep their names.
Uninstalling removes the installed files and that PATH entry. The Start menu
entries *Agent Commands Terminal* (Command Prompt with the folder at the front
of PATH for that window) and *Quick Start* are conveniences, not required
entry points. Silent install: `Setup.exe /VERYSILENT /DIR=<folder>`, with
`/TASKS=addtopath` to opt into PATH. Silent uninstall:
`"<folder>\unins000.exe" /VERYSILENT`.

## Release workflow and legacy installers

`.github/workflows/release.yml` builds and verifies the Windows ZIP, the Linux
x86-64 tar.gz (built on Ubuntu 22.04, so it requires glibc 2.35 or newer), the
macOS arm64 tar.gz and the Inno Setup installer. It then creates a combined
`SHA256SUMS.txt`. The installer smoke test installs into a runner temp
directory, verifies the installed folder with `verify-package.ps1`,
uninstalls, and checks that the files are gone. To build without publishing,
run the workflow manually with `tag` set to a commit, branch or tag and leave
`publish` unchecked (the default), then download the `release-assets`
artifact. Pushing a version tag publishes a GitHub release. The tag must equal
`v` followed by the version in `Cargo.toml`.

`windows.iss` and `linux.iss` are legacy IronSetup scripts. Both install the
staged package: for `linux.iss`, copy the output of `scripts/package.sh` into
`packaging/payload/` and compile on Linux so executable modes are kept.
