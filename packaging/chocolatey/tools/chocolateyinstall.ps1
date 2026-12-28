$ErrorActionPreference = 'Stop'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  fileType       = 'exe'
  url64bit       = 'https://github.com/TheVolecitor/BeatBoss/releases/download/2.1.0/BeatBoss-win64-inno-2.1.0.exe'
  softwareName   = 'BeatBoss*'
  checksum64     = '85573E07A1E14330859116E790BF512469377E32D59EED604588C262D27ABAD8'
  checksumType64 = 'sha256'
  silentArgs     = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'
  validExitCodes = @(0)
}

Install-ChocolateyPackage @packageArgs

