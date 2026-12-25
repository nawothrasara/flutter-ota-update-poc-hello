; Build with tool\package_windows.ps1, which passes /DMyAppVersion.
#ifndef MyAppVersion
  #error MyAppVersion is missing. Run tool\package_windows.ps1
#endif

#define MyAppName "Hello Rasara"
#define MyAppExe "hello.exe"

[Setup]
; Never change AppId: Windows uses it to recognise updates of the same app.
AppId={{D0440B91-C404-4A01-B501-4FC3F51957B8}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\HelloRasara
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExe}
WizardStyle=modern
OutputDir=build\installer
OutputBaseFilename=hello-setup

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExe}"

[Run]
; No skipifsilent: the app must reopen after a /SILENT update.
Filename: "{app}\{#MyAppExe}"; Description: "Open {#MyAppName}"; Flags: nowait postinstall
