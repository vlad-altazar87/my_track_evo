; My Track Evo — установщик Windows (Inno Setup 6).
; Сборка: ISCC.exe /DMyAppVersion=X.Y.Z installer\setup.iss
; (после flutter build windows --release). Установка per-user, без админа.

#define MyAppName "My Track Evo"
#define MyAppExeName "my_track_evo.exe"
#ifndef MyAppVersion
#define MyAppVersion "0.0.0"
#endif

[Setup]
AppId={{7C9E4B1A-3D5F-4E8A-9B2C-51D30A2F6E01}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher=Vladimir Deryabov
AppPublisherURL=https://github.com/vlad-altazar87/my_track_evo
DefaultDirName={localappdata}\Programs\My Track Evo
DefaultGroupName={#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
OutputDir=..\build\windows\installer
OutputBaseFilename=my_track_evo-windows-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no
SetupIconFile=..\windows\runner\resources\app_icon.ico

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall skipifsilent
