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

Write-Host "1. Compiling 32-bit x86 UI DLL (beatboss_ui.dll)..."
$vcvars = $null
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhere) {
  $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
  if ($vsPath) {
    $candidate = Join-Path $vsPath "VC\Auxiliary\Build\vcvars32.bat"
    if (Test-Path $candidate) { $vcvars = $candidate }
  }
}
if (-not $vcvars) {
  $fallback = @(
    "C:\Program Files\Microsoft Visual Studio\18\Community\VC\Auxiliary\Build\vcvars32.bat",
    "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars32.bat",
    "C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars32.bat"
  ) | Where-Object { Test-Path $_ } | Select-Object -First 1
  $vcvars = $fallback
}
if (-not $vcvars) { throw "Visual Studio C++ x86 tools (vcvars32.bat) not found" }

$resOut = Join-Path $PSScriptRoot "installer.res"
$dllOut = Join-Path $PSScriptRoot "beatboss_ui.dll"
$defFile = Join-Path $PSScriptRoot "beatboss_ui.def"

cmd /c "`"$vcvars`" && rc /nologo /fo `"$resOut`" `"$PSScriptRoot\installer.rc`" && cl /nologo /utf-8 /O2 /MD /EHsc /LD /Fe:`"$dllOut`" `"$PSScriptRoot\main.cpp`" `"$resOut`" /link /DEF:`"$defFile`""
if ($LASTEXITCODE -ne 0) { throw "MSVC x86 DLL build failed" }

Write-Host "2. Compiling Inno Setup outer installer (beatboss.iss)..."
New-Item -ItemType Directory -Force -Path "installer" | Out-Null
& $IsccPath "beatboss.iss"
if ($LASTEXITCODE -ne 0) { throw "iscc failed" }

Write-Host "Done: installer\BeatBoss-win64-2.1.0.exe"
