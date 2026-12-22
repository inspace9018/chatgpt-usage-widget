$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$testRoot=Join-Path $repo ('work\widget-ui-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($testRoot)
$previousData=$env:CHATGPT_USAGE_WIDGET_DATA_DIR
try {
 $env:CHATGPT_USAGE_WIDGET_DATA_DIR=$testRoot
 $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();$end=$now+345600;$start=$end-604800
 $fixture=@{status='ok';updatedAt=[DateTimeOffset]::UtcNow.ToString('o');windows=@(@{windowDurationMins=10080;usedPercent=35;resetsAt=$end});chart=@{periodStart=$start;periodEnd=$end;observedAt=$now;actual=@(@{at=$start+86400;usedPercent=10},@{at=$now;usedPercent=35});baseline=@(@{progress=0;usedPercent=0},@{progress=.5;usedPercent=50},@{progress=1;usedPercent=100});baselineLabel='균등 기준';note='데모 데이터 · 실제 계정 기록 아님';differencePp=-7.9}}
 $statePath=Join-Path $testRoot 'state.json';$fixture|ConvertTo-Json -Depth 8|Set-Content -LiteralPath $statePath -Encoding UTF8
 foreach($case in @(@{scale=.75;width=240;expanded=$false},@{scale=1.25;width=400;expanded=$false},@{scale=2.0;width=640;expanded=$true})) {
  @{version=3;edge='top';position=.9;placement='free';relativeX=.35;relativeY=.6;uiScale=$case.scale;compactWidth=$case.width}|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $testRoot 'widget-settings.json') -Encoding UTF8
  $name=if($case.expanded){'expanded'}else{'compact-'+$case.scale}
  $arguments=@('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',(Join-Path $repo 'UsageWidget.ps1'),'-Preview','-Verify','-StateFile',$statePath,'-PreviewPath',(Join-Path $testRoot ($name+'.png')))
  if($case.expanded){$arguments+='-PreviewExpanded'}
  $output=& powershell.exe @arguments
  if($LASTEXITCODE -ne 0){throw ($output|Out-String)}
  $json=($output|Select-Object -Skip 1|Out-String)|ConvertFrom-Json
  $expectedWidth=if($case.expanded){480*$case.scale}else{$case.width*$case.scale}
  $expectedHeight=if($case.expanded){292*$case.scale}else{20*$case.scale}
  if($json.WindowWidth -ne $expectedWidth -or $json.WindowHeight -ne $expectedHeight -or $json.UIScale -ne $case.scale -or $json.Placement -ne 'free'){throw "Saved layout failed: $name"}
  if([Math]::Abs($json.ActualBarWidth-($case.width-166)*.35) -gt .01){throw "Resized usage bar ratio changed: $name"}
  if($json.GraphShapes -lt 10 -or $json.Topmost){throw "Graph or window layer changed: $name"}
  if($case.expanded -and $json.SummaryVisibility -ne 'Collapsed'){throw 'Compact bar visible in hover view'}
  if($case.expanded -and ($json.ScaleGripWidth -lt 12 -or $json.ScaleGripHeight -lt 12)){throw 'Resize grip has no usable hit target'}
  if($case.expanded -and ($json.GripLeft+$json.ScaleGripWidth -gt $json.WindowWidth -or $json.GripTop+$json.ScaleGripHeight -gt $json.WindowHeight)){throw "Resize grip is outside the window: $($json.GripLeft),$($json.GripTop)"}
 }
 $output=& powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File (Join-Path $repo 'UsageWidget.ps1') -Preview -VerifyInteractions -StateFile $statePath -PreviewPath (Join-Path $testRoot 'interactions.png')
 if($LASTEXITCODE -ne 0){throw ($output|Out-String)}
 Write-Output 'Widget UI checks passed: saved sizes and free position, scaled text/chart, usage ratios, drag events, scale bounds, hover guard, reset menu'
 Write-Output ('Synthetic previews: '+$testRoot)
} finally {$env:CHATGPT_USAGE_WIDGET_DATA_DIR=$previousData}
