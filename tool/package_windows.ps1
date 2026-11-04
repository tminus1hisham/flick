# Portable Windows release: build\Flick-windows-x64.zip, a Flick folder that runs without an installer.
# Needs the Visual Studio C++ build tools and libtorrent from vcpkg (design/windows-torrents.md).
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)
flutter build windows --release
if ($LASTEXITCODE) { exit $LASTEXITCODE }

$stage = 'build\release\Flick'
Remove-Item -Recurse -Force build\release -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item -Recurse build\windows\x64\runner\Release\* $stage
Remove-Item "$stage\*.lib"  # the torrent bridge's static library, already linked into flick.exe

# The runner uses the DLL C runtime; shipping it beside the exe (app-local) spares users the VC++ redistributable.
$crt = Get-ChildItem "${env:ProgramFiles(x86)}\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\x64\Microsoft.VC14*.CRT" -Directory |
  Sort-Object FullName | Select-Object -Last 1
if (-not $crt) { throw 'VC++ redistributable folder not found' }
Copy-Item "$($crt.FullName)\msvcp140.dll", "$($crt.FullName)\vcruntime140.dll", "$($crt.FullName)\vcruntime140_1.dll" $stage

Remove-Item build\Flick-windows-x64.zip -ErrorAction SilentlyContinue
Compress-Archive -Path $stage -DestinationPath build\Flick-windows-x64.zip
Get-Item build\Flick-windows-x64.zip | Select-Object Name, Length
