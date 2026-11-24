# Agent Commands

Native, standalone Linux-style command-line tools for Windows, Linux and macOS.
The toolkit has 115 commands (`grep`, `ls`, `wc`, `sed`, `awk`, `find`, `tar`,
`curl` and more). Each one is its own executable: you type the command name and its
arguments. You don't need a launcher, an `agentcmd` prefix, a language runtime or
an AI agent. Commands implement the documented subsets in
[Linux commands](docs/spec/linux-commands/README.md).

Windows (PowerShell or Command Prompt, in the extracted folder):

```powershell
.\grep.exe -n "TODO" notes.txt
.\ls.exe -lah
.\wc.exe -l notes.txt
```

Linux or macOS (in the extracted folder):

```sh
./grep -n "TODO" notes.txt
./ls -lah
./wc -l notes.txt
```

After you [add the folder to PATH](#optional-add-the-folder-to-path) and
[confirm how the names resolve](#name-conflicts-and-deterministic-calls), you
can type plain names such as `grep -n TODO notes.txt`.

## Downloads and system requirements

| Platform | Package | Minimum system | Needed at run time |
|---|---|---|---|
| Windows x64 | `agent-commands-<version>-windows-x86_64.zip` (portable); optional `Agent-Commands-<version>-Windows-Setup.exe` | Windows 10 or Windows Server 2016 or later, x64 | Only DLLs that ship with Windows (kernel32, the Universal C Runtime `api-ms-win-crt-*`, ws2_32, …). No Visual C++ Redistributable. |
| Linux x86-64 | `agent-commands-<version>-linux-x86_64.tar.gz` | glibc 2.35 or newer, for example Ubuntu 22.04+, Debian 12+, RHEL/Rocky/Alma 9+, Fedora 36+ | Only glibc: `libc.so.6` (plus `libm.so.6` for `awk`) and the dynamic loader. A native build may also link `libgcc_s.so.1`, which every glibc distribution provides. Not for musl distributions such as Alpine, or for other CPU architectures. |
| macOS Apple silicon | `agent-commands-<version>-macos-aarch64.tar.gz` | macOS 11 Big Sur or later, arm64 | System libraries only. Intel Macs are not packaged. |

The prebuilt packages do not need Rust, Python, Node.js, Git Bash, WSL, an AI
agent or `agentcmd`. Time-zone data and TLS root certificates (for `curl`) are
built into the executables. Windows on ARM64 may run the x64 package under
emulation, but that is not tested. Other operating systems and versions are
not supported. Windows binaries are built on `windows-latest`, Linux binaries
on Ubuntu 22.04, and macOS binaries on `macos-latest` (see
[packaging](packaging/README.md)).

### Package contents

```text
agent-commands-<version>-<platform>/      (the archive root)
  grep(.exe) ls(.exe) wc(.exe) …          every command, one standalone executable each
  [(.exe)                                 a regular copy of test, which acts as [ by its name
  extras\link.exe                         Windows only: the link tool, kept off PATH (see below)
  compat/agentcmd(.exe)                   optional legacy multi-call interface (not needed)
  COMMANDS.txt                            every command name and its file, tab separated
  QuickStart.txt README.md LICENSE NOTICE.md
  shell/cd.ps1 shell/cd.bash              optional `cd` integrations for the current shell
  Agent Commands.cmd                      Windows only: opens Command Prompt with the folder on PATH
```

On Linux and macOS, `link` sits in the package root like every other command.
No command needs another file from the package. You can copy a single
executable, such as `grep.exe` or `[`, to an empty folder and run it there.

## Using the tools

### Run by explicit path

This always works and never depends on PATH, aliases or shell builtins:

```powershell
C:\Tools\agent-commands\grep.exe -n TODO notes.txt      # Windows, any shell
& 'C:\Tools\agent commands\sort.exe' data.txt            # PowerShell, path with spaces
"C:\Tools\agent commands\sort.exe" data.txt              # Command Prompt, path with spaces
```

```sh
~/agent-commands/grep -n TODO notes.txt
"$HOME/agent commands/sort" data.txt
```

Every command reads standard input and writes standard output, so the tools
combine in pipelines, for example
`.\cat.exe notes.txt | .\sort.exe | .\uniq.exe -c` or
`./cat notes.txt | ./sort | ./uniq -c`.

### Optional: add the folder to PATH

PATH is a convenience, not a requirement. Nothing in the package changes PATH,
shell profiles or existing commands on its own.

For the current window only (closing the window undoes it):

```powershell
$env:PATH = "C:\Tools\agent-commands;$env:PATH"          # PowerShell
```

```bat
set "PATH=C:\Tools\agent-commands;%PATH%"                 & rem Command Prompt
```

```sh
export PATH="$HOME/agent-commands:$PATH"; hash -r         # Bash / Zsh
```

`Agent Commands.cmd` in the Windows package opens a Command Prompt window that
has the folder at the front of PATH. Nothing outside that window changes.

To keep the folder on PATH for your user account:

- **Windows:** use *Settings › System › About › Advanced system settings ›
  Environment Variables* and add the folder to the user `Path`. To undo, remove
  the entry. Alternatively, select the installer's optional *Add the install
  directory to my user PATH* task. That task is not selected by default, and
  uninstalling removes the entry. A user PATH entry comes after the system PATH,
  so Windows' own `sort.exe`, `find.exe`, `curl.exe`, `tar.exe`, `timeout.exe`
  and similar programs still take precedence for those names.
- **Linux/macOS:** add `export PATH="$HOME/agent-commands:$PATH"` to your
  `~/.bashrc` or `~/.zshrc` yourself. To undo, delete that line.

### Name conflicts and deterministic calls

Many of these names already mean something in your shell. Plain names follow
each shell's normal rules: aliases, functions and builtins first, then PATH in
order. A name with a path or a `.exe` suffix skips the alias and builtin lookup.

| Environment | Names that resolve elsewhere first | Deterministic call |
|---|---|---|
| PowerShell 7 aliases/functions | `cat cd cp diff echo kill ls mv ps pwd rm rmdir sleep sort tee` (aliases), `mkdir` (function) | `ls.exe` (searches PATH) or `.\ls.exe` / full path |
| Windows PowerShell 5.1 | the same, plus the `curl` alias (Invoke-WebRequest) | `curl.exe` or a full path |
| Command Prompt builtins | `cd date echo mkdir rmdir` | `echo.exe`, `.\echo.exe` or a full path; the `.exe` suffix bypasses the builtin |
| Bash/Zsh builtins | `[ cd echo false kill printf pwd read test true` | `./echo`, a full path, or `env echo` (env searches PATH) |
| Windows programs (System32) | `curl.exe expand.exe find.exe hostname.exe sort.exe tar.exe timeout.exe tree.com whoami.exe` | a full path, or put the folder *before* System32 in a session PATH |
| Visual Studio / MSVC | `link.exe` (the linker) | `extras\link.exe` by path; see [link](#link-on-windows) |
| Linux/macOS system tools | most names (in `/usr/bin`, `/bin`) | a path, or put the folder first in PATH |

To check what a name resolves to before you use it:

```powershell
Get-Command grep -All          # PowerShell: aliases, functions and every grep.exe on PATH
where.exe sort                 # Command Prompt / PowerShell: executables in search order
```

```sh
type -a grep                   # Bash/Zsh: builtins, functions and every file on PATH
```

All tools read and write UTF-8. Output shown directly in a console window is
displayed correctly. When PowerShell captures output from native programs or
pipes it between them, it decodes that output with `[Console]::OutputEncoding`
and encodes pipeline input with `$OutputEncoding`. In Windows PowerShell 5.1,
`$OutputEncoding` is ASCII by default. To keep non-ASCII text such as Chinese
intact, set both first:

```powershell
[Console]::OutputEncoding = $OutputEncoding = [Text.UTF8Encoding]::new($false)
```

Command Prompt pipes (`cat.exe a.txt | sort.exe`) and Bash pipes pass bytes
through unchanged.

### Special commands

#### cd

An external program cannot change the working directory of the shell that
started it, so `cd` is a special case. The `cd` executable only checks a
directory and prints its absolute path. It exits 0 on success and 1 with a
message on standard error otherwise. Use your shell's own `cd` to change
directories. Alternatively, load the included integration, which makes `cd`
in the current shell call the bundled `cd` executable and then change
directory. It uses the `cd` executable next to the `shell` folder, so PATH
does not need to change:

```powershell
. 'C:\Tools\agent-commands\shell\cd.ps1'     # PowerShell; cd.exe output is read as UTF-8
# undo: Remove-Item Alias:cd -Force; Set-Alias -Name cd -Value Set-Location -Option AllScope -Scope Global -Force
#       Remove-Item Function:Invoke-AgentCd, Variable:AgentCommandsCd
```

```sh
source ~/agent-commands/shell/cd.bash         # Bash
# undo: unset -f cd; unset __agent_commands_cd
```

Both integrations affect only the current session. Opening a new window also
undoes them. `cd -` requires `OLDPWD` to be set.

#### [ and test

`[` is a regular copy of the `test` executable that switches to bracket syntax
when its file name is `[`. `[` requires `]` as its last argument, and
`[ --help` / `[ --version` print help and version. `test --help` follows GNU
`test`: it is a one-argument expression that is true, so it prints nothing and
exits 0. Exit status is 0 for true, 1 for false and 2 for errors.
`echo` keeps its documented option handling (`-n`, `-e`, `-E`), and
`--help`/`--version` work as in GNU echo. Calling the file is shell-specific:

```powershell
.\test.exe 1 -eq 1; $LASTEXITCODE               # PowerShell: test.exe is the same program
& '.\[.exe' 1 -eq 1 ']'                         # PowerShell 7
& (Get-Command ([WildcardPattern]::Escape("$PWD\[.exe"))) 1 -eq 1 ']'   # Windows PowerShell 5.1
```

```bat
"[.exe" 1 -eq 1 ] & echo %ERRORLEVEL%           & rem Command Prompt
```

```sh
"./[" 1 -eq 1 ]; echo $?                        # Bash; plain [ is the shell builtin
```

#### link on Windows

`link` creates a hard link (`link FILE1 FILE2`). On Windows, `link.exe` is
also the name of the Visual Studio (MSVC) linker, and build tools find the
linker through PATH. The package therefore keeps this tool in
`extras\link.exe`, which is not part of the folder you add to PATH, and you
call it by path:

```powershell
C:\Tools\agent-commands\extras\link.exe original.txt hardlink.txt
```

Do not add `extras` to a PATH used for builds. On Linux and macOS, `link` is
in the package root.

## Commands

[`COMMANDS.txt`](#package-contents) in each package lists every command and its
file. The same list is built from the command registry at packaging time and
checked against the package contents.

| Category | Commands |
|---|---|
| Shell, environment and scripting | `[` `cd` `echo` `env` `false` `printenv` `printf` `pwd` `test` `true` `xargs` `yes` |
| Search, inspection and agent tools | `cmp` `curl` `diff` `egrep` `fgrep` `find` `grep` `less` `list` `rg` `search` `tree` `which` |
| Filesystem and paths | `basename` `chmod` `cp` `dirname` `link` `ln` `ls` `mkdir` `mktemp` `mv` `pathchk` `readlink` `realpath` `rm` `rmdir` `stat` `touch` `truncate` `unlink` |
| Text viewing and reporting | `cat` `column` `comm` `fold` `head` `nl` `paste` `pr` `read` `rev` `sort` `tac` `tail` `tee` `unexpand` `uniq` `wc` |
| Text transformation and records | `awk` `csplit` `cut` `expand` `file` `fmt` `join` `od` `patch` `ptx` `sed` `split` `tr` `tsort` `xxd` |
| System information and processes | `arch` `date` `df` `du` `free` `hostname` `kill` `nproc` `pgrep` `pkill` `ps` `sleep` `timeout` `uname` `uptime` `whoami` |
| Numbers and sequences | `expr` `factor` `numfmt` `seq` `shuf` |
| Encoding, checksums and archives | `b2sum` `base32` `base64` `basenc` `cksum` `dos2unix` `gunzip` `gzip` `md5sum` `sha1sum` `sha224sum` `sha256sum` `sha384sum` `sha512sum` `sum` `tar` `unix2dos` `zcat` |

### Examples

```sh
search 'fn\s+main' src
search -F -i 'todo' .
search --json -g '*.rs' 'error' src
list --max-depth 2 src
list --all --no-ignore .
env read --start 20 --end 50 src/main.rs
env read --start 20 --limit 30 src/main.rs
diff --context 3 old.txt new.txt
```

Use `--` before positional arguments that begin with a dash. Arguments must be valid UTF-8. Commands write result data to standard output and errors to standard error. Search returns **0** for matches, **1** for none and **2** for errors; diff returns **0** for equal files, **1** for differences and **2** for errors. `cat`, `cd`, `df`, `find`, `head`, `less`, `ps`, `pwd`, and `tail` return **1** for errors; `ls` returns **1** for minor errors and **2** for serious errors; the new Phase 1 utilities normally return **1** for errors (`sort`, `test`, `[` and grep use **2** for usage errors); `list` and `read` return **2** for errors; `curl -f` returns **22** for HTTP error responses. Search can emit partial results before reporting an error, so always check the exit status.

### Text pipelines

The registry includes 115 names: the original 17, these 29 Phase 1 names, 32 Phase 2 names, 13 Phase 3 names, 16 Phase 4 names, and 8 Phase 5 names:

`wc sort uniq cut tr tee echo printf true false test [ seq tac nl paste comm fold expand unexpand yes basename dirname xargs env printenv sleep egrep fgrep`.

Each is a standalone executable; in packages `[` is a regular copy of `test`. `egrep` and `fgrep` select extended and fixed-string grep. `head -z` and `tail -z` process NUL-delimited records; `cat -u` is accepted. Grep additionally supports NUL records and filenames, byte offsets, initial tabs, stdin labels, exclude files, and directory/device actions. Use each command's `--help` for the supported options.

Examples:

```sh
seq 1 5
cut -d, -f2 data.csv
sort -t, -k2,2n data.csv
env -i PATH=/usr/bin:/bin printenv PATH
```

Text processing uses byte order and ASCII classes in the C locale. `wc -m` explicitly counts UTF-8 characters, including one character per invalid byte. `seq` uses exact decimal steps unless scientific notation or a custom format requires floating point. `printf`, `seq`, and `sort -g` use `f64`. `sort` spills to a stable external merge when its 256 MiB memory budget (or `-S`) is exceeded; `-T` and `--batch-size` control its temporary storage and merge fan-in. Broken output pipes exit silently with status 0. The full specification and documented exceptions are in [Linux commands](docs/spec/linux-commands/README.md) and its [known differences](docs/spec/linux-commands/07-phases.md).

On Windows, `echo`, `tee`, `sort`, and `sleep` can conflict with PowerShell commands, while `expand` and `sort` also conflict with System32 executables. Use `name.exe` or an explicit executable path to select this implementation (see [name conflicts](#name-conflicts-and-deterministic-calls)).

### Filesystem, checksums and system information

Filesystem and system commands include `mkdir rm rmdir cp mv touch ln link unlink realpath readlink stat du
mktemp date md5sum sha1sum sha224sum sha256sum sha384sum sha512sum b2sum cksum
sum base64 base32 basenc truncate nproc hostname arch uptime`.

Run `<name> --help` for the supported options. Filesystem commands accept
Unix paths on every platform. Windows permissions use 0644 for files and 0755 for
directories or executable extensions, with write bits removed for read-only files.
Creating symlinks on Windows requires Developer Mode or an elevated shell.
On Windows, `link.exe` ships in `extras\` because the MSVC linker has the same
name; call it by path (see [link on Windows](#link-on-windows)). `hostname` and `uptime` also overlap Windows commands.

Checksums and base encodings stream input. `date` uses bundled timezone data;
Windows system information omits unavailable load-average and login-user fields.
`hostname HOSTNAME` is deliberately rejected as an unprivileged operation.
See the specification's known differences for platform details and date limits.

### Search

`search [OPTIONS] PATTERN [PATH...]` uses the Rust `regex` crate syntax, matches each line independently and defaults to the current directory. `-F` searches a literal string; `-i` ignores case. Results are `path:line:text` by default; `--no-line-number` omits the line number. Use `--json` for newline-delimited JSON objects with `path` (string), `line_number` (one-based integer), and `text` (string); JSON is preferable when paths or lines contain colons. `-g GLOB` filters traversed files and can be repeated; explicit file arguments bypass glob filtering.

Directory traversal skips hidden entries and honors ignore rules supplied by the `ignore` crate. `--hidden` includes hidden entries, while `--no-ignore` disables ignore files; use both to include both categories. Explicit files are searched regardless of these traversal filters. Traversal does not follow symlinks; an explicitly named symlink to a file is opened. Files containing a NUL byte are skipped; other invalid UTF-8 is reported as an error. Files are read fully into memory, and traversal result order is not guaranteed. `search` accepts `-` as an explicit standard-input path; `rg` also detects piped standard input when no path is given. Both load each input fully into memory.

### List

`list [OPTIONS] [PATH]` outputs sorted, `/`-separated paths relative to the requested directory. It skips dot-prefixed names and common generated directories (`target`, `node_modules`, `venv`, `__pycache__`, and version-control directories) by default. Unlike search, it does not interpret `.gitignore` files. `--all` includes dot-prefixed entries; `--no-ignore` includes common generated directories; `--dirs` also lists directories. `--max-depth N` limits traversal: direct children have depth 1, and depth 0 returns no entries. Symlinks are listed but not followed during traversal. For paths with newlines or non-UTF-8 names, this line-based output may be ambiguous or lossy.

### Read and diff

`read` accepts UTF-8 text and prints one-based line numbers. `--start` and `--end` are inclusive; `--limit` caps the number of displayed lines. A start beyond the end of a file produces no output. Lines are read incrementally and reading stops at the selected end or limit; a single long line can still consume substantial memory. Invalid UTF-8 beyond the selected range is not read or validated. Line terminators are normalized in output.

`diff` compares two files (or `-` for stdin) and prints normal format by default. Use `-u` for unified output, `-c`/`-C N` for context output, or `-y`/`-W N` for side-by-side output. It supports `-u`, `-U N`, `--unified[=N]`, `-q`, `-s`, `-r`, `-N`, `-w`, `-b`, `-B`, `-i`, `--strip-trailing-cr`, `-a`, and `--label`. Two directory operands compare their direct entries; `-r` also descends into common subdirectories. A file and a directory compare the file with the entry of the same name inside the directory. Non-UTF-8 or NUL-containing files are reported as `Binary files A and B differ` unless `-a`/`--text` is used, which compares and prints their original bytes. Case folding and whitespace handling use ASCII rules, as in the C locale. Very large inputs can consume substantial memory.

### Additional commands

These commands accept the GNU, BSD, and ripgrep options that coding agents such as Claude Code typically use: bundled short flags (`-rn`, `-sSL`, `-lah`), attached values (`-A3`, `-m1`), and `--opt=value`. `--color[=WHEN]` works as described in [Colors and terminal formatting](#colors-and-terminal-formatting). On Windows, printed paths use `/` so they can be pasted back into Bash. Git for Windows aliases `ls` and `grep` to `ls -F --color=auto --show-control-chars` and `grep --color=auto`; both forms work. Unsupported options fail with exit status 2 and a message instead of producing different output.

- `grep` defaults to GNU basic regular expressions (`a\|b`, `\(x\)`), with `-E`, `-F`, and `-P` (Rust regex; no lookaround or backreferences). It supports `-r`/`-R` with `--include`, `--exclude`, `--exclude-dir`; `-i -v -w -x -o -n -c -l -L -q -s -H -h -m`; `-A/-B/-C/-NUM` context; repeated `-e` and `-f FILE`; binary file detection with `-a` and `-I`.
- `rg` shares the `search` engine and supports `-l`, `-c`, `--count-matches`, `-o`, `-q`, `-A/-B/-C`, `-t/-T`, `-g` (including `!` negation), `--iglob`, `-U`, `-w -x -v -S -s -i -F`, `-m`, `-M/--max-columns`, `-d`, `--max-filesize`, `-L`, `--sort/--sortr` (including with `--files`), `--column`, `-0`, `--hidden`, `-u/-uu/-uuu`, and `--no-ignore`. `-P` uses Rust regex syntax.
- `ls` supports `-a -A -l -h -F -p -R -t -S -r -d -1 -x -U -v -G -o -g -n`, `--group-directories-first`, and `--time-style`. `-h` means human-readable sizes; use `--help` for help. `-l` prints a GNU-like line with mode, link count, size, and UTC modification time; owner and group use native identifiers and names where available. `pwd` accepts `-L` and `-P`.
- `find` evaluates GNU-style expressions with `!`/`-not`, `-a`, `-o`, and parentheses. Tests include `-name`, `-iname`, `-path`, `-ipath`, `-regex` (Rust syntax), `-type`, `-empty`, `-size`, `-newer`, `-mtime`, and `-mmin`. Actions include `-print`, `-print0`, `-printf`, `-ls`, `-prune`, `-quit`, `-delete`, `-exec`, and `-execdir`. `-maxdepth`, `-mindepth`, `-depth`, and `-L` are also supported. Results are listed in pre-order with entries sorted by name.
- `cat` supports `-n -b -s -E -T -v -A -e -t`. `head` and `tail` support `-n`, `-c`, `-NUM`, `-q`, and `-v`. `head -n -N` prints everything except the last N lines, and `tail -n +N` starts at line N. `tail -f`/`-F` follow files, with `--pid` and `-s`.
- `less FILE` provides a basic interactive pager on a terminal; Space, Enter, b, g, G, and q navigate. `-N` adds line numbers, and common flags such as `-R -S -F -X` are accepted. Piped input or redirected output is copied without interactive paging.
- `ps` lists processes in its compact default format and also accepts `aux`, `-ef`, `-W`, `-o FIELDS`, `-p`, `-u`, `-C`, `--sort`, `--no-headers`, and `--json`. `df` supports `-h -H -k -m -B -T -P -l -t -x` and `--output`. TTY and CPU time are not available and are shown as `?`.
- `curl URL` supports HTTP(S) with bundled flags (`-fsSL`), `-I -i -v -k -X -H -A -e -b -u`, `-d`/`--data-raw`/`--data-binary`/`--data-urlencode`/`--json`/`-G`, `-o`/`-O`/`--create-dirs`/`-D`, `-w` write-out variables, `-L`/`--max-redirs`, `-f`/`--fail-with-body` (exit 22), `-m`/`--connect-timeout`, `--retry`, and `-x` proxies. Multipart `-F` is rejected. Response header names are printed in lowercase, and `--compressed` does not decode responses. `-d` and custom methods may change server state, and `-o` writes the chosen local file.

Use `--help` on each command for the implemented options. Standard input is selected by `-` for `cat`, `head`, `tail`, `grep`, `search`, and `rg`.

### Additional data and formatting commands

`join od split csplit fmt pr shuf tsort numfmt factor expr pathchk ptx` are standalone executables. Duplicate join groups and permuted indexes spill to private temporary files. `factor` supports u128 values using certified prime factors; `expr` uses checked i128 arithmetic. See each command's help for options and the known-differences table for required GNU exceptions. Attribution for the MIT-licensed formatting components is in [NOTICE.md](NOTICE.md).

### Additional Linux tools

`sed which tree uname whoami timeout kill pgrep pkill free cmp rev column dos2unix unix2dos chmod` are standalone commands.

**Diff format change:** `diff` now defaults to GNU normal format. Use `diff -u` for unified output; `-c`/`-C` select context and `-y`/`-W` select side-by-side output.

On Windows, `tree`, `whoami`, `timeout` and `kill` conflict with system executables or PowerShell commands. Use `NAME.exe` or the executable's full path to select this implementation. Unix permission bits map to the Windows read-only attribute for chmod; signal delivery terminates the selected process, while timeout uses a Job Object for its owned process tree.


### Programs, archives and binary inspection

Program, archive and inspection commands include `awk tar gzip gunzip zcat patch xxd file`. AWK supports records,
arrays, functions, arithmetic, regular expressions, and file redirection;
command pipes and `system()` are deliberately unsupported. Function-call
nesting is limited to 1024; regex compilation has explicit resource budgets.
Use each command's help and the specification for the supported subset.

Gzip handles concatenated members and validates trailers. Tar supports plain
and gzip archives and rejects extraction through symlinks or parent components.
Patch applies unified and Git text patches with atomic file installation. Xxd
dumps and reverses bytes; file identifies a documented signature/text subset.
Windows also supplies a `tar.exe` in System32; select this implementation with
its explicit executable path.

## Colors and terminal formatting

Each command colors and formats its own output, like GNU coreutils, GNU grep
and ripgrep do. Nothing needs to wrap the command:

| Command | On a terminal |
|---|---|
| `ls` | Names colored by type (`LS_COLORS` honored, GNU defaults otherwise); entries laid out in columns |
| `grep`, `egrep`, `fgrep` | Matches, file names, line numbers and separators colored (`GREP_COLORS` honored) |
| `rg`, `search` | Matches, paths and line numbers colored (`--colors` honored); matches grouped under file headings with line numbers |
| `diff` | Headers bold, hunks cyan, removed lines red, added lines green |
| `df`, `ps` | Bold header row; `df` colors `Use%` green/yellow/red |

Whether a command colors its output is decided in this order:

1. The command's own `--color[=WHEN]` option (`always`, `never`, `auto`), where it has one.
2. `AGENTCMD_COLOR=always|never|auto` in the environment.
3. `auto`, or `never` when `NO_COLOR` is set.

`auto` colors only when stdout is a terminal and `TERM` is not `dumb`. Piped
or captured output, which is what coding agents read, stays plain and
byte-for-byte unchanged, and so does the terminal-only layout (`ls` columns, `rg`
headings). Column width comes from `COLUMNS`, then the terminal size, then 80.
On Windows, console virtual-terminal processing is enabled automatically, and
`auto` stays plain if the console cannot enable it.

```bash
ls                                  # colored columns in a terminal
ls --color=always | less -R         # keep colors through a pipe
grep --color=never -n TODO src/*.rs
AGENTCMD_COLOR=never rg fn src      # turn colors off for every command
```

## Known differences from GNU

The complete, case-linked list is maintained in the specification's
[known differences](docs/spec/linux-commands/07-phases.md). Key contracts are:

| Area | Behavior |
|---|---|
| Output pipes | A closed output pipe exits quietly with status 0. |
| Terminals | ls, grep, rg, diff, df and ps can format/color terminal output automatically; captured output stays plain. |
| Windows | Globs are not expanded. Permissions/ownership use the documented Windows mapping; POSIX signals use native process termination. |
| Numeric limits | expr uses checked i128; printf, seq and general numeric sorting use f64; od long double uses f64. Date/calendar values are limited to years -9999 through 9999. |
| Required semantics | UTF-8 counting/reversal, seq precision, printenv option permutation, test string comparisons and several error statuses follow the specification even where Ubuntu GNU differs. |
| Existing behavior | ls owner/group placeholders, its colour alias and grep -L selection-status behavior are retained. |
| Filesystem protection | Roots, symlink traversal and source/output/backup collisions follow the documented preservation policies. |
| Older references | Required CRC32B, cp/mv update modes, information options and converter aliases may exceed the Ubuntu reference's interface. |
| AWK | Command pipes/system() are unsupported; recursion and regex compilation have documented limits. Random sequences are implementation-defined. Required gawk extensions are supported independently of --posix reference restrictions. |
| sed / patch / file | sed pattern backreferences are unsupported; patch accepts unified/Git text patches and uses the specified batch skip policy; file implements the listed signature/text subset. |

Optional release performance comparisons are available with
`cargo test --release --locked --test perf_smoke -- --ignored --nocapture`.
They verify output digests and report timings against GNU tools; timing targets
are observations rather than pass/fail thresholds.

## Building from source

Install Rust (stable) and run:

```sh
cargo build --release --bins --locked
cargo test --locked
```

Each command is built as its own executable in `target/release/` (`.exe` on
Windows). Every `src/bin/<name>.rs` entry point calls its command module
directly. All entry points share one Rust library at compile time, but no
executable loads another or starts `agentcmd` at run time. Commands that run
programs by design (`env`, `xargs`, `timeout`, `find -exec`/`-execdir`) start
the program you name, searched on PATH.

Build the portable packages from a release build:

```powershell
.\scripts\package.ps1 -BinaryDirectory .\target\release -StageDirectory .\dist\stage -OutputDirectory .\dist\out
.\scripts\verify-package.ps1 -Package .\dist\out\agent-commands-<version>-windows-x86_64.zip
```

```sh
scripts/package.sh target/release dist/stage dist/out linux-x86_64
scripts/verify-package.sh dist/out/agent-commands-<version>-linux-x86_64.tar.gz
```

See [packaging](packaging/README.md) for the package layout, the installer and
the verification checks.

## Compatibility: the agentcmd multi-call interface

Earlier releases presented the tools through `agentcmd <command> ...`. That
interface is kept for compatibility as `compat/agentcmd(.exe)` in each package.
It is optional: no standalone command needs it, and it is not in the package
root, so adding the package folder to PATH does not add it.

```sh
compat/agentcmd grep -n TODO notes.txt     # same as: grep -n TODO notes.txt
compat/agentcmd --list                     # one registry name per line
compat/agentcmd --help [COMMAND]
compat/agentcmd --version                  # agentcmd <version> (multi-call binary)
```

`agentcmd` without arguments reports `agentcmd: missing argument` and exits 1.
A copy or link of `agentcmd` named after a command (for example `x86_64-sort`)
runs that command. The packaging scripts use `agentcmd --list` at build time
to read the command registry.

## Development

Automated CLI tests use temporary directories and owned process fixtures.
Run `cargo fmt --check`, `cargo clippy --all-targets --locked -- -D warnings`,
and `cargo test --locked`. On Linux, run the enabled GNU reference suite with
`AGENTCMD_GNU_DIFF=1 cargo test --locked --test gnu_diff`.
