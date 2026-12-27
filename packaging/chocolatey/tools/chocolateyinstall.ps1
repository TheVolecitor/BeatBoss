$ErrorActionPreference = 'Stop'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  fileType       = 'exe'
  url64bit       = 'https://github.com/TheVolecitor/BeatBoss/releases/download/2.1.0/BeatBoss-win64-2.1.0.exe'
  softwareName   = 'BeatBoss*'
  checksum64     = '6DF3D113D2630E3945AD33A5A73C11C22D8CAB677903019ABC298CF76D031157'
  checksumType64 = 'sha256'
  silentArgs     = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'
  validExitCodes = @(0)
}

Install-ChocolateyPackage @packageArgs

