$ErrorActionPreference = 'Stop'
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Use a fresh GitHub-hosted runner' }
$dir = Join-Path $env:RUNNER_TEMP '博客工具 Release'
$setup = (Resolve-Path "blog-tool-v$env:BLOG_VERSION-windows-x64-setup.exe").Path
$setupLog = Join-Path $env:RUNNER_TEMP 'setup.log'
function Install-BlogTool {
  $proc = Start-Process $setup -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR=$([char]34)$dir$([char]34) /LOG=$setupLog" -Wait -PassThru
  if ($proc.ExitCode -ne 0) { Get-Content $setupLog -Tail 20; throw "Installer failed: $($proc.ExitCode)" }
}
Install-BlogTool
$exe = Join-Path $dir 'blog_admin.exe'
if (!(Test-Path $exe)) { throw 'Missing installed executable' }
$env:BLOG_PREVIEW_DIAGNOSTICS = "1"
dart windows/preview/check.dart "$dir\preview\BlogPreview.exe"
Remove-Item Env:BLOG_PREVIEW_DIAGNOSTICS
if ($LASTEXITCODE -ne 0) { throw 'Renderer integration failed' }

Add-Type -AssemblyName System.Drawing
foreach ($name in 'light','dark','recovered') {
  $bmp = [Drawing.Bitmap]::new((Resolve-Path "$name.png").Path)
  try {
    $colors = [Collections.Generic.HashSet[int]]::new()
    for ($x=0; $x -lt $bmp.Width; $x+=2) {
      for ($y=0; $y -lt $bmp.Height; $y+=2) { [void]$colors.Add($bmp.GetPixel($x,$y).ToArgb()) }
    }
    Write-Host "$name $($bmp.Width)x$($bmp.Height) $($colors.Count) colors"
    if ($colors.Count -lt 8) { throw "Empty chart: $name" }
  } finally { $bmp.Dispose() }
}

$repo = Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'com.oioiovo\blog_admin\BlogAdmin\repository'
if (Test-Path $repo) { throw 'Expected a fresh hosted runner' }
git --version
$marker = "Release smoke test $env:GITHUB_RUN_ID"
$post = Join-Path $repo 'content\posts\ci-local-note.md'
$fetch = Join-Path $repo '.git\FETCH_HEAD'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WindowProbe {
  [StructLayout(LayoutKind.Sequential)]
  public struct Rect { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int width, int height, bool repaint);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int mode);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out Rect rect);
  public static int[] Bounds(IntPtr h) {
    Rect r;
    if (!GetWindowRect(h, out r)) throw new Exception("Cannot read window bounds");
    return new int[] {r.Left, r.Top, r.Right-r.Left, r.Bottom-r.Top};
  }
}
'@
$lastFetch = [datetime]::MinValue
foreach ($attempt in 1,2) {
  if ($attempt -eq 2) { Install-BlogTool }
  $app = Start-Process -FilePath $exe -WorkingDirectory $env:RUNNER_TEMP -PassThru
  try {
    $deadline = (Get-Date).AddSeconds(190)
    do {
      Start-Sleep -Seconds 2
      $app.Refresh()
      if ($app.HasExited) { throw "Early exit $($app.ExitCode)" }
      $window = $app.MainWindowHandle -ne 0 -and $app.Responding
      $updated = (Test-Path $fetch) -and ((Get-Item $fetch).LastWriteTimeUtc -gt $lastFetch)
      if ((Get-Date) -gt $deadline) {
        throw "Startup timed out. Window=$window, repository=$(Test-Path $repo), fetch=$updated"
      }
    } until ($window -and $updated)
    Start-Sleep -Seconds 4
    $lastFetch = (Get-Item $fetch).LastWriteTimeUtc
    if ((git -C $repo branch --show-current) -ne 'workspace') { throw 'Wrong branch' }
    if (!(Test-Path "$repo\config\site.json")) { throw 'Missing site configuration' }
    $posts = @(Get-ChildItem "$repo\content\posts" -File -Recurse -Filter '*.md')
    if (!$posts.Count) { throw 'No articles cloned' }
    Write-Host "Launch $attempt succeeded. Window $($app.MainWindowTitle), $($posts.Count) articles, FETCH_HEAD $lastFetch"
    $handle = $app.MainWindowHandle
    if ($attempt -eq 1) {
      if (![WindowProbe]::MoveWindow($handle, 42, 53, 720, 460, $true)) { throw 'MoveWindow failed' }
      $normal = [WindowProbe]::Bounds($handle)
      [void][WindowProbe]::ShowWindow($handle, 3) # SW_MAXIMIZE
      if (![WindowProbe]::IsZoomed($handle)) { throw 'Maximize failed' }
      [void][WindowProbe]::ShowWindow($handle, 6) # SW_MINIMIZE
      if (![WindowProbe]::IsIconic($handle)) { throw 'Minimize failed' }
    } else {
      if (![WindowProbe]::IsZoomed($handle)) { throw 'Maximized state was lost on relaunch' }
      [void][WindowProbe]::ShowWindow($handle, 9) # SW_RESTORE
      $actual = [WindowProbe]::Bounds($handle)
      for ($i = 0; $i -lt 4; $i++) {
        if ([Math]::Abs($actual[$i] - $normal[$i]) -gt 2) {
          throw "Window bounds changed from $normal to $actual"
        }
      }
      Write-Host "Window placement restored: $actual"
      if ((Get-Content $post -Raw) -notmatch $marker) { throw 'Local content lost' }
      git -C $repo ls-files --error-unmatch content/posts/ci-local-note.md
      if ($LASTEXITCODE -ne 0) { throw 'Local checkpoint missing' }
    }
  } finally {
    if (!$app.HasExited) {
      [void]$app.CloseMainWindow()
      if (!$app.WaitForExit(10000)) { $app.Kill(); throw 'Window did not close' }
    }
  }
  if ($attempt -eq 1) {
    if (Test-Path $post) { throw 'Test article already exists' }
    Set-Content -LiteralPath $post -Encoding utf8 -Value "---$([Environment]::NewLine)title: CI$([Environment]::NewLine)---$([Environment]::NewLine)$marker"
  }
}

