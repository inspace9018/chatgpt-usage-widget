# Execute the actual WPF handlers in a private process, without a Codex account or real mouse input.
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
$root=Join-Path $repo ('work\move-test-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
foreach($name in 'UsageChart.ps1','WidgetPlacement.cs','ResetAlerts.ps1'){Copy-Item (Join-Path $repo $name) $root}
$source=[IO.File]::ReadAllText((Join-Path $repo 'UsageWidget.ps1'))
$end=$source.LastIndexOf('if ($Preview) {')
if($end -lt 0){throw 'Cannot locate widget startup'}
$source=$source.Substring(0,$end).Replace('Local\CodexUsageWidget_20261028',('Local\WidgetMoveTest_'+[guid]::NewGuid().ToString('N')))
$source+=@'
function Assert-Move($ok,$label){if(!$ok){throw $label}}
function Pt([int]$x,[int]$y){return [UsageWindowNative+Point]::new($x,$y)}
$script:windowHandle=[Windows.Interop.WindowInteropHelper]::new($window).EnsureHandle()
$script:hostBox=[UsageWidget.Box]::new(0,0,1100,740)
$script:placementMode='free';$script:relativeX=.25;$script:relativeY=.12
$window.Show();Apply-WidgetLayout
$window.UpdateLayout()
$Error.Clear()
foreach($expanded in $false,$true){
  Set-Expanded $expanded
  $surface=if($expanded){$script:controls.DetailDragArea}else{$script:controls.Summary}
  $window.UpdateLayout()
  [void]$window.Dispatcher.Invoke([Windows.Threading.DispatcherPriority]::ApplicationIdle,[Action]{})
  $initial=[UsageWindowNative]::Bounds($script:windowHandle)
  foreach($i in 1..12){
    $ev=[Windows.Input.MouseButtonEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice,[Environment]::TickCount,[Windows.Input.MouseButton]::Left)
    $ev.RoutedEvent=[Windows.UIElement]::MouseLeftButtonDownEvent
    $surface.RaiseEvent($ev)
    Assert-Move (!$script:dragging -and $window.IsVisible) 'Late mouse down failed'
    Start-WidgetMove $surface (Pt 200 100)
    Assert-Move (($surface.IsMouseCaptured -or $moveTimer.IsEnabled) -and $script:dragging) 'Neither mouse capture nor fallback available'
    Step-WidgetMove (Pt 201 101)
    Assert-Move (!$script:moveState.moved) 'One pixel moved the widget'
    $up=[Windows.Input.MouseButtonEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice,[Environment]::TickCount,[Windows.Input.MouseButton]::Left)
    $up.RoutedEvent=[Windows.UIElement]::MouseLeftButtonUpEvent
    $surface.RaiseEvent($up)
    Assert-Move (!$script:dragging -and !$surface.IsMouseCaptured) 'Click did not release capture'
  }
  $after=[UsageWindowNative]::Bounds($script:windowHandle)
  Assert-Move ($initial.Left -eq $after.Left -and $initial.Top -eq $after.Top) 'Click shifted location'
  Start-WidgetMove $surface (Pt 200 100);Step-WidgetMove (Pt 280 140)
  if($surface.IsMouseCaptured){
    Write-Output 'WPF capture active'
    $surface.ReleaseMouseCapture()
  }else{
    Write-Output 'No desktop mouse, fallback active'
    $lost=[Windows.Input.MouseEventArgs]::new([Windows.Input.Mouse]::PrimaryDevice,[Environment]::TickCount)
    $lost.RoutedEvent=[Windows.Input.Mouse]::LostMouseCaptureEvent
    $surface.RaiseEvent($lost)
  }
  Assert-Move (!$script:dragging -and !$script:moveState) 'Lost capture did not cancel'
  $x=$script:relativeX
  foreach($i in 1..12){
    Start-WidgetMove $surface (Pt 200 100);Step-WidgetMove (Pt 205 104);Complete-WidgetMove
    Assert-Move (!$script:dragging -and $window.IsVisible -and !$surface.IsMouseCaptured) 'Drag did not release'
  }
  Assert-Move ($script:relativeX -gt $x) 'Drag did not update position'
  $saved=Get-Content $settingsPath -Raw -Encoding UTF8|ConvertFrom-Json
  Assert-Move ([Math]::Abs($saved.relativeX-$script:relativeX) -lt .00001) 'Position was not saved'
  Write-Output "expanded=$expanded quick click / click / capture loss / drag / save passed"
}
Set-Expanded $false
Start-WidgetMove $script:controls.Summary (Pt 200 100)
Step-WidgetMove (Pt -10000 -10000)
Complete-WidgetMove
$after=[UsageWindowNative]::Bounds($script:windowHandle)
Assert-Move ($after.Left -ge 0 -and $after.Top -ge 0) 'Offscreen drag'
Write-Output "offscreen clamp passed, errors=$($Error.Count)"
if($Error.Count){$Error[0]|Format-List * -Force}
$window.Close()
'@
$file=Join-Path $root 'move-test.ps1'
[IO.File]::WriteAllText($file,$source,[Text.UTF8Encoding]::new($true))
$old=$env:CHATGPT_USAGE_WIDGET_DATA_DIR
try{
 $env:CHATGPT_USAGE_WIDGET_DATA_DIR=$root
 & powershell.exe -NoProfile -STA -File $file
 if($LASTEXITCODE){throw 'Move test failed'}
}finally{$env:CHATGPT_USAGE_WIDGET_DATA_DIR=$old}
