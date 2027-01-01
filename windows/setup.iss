#define AppVersion GetEnv("BLOG_VERSION")
#define AppDir "..\build\windows\x64\runner\Release"
[Setup]
AppId=com.oioiovo.blogAdmin
AppName=Blog Tool
AppVersion={#AppVersion}
AppPublisher=oioiovo
AppPublisherURL=https://github.com/oioiovo/blog-tool
DefaultDirName={localappdata}\Programs\Blog Tool
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\blog_admin.exe
SetupIconFile=runner\resources\app_icon.ico
OutputDir=..\build\installer
OutputBaseFilename=blog-tool-v{#AppVersion}-windows-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "{#AppDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\build\MicrosoftEdgeWebview2Setup.exe"; Flags: dontcopy

[Icons]
Name: "{userprograms}\Blog Tool"; Filename: "{app}\blog_admin.exe"
Name: "{userdesktop}\Blog Tool"; Filename: "{app}\blog_admin.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\blog_admin.exe"; Description: "{cm:LaunchProgram,Blog Tool}"; Flags: postinstall nowait skipifsilent

[Code]
function WebViewPresent(Root: Integer): Boolean;
var Version: String;
begin
  Result := RegQueryStringValue(Root, 'Software\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}', 'pv', Version)
    and (Version <> '') and (Version <> '0.0.0.0');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var Code: Integer;
begin
  Result := '';
  if WebViewPresent(HKLM32) or WebViewPresent(HKCU) then Exit;
  ExtractTemporaryFile('MicrosoftEdgeWebview2Setup.exe');
  if not Exec(ExpandConstant('{tmp}\MicrosoftEdgeWebview2Setup.exe'), '/silent /install',
    '', SW_HIDE, ewWaitUntilTerminated, Code) or
    not (WebViewPresent(HKLM32) or WebViewPresent(HKCU)) then
    Result := 'Microsoft Edge WebView2 Runtime is required. Connect to the internet or install it and retry.';
end;
