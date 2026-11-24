[Setup]
AppId=AgentCommands.Linux
AppName=Agent Commands Linux
AppVersion=0.2.0
AppPublisher=Agent Commands
DefaultDirName={localappdata}\Programs\AgentCommands
DefaultGroupName=Agent Commands
PrivilegesRequired=lowest
Uninstallable=yes
Compression=zip
SourceDir=payload
OutputBaseFilename=Agent-Commands-0.2.0-Linux-x86_64
LicenseFile=LICENSE
InfoAfterFile=QuickStart.txt

[Files]
; Legacy IronSetup script. The payload is the package staged by
; scripts/package.sh (every command, [ as a copy of test, COMMANDS.txt, docs,
; QuickStart.txt, compat/agentcmd and shell/).
Source: "*"; DestDir: "{app}"; Flags: ignoreversion
Source: "compat\*"; DestDir: "{app}\compat"; Flags: ignoreversion
Source: "shell\*"; DestDir: "{app}\shell"; Flags: ignoreversion
