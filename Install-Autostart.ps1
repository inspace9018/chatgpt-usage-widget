param([switch]$Uninstall)
$ErrorActionPreference='Stop'
$startup=[Environment]::GetFolderPath([Environment+SpecialFolder]::Startup)
$shortcutPath=Join-Path $startup 'ChatGPT Usage Widget.lnk'
$pathsFile=Join-Path $PSScriptRoot 'autostart-paths.json'
if($Uninstall) {
 if(Test-Path -LiteralPath $shortcutPath){Remove-Item -LiteralPath $shortcutPath}
 try {
  $stop=[Threading.EventWaitHandle]::OpenExisting('Local\ChatGPTUsageWidgetAutoStartStop')
  [void]$stop.Set();$stop.Dispose()
 }catch [Threading.WaitHandleCannotBeOpenedException]{}
 if(Test-Path -LiteralPath $pathsFile){Remove-Item -LiteralPath $pathsFile}
 Write-Output 'ChatGPT usage widget auto-start removed. The current widget stays open.'
 exit
}
$watcher=Join-Path $PSScriptRoot 'Watch-ChatGPT.ps1'
if(-not(Test-Path -LiteralPath $watcher)){throw 'Watch-ChatGPT.ps1 is missing.'}
@{codex=(Get-Command codex.exe -ErrorAction Stop).Source;node=(Get-Command node.exe -ErrorAction Stop).Source}|ConvertTo-Json|Set-Content -LiteralPath $pathsFile -Encoding UTF8
$powershell=Join-Path $PSHOME 'powershell.exe'
$arguments='-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "'+$watcher+'"'
$shell=New-Object -ComObject WScript.Shell
$link=$shell.CreateShortcut($shortcutPath)
$link.TargetPath=$powershell
$link.Arguments=$arguments
$link.WorkingDirectory=$PSScriptRoot
$link.WindowStyle=7
$link.Description='Open the usage widget when a ChatGPT or Codex app window opens.'
$link.Save()
[Runtime.InteropServices.Marshal]::ReleaseComObject($link)|Out-Null
[Runtime.InteropServices.Marshal]::ReleaseComObject($shell)|Out-Null
Start-Process -FilePath $powershell -ArgumentList $arguments -WindowStyle Hidden
Write-Output ('Auto-start installed: '+$shortcutPath)
