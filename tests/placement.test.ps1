$ErrorActionPreference='Stop'
Add-Type -Path (Join-Path $PSScriptRoot '..\WidgetPlacement.cs')
function Assert($condition,$message) {if(-not $condition){throw $message}}
$hostBox=[UsageWidget.Box]::new(100,100,1200,800)
$work=[UsageWidget.Box]::new(0,0,1920,1080)
Assert ([UsageWidget.Sizing]::CompactWidth(1) -eq 240 -and [UsageWidget.Sizing]::CompactWidth(9999) -eq 640) 'Compact minimum or maximum width failed'
Assert ([UsageWidget.Sizing]::CompactWidth([double]::NaN) -eq 270) 'Invalid saved width did not use default'
Assert ([UsageWidget.Sizing]::DetailWidth(1) -eq 420 -and [UsageWidget.Sizing]::DetailHeight(1) -eq 292) 'Detail panel minimum failed'
$directions=@{left='right';right='left';top='down';bottom='up'}
foreach($edge in @('left','right','top','bottom')) {
 $small=[UsageWidget.Placement]::Dock($hostBox,270,20,$edge,.5,10)
 $large=[UsageWidget.Placement]::Hover($hostBox,$work,$small,480,292,$edge)
 Assert ($large.Direction -eq $directions[$edge]) ('Wrong opening direction: '+$edge)
 Assert ($large.Left -ge $hostBox.Left -and $large.Right -le $hostBox.Right -and $large.Top -ge $hostBox.Top -and $large.Bottom -le $hostBox.Bottom) ('Outside app: '+$edge)
 $moved=[UsageWidget.Placement]::Dock([UsageWidget.Box]::new(400,300,1200,800),270,20,$edge,.5,10)
 Assert ([Math]::Abs($moved.Left-$small.Left-300)-lt .01 -and [Math]::Abs($moved.Top-$small.Top-200)-lt .01) ('Move offset changed: '+$edge)
 $resizedHost=[UsageWidget.Box]::new(100,100,1600,1000)
 $resized=[UsageWidget.Placement]::Dock($resizedHost,270,20,$edge,.5,10)
 if($edge -eq 'right'){Assert ([Math]::Abs($resizedHost.Right-$resized.Right-10)-lt .01) 'Right edge inset lost after resize'}
 if($edge -eq 'bottom'){Assert ([Math]::Abs($resizedHost.Bottom-$resized.Bottom-10)-lt .01) 'Bottom edge inset lost after resize'}
}
foreach($edge in @('left','right','top','bottom')) {
 foreach($position in @(0.0,.5,1.0)) {
  $app=[UsageWidget.Box]::new(-1700,80,450,380)
  $monitor=[UsageWidget.Box]::new(-1920,0,1920,1040)
  $small=[UsageWidget.Placement]::Dock($app,270,20,$edge,$position,10)
  $large=[UsageWidget.Placement]::Hover($app,$monitor,$small,480,292,$edge)
  Assert ($large.Left -ge $app.Left -and $large.Right -le $app.Right -and $large.Top -ge $app.Top -and $large.Bottom -le $app.Bottom) 'Small app overflow'
  Assert ($large.Left -le $small.Left -and $large.Right -ge $small.Right -and $large.Top -le $small.Top -and $large.Bottom -ge $small.Bottom) 'Hover would jump away from cursor'
 }
}
$largeHost=[UsageWidget.Box]::new(0,0,1920,1080)
$small=[UsageWidget.Placement]::Dock($largeHost,405,30,'right',.9,15)
$expanded=[UsageWidget.Placement]::Hover($largeHost,$work,$small,720,438,'right')
Assert ($expanded.Width -eq 720) 'High DPI size changed'
foreach($scale in @(.75,1.0,1.5,2.0)) {
 foreach($width in @(240,400,640)) {
  $box=[UsageWidget.Placement]::Free($hostBox,$width*$scale,20*$scale,.35,.6,10)
  if($width*$scale -lt $hostBox.Width-20) {
   $anchor=[UsageWidget.Placement]::InferFree($hostBox,$box,10)
   Assert ([Math]::Abs($anchor.X-.35)-lt .001 -and [Math]::Abs($anchor.Y-.6)-lt .001) 'Free position changed when restored'
  }
  $moved=[UsageWidget.Placement]::Free([UsageWidget.Box]::new(-500,300,1200,800),$width*$scale,20*$scale,.35,.6,10)
  Assert ([Math]::Abs($moved.Left-$box.Left+600)-lt .001 -and [Math]::Abs($moved.Top-$box.Top-200)-lt .001) 'Free position did not follow host movement'
 }
}
$box=[UsageWidget.Placement]::Free($hostBox,400,30,-1,3,10)
Assert ($box.Left -eq 110 -and $box.Bottom -eq 890) 'Out of range free anchors were not clamped'
$large=[UsageWidget.Placement]::Hover($hostBox,$work,$box,960,584,'bottom')
Assert ($large.Right -le $hostBox.Right -and $large.Bottom -le $hostBox.Bottom) 'Scaled hover overflowed host'
$wide=[UsageWidget.Placement]::Free($hostBox,640,20,.4,.4,10)
$large=[UsageWidget.Placement]::Hover($hostBox,$work,$wide,480,292,'top')
$adjusted=[UsageWidget.Placement]::KeepPointer($large,$hostBox,$wide.Right-3,$wide.Top+10)
Assert ($adjusted.Left -le $wide.Right-3 -and $adjusted.Right -gt $wide.Right-3 -and $adjusted.Top -le $wide.Top+10 -and $adjusted.Bottom -gt $wide.Top+10) 'Wide strip hover lost the pointer'
Write-Output 'Placement checks passed: four edges, move offsets, resize anchors, small windows, corners, negative monitor coordinates, 150% scaling'
