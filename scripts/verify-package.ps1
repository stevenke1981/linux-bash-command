[CmdletBinding()]
param(
    # Portable ZIP produced by package.ps1, or an extracted/installed directory.
    [Parameter(Mandatory = $true)] [string] $Package,
    # Optional registry list (one name per line, e.g. from `agentcmd --list` at
    # build time). When given, COMMANDS.txt must contain exactly these names.
    [string] $ExpectedList,
    # Optional Markdown report path.
    [string] $Report,
    # Keep the temporary verification directory for inspection.
    [switch] $KeepWorkDirectory
)
# Verifies a Windows package without agentcmd: every tool is run by its explicit
# path, with PATH limited to the package (or to a directory holding only that
# tool), inside a new temporary directory whose path contains spaces and
# Chinese characters. Nothing outside that directory is written; the user and
# system PATH are never modified. Results are PASS, FAIL or NOT_RUN.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Get-Text([int[]] $Codes) { -join ($Codes | ForEach-Object { [char] $_ }) }
$zh = Get-Text 0x4E2D, 0x6587          # "Chinese"
$zt = Get-Text 0x6E2C, 0x8A66          # "test"
$utf8 = [Text.UTF8Encoding]::new($false)
$results = [Collections.Generic.List[object]]::new()

function Add-Result([string] $Status, [string] $Name, [string] $Detail = '') {
    $results.Add([pscustomobject] @{ Status = $Status; Name = $Name; Detail = $Detail })
    $line = '{0,-8} {1}' -f $Status, $Name
    if ($Detail) { $line += " - $Detail" }
    Write-Output $line
}
function Test-Case([string] $Name, [scriptblock] $Body) {
    try {
        $failure = & $Body
        if ($failure) { Add-Result 'FAIL' $Name ([string] $failure) } else { Add-Result 'PASS' $Name }
    } catch {
        Add-Result 'FAIL' $Name "exception: $($_.Exception.Message)"
    }
}
function ConvertTo-CommandLine([string[]] $Arguments) {
    $parts = foreach ($argument in $Arguments) {
        if ($argument.Length -gt 0 -and $argument -notmatch '[\s"]') { $argument; continue }
        $builder = [Text.StringBuilder]::new('"')
        $slashes = 0
        foreach ($c in $argument.ToCharArray()) {
            if ($c -eq [char] 92) { $slashes++; continue }
            if ($c -eq '"') { [void] $builder.Append([char] 92, 2 * $slashes + 1) } else { [void] $builder.Append([char] 92, $slashes) }
            [void] $builder.Append($c)
            $slashes = 0
        }
        [void] $builder.Append([char] 92, 2 * $slashes).Append('"')
        $builder.ToString()
    }
    return ($parts -join ' ')
}
# Runs a program directly (no shell) and captures raw UTF-8 stdout/stderr.
function Invoke-Tool {
    param(
        [Parameter(Mandatory = $true)] [string] $File,
        [string[]] $Arguments = @(),
        [string] $Stdin,
        [string] $Cwd = $script:sandbox,
        [string] $PathValue = $script:pkg,
        [string] $RawArguments,
        [int] $TimeoutMs = 60000
    )
    $info = [Diagnostics.ProcessStartInfo]::new($File)
    $info.Arguments = if ($PSBoundParameters.ContainsKey('RawArguments')) { $RawArguments } else { ConvertTo-CommandLine $Arguments }
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.WorkingDirectory = $Cwd
    $info.EnvironmentVariables['PATH'] = $PathValue
    foreach ($name in 'AGENTCMD_COLOR', 'COLUMNS', 'POSIXLY_CORRECT', 'GREP_COLORS', 'LS_COLORS') {
        if ($info.EnvironmentVariables.ContainsKey($name)) { $info.EnvironmentVariables.Remove($name) }
    }
    # Child stdin must carry exactly the given bytes. .NET (Core) takes an explicit
    # encoding; .NET Framework (Windows PowerShell 5.1) uses Console.InputEncoding
    # and would write its UTF-8 BOM, so swap in a BOM-free encoding while starting.
    $savedInput = $null
    if ($info.GetType().GetProperty('StandardInputEncoding')) {
        $info.StandardInputEncoding = $utf8
    } else {
        try { $savedInput = [Console]::InputEncoding; [Console]::InputEncoding = $utf8 } catch { $savedInput = $null }
    }
    try {
        $process = [Diagnostics.Process]::Start($info)
    } finally {
        if ($savedInput) { try { [Console]::InputEncoding = $savedInput } catch { } }
    }
    $out = [IO.MemoryStream]::new()
    $err = [IO.MemoryStream]::new()
    $outTask = $process.StandardOutput.BaseStream.CopyToAsync($out)
    $errTask = $process.StandardError.BaseStream.CopyToAsync($err)
    if ($PSBoundParameters.ContainsKey('Stdin')) {
        $bytes = $utf8.GetBytes($Stdin)
        $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    }
    $process.StandardInput.Close()
    if (-not $process.WaitForExit($TimeoutMs)) {
        $process.Kill()
        throw "$([IO.Path]::GetFileName($File)) timed out after $TimeoutMs ms"
    }
    $outTask.Wait()
    $errTask.Wait()
    [pscustomobject] @{
        Code = $process.ExitCode
        Out = $utf8.GetString($out.ToArray())
        Err = $utf8.GetString($err.ToArray())
    }
}
function Format-Result($r) { "exit=$($r.Code) stdout=[$($r.Out)] stderr=[$($r.Err)]" }
# Returns the DLL names imported by a PE file.
function Get-PeImports([string] $Path) {
    $d = [IO.File]::ReadAllBytes($Path)
    $pe = [BitConverter]::ToInt32($d, 0x3c)
    $sections = [BitConverter]::ToUInt16($d, $pe + 6)
    $optionalSize = [BitConverter]::ToUInt16($d, $pe + 20)
    $optional = $pe + 24
    $directories = $optional + $(if ([BitConverter]::ToUInt16($d, $optional) -eq 0x20b) { 112 } else { 96 })
    $importRva = [BitConverter]::ToUInt32($d, $directories + 8)
    $table = for ($i = 0; $i -lt $sections; $i++) {
        $s = $optional + $optionalSize + 40 * $i
        [pscustomobject] @{
            Va = [BitConverter]::ToUInt32($d, $s + 12)
            Size = [Math]::Max([BitConverter]::ToUInt32($d, $s + 8), [BitConverter]::ToUInt32($d, $s + 16))
            Raw = [BitConverter]::ToUInt32($d, $s + 20)
        }
    }
    $offset = { param($rva) foreach ($t in $table) { if ($rva -ge $t.Va -and $rva -lt $t.Va + $t.Size) { return [int] ($rva - $t.Va + $t.Raw) } } }
    $o = & $offset $importRva
    while ($true) {
        $nameRva = [BitConverter]::ToUInt32($d, $o + 12)
        if ($nameRva -eq 0) { break }
        $n = & $offset $nameRva
        $end = [Array]::IndexOf($d, [byte] 0, $n)
        [Text.Encoding]::ASCII.GetString($d, $n, $end - $n)
        $o += 20
    }
}

