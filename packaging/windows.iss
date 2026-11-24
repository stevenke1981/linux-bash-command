[Setup]
AppId=AgentCommands.Tools
AppName=Agent Commands
AppVersion=0.2.0
AppPublisher=Agent Commands
DefaultDirName={localappdata}\Programs\Agent Commands
DefaultGroupName=Agent Commands
PrivilegesRequired=lowest
Uninstallable=yes
Compression=zip
ArchitecturesAllowed=x64compatible
SourceDir=..
OutputBaseFilename=Agent-Commands-0.2.0-Windows-Setup
LicenseFile=LICENSE
InfoAfterFile=packaging\QuickStart.txt

[Files]
; Legacy IronSetup script; agent-commands.iss (Inno Setup) is the maintained
; installer. Both install the package staged by scripts\package.ps1.
Source: "dist\windows-x86_64\*"; DestDir: "{app}"; Flags: ignoreversion
Source: "dist\windows-x86_64\extras\*"; DestDir: "{app}\extras"; Flags: ignoreversion
Source: "dist\windows-x86_64\compat\*"; DestDir: "{app}\compat"; Flags: ignoreversion
Source: "dist\windows-x86_64\shell\*"; DestDir: "{app}\shell"; Flags: ignoreversion

[Icons]
Name: "{group}\Agent Commands Terminal"; Filename: "{app}\Agent Commands.cmd"; WorkingDir: "{app}"; Comment: "Open a terminal with Agent Commands on PATH"
Name: "{group}\Uninstall Agent Commands"; Filename: "{uninstallexe}"
