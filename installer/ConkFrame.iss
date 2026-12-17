; ConkFrame Setup — Inno Setup, per-user install (ora admin/UAC).
; v0.4.3: pindah dari Program Files ke {localappdata}\Programs\ConkFrame
; biar drag & drop ora ke-block UIPI dan update ora minta admin terus.
#define AppName "ConkFrame"
#define AppVersion "0.5.3"
#define AppPublisher "Conk Labs"
#define AppExeName "ConkFrame.exe"
#define SourceDir "..\build\windows\x64\runner\Release"

[Setup]
AppId={{8F3A2B41-6C7D-4E5A-9B1C-0C04F12A9E40}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
VersionInfoVersion={#AppVersion}.0
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
MinVersion=10.0
OutputDir=..\dist
OutputBaseFilename=ConkFrame-Setup-v{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
CloseApplicationsFilter={#AppExeName}
RestartApplications=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Buat shortcut di Desktop"; GroupDescription: "Shortcut:"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Buka ConkFrame sekarang"; Flags: nowait postinstall skipifsilent runasoriginaluser

[Code]
function VersionPart(S: String; Index: Integer): Integer;
var
  I, Count, Start: Integer;
  Part: String;
begin
  Result := 0;
  Count := 0;
  Start := 1;
  for I := 1 to Length(S) + 1 do
  begin
    if (I > Length(S)) or (S[I] = '.') then
    begin
      if Count = Index then
      begin
        Part := Copy(S, Start, I - Start);
        Result := StrToIntDef(Part, 0);
        Exit;
      end;
      Count := Count + 1;
      Start := I + 1;
    end;
  end;
end;

function CompareVersions(A, B: String): Integer;
var
  I, PA, PB: Integer;
begin
  Result := 0;
  for I := 0 to 2 do
  begin
    PA := VersionPart(A, I);
    PB := VersionPart(B, I);
    if PA <> PB then
    begin
      if PA > PB then Result := 1 else Result := -1;
      Exit;
    end;
  end;
end;

function InitializeSetup(): Boolean;
var
  Installed: String;
begin
  Result := True;
  // Downgrade guard: tolak install versi lebih lama dari yang terpasang.
  if RegQueryStringValue(HKCU,
      'Software\Microsoft\Windows\CurrentVersion\Uninstall\{8F3A2B41-6C7D-4E5A-9B1C-0C04F12A9E40}_is1',
      'DisplayVersion', Installed) then
  begin
    if CompareVersions(Installed, '{#AppVersion}') > 0 then
    begin
      MsgBox('ConkFrame ' + Installed + ' sudah terpasang, lebih baru dari '
        + '{#AppVersion}' + '. Install dibatalkan biar ora downgrade.',
        mbError, MB_OK);
      Result := False;
    end;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Answer: Integer;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    Answer := MsgBox('Hapus juga setting ConkFrame di AppData?',
      mbConfirmation, MB_YESNO);
    if Answer = IDYES then
      DelTree(ExpandConstant('{userappdata}\ConkFrame'), True, True, True);
  end;
end;
