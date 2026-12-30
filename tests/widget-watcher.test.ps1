# Private names and mock window IDs keep the live desktop and startup watcher untouched.
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$key=[guid]::NewGuid().ToString('N')
$root=Join-Path $repo ('work\watch-test-'+$key)
[void][IO.Directory]::CreateDirectory($root)
$source=[IO.File]::ReadAllText((Join-Path $repo 'Watch-ChatGPT.ps1'))
$source=$source.Replace('Local\','Local\'+$key).Replace('WaitOne(3000)','WaitOne(100)').Replace('AddSeconds(15)','AddSeconds(1)')
$source=$source.Replace('$windows=@([ChatGPTWindowWatch]::Windows())','$windows=@([pscustomobject]@{Handle=([long](Get-Content "$PSScriptRoot\host.txt"));Ready=$true})')
$mock=@'
$ErrorActionPreference='Stop'
$mutex=[Threading.Mutex]::new($true,'Local\CodexUsageWidget_20261028')
try {
  $h=Get-Content "$PSScriptRoot\host.txt"
  Add-Content "$PSScriptRoot\starts.txt" $h
  Start-Sleep -Milliseconds 500
  if(@(Get-Content "$PSScriptRoot\starts.txt").Count -eq 2){
    $signal=[Threading.EventWaitHandle]::OpenExisting('Local\ChatGPTUsageWidgetUserClose')
    [void]$signal.Set();$signal.Dispose()
  }
}finally{$mutex.ReleaseMutex();$mutex.Dispose()}
'@
$mock=$mock.Replace('Local\','Local\'+$key)
[IO.File]::WriteAllText("$root\UsageWidget.ps1",$mock)
[IO.File]::WriteAllText("$root\watch.ps1",$source)
Set-Content "$root\host.txt" 101
$proc=Start-Process powershell.exe -ArgumentList ('-NoProfile -File "'+$root+'\watch.ps1"') -PassThru -WindowStyle Hidden
try{
 for($i=0;$i -lt 80;$i++){
   if((Test-Path "$root\starts.txt") -and @(Get-Content "$root\starts.txt").Count -ge 2){break}
   Start-Sleep -Milliseconds 150
 }
 Start-Sleep -Seconds 2
 if((@(Get-Content "$root\starts.txt") -join ',') -ne '101,101'){throw 'Unexpected exit or explicit close not respected'}
 Set-Content "$root\host.txt" 202
 for($i=0;$i -lt 30;$i++){if(@(Get-Content "$root\starts.txt").Count -ge 3){break};Start-Sleep -Milliseconds 150}
 if((@(Get-Content "$root\starts.txt") -join ',') -ne '101,101,202'){throw 'New host did not restart widget'}
 Write-Output 'Watcher recovery, explicit-close suppression and new-window relaunch passed'
}finally{
 if(!$proc.HasExited){
   $stop=[Threading.EventWaitHandle]::OpenExisting('Local\'+$key+'ChatGPTUsageWidgetAutoStartStop')
   [void]$stop.Set();$stop.Dispose();[void]$proc.WaitForExit(2000)
 }
}
