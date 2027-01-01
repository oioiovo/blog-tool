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
foreach ($name in 'light','dark','recovered','svg') {
  $bmp = [Drawing.Bitmap]::new((Resolve-Path "$name.png").Path)
  try {
    $colors = [Collections.Generic.HashSet[int]]::new()
    for ($x=0; $x -lt $bmp.Width; $x+=2) {
      for ($y=0; $y -lt $bmp.Height; $y+=2) { [void]$colors.Add($bmp.GetPixel($x,$y).ToArgb()) }
    }
    Write-Host "$name $($bmp.Width)x$($bmp.Height) $($colors.Count) colors"
    if ($name -eq 'svg') {
      if ($bmp.GetPixel(10,10).R -lt 220 -or $bmp.GetPixel($bmp.Width-10,10).B -lt 220 -or $colors.Count -lt 2) {
        throw 'SVG did not render red and blue panels'
      }
    } elseif ($colors.Count -lt 8) { throw "Empty chart: $name" }
  } finally { $bmp.Dispose() }
}

$repo = Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'com.oioiovo\blog_admin\BlogAdmin\repository'
if (Test-Path $repo) { throw 'Expected a fresh hosted runner' }
git --version
$marker = "Release smoke test $env:GITHUB_RUN_ID"
$post = Join-Path $repo 'content\posts\ci-local-note.md'
$fetch = Join-Path $repo '.git\FETCH_HEAD'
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
    if ($attempt -eq 2) {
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

$uninstall = Start-Process "$dir\unins000.exe" -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -PassThru -Wait
if ($uninstall.ExitCode -ne 0 -or (Test-Path $exe)) { throw 'Uninstall failed' }
if ((Get-Content $post -Raw) -notmatch $marker) { throw 'Uninstaller removed user data' }
Write-Host 'Windows install, upgrade, clone, relaunch, local checkpoint and uninstall passed'
