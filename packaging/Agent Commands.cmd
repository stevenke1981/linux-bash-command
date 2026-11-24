@echo off
rem Convenience launcher: opens Command Prompt with this folder at the front of
rem PATH for this window only. The tools also run without it, by path.
set "PATH=%~dp0;%PATH%"
echo Agent Commands tools are at the front of PATH in this window.
echo Type command names such as grep, ls, wc, sed, sort, find, tar and curl.
echo COMMANDS.txt lists every command; link is extras\link.exe.
echo Type exit to close this window. No other PATH or setting is changed.
cmd.exe /k
