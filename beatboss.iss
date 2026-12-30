#define MyAppName "BeatBoss"
#define MyAppVersion "2.1.0"
#define MyAppPublisher "TheVolecitor"
#define MyAppURL "https://github.com/TheVolecitor/BeatBoss"
#define MyAppExeName "beatboss.exe"

[Setup]
AppId={{86753099-C5A2-4B18-8F3D-123456789ABC}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
AppComments=Fast, modular cross-platform music player powered by libmpv.
DefaultDirName={localappdata}\Programs\{#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=installer
OutputBaseFilename=BeatBoss-win64-{#MyAppVersion}
SetupIconFile=windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
LicenseFile=windows\installer\LICENSE_AGPLv3.txt
WizardImageFile=windows\installer\wizard_sidebar.bmp
WizardSmallImageFile=windows\installer\wizard_small.bmp
WizardStyle=modern
WizardResizable=no
Compression=lzma2/ultra64
SolidCompression=yes
CloseApplications=yes
RestartApplications=yes
ChangesAssociations=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Messages]
SetupWindowTitle={#MyAppName} {#MyAppVersion} Setup
WelcomeLabel1=Welcome to {#MyAppName}
WelcomeLabel2=You are about to install {#MyAppName} {#MyAppVersion} - a fast, modular music player with libmpv audio, themes, plugins, and lyrics card exports.%n%nClick Next to review the GNU AGPLv3 license and customize your setup.
LicenseLabel=License Agreement (AGPLv3)
LicenseLabel3=Please read the GNU Affero General Public License v3.0 (AGPLv3) below before continuing.
FinishedHeadingLabel={#MyAppName} is Ready
FinishedLabel=Setup has finished installing {#MyAppName} {#MyAppVersion} on your computer. Launch it now to start listening.

[Tasks]
Name: "desktopicon"; Description: "Create a &Desktop shortcut"; GroupDescription: "Shortcuts:"
Name: "associatefiles"; Description: "Associate .bbdat backups and .bbplugin files with {#MyAppName}"; GroupDescription: "Integration:"

[Files]
Source: "windows\custom_installer\beatboss_ui.dll"; Flags: dontcopy
Source: "build\windows\x64\runner\Release\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Classes\.bbdat"; ValueType: string; ValueName: ""; ValueData: "BeatBoss.Backup"; Flags: uninsdeletevalue; Tasks: associatefiles
Root: HKCU; Subkey: "Software\Classes\beatboss"; ValueType: string; ValueName: ""; ValueData: "URL:BeatBoss Protocol"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\beatboss"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\beatboss\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\BeatBoss.Backup"; ValueType: string; ValueName: ""; ValueData: "BeatBoss Backup File"; Flags: uninsdeletekey; Tasks: associatefiles
Root: HKCU; Subkey: "Software\Classes\BeatBoss.Backup\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName},0"; Tasks: associatefiles
Root: HKCU; Subkey: "Software\Classes\.bbplugin"; ValueType: string; ValueName: ""; ValueData: "BeatBoss.Plugin"; Flags: uninsdeletevalue; Tasks: associatefiles
Root: HKCU; Subkey: "Software\Classes\BeatBoss.Plugin"; ValueType: string; ValueName: ""; ValueData: "BeatBoss Plugin Bundle"; Flags: uninsdeletekey; Tasks: associatefiles
Root: HKCU; Subkey: "Software\Classes\BeatBoss.Plugin\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName},0"; Tasks: associatefiles

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Launch {#MyAppName} now"; Flags: nowait postinstall skipifsilent; Check: ShouldAutoLaunchSilent

[Code]
var
  CustomUiActive: Boolean;
  WelcomeDone: Boolean;
  UserCancelled: Boolean;

function PostMessage(hWnd: HWND; Msg: UINT; wParam, lParam: Longint): BOOL;
  external 'PostMessageW@user32.dll stdcall';
function GetWindowLong(hWnd: HWND; nIndex: Integer): Longint;
  external 'GetWindowLongW@user32.dll stdcall';
function SetWindowLong(hWnd: HWND; nIndex: Integer; dwNewLong: Longint): Longint;
  external 'SetWindowLongW@user32.dll stdcall';
function SetLayeredWindowAttributes(hwnd: HWND; crKey: Longword; bAlpha: Byte; dwFlags: Longword): BOOL;
  external 'SetLayeredWindowAttributes@user32.dll stdcall';
function ShowWelcomeWizard(InitialDir: string): Integer;
  external 'ShowWelcomeWizard@files:beatboss_ui.dll stdcall';
procedure GetSelectedInstallDir(OutBuf: string; MaxChars: Integer);
  external 'GetSelectedInstallDir@files:beatboss_ui.dll stdcall';
function GetDesktopShortcut(): Integer;
  external 'GetDesktopShortcut@files:beatboss_ui.dll stdcall';
function GetAssociateFiles(): Integer;
  external 'GetAssociateFiles@files:beatboss_ui.dll stdcall';
procedure UpdateInstallProgress(Current, MaxVal: Integer);
  external 'UpdateInstallProgress@files:beatboss_ui.dll stdcall';
function ShowInstallFinished(FinalDir: string): Integer;
  external 'ShowInstallFinished@files:beatboss_ui.dll stdcall';
procedure DestroyCustomWizard();
  external 'DestroyCustomWizard@files:beatboss_ui.dll stdcall';

function ShouldAutoLaunchSilent(): Boolean;
begin
  Result := not CustomUiActive;
end;

function TrimNullTerminated(const S: string): string;
var
  P: Integer;
begin
  P := Pos(#0, S);
  if P > 0 then
    Result := Copy(S, 1, P - 1)
  else
    Result := S;
end;

procedure InitializeWizard();
begin
  CustomUiActive := not WizardSilent();
  WelcomeDone := False;
  UserCancelled := False;

  if CustomUiActive then
  begin
    WizardForm.Position := poDesigned;
    WizardForm.BorderStyle := bsNone;
    WizardForm.Width := 100;
    WizardForm.Height := 100;
    WizardForm.Left := -32000;
    WizardForm.Top := -32000;
    SetWindowLong(WizardForm.Handle, -20,
      GetWindowLong(WizardForm.Handle, -20) or $00080000 or $00000080);
    SetLayeredWindowAttributes(WizardForm.Handle, 0, 0, $00000002);
  end;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := False;
  if CustomUiActive then
  begin
    if (PageID = wpLicense) or (PageID = wpSelectDir) or
       (PageID = wpSelectProgramGroup) or (PageID = wpSelectTasks) or
       (PageID = wpReady) or (PageID = wpPreparing) then
    begin
      Result := True;
    end;
  end;
end;

procedure CurPageChanged(CurPageID: Integer);
var
  Res: Integer;
  DirBuf: string;
  ErrCode: Integer;
begin
  if not CustomUiActive then
    Exit;

  if (CurPageID = wpWelcome) and (not WelcomeDone) then
  begin
    WelcomeDone := True;
    Res := ShowWelcomeWizard(WizardForm.DirEdit.Text);
    if Res = 0 then
    begin
      UserCancelled := True;
      DestroyCustomWizard();
      WizardForm.Close;
      Exit;
    end;

    SetLength(DirBuf, 1024);
    GetSelectedInstallDir(DirBuf, 1024);
    DirBuf := TrimNullTerminated(DirBuf);
    if DirBuf <> '' then
      WizardForm.DirEdit.Text := DirBuf;

    if WizardForm.TasksList.Items.Count >= 2 then
    begin
      WizardForm.TasksList.Checked[0] := (GetDesktopShortcut() <> 0);
      WizardForm.TasksList.Checked[1] := (GetAssociateFiles() <> 0);
    end;

    WizardForm.NextButton.Enabled := True;
    PostMessage(WizardForm.NextButton.Handle, $00F5, 0, 0);
  end
  else if CurPageID = wpFinished then
  begin
    Res := ShowInstallFinished(ExpandConstant('{app}'));
    DestroyCustomWizard();
    if Res = 1 then
      Exec(ExpandConstant('{app}\{#MyAppExeName}'), '', ExpandConstant('{app}'),
           SW_SHOWNORMAL, ewNoWait, ErrCode);
    WizardForm.NextButton.Enabled := True;
    PostMessage(WizardForm.NextButton.Handle, $00F5, 0, 0);
  end;
end;

procedure CurInstallProgressChanged(CurProgress, MaxProgress: Integer);
begin
  if CustomUiActive then
    UpdateInstallProgress(CurProgress, MaxProgress);
end;

procedure CancelButtonClick(CurPageID: Integer; var Cancel, Confirm: Boolean);
begin
  if CustomUiActive and UserCancelled then
    Confirm := False;
end;

procedure DeinitializeSetup();
begin
  if CustomUiActive then
  begin
    DestroyCustomWizard();
    UnloadDLL(ExpandConstant('{tmp}\beatboss_ui.dll'));
  end;
end;
