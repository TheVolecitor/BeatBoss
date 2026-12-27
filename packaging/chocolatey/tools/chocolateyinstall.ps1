$ErrorActionPreference = 'Stop'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  fileType       = 'exe'
  url64bit       = 'https://github.com/TheVolecitor/BeatBoss/releases/download/2.1.0/BeatBoss-win64-inno-2.1.0.exe'
  softwareName   = 'BeatBoss*'
  checksum64     = 'E3DCC0CBA255E0F9EDCA47E69ABD2CC83151C1F4202F22499D0FC8FA5BF1EC55'
  checksumType64 = 'sha256'
  silentArgs     = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'
  validExitCodes = @(0)
}

Install-ChocolateyPackage @packageArgs

