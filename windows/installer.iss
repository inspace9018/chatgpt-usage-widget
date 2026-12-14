#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
[Setup]
AppId=io.github.inspace9018.ChatGPTUsageWidget
AppName=ChatGPT Usage Widget
AppVersion={#AppVersion}
AppPublisher=inspace9018
AppPublisherURL=https://github.com/inspace9018/chatgpt-usage-widget
DefaultDirName={localappdata}\Programs\ChatGPTUsageWidget
DefaultGroupName=ChatGPT Usage Widget
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
OutputDir=..\dist
OutputBaseFilename=ChatGPTUsageWidget-{#AppVersion}-Windows-Setup
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\ChatGPTUsageWidget.exe
WizardStyle=modern

[Files]
Source: "..\build\windows\app\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\ChatGPT Usage Widget"; Filename: "{app}\ChatGPTUsageWidget.exe"
Name: "{group}\Enable automatic start"; Filename: "{app}\ChatGPTUsageWidget.exe"; Parameters: "--enable-autostart"
Name: "{group}\Disable automatic start"; Filename: "{app}\ChatGPTUsageWidget.exe"; Parameters: "--disable-autostart"

[Tasks]
Name: "autostart"; Description: "Start the widget when ChatGPT opens"

[Run]
Filename: "{app}\ChatGPTUsageWidget.exe"; Parameters: "--enable-autostart"; Tasks: autostart; Flags: runhidden waituntilterminated
Filename: "{app}\ChatGPTUsageWidget.exe"; Description: "Open ChatGPT Usage Widget"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\ChatGPTUsageWidget.exe"; Parameters: "--shutdown"; Flags: runhidden waituntilterminated
