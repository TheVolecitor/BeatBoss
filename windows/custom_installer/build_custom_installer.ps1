param(
  [string]$IsccPath = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Set-Location $root

if (-not $IsccPath) {
  $cmdIscc = Get-Command "iscc" -ErrorAction SilentlyContinue
  if ($cmdIscc) {
    $IsccPath = $cmdIscc.Source
  } elseif (Test-Path "C:\Program Files (x86)\Inno Setup 6\ISCC.exe") {
    $IsccPath = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
  } else {
    throw "ISCC.exe not found. Pass -IsccPath `"C:\Path\To\ISCC.exe`"."
  }
}

Write-Host "1. Compiling Inno Setup payload (beatboss.iss)..."
& $IsccPath "beatboss.iss"
if ($LASTEXITCODE -ne 0) { throw "iscc failed" }

Write-Host "2. Compiling custom BeatBossSetup-win64-2.0.8.exe..."
New-Item -ItemType Directory -Force -Path "installer" | Out-Null

# Locate MSVC vcvars64.bat
$vcvars = $null
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhere) {
  $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
  if ($vsPath) {
    $candidate = Join-Path $vsPath "VC\Auxiliary\Build\vcvars64.bat"
    if (Test-Path $candidate) { $vcvars = $candidate }
  }
}
if (-not $vcvars) {
  $fallback = @(
    "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars64.bat",
    "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat",
    "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat"
  ) | Where-Object { Test-Path $_ } | Select-Object -First 1
  $vcvars = $fallback
}
if (-not $vcvars) { throw "Visual Studio C++ tools (vcvars64.bat) not found" }

$resOut = Join-Path $PSScriptRoot "installer.res"
$exeOut = Join-Path $root "installer\BeatBossSetup-win64-2.0.8.exe"

cmd /c "`"$vcvars`" && rc /nologo /DHAS_INNO_PAYLOAD /fo `"$resOut`" `"$PSScriptRoot\installer.rc`" && cl /nologo /utf-8 /O2 /EHsc /Fe:`"$exeOut`" `"$PSScriptRoot\main.cpp`" `"$resOut`" /link /SUBSYSTEM:WINDOWS"
if ($LASTEXITCODE -ne 0) { throw "MSVC build failed" }

Write-Host "Done: $exeOut"

