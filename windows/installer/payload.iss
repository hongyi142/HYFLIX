[Setup]
AppId=HYFLIX
AppName=HYFLIX
AppVersion={#MyVersion}
DefaultDirName={localappdata}\Programs\HYFLIX
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\hyflix.exe
OutputBaseFilename=payload
Compression=lzma2/fast
SolidCompression=yes
DisableProgramGroupPage=yes
RestartApplications=no
CloseApplications=no

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"

[Icons]
Name: "{userprograms}\HYFLIX"; Filename: "{app}\hyflix.exe"
Name: "{userdesktop}\HYFLIX"; Filename: "{app}\hyflix.exe"; Tasks: desktopicon
