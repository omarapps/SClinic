; ============================================================================
; S-Clinic Dental & Booking ERP - Portable-First Silent Installer (Inno Setup 6)
; ============================================================================
; Default install path: D:\S-Clinic (if D: exists) else C:\Users\<user>\AppData\Local\S-Clinic
; Preserves sclinic_data\ (SQLCipher DB, Backups, Attachments) on upgrade & uninstall.
; Supports silent install: S-Clinic_Setup.exe /VERYSILENT /SUPPRESSMSGBOXES
; Silent update flow (staged by the app updater): /VERYSILENT /RESTARTAPP=1
; ============================================================================

#define MyAppName "S-Clinic"
#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#define MyAppPublisher "Suezat"
#define MyAppExeName "sclinic_app.exe"
#define BuildOutputDir "..\build\windows\x64\runner\Release"

[Setup]
AppId={{7C3A1E42-59D8-4B6F-9E21-8A4D0F2C6B13}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={code:GetDefaultInstallDir}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=output
OutputBaseFilename=S-Clinic_Setup_v{#MyAppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
UninstallFilesDir={app}\uninst

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "autostart"; Description: "تشغيل S-Clinic تلقائياً مع بدء تشغيل ويندوز"; GroupDescription: "خيارات إضافية:"; Flags: unchecked

[Files]
; Copy application binaries & Flutter assets (never touch sclinic_data!)
Source: "{#BuildOutputDir}\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BuildOutputDir}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BuildOutputDir}\native_assets.json"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "{#BuildOutputDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
; Bundle app-local MSVC CRT DLLs so app launches even without Admin rights
Source: "redist\crt\*.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
; Bundle official VC++ 2015-2022 Redistributable x64 for system-wide runtime setup
Source: "redist\vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall skipifsourcedoesntexist

[Dirs]
; Ensure portable data directory exists, is writable, and is NEVER deleted on uninstall
Name: "{app}\sclinic_data"; Permissions: users-modify; Flags: uninsneveruninstall

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "SClinic"; ValueData: """{app}\{#MyAppExeName}"""; Flags: uninsdeletevalue; Tasks: autostart

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /passive /norestart"; StatusMsg: "تثبيت حزمة تشغيل Microsoft Visual C++ المطلوبة..."; Flags: waituntilterminated skipifsilent; Check: NeedsVcRedistInstall
Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifnotsilent; Check: ShouldRelaunchAfterSilentUpdate

[Code]
function NeedsVcRedistInstall: Boolean;
var
  Installed: Cardinal;
begin
  Result := False;
  if not FileExists(ExpandConstant('{tmp}\vc_redist.x64.exe')) then
    Exit;
  Result := True;
  if IsWin64 and RegQueryDWordValue(HKLM64, 'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64', 'Installed', Installed) then
  begin
    if Installed = 1 then
      Result := False;
  end;
end;

function ShouldRelaunchAfterSilentUpdate: Boolean;
begin
  Result := ExpandConstant('{param:RESTARTAPP|0}') = '1';
end;

function GetDefaultInstallDir(Param: string): string;
begin
  if DirExists('D:\') then
    Result := 'D:\S-Clinic'
  else
    Result := ExpandConstant('{localappdata}\S-Clinic');
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  DbFile, BackupDir, BackupFile: string;
begin
  if CurStep = ssInstall then
  begin
    DbFile := ExpandConstant('{app}\sclinic_data\sclinic.db');
    if FileExists(DbFile) then
    begin
      BackupDir := ExpandConstant('{app}\sclinic_data\PreUpgradeBackups');
      ForceDirectories(BackupDir);
      BackupFile := BackupDir + '\sclinic_before_upgrade_' + GetDateTimeString('yyyy_mm_dd_hh_nn', '-', '-') + '.db';
      CopyFile(DbFile, BackupFile, False);
      if FileExists(DbFile + '-wal') then
        CopyFile(DbFile + '-wal', BackupFile + '-wal', False);
      if FileExists(DbFile + '-shm') then
        CopyFile(DbFile + '-shm', BackupFile + '-shm', False);
    end;
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
  begin
    if DirExists(ExpandConstant('{app}\sclinic_data')) then
    begin
      if not UninstallSilent then
        MsgBox('تمت إزالة ملفات البرنامج بنجاح، وتم الاحتفاظ بقواعد البيانات والنسخ الاحتياطية في:' + #13#10 + ExpandConstant('{app}\sclinic_data'), mbInformation, MB_OK);
    end;
  end;
end;