# --- Isolated work area ---------------------------------------------------
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$root = Join-Path $temp ("agent-commands-verify-" + [Guid]::NewGuid().ToString('N').Substring(0, 12))
$pkg = Join-Path $root "$zh pkg"
$sandbox = Join-Path $root "$zt work"
$solo = Join-Path $root 'solo'
New-Item -ItemType Directory -Path $pkg, $sandbox, $solo | Out-Null
$originalPath = $env:PATH
$packagePath = (Resolve-Path -LiteralPath $Package).ProviderPath
if (Test-Path -LiteralPath $packagePath -PathType Container) {
    Get-ChildItem -LiteralPath $packagePath -Force | Copy-Item -Destination $pkg -Recurse
    $source = "directory $packagePath"
} else {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($packagePath, $pkg)
    $source = "archive $packagePath"
}
Write-Output "Verifying $source"
Write-Output "Work directory: $root"
function Get-Tool([string] $Name) { Join-Path $script:pkg $script:paths[$Name] }

# --- A. Package integrity -------------------------------------------------
$paths = [ordered] @{}
Test-Case 'A1 COMMANDS.txt lists every command with a path' {
    $file = Join-Path $pkg 'COMMANDS.txt'
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return 'COMMANDS.txt is missing' }
    foreach ($line in [IO.File]::ReadAllLines($file)) {
        $fields = $line.Split("`t")
        if ($fields.Count -ne 2) { return "malformed line: $line" }
        if ($paths.Contains($fields[0])) { return "duplicate name: $($fields[0])" }
        $paths[$fields[0]] = $fields[1]
    }
    if ($paths.Count -eq 0) { return 'COMMANDS.txt is empty' }
}
if ($ExpectedList) {
    Test-Case 'A2 COMMANDS.txt matches the registry list' {
        $expected = @([IO.File]::ReadAllLines((Resolve-Path -LiteralPath $ExpectedList).ProviderPath) | Where-Object { $_ })
        $actual = @($paths.Keys)
        $missing = @($expected | Where-Object { $actual -cnotcontains $_ })
        $extra = @($actual | Where-Object { $expected -cnotcontains $_ })
        if ($missing.Count -or $extra.Count) { return "missing=[$($missing -join ' ')] extra=[$($extra -join ' ')]" }
        if (($expected -join "`n") -cne ($actual -join "`n")) { return 'order differs from the registry' }
    }
} else {
    Add-Result 'NOT_RUN' 'A2 COMMANDS.txt matches the registry list' 'no -ExpectedList given'
}
Test-Case 'A3 every listed command file exists' {
    $missing = @($paths.Keys | Where-Object { -not (Test-Path -LiteralPath (Get-Tool $_) -PathType Leaf) })
    if ($missing.Count) { return "missing: $($missing -join ' ')" }
}
Test-Case 'A4 link and agentcmd are kept off the package root' {
    if ($paths['link'] -cne 'extras/link.exe') { return "link path is $($paths['link'])" }
    foreach ($name in 'link.exe', 'agentcmd.exe') {
        if (Test-Path -LiteralPath (Join-Path $pkg $name)) { return "$name is in the package root" }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $pkg 'compat\agentcmd.exe') -PathType Leaf)) { return 'compat\agentcmd.exe is missing' }
}
Test-Case 'A5 the package root holds only listed executables' {
    $listed = @($paths.Values)
    # An installed folder also holds the Inno Setup uninstaller (unins000.exe).
    $extra = @(Get-ChildItem -LiteralPath $pkg -File | Where-Object {
            $_.Extension -in '.exe', '.com', '.bat', '.ps1' -and $listed -notcontains $_.Name -and $_.Name -notmatch '^unins\d{3}\.exe$' })
    if ($extra.Count) { return "unlisted: $($extra.Name -join ' ')" }
}
Test-Case 'A6 documentation and shell integrations are included' {
    $missing = @('README.md', 'LICENSE', 'NOTICE.md', 'QuickStart.txt', 'COMMANDS.txt', 'Agent Commands.cmd', 'shell\cd.ps1', 'shell\cd.bash' |
        Where-Object { -not (Test-Path -LiteralPath (Join-Path $pkg $_) -PathType Leaf) })
    if ($missing.Count) { return "missing: $($missing -join ' ')" }
}
Test-Case 'A7 executables need no Visual C++ Redistributable' {
    $bad = foreach ($exe in Get-ChildItem -LiteralPath $pkg -Filter '*.exe' -File -Recurse) {
        $dlls = @(Get-PeImports $exe.FullName | Where-Object { $_ -match '(?i)^(vcruntime|msvcp|msvcr|concrt)' })
        if ($dlls.Count) { "$($exe.Name): $($dlls -join ',')" }
    }
    if ($bad) { return ($bad -join '; ') }
}

