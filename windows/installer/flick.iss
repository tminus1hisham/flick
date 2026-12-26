; Flick's Windows installer (Inno Setup 6). Per-user, so no administrator prompt.
; Build, from the repo root:
;   flutter build windows --release
;   ISCC.exe /DAppVersion=<pubspec version> windows\installer\flick.iss
; Add /DSourceDir=<folder> to package another build, such as the installed copy.
; Output: build\installer\Flick-Setup-<version>.exe

#ifndef AppVersion
  #error Pass /DAppVersion=<version from pubspec.yaml>
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
; Never change AppId: it is how a newer installer upgrades an older one.
AppId={{8F3C1E57-2B9A-4D6E-A1C4-5E0B7D92F613}
AppName=Flick
AppVersion={#AppVersion}
AppVerName=Flick {#AppVersion}
DefaultDirName={localappdata}\Programs\Flick
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
CloseApplications=yes
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\flick.exe
OutputDir=..\..\build\installer
OutputBaseFilename=Flick-Setup-{#AppVersion}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
; *.lib are link-time leftovers of the build, not needed to run.
Source: "{#SourceDir}\*"; DestDir: "{app}"; Excludes: "*.lib,*.exp,*.pdb"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Flick"; Filename: "{app}\flick.exe"
Name: "{autodesktop}\Flick"; Filename: "{app}\flick.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\flick.exe"; Description: "{cm:LaunchProgram,Flick}"; Flags: nowait postinstall skipifsilent
