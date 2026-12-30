$ErrorActionPreference = 'Stop'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  fileType       = 'exe'
  url64bit       = 'https://github.com/TheVolecitor/BeatBoss/releases/download/2.1.0/BeatBoss-win64-2.1.0.exe'
  softwareName   = 'BeatBoss*'
  checksum64     = '5AD7FC99C58FA88B6C14F7D719FA8CA052B5D84248F2BF9DEE9979E3525F8685'
  checksumType64 = 'sha256'
  silentArgs     = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'
  validExitCodes = @(0)
}

Install-ChocolateyPackage @packageArgs

