#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#ifndef AppRuntime
  #define AppRuntime "win-x64"
#endif

#ifndef AppArchitecture
  #define AppArchitecture "x64compatible"
#endif

#ifndef PublishDir
  #define PublishDir "..\dist\windows-win-x64"
#endif

[Setup]
AppId={{41D5D289-4338-41F8-B1B5-91AE3E6DA451}
AppName=CCNotify
AppVersion={#AppVersion}
AppVerName=CCNotify {#AppVersion}
AppPublisher=CCNotify
VersionInfoVersion={#AppVersion}
VersionInfoProductVersion={#AppVersion}
VersionInfoProductName=CCNotify
VersionInfoDescription=CCNotify Windows Installer
DefaultDirName={localappdata}\Programs\CCNotify
DefaultGroupName=CCNotify
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed={#AppArchitecture}
ArchitecturesInstallIn64BitMode={#AppArchitecture}
MinVersion=10.0
OutputDir=..\dist
OutputBaseFilename=CCNotify-{#AppVersion}-{#AppRuntime}-Setup
SetupIconFile=..\web\src\app\favicon.ico
UninstallDisplayIcon={app}\CCNotify.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
CloseApplicationsFilter=CCNotify.exe
RestartApplications=no

[Tasks]
Name: "startup"; Description: "Start CCNotify when I sign in"; GroupDescription: "Additional options:"; Flags: checkedonce
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional options:"; Flags: unchecked
Name: "wsl"; Description: "Configure CCNotify for installed WSL distributions"; GroupDescription: "Additional options:"; Flags: checkedonce

[Files]
Source: "{#PublishDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\CCNotify"; Filename: "{app}\CCNotify.exe"; WorkingDir: "{app}"
Name: "{group}\Uninstall CCNotify"; Filename: "{uninstallexe}"
Name: "{autodesktop}\CCNotify"; Filename: "{app}\CCNotify.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "CCNotify"; ValueData: """{app}\CCNotify.exe"" --background"; Flags: uninsdeletevalue; Tasks: startup

[Run]
Filename: "{app}\CCNotify.exe"; Parameters: "--install-hook"; StatusMsg: "Connecting CCNotify to Claude Code..."; Flags: runhidden waituntilterminated
Filename: "{app}\CCNotify.exe"; Parameters: "--install-wsl-hooks"; StatusMsg: "Configuring CCNotify in WSL..."; Flags: runhidden waituntilterminated; Tasks: wsl
Filename: "{app}\CCNotify.exe"; Parameters: "--background"; WorkingDir: "{app}"; Description: "Launch CCNotify"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\CCNotify.exe"; Parameters: "--uninstall-hook"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveClaudeHook"
Filename: "{app}\CCNotify.exe"; Parameters: "--uninstall-wsl-hooks"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveWslHooks"