# --- B. Every command alone ----------------------------------------------
Test-Case "B1 each of the $($paths.Count) commands runs alone in an empty directory" {
    $failures = [Collections.Generic.List[string]]::new()
    $index = 0
    foreach ($name in $paths.Keys) {
        $dir = Join-Path $solo ($index++)
        New-Item -ItemType Directory -Path $dir | Out-Null
        $exe = Join-Path $dir ([IO.Path]::GetFileName($paths[$name]))
        Copy-Item -LiteralPath (Get-Tool $name) -Destination $exe
        $r = Invoke-Tool -File $exe -Arguments '--version' -Cwd $dir -PathValue $dir
        $ok = switch ($name) {
            'test' { $r.Code -eq 0 -and $r.Out -eq '' }        # one non-empty argument is true
            'false' { $r.Code -eq 1 -and $r.Out.StartsWith('false ') }
            { $_ -in 'egrep', 'fgrep' } { $r.Code -eq 0 -and $r.Out.StartsWith('grep ') }   # GNU-style grep variants
            default { $r.Code -eq 0 -and $r.Out.StartsWith("$name ") }
        }
        if (-not $ok -or $r.Err) { $failures.Add("$name $(Format-Result $r)") }
    }
    if ($failures.Count) { return ($failures -join '; ') }
}

