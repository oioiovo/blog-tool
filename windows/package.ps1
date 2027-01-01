$ErrorActionPreference = 'Stop'
$dir = 'build/windows/x64/runner/Release'
foreach ($file in 'blog_admin.exe','flutter_windows.dll','data/app.so','data/flutter_assets/assets/mermaid/mermaid.min.js',
    'msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll','preview/BlogPreview.exe',
    'preview/WebView2Loader.dll','preview/Microsoft.Web.WebView2.Core.dll') {
  if (!(Test-Path "$dir/$file")) { throw "Missing $file" }
}
Compress-Archive -Path "$dir/*" -DestinationPath $env:ARCHIVE
$bootstrap = 'build/MicrosoftEdgeWebview2Setup.exe'
Invoke-WebRequest 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -OutFile $bootstrap -MaximumRetryCount 3
$signature = Get-AuthenticodeSignature $bootstrap
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'CN=Microsoft Corporation,') {
  throw 'Invalid Microsoft WebView2 bootstrapper signature'
}
$compiler = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (!(Test-Path $compiler)) {
  choco install innosetup --yes --no-progress --version=6.4.3
  if ($LASTEXITCODE -ne 0) { throw 'Cannot install Inno Setup' }
}
& $compiler /Qp windows/setup.iss
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup failed' }
Copy-Item "build/installer/blog-tool-v$env:BLOG_VERSION-windows-x64-setup.exe" .
