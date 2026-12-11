; Fic Tracker for Windows: the double-click installer.
;
; Inno Setup reads this file. The build makes one file:
;   dist\fic-tracker-<version>-setup.exe
;
; It installs for the person who runs it, in their own folder, so no
; administrator password is needed. It only writes program files and shortcuts.
; My library, backups and settings live in my user data folder and are never
; touched, by an install, an update or an uninstall.

#define MyAppName "Fic Tracker"
#ifndef MyAppVersion
  #define MyAppVersion "0.0.0"
#endif
#define MyAppExeName "fic_tracker.exe"

[Setup]
; A fixed id, so a newer installer updates the old app instead of adding a
; second copy.
AppId={{6F3C1B42-5C17-4B7E-9C1A-3E51E0A1D7C4}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher=Fic Tracker contributors
AppPublisherURL=https://github.com/lizziewyott-debug/fic-tracker
AppSupportURL=https://github.com/lizziewyott-debug/fic-tracker/issues
DefaultDirName={autopf}\Fic Tracker
DefaultGroupName=Fic Tracker
DisableProgramGroupPage=yes
; Per person, with no administrator prompt, so the silent update works.
PrivilegesRequired=lowest
OutputDir=..\..\dist
OutputBaseFilename=fic-tracker-{#MyAppVersion}-setup
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; Close a running Fic Tracker so its files can be replaced.
CloseApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Other:"; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
; Starts the app again after an install, including a silent update. This is
; how "Update now" brings Fic Tracker back by itself.
Filename: "{app}\{#MyAppExeName}"; Description: "Start {#MyAppName}"; Flags: nowait
