$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) { throw 'The .NET Framework C# compiler was not found.' }
& $compiler /nologo /target:exe /platform:anycpu /out:AdmissionArchive.exe AdmissionArchiveLauncher.cs
if ($LASTEXITCODE -ne 0) { throw 'Launcher compilation failed.' }
Write-Host 'Created AdmissionArchive.exe in the project folder.'
