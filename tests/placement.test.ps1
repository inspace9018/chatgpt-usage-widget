$ErrorActionPreference='Stop'
Add-Type -Path (Join-Path $PSScriptRoot '..\WidgetPlacement.cs')
function Assert($condition,$message) {if(-not $condition){throw $message}}
$hostBox=[UsageWidget.Box]::new(100,100,1200,800)
$work=[UsageWidget.Box]::new(0,0,1920,1080)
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
Write-Output 'Placement checks passed: four edges, move offsets, resize anchors, small windows, corners, negative monitor coordinates, 150% scaling'