# --- C. Direct use, arguments, streams, exit codes ------------------------
$notes = "first line`nTODO: $zh $zt`nlast line`n"
[IO.File]::WriteAllText((Join-Path $sandbox 'notes.txt'), $notes, $utf8)
$subdir = Join-Path $sandbox "$zh dir"
New-Item -ItemType Directory -Path $subdir | Out-Null
$spaced = "$zh dir\$zt file.txt"
[IO.File]::WriteAllText((Join-Path $sandbox $spaced), "$zh content`n", $utf8)

Test-Case 'C1 grep -n "TODO" notes.txt' {
    $r = Invoke-Tool (Get-Tool grep) '-n', 'TODO', 'notes.txt'
    if ($r.Code -ne 0 -or $r.Out -cne "2:TODO: $zh $zt`n" -or $r.Err) { Format-Result $r }
}
Test-Case 'C2 grep exit 1 on no match, 2 on a bad option' {
    $none = Invoke-Tool (Get-Tool grep) 'NOPE', 'notes.txt'
    $bad = Invoke-Tool (Get-Tool grep) '--no-such-option', 'x', 'notes.txt'
    if ($none.Code -ne 1 -or $none.Out -or $bad.Code -ne 2 -or -not $bad.Err -or $bad.Out) { "$(Format-Result $none) / $(Format-Result $bad)" }
}
Test-Case 'C3 ls -lah' {
    $r = Invoke-Tool (Get-Tool ls) '-lah'
    if ($r.Code -ne 0 -or $r.Out -notmatch 'notes\.txt' -or $r.Err) { Format-Result $r }
}
Test-Case 'C4 wc -l notes.txt and wc -l from stdin' {
    $file = Invoke-Tool (Get-Tool wc) '-l', 'notes.txt'
    $stdin = Invoke-Tool (Get-Tool wc) '-l' -Stdin "a`nb`n"
    if ($file.Out -cne "3 notes.txt`n" -or $stdin.Out -cne "2`n" -or $file.Code -or $stdin.Code) { "$(Format-Result $file) / $(Format-Result $stdin)" }
}
Test-Case 'C5 text pipeline cat | sort | head through stdin/stdout' {
    $a = Invoke-Tool (Get-Tool cat) 'notes.txt'
    $b = Invoke-Tool (Get-Tool sort) -Stdin $a.Out
    $c = Invoke-Tool (Get-Tool head) '-n', '1' -Stdin $b.Out
    if ($c.Out -cne "TODO: $zh $zt`n" -or $a.Code -or $b.Code -or $c.Code) { Format-Result $c }
}
Test-Case 'C6 OS pipe in cmd.exe resolves only package tools' {
    $r = Invoke-Tool $env:ComSpec -RawArguments '/d /s /c "cat.exe notes.txt | sort.exe -r | head.exe -n 1"'
    if ($r.Code -ne 0 -or $r.Out -cne "last line`n") { Format-Result $r }
}
Test-Case 'C7 Chinese and space paths (file, directory, recursive grep)' {
    $cat = Invoke-Tool (Get-Tool cat) $spaced
    $grep = Invoke-Tool (Get-Tool grep) '-rl', $zh, '.'
    $lines = @($grep.Out.TrimEnd("`n").Split("`n") | Sort-Object)
    $want = @('./notes.txt', "./$zh dir/$zt file.txt" | Sort-Object)
    if ($cat.Out -cne "$zh content`n" -or $cat.Code -or $grep.Code -or (($lines -join '|') -cne ($want -join '|'))) { "$(Format-Result $cat) / $(Format-Result $grep)" }
}
Test-Case 'C8 errors go to stderr with exit 1' {
    $r = Invoke-Tool (Get-Tool cat) 'missing.txt'
    if ($r.Code -ne 1 -or $r.Out -or $r.Err -notmatch 'missing\.txt') { Format-Result $r }
}
Test-Case 'C9 echo and printf arguments' {
    $e = Invoke-Tool (Get-Tool echo) '-n', "a  b $zh"
    $p = Invoke-Tool (Get-Tool printf) '%s|%d\n', 'x y', '42'
    if ($e.Out -cne "a  b $zh" -or $p.Out -cne "x y|42`n" -or $e.Code -or $p.Code) { "$(Format-Result $e) / $(Format-Result $p)" }
}
Test-Case 'C10 [ and test keep their argument and help rules' {
    $b = Get-Tool '['
    $true1 = Invoke-Tool $b '1', '=', '1', ']'
    $false1 = Invoke-Tool $b '1', '=', '2', ']'
    $missing = Invoke-Tool $b '1', '=', '1'
    $help = Invoke-Tool $b '--help'
    $testHelp = Invoke-Tool (Get-Tool test) '--help'
    $file = Invoke-Tool (Get-Tool test) '-f', 'notes.txt'
    if ($true1.Code -ne 0 -or $false1.Code -ne 1 -or $missing.Code -ne 2 -or -not $missing.Err -or
        $help.Code -ne 0 -or -not $help.Out.StartsWith('Usage: [') -or $testHelp.Code -ne 0 -or $testHelp.Out -or $file.Code -ne 0) {
        "true=$($true1.Code) false=$($false1.Code) missing=$($missing.Code) help=$(Format-Result $help) test--help=$(Format-Result $testHelp)"
    }
}
Test-Case 'C11 cd.exe validates and prints a directory only' {
    $r = Invoke-Tool (Get-Tool cd) "$zh dir"
    $bad = Invoke-Tool (Get-Tool cd) 'no-such-dir'
    $printed = [IO.Path]::GetFullPath($r.Out.TrimEnd("`n"))
    if ($r.Code -ne 0 -or $printed -ne $subdir -or $bad.Code -ne 1 -or -not $bad.Err) { "$(Format-Result $r) / $(Format-Result $bad)" }
}
Test-Case 'C12 extras\link.exe creates a hard link' {
    [IO.File]::WriteAllText((Join-Path $sandbox 'a.txt'), "one`n", $utf8)
    $r = Invoke-Tool (Get-Tool link) 'a.txt', 'b.txt'
    [IO.File]::AppendAllText((Join-Path $sandbox 'a.txt'), "two`n", $utf8)
    $b = [IO.File]::ReadAllText((Join-Path $sandbox 'b.txt'))
    if ($r.Code -ne 0 -or $b -cne "one`ntwo`n") { "$(Format-Result $r) b.txt=[$b]" }
}
Test-Case 'C13 env runs a package program from PATH' {
    $r = Invoke-Tool (Get-Tool env) 'FOO=bar baz', 'printenv', 'FOO'
    if ($r.Code -ne 0 -or $r.Out -cne "bar baz`n") { Format-Result $r }
}
Test-Case 'C14 xargs runs echo from PATH' {
    $r = Invoke-Tool (Get-Tool xargs) 'echo' -Stdin "a`nb`n"
    if ($r.Code -ne 0 -or $r.Out -cne "a b`n") { Format-Result $r }
}
Test-Case 'C15 find -exec runs a package program' {
    $r = Invoke-Tool (Get-Tool find) '.', '-name', 'notes.txt', '-exec', 'wc', '-l', '{}', ';'
    if ($r.Code -ne 0 -or $r.Out -cne "3 ./notes.txt`n") { Format-Result $r }
}
Test-Case 'C16 timeout exit 0 for a finished child and 124 on expiry' {
    $ok = Invoke-Tool (Get-Tool timeout) '10', 'sleep', '0.1'
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $late = Invoke-Tool (Get-Tool timeout) '0.5', 'sleep', '10'
    if ($ok.Code -ne 0 -or $late.Code -ne 124 -or $watch.Elapsed.TotalSeconds -gt 8) { "$(Format-Result $ok) / $(Format-Result $late) after $($watch.Elapsed.TotalSeconds)s" }
}
Test-Case 'C17 mkdir, touch, cp, mv and rm inside the sandbox' {
    $codes = @(
        (Invoke-Tool (Get-Tool mkdir) '-p', "$zh tree/a b").Code
        (Invoke-Tool (Get-Tool touch) "$zh tree/a b/x.txt").Code
        (Invoke-Tool (Get-Tool cp) "$zh tree/a b/x.txt", "$zh tree/y.txt").Code
        (Invoke-Tool (Get-Tool mv) "$zh tree/y.txt", "$zh tree/z.txt").Code
    )
    $exists = Test-Path -LiteralPath (Join-Path $sandbox "$zh tree\z.txt")
    $rm = Invoke-Tool (Get-Tool rm) '-r', "$zh tree"
    if (($codes -ne 0).Count -or -not $exists -or $rm.Code -or (Test-Path -LiteralPath (Join-Path $sandbox "$zh tree"))) { "codes=$codes exists=$exists rm=$(Format-Result $rm)" }
}
Test-Case 'C18 sed, sha256sum and base64 on stdin' {
    $sed = Invoke-Tool (Get-Tool sed) '-n', '2p', 'notes.txt'
    $sha = Invoke-Tool (Get-Tool sha256sum) -Stdin 'abc'
    $b64 = Invoke-Tool (Get-Tool base64) -Stdin "$zh"
    if ($sed.Out -cne "TODO: $zh $zt`n" -or $sha.Out -cne "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad  -`n" -or $b64.Out -cne "5Lit5paH`n") {
        "$(Format-Result $sed) / $(Format-Result $sha) / $(Format-Result $b64)"
    }
}