# The hosted runner has no real credentials or user documents.
$dataRoot = Split-Path $repo
$support = Split-Path $dataRoot
$vault = Join-Path $support 'flutter_secure_storage.dat'
$profile = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'BlogAdmin\WebView2'
$layout = 'HKCU:\Software\oioiovo\BlogAdmin'
$other = Join-Path $support 'unrelated.txt'
if (!(Test-Path $profile)) { throw 'Missing WebView2 test profile' }
if (!(Get-ItemProperty -Path $layout -Name WindowStateV1)) { throw 'Missing window state' }
New-ItemProperty -Path $layout -Name WindowSize -PropertyType Binary -Value ([byte[]](1,2)) -Force | Out-Null
foreach ($folder in 'drafts','.post-trash') {
  $path = Join-Path $dataRoot $folder
  New-Item -ItemType Directory -Path $path -Force | Out-Null
  Set-Content -LiteralPath (Join-Path $path 'test.json') -Value '{}'
}
Set-Content -LiteralPath $other -Value $marker
if (!(Test-Path $vault)) { Set-Content -LiteralPath $vault -Value 'CI fixture' }

$uninstall = Start-Process "$dir\unins000.exe" -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait
if ($uninstall.ExitCode -ne 0 -or (Test-Path $exe)) { throw 'Uninstall failed' }
foreach ($path in $dataRoot,$vault,$profile) {
  if (Test-Path -LiteralPath $path) { throw "Uninstall left application data at $path" }
}
if (Test-Path $layout) {
  $values = (Get-Item $layout).GetValueNames()
  if ($values -contains 'WindowSize' -or $values -contains 'WindowStateV1') {
    throw 'Window preferences survived uninstall'
  }
}
if ((Get-Content -LiteralPath $other -Raw).Trim() -ne $marker) { throw 'Unrelated file was removed' }
Write-Host 'Windows upgrade preserved edits and uninstall removed app data only'
