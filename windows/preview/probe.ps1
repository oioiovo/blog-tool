# Run the native WebView2 probe before downloading Flutter.
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:RUNNER_TEMP 'preview-probe'
New-Item -ItemType Directory -Path $root -Force | Out-Null
@'
cmake_minimum_required(VERSION 3.14)
project(preview_probe LANGUAGES NONE)
set(BINARY_NAME probe)
add_custom_target(probe ALL)
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")
add_subdirectory("${preview}" helper)
'@ | Set-Content "$root/CMakeLists.txt" -Encoding utf8
cmake -S $root -B "$root/build" -A x64 "-Dpreview=$pwd/windows/preview" "-DCMAKE_INSTALL_PREFIX=$root/app"
if ($LASTEXITCODE -ne 0) { throw 'Cannot configure preview probe' }
cmake --build "$root/build" --target INSTALL --config Release
if ($LASTEXITCODE -ne 0) { throw 'Cannot compile preview probe' }
New-Item -ItemType Directory -Path "$root/app/data/flutter_assets/assets" -Force | Out-Null
Copy-Item assets/mermaid "$root/app/data/flutter_assets/assets/" -Recurse
$start = [Diagnostics.ProcessStartInfo]::new("$root/app/preview/BlogPreview.exe")
$start.UseShellExecute = $false
$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.Environment['BLOG_PREVIEW_DIAGNOSTICS'] = '1'
$child = [Diagnostics.Process]::Start($start)
try {
  foreach ($request in @(
    '{"source":"flowchart LR\nA[中文] --> B","svg":false,"dark":false}',
    '{"source":"sequenceDiagram\nAlice->>Bob: Hello","svg":false,"dark":true}',
    '{"source":"flowchart TB\nFirst --> Second","svg":false,"dark":false}'
  )) {
    $child.StandardInput.WriteLine($request)
    $line = $child.StandardOutput.ReadLineAsync()
    if (!$line.Wait(18000)) { throw 'No WebView2 reply' }
    $reply = $line.Result | ConvertFrom-Json
    if (!$reply.data) { throw "Preview error: $($reply.error)" }
    Write-Host "PNG base64 length $($reply.data.Length)"
  }
} finally {
  $child.StandardInput.Close()
  if (!$child.WaitForExit(5000)) { $child.Kill() }
}
