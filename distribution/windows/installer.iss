; Inno Setup script. Values are passed by release.yml via /D defines.
#ifndef AppName
  #define AppName "GoldShop"
#endif
#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef AppId
  #define AppId "goldshop"
#endif
; Multi-size app icon (16…256, written by tool/make_app_icon.py / release.yml).
#ifndef SetupIcon
  #define SetupIcon AddBackslash(SourcePath) + "..\..\windows\runner\resources\app_icon.ico"
#endif

; App data (database, session, settings) lives in %APPDATA%\app.goldshop\…
; (path_provider's support directory), never under {app}: installing a new
; version over the old one - including the app's silent one-tap update -
; keeps it.
[Setup]
AppId={#AppId}
AppName={#AppName}
AppVersion={#AppVersion}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
OutputDir={#OutDir}
OutputBaseFilename={#OutName}
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
SetupIconFile={#SetupIcon}
UninstallDisplayIcon={app}\{#AppExe}
CloseApplications=yes

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"

[Run]
; Refresh the shell icon cache so shortcuts show the new icon (failures ignored).
Filename: "{sys}\ie4uinit.exe"; Parameters: "-show"; Flags: runhidden skipifdoesntexist
Filename: "{app}\{#AppExe}"; Description: "Launch {#AppName}"; Flags: nowait postinstall skipifsilent
; In-app update: the app runs this installer with /VERYSILENT ... /RELAUNCH=1
; and exits; start it again once the new files are in place.
; Wait first: relaunching the instant the files land can hit a sharing
; violation (0xc0000043) while antivirus still scans the new files.
Filename: "{app}\{#AppExe}"; Flags: nowait runasoriginaluser; Check: RelaunchAfterUpdate; BeforeInstall: WaitBeforeRelaunch

[Code]
procedure WaitBeforeRelaunch;
begin
  Sleep(3000);
end;

function RelaunchAfterUpdate: Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:RELAUNCH|0}') = '1');
end;