# --- D. Windows shells, name conflicts and optional integrations ----------
Test-Case 'D1 cmd.exe runs name.exe instead of its echo/cd builtins' {
    $echo = Invoke-Tool $env:ComSpec -RawArguments '/d /s /c "echo.exe -n x"' -Cwd $pkg
    $cd = Invoke-Tool $env:ComSpec -RawArguments '/d /s /c "cd.exe ."' -Cwd $pkg
    $full = Invoke-Tool $env:ComSpec -RawArguments ('/d /s /c ""' + (Get-Tool echo) + '" -n y"') -PathValue "$env:SystemRoot\System32"
    if ($echo.Out -cne 'x' -or -not $cd.Out -or $full.Out -cne 'y') { "$(Format-Result $echo) / $(Format-Result $cd) / $(Format-Result $full)" }
}
$hostExe = (Get-Process -Id $PID).Path
$child = Join-Path $root 'child.ps1'
[IO.File]::WriteAllText($child, @'
param([string] $Pkg, [string] $Sandbox, [string] $Dir, [string] $Mode, [string] $Out)
$ErrorActionPreference = 'Stop'
$r = [ordered] @{}
if ($Mode -eq 'path') {
    $before = $env:PATH
    $env:PATH = "$Pkg;$env:PATH"
    $r.lsType = [string] (Get-Command ls).CommandType
    $r.lsExe = (Get-Command ls.exe).Source
    $r.sortExe = (Get-Command sort.exe).Source
    $r.linkInPkg = @(Get-Command link.exe -All -ErrorAction SilentlyContinue | Where-Object { $_.Source -like "$Pkg\*" }).Count
    Set-Location -LiteralPath $Sandbox
    $r.grep = [string] (grep.exe -c TODO notes.txt)
    # Native output is decoded with [Console]::OutputEncoding and native input is
    # encoded with $OutputEncoding (ASCII in 5.1); UTF-8 keeps Chinese text intact.
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $OutputEncoding = [Text.UTF8Encoding]::new($false)
    $r.utf8 = (cat.exe notes.txt | grep.exe TODO) -ceq (Get-Content -LiteralPath notes.txt -Encoding UTF8)[1]
    # [ is a wildcard character for the 5.1 call operator; test.exe is the same program.
    if ($PSVersionTable.PSVersion.Major -ge 6) {
        & "$Pkg\[.exe" 1 -eq 1 ']'
    } else {
        & (Get-Command -Name ([Management.Automation.WildcardPattern]::Escape("$Pkg\[.exe"))) 1 -eq 1 ']'
    }
    $r.bracket = $LASTEXITCODE
    test.exe 1 -eq 2
    $r.test = $LASTEXITCODE
    $env:PATH = $before
    $r.restored = -not (Get-Command grep.exe -ErrorAction SilentlyContinue | Where-Object { $_.Source -like "$Pkg\*" })
} else {
    Set-Location -LiteralPath $Sandbox
    . "$Pkg\shell\cd.ps1"
    cd $Dir
    $r.after = (Get-Location).ProviderPath
    $ErrorActionPreference = 'Continue'
    cd 'no-such-dir' 2>$null
    $ErrorActionPreference = 'Stop'
    $r.stayed = (Get-Location).ProviderPath
    Remove-Item Alias:cd -Force
    Set-Alias -Name cd -Value Set-Location -Option AllScope -Scope Global -Force
    Remove-Item Function:Invoke-AgentCd, Variable:AgentCommandsCd
    $r.undone = (Get-Alias cd).Definition
    cd ..
    $r.native = (Get-Location).ProviderPath
}
[IO.File]::WriteAllText($Out, ($r | ConvertTo-Json -Compress), [Text.UTF8Encoding]::new($false))
'@, $utf8)
function Invoke-Child([string] $Mode) {
    $out = Join-Path $root "child-$Mode.json"
    $r = Invoke-Tool $hostExe -Arguments '-NoProfile', '-NonInteractive', '-File', $child, $pkg, $sandbox, "$zh dir", $Mode, $out -PathValue $originalPath
    if ($r.Code -ne 0) { throw "child PowerShell failed: $(Format-Result $r)" }
    Get-Content -LiteralPath $out -Raw -Encoding UTF8 | ConvertFrom-Json
}
Test-Case 'D2 PowerShell: aliases stay, name.exe and [.exe select package tools; session PATH is undone' {
    $j = Invoke-Child 'path'
    if ($j.lsType -ne 'Alias' -or $j.lsExe -ne (Join-Path $pkg 'ls.exe') -or $j.sortExe -ne (Join-Path $pkg 'sort.exe') -or
        $j.linkInPkg -ne 0 -or $j.grep -ne '1' -or -not $j.utf8 -or $j.bracket -ne 0 -or $j.test -ne 1 -or -not $j.restored) { $j | ConvertTo-Json -Compress }
}
Test-Case 'D3 shell\cd.ps1 changes the session directory without PATH and can be undone' {
    $j = Invoke-Child 'cd'
    if ($j.after -ne $subdir -or $j.stayed -ne $subdir -or $j.undone -ne 'Set-Location' -or $j.native -ne $sandbox) { $j | ConvertTo-Json -Compress }
}
Test-Case 'D4 the verifier left the parent PATH unchanged' {
    if ($env:PATH -cne $originalPath) { 'PATH changed' }
}
Add-Result 'NOT_RUN' 'D5 persistent user PATH and Inno Setup install/uninstall' 'changes the real user environment; covered by the release workflow on a CI runner'

# --- Summary --------------------------------------------------------------
$counts = $results | Group-Object Status -NoElement | ForEach-Object { "$($_.Name)=$($_.Count)" }
Write-Output "Summary: $($counts -join ' ')"
if ($Report) {
    $lines = @("# Windows package verification", '', "- Source: $source", "- Date: $((Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm')) UTC",
        "- Host: $([Environment]::OSVersion.VersionString), PowerShell $($PSVersionTable.PSVersion)", "- Summary: $($counts -join ' ')", '',
        '| Result | Check | Detail |', '|---|---|---|')
    $lines += $results | ForEach-Object { "| $($_.Status) | $($_.Name) | $(($_.Detail -replace '\|', '\|') -replace "`r?`n", ' ') |" }
    [IO.File]::WriteAllText([IO.Path]::GetFullPath($Report), (($lines -join "`n") + "`n"), $utf8)
}
if (-not $KeepWorkDirectory) { Remove-Item -LiteralPath $root -Recurse -Force }
if (@($results | Where-Object Status -eq 'FAIL').Count) { exit 1 }
exit 0
