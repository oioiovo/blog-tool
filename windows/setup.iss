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
AppMutex=com.oioiovo.blogAdmin.Running

[Messages]
ConfirmUninstall=确定卸载 %1 并永久删除本机应用数据吗？%n%n安装版与便携版共用的本地仓库、未发布修改、草稿、回收站、登录信息和设置都将删除。请先备份需要保留的内容。%n%n不会删除 GitHub 上的仓库或已上传的内容。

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

[UninstallDelete]
; Only remove directories owned by this app. Never recurse into vendor roots.
Type: filesandordirs; Name: "{userappdata}\com.oioiovo\blog_admin\BlogAdmin"
Type: files; Name: "{userappdata}\com.oioiovo\blog_admin\flutter_secure_storage.dat"
Type: dirifempty; Name: "{userappdata}\com.oioiovo\blog_admin"
Type: dirifempty; Name: "{userappdata}\com.oioiovo"
Type: filesandordirs; Name: "{localappdata}\BlogAdmin\WebView2"
Type: dirifempty; Name: "{localappdata}\BlogAdmin"

[Code]
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var LayoutKey: String;
begin
  if CurUninstallStep = usPostUninstall then begin
    LayoutKey := 'Software\oioiovo\BlogAdmin';
    RegDeleteValue(HKCU, LayoutKey, 'WindowSize');
    RegDeleteValue(HKCU, LayoutKey, 'WindowStateV1');
    RegDeleteKeyIfEmpty(HKCU, LayoutKey);
  end;
end;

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
