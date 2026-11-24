# Optional PowerShell integration: makes `cd` in the current session use the
# bundled cd.exe (which only validates and prints a directory) and then change
# the session's own location. No PATH change is required:
#     . 'C:\path\to\agent-commands\shell\cd.ps1'
# It falls back to the first cd.exe on PATH when the package's cd.exe is not
# next to this directory. Undo in the same session (or open a new session):
#     Remove-Item Alias:cd -Force
#     Set-Alias -Name cd -Value Set-Location -Option AllScope -Scope Global -Force
#     Remove-Item Function:Invoke-AgentCd, Variable:AgentCommandsCd
$global:AgentCommandsCd = Join-Path (Split-Path -Parent $PSScriptRoot) 'cd.exe'
function global:Invoke-AgentCd {
    if (Test-Path -LiteralPath $global:AgentCommandsCd -PathType Leaf) {
        $executable = $global:AgentCommandsCd
    } else {
        $executable = (Get-Command cd.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    }
    # cd.exe prints UTF-8; decode it as UTF-8 regardless of the console code page.
    $encoding = [Console]::OutputEncoding
    try {
        try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch { }
        $resolved = & $executable @args
        $status = $LASTEXITCODE
    } finally {
        try { [Console]::OutputEncoding = $encoding } catch { }
    }
    if ($status -ne 0) { return }
    Set-Location -LiteralPath $resolved
}
Set-Alias -Name cd -Value Invoke-AgentCd -Scope Global -Option AllScope -Force
