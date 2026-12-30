param([switch]$SkipInstaller,[string]$InnoCompiler)
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$version=(Get-Content -LiteralPath (Join-Path $repo 'package.json') -Raw|ConvertFrom-Json).version
$stage=Join-Path $repo 'build\windows\app'
$buildRoot=[IO.Path]::GetFullPath((Join-Path $repo 'build'))+[IO.Path]::DirectorySeparatorChar
$resolved=[IO.Path]::GetFullPath($stage)
if(-not $resolved.StartsWith($buildRoot,[StringComparison]::OrdinalIgnoreCase)){throw 'Unexpected build target'}
if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $resolved -Recurse -Force}
[void][IO.Directory]::CreateDirectory((Join-Path $stage 'runtime'))
[void][IO.Directory]::CreateDirectory((Join-Path $repo 'dist'))
$files=@('UsageWidget.ps1','ResetAlerts.ps1','reset-x.js','reset-scan.cjs','UsageChart.ps1','WidgetPlacement.cs','usage-reader.cjs','usage-chart.cjs','codex-runtime.cjs','Watch-ChatGPT.ps1','Install-Autostart.ps1','README.md','사용 안내.txt')
foreach($name in $files){Copy-Item -LiteralPath (Join-Path $repo $name) -Destination (Join-Path $stage $name)}
$node=(Get-Command node.exe -ErrorAction Stop).Source
Copy-Item -LiteralPath $node -Destination (Join-Path $stage 'runtime\node.exe')
$nodeVersion=(& $node -p 'process.version').Trim()
Invoke-WebRequest -UseBasicParsing -Uri ('https://raw.githubusercontent.com/nodejs/node/'+$nodeVersion+'/LICENSE') -OutFile (Join-Path $stage 'runtime\NODE-LICENSE.txt')
$compiler=Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
& $compiler /nologo /codepage:65001 /target:winexe /platform:anycpu /reference:System.Windows.Forms.dll ('/out:'+(Join-Path $stage 'ChatGPTUsageWidget.exe')) (Join-Path $repo 'windows\Launcher.cs')
if($LASTEXITCODE -ne 0){throw 'Launcher compilation failed'}
$check=Start-Process -FilePath (Join-Path $stage 'ChatGPTUsageWidget.exe') -ArgumentList '--self-test' -WindowStyle Hidden -Wait -PassThru
if($check.ExitCode -ne 0){throw 'Windows package self-test failed'}
$zip=Join-Path $repo ('dist\ChatGPTUsageWidget-'+$version+'-Windows-Portable.zip')
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -Force
if(-not $SkipInstaller) {
 $iscc=if($InnoCompiler){$InnoCompiler}else{Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'}
 if(-not(Test-Path -LiteralPath $iscc)){throw 'Inno Setup 6 is required for the installer. Use -SkipInstaller to build a portable ZIP.'}
 & $iscc ('/DAppVersion='+$version) (Join-Path $repo 'windows\installer.iss')
 if($LASTEXITCODE -ne 0){throw 'Installer compilation failed'}
}
Write-Output ('Windows packages: '+(Join-Path $repo 'dist'))
