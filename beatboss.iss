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
Filename: "{app}\{#MyAppExeName}"; Description: "Launch {#MyAppName} now"; Flags: nowait postinstall skipifsilent

[Code]
procedure InitializeWizard();
begin
  WizardForm.Font.Name := 'Segoe UI';
  WizardForm.WelcomeLabel1.Font.Name := 'Segoe UI Semibold';
  WizardForm.WelcomeLabel1.Font.Size := 16;
  WizardForm.PageNameLabel.Font.Name := 'Segoe UI Semibold';
  WizardForm.PageNameLabel.Font.Size := 11;
  WizardForm.FinishedHeadingLabel.Font.Name := 'Segoe UI Semibold';
  WizardForm.FinishedHeadingLabel.Font.Size := 15;
  WizardForm.WizardBitmapImage.Stretch := False;
  WizardForm.WizardSmallBitmapImage.Stretch := False;
end;
