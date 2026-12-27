$ErrorActionPreference = 'Stop'

$packageArgs = @{
  packageName    = $env:ChocolateyPackageName
  fileType       = 'exe'
  url64bit       = 'https://github.com/TheVolecitor/BeatBoss/releases/download/2.1.0/BeatBoss-win64-inno-2.1.0.exe'
  softwareName   = 'BeatBoss*'
  checksum64     = '74ED05ECEF0F9AA9ED4820B87179A528D86C56E1B461138B2837E7034D0DFA26'
  checksumType64 = 'sha256'
  silentArgs     = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'
  validExitCodes = @(0)
}

Install-ChocolateyPackage @packageArgs

