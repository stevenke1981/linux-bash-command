# Standalone native tools: change and acceptance report

Branch `feat/standalone-native-tools` (from `main` at 799d556), 2026-11-24.

## Goal

The standalone executables are the primary interface: `grep.exe -n TODO notes.txt`
on Windows and `./grep -n TODO notes.txt` on Linux, without `agentcmd`, a
launcher, PATH changes or an AI agent. `agentcmd` remains an optional
compatibility interface.

## Starting point (verified in code)

- Every registry name except `[` already had its own `src/bin/<name>.rs`
  entry point: 114 binaries plus `agentcmd`. Each entry point calls its command
  module directly through the shared library (`agentcmd::run_with_status` is a
  pass-through hook). No standalone binary starts `agentcmd` or another tool.
  `tests/option_coverage.rs` already checked that every registry name has a
  binary.
- `[` is the `test` binary, which switches to bracket syntax when argv[0] is
  `[`.
- Gaps: Windows packages left out `link.exe`, which was then reachable only as
  `agentcmd link`. Unix packages shipped `[` as a symlink to `test`, so the file
  could not be copied alone. `agentcmd` sat next to the tools and the docs led
  with it. Unix packaging was inline YAML. No package carried a command list,
  and no script checked package contents. The installer's PATH task was
  checked by default. `shell/cd.ps1` required PATH and garbled non-ASCII
  directory names.

## Changes

| Area | Change |
|---|---|
| Rust sources | None. Command semantics, exit codes, streams, colors and help/version special cases are unchanged. |
| Windows package (`scripts/package.ps1`) | Root: every tool `.exe` and `[.exe` (copy of `test.exe`). `extras\link.exe` sits outside the PATH folder. `compat\agentcmd.exe`. Generated `COMMANDS.txt`, with a self-check that every listed file exists and that the root has no unlisted executables. |
| Unix package (`scripts/package.sh`, new) | Same layout. `[` is a regular copy of `test`, and `link` is in the root. Uses GNU tar modes 0755/0644 with owner 0:0. Bash 3.2 compatible (macOS). Accepts a pre-generated list for cross builds. |
| Verification (`scripts/verify-package.ps1`, `scripts/verify-package.sh`, new) | Extract into a temporary path containing spaces and Chinese characters, without `agentcmd`, with PATH limited to the package. Report PASS/FAIL/NOT_RUN. The Bash script also runs under Git Bash. |
| `shell/cd.ps1`, `shell/cd.bash` | Prefer the bundled `cd` next to `shell/`, so PATH is optional, with PATH as the fallback. Document how to undo. `cd.ps1` decodes `cd.exe` output as UTF-8, which fixes Chinese paths. |
| Installer (`packaging/agent-commands.iss`) | Installs the staged tree, including `extras`, `compat` and `COMMANDS.txt`. The PATH task is opt-in (unchecked). Shortcuts are documented as conveniences. Adds a Quick Start shortcut. |
| CI | `build.yml`: every OS packages and verifies its archive. `release.yml`: Windows and Unix archives come from the package scripts and are verified. The installer smoke test verifies the installed folder without `agentcmd`, checks that PATH is unchanged, uninstalls, and checks that the files are removed. |
| Docs | README rewritten around direct use: requirements, layout, explicit paths, optional PATH with undo, a conflict table, and the `cd`/`[`/`link` special cases. `agentcmd` moved to a compatibility section. QuickStart files, `packaging/README.md`, and spec `01` §5.1 (v1.1), `03` link, `06` CI and spec README goal 5 updated. |

A `+crt-static` build flag was evaluated and dropped. With the current
toolchain, binaries with and without it both import only Windows system DLLs
(UCRT `api-ms-win-crt-*`, kernel32, …) and no `VCRUNTIME140.dll`. The
verifier checks this on every build.

## Command and platform inventory

- 115 commands (`COMMANDS.txt`, registry order): `[` plus the 114 names in
  `src/bin/`. The categorized list is in README → Commands.
