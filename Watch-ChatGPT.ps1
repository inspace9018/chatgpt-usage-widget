param([switch]$Probe)
$ErrorActionPreference='Stop'
$widgetScript=Join-Path $PSScriptRoot 'UsageWidget.ps1'
$watcherMutexName='Local\ChatGPTUsageWidgetAutoStart'
$widgetMutexName='Local\CodexUsageWidget_20261028'
$stopEventName='Local\ChatGPTUsageWidgetAutoStartStop'
$dataRoot=if($env:CHATGPT_USAGE_WIDGET_DATA_DIR){$env:CHATGPT_USAGE_WIDGET_DATA_DIR}else{$PSScriptRoot}
try {
 $paths=Get-Content -LiteralPath (Join-Path $dataRoot 'autostart-paths.json') -Raw -Encoding UTF8|ConvertFrom-Json
 $directories=@($paths.codex,$paths.node)|Where-Object {$_ -and (Test-Path -LiteralPath $_ -PathType Leaf)}|ForEach-Object {Split-Path -Parent $_}|Select-Object -Unique
 if($directories){$env:PATH=($directories -join ';')+';'+$env:PATH}
}catch{}
Add-Type @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
public static class ChatGPTWindowWatch {
 public class AppWindow {public long Handle;public bool Ready;}
 public delegate bool EnumProc(IntPtr h,IntPtr p);
 [StructLayout(LayoutKind.Sequential)]public struct Rect{public int Left,Top,Right,Bottom;}
 [DllImport("user32.dll")]public static extern bool EnumWindows(EnumProc c,IntPtr p);
 [DllImport("user32.dll")]public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")]public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")]public static extern IntPtr GetWindow(IntPtr h,uint c);
 [DllImport("user32.dll")]public static extern uint GetWindowThreadProcessId(IntPtr h,out uint id);
 [DllImport("user32.dll")]public static extern bool GetWindowRect(IntPtr h,out Rect r);
 public static AppWindow[] Windows() {
  var ids=new HashSet<int>();
  foreach(string name in new[]{"ChatGPT","Codex"}) {
   foreach(var process in Process.GetProcessesByName(name)) {
    using(process){ids.Add(process.Id);}
   }
  }
  var result=new List<AppWindow>();
  if(ids.Count==0)return result.ToArray();
  EnumWindows((h,p)=>{
   uint id;GetWindowThreadProcessId(h,out id);
   if(!ids.Contains((int)id)||!IsWindowVisible(h)||GetWindow(h,4)!=IntPtr.Zero)return true;
   Rect r;bool minimized=IsIconic(h);
   if(minimized||(GetWindowRect(h,out r)&&r.Right-r.Left>400&&r.Bottom-r.Top>240))
    result.Add(new AppWindow{Handle=h.ToInt64(),Ready=!minimized});
   return true;
  },IntPtr.Zero);
  return result.ToArray();
 }
}
'@
function Test-MutexHeld([string]$name) {
 $handle=$null;$acquired=$false
 try {
  $handle=[Threading.Mutex]::OpenExisting($name)
  try{$acquired=$handle.WaitOne(0)}catch [Threading.AbandonedMutexException]{$acquired=$true}
  return (-not $acquired)
 }catch [Threading.WaitHandleCannotBeOpenedException]{return $false}
 finally {if($handle){if($acquired){$handle.ReleaseMutex()};$handle.Dispose()}}
}
if($Probe) {
 $windows=@([ChatGPTWindowWatch]::Windows())
 @{AppWindows=$windows.Count;ReadyWindows=@($windows|Where-Object Ready).Count;WidgetRunning=(Test-MutexHeld $widgetMutexName);WatcherRunning=(Test-MutexHeld $watcherMutexName)}|ConvertTo-Json
 exit
}
$watcherMutex=[Threading.Mutex]::new($false,$watcherMutexName)
try{$ownsWatcher=$watcherMutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$ownsWatcher=$true}
if(-not $ownsWatcher){$watcherMutex.Dispose();exit}
$stopEvent=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::ManualReset,$stopEventName)
[void]$stopEvent.Reset()
$userClose=[Threading.EventWaitHandle]::new($false,[Threading.EventResetMode]::AutoReset,'Local\ChatGPTUsageWidgetUserClose')
$wasRunning=$false
$handled=[Collections.Generic.HashSet[long]]::new()
$pending=$null;$retryAt=[DateTime]::MinValue
try {
 while(-not $stopEvent.WaitOne(0)) {
  $windows=@([ChatGPTWindowWatch]::Windows())
  if($windows.Count -eq 0){$handled.Clear()}
  $running=Test-MutexHeld $widgetMutexName
  if($running) {
   $handled.Clear()
   foreach($appWindow in $windows){[void]$handled.Add($appWindow.Handle)}
   if($pending){$pending.Dispose();$pending=$null}
  }elseif($userClose.WaitOne(0)){
   foreach($appWindow in $windows){[void]$handled.Add($appWindow.Handle)}
   if($pending){$pending.Dispose();$pending=$null}
  }elseif($wasRunning){
   # An unexpected exit must not blacklist the current host window.
   $handled.Clear()
  }elseif($pending -and $pending.HasExited) {
   $pending.Dispose();$pending=$null;$retryAt=[DateTime]::UtcNow.AddSeconds(30)
  }
  $wasRunning=$running
  $newReady=@($windows|Where-Object {$_.Ready -and -not $handled.Contains($_.Handle)})
  if(-not $running -and -not $pending -and $newReady.Count -gt 0 -and [DateTime]::UtcNow -ge $retryAt) {
   $retryAt=[DateTime]::UtcNow.AddSeconds(15)
   try {
    $arguments='-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "'+$widgetScript+'"'
    $pending=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -WindowStyle Hidden -PassThru
   }catch{$retryAt=[DateTime]::UtcNow.AddSeconds(30)}
  }
  [void]$stopEvent.WaitOne(3000)
 }
}finally {
 if($pending){$pending.Dispose()}
 $userClose.Dispose();$stopEvent.Dispose();$watcherMutex.ReleaseMutex();$watcherMutex.Dispose()
}