- Windows x64 ZIP: 114 root `.exe` files (113 tools plus `[.exe`), with
  `extras\link.exe` as the 115th command, `compat\agentcmd.exe`, docs,
  `shell\`, and `Agent Commands.cmd`. Total 124 files.
- Linux x86-64 / macOS arm64 tar.gz: 115 root executables, `compat/agentcmd`,
  docs and `shell/`. Total 123 files.
- Build-time only: Rust toolchain, the shared `agentcmd` library (statically
  linked into each tool), and `agentcmd --list`, which packaging uses as the
  single command list.
- Run time: Windows 10 / Server 2016+ x64 system DLLs only. Linux: glibc
  ≥ 2.35 (`libc.so.6`; `awk` and `compat/agentcmd` also use `libm.so.6`).
  macOS 11+ arm64 system libraries.

## Acceptance results

### Local Windows host (Windows 11 Pro 22631, PowerShell 7.7.0 and Windows PowerShell 5.1)

| Result | Check |
|---|---|
| PASS | `cargo fmt --check`, `cargo clippy --all-targets --locked -- -D warnings` |
| PASS | `cargo test --locked`: 170 suites, 2,204 passed, 0 failed, 1 ignored (opt-in performance test) |
| PASS | `verify-package.ps1` on the final ZIP under PowerShell 7.7: 30 PASS, 0 FAIL, 1 NOT_RUN |
| PASS | `verify-package.ps1` on the final ZIP under Windows PowerShell 5.1: 30 PASS, 0 FAIL, 1 NOT_RUN |
| PASS | `verify-package.sh` under Git Bash on the extracted Windows package: 27 PASS, 0 FAIL, 2 NOT_RUN (no `ldd`; shell profiles) |
| PASS | `tests/shell_cd.bash` under Git Bash (PATH fallback of `cd.bash`) |
| PASS | Linux tar.gz cross-built with cargo-zigbuild for glibc 2.35, packaged by `package.sh`, statically checked: list equals the registry, all modes 0755, `[` a regular file, no links, docs 0644, owners 0:0, ELF needs only `libc.so.6`/`libm.so.6`, highest symbol GLIBC_2.34 |
| PASS | Documented snippets: `"[.exe" 1 -eq 1 ]` in CMD gives 0/1/2 for true, false and missing `]`. The PowerShell 7 and 5.1 `[.exe` forms and `test.exe` work. The UTF-8 encoding line fixes 5.1 pipelines. |
| NOT_RUN | Running Linux binaries: there is no Linux runtime on this host (WSL has no distribution, no Docker). Covered by `build.yml`/`release.yml` (`verify-package.sh` on Ubuntu). |
| NOT_RUN | macOS build and verification: no macOS host. Covered by CI. |
| NOT_RUN | Inno Setup installer build, install and uninstall: Inno Setup is not installed, and installing would change the real user environment. Covered by the `release.yml` smoke test on a disposable runner. |
| NOT_RUN | Persistent user PATH changes: excluded so the real user environment is not changed. |
| NOT_RUN | `AGENTCMD_GNU_DIFF=1 cargo test --test gnu_diff`: Linux only (CI `gnu-diff` job). No Rust code changed. |
| NOT_RUN | CI workflows themselves: nothing was pushed (per instructions). The YAML parses; steps reuse the locally tested scripts. |

Verifier checks (both platforms unless noted):

- A: `COMMANDS.txt` matches the registry; every file is present; no unlisted
  root executables; `link`/`agentcmd` placement; `[` is a real file; docs are
  present. Windows: no `VCRUNTIME*`/`MSVCP*` imports. Linux: `ldd` and glibc
  report.
- B: each of the 115 tools is copied alone into an empty folder and runs
  `--version` with PATH set to that folder. `test --version` stays silent and
  true; `false` exits 1; `egrep`/`fgrep` report as `grep`, as in GNU.
- C: `grep -n TODO notes.txt` (exit 0/1/2), `ls -lah`, `wc -l` from a file and
  from stdin, a stdin/stdout pipeline and an OS pipeline (CMD on Windows),
  Chinese and space paths, stderr with exit 1, `echo`/`printf` arguments, the
  `[`/`test` rules (`--help`, missing `]` → 2), `cd` (prints the path; missing
  directory → 1), `link` (verified hard link), `env`, `xargs`, `find -exec`,
  `timeout` (0 and 124), and `mkdir/touch/cp/mv/rm` inside the sandbox, plus
  `sed`, `sha256sum` and `base64` on stdin.
- D (Windows): CMD runs `echo.exe`/`cd.exe` rather than its builtins. In
  PowerShell, aliases are untouched, `ls.exe`/`sort.exe` resolve to the
  package when it is first on PATH, the package adds no `link.exe` to PATH,
  `[.exe`/`test.exe` work, UTF-8 pipelines work, and a session PATH change is
  undone. `cd.ps1` works without PATH and can be undone.
- D (Bash): builtins stay builtins; `type -P`, `command -v` and `env echo`
  select the package; `cd.bash` works without PATH and can be undone.

### Final local packages (git-ignored `dist/standalone-0.2.0/`)

| File | Bytes | SHA-256 |
|---|---|---|
| `windows/agent-commands-0.2.0-windows-x86_64.zip` | 33,001,884 | `145df5934c3bc67ebcce552deabb870bf46aae7c87828348dacf73ee5e2eb27f` |
| `linux/agent-commands-0.2.0-linux-x86_64.tar.gz` (local cross build, not runtime-tested) | 35,412,879 | `ecf2f1ad87a0494dc300332c8f360270babf8a739d9f23ddb7fa181f5d9d5bf2` |

The verification reports are next to them. Official release archives come from
`release.yml` (Linux built natively on Ubuntu 22.04).

## Known limitations and compatibility notes

- `cd` cannot change the parent shell's directory. The executable only
  validates and prints a path. Use the shell's own `cd` or the optional
  `shell/` integration.
- Windows `link.exe` is reachable only by path (`extras\link.exe`). This is
  intentional, so that the MSVC linker is never shadowed.
- Windows PowerShell 5.1 treats `[` as a wildcard in `& '.\[.exe'`. Use
  `test.exe`, or the documented `Get-Command`/`WildcardPattern.Escape` form.
  PowerShell 7 accepts `& '.\[.exe'`.
- PowerShell decodes captured native output with `[Console]::OutputEncoding`.
  5.1 also encodes pipeline input as ASCII. Non-ASCII text needs the documented
  UTF-8 line. Console display, CMD pipes and Bash pipes are unaffected.
- A user PATH entry (the installer's opt-in task, or manual) comes after
  System32. Windows' own `curl.exe expand.exe find.exe hostname.exe sort.exe
  tar.exe timeout.exe tree.com whoami.exe` keep precedence for plain names.
  Use full paths or a session PATH with the folder first.
- Existing error messages such as `option '--debug' is not supported by
  agentcmd` keep their text, so the documented stderr does not change.
- Linux packages require glibc 2.35+ x86-64 (no musl/Alpine, no ARM). macOS
  packages are arm64 only. Windows on ARM64 is untested.
- Moving `agentcmd.exe` to `compat\` means scripts that called `agentcmd` from
  the installed folder on PATH must call `compat\agentcmd.exe` or the
  standalone tool instead.
