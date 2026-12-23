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
 foreach($case in @(@{width=1;expanded=$false;detail=480;height=292},@{width=270;expanded=$false;detail=480;height=292},@{width=640;expanded=$false;detail=480;height=292},@{width=400;expanded=$true;detail=720;height=438},@{width=240;expanded=$true;detail=1;height=1},@{width=240;scale=.75;expanded=$false;detail=480;height=292},@{width=400;scale=1.25;expanded=$false;detail=480;height=292})) {
  $settings=@{version=4;edge='top';position=.9;placement='free';relativeX=.35;relativeY=.6;compactWidth=$case.width;expandedWidth=$case.detail;expandedHeight=$case.height}
  if($case.scale){$settings.version=3;$settings.uiScale=$case.scale}
  $settings|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $testRoot 'widget-settings.json') -Encoding UTF8
  $savedWidth=if($case.scale){$case.width*$case.scale}else{$case.width}
  $compactWidth=[Math]::Max(240.0,[Math]::Min(640.0,$savedWidth))
  $name=if($case.expanded){'expanded-'+$case.detail}else{'compact-'+$compactWidth}
  $arguments=@('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',(Join-Path $repo 'UsageWidget.ps1'),'-Preview','-Verify','-StateFile',$statePath,'-PreviewPath',(Join-Path $testRoot ($name+'.png')))
  if($case.expanded){$arguments+='-PreviewExpanded'}
  $output=& powershell.exe @arguments
  if($LASTEXITCODE -ne 0){throw ($output|Out-String)}
  $json=($output|Select-Object -Skip 1|Out-String)|ConvertFrom-Json
  $expectedWidth=if($case.expanded){[Math]::Max(420,[Math]::Min(960,$case.detail))}else{$compactWidth}
  $expectedHeight=if($case.expanded){[Math]::Max(292,[Math]::Min(640,$case.height))}else{20}
  if($json.WindowWidth -ne $expectedWidth -or $json.WindowHeight -ne $expectedHeight -or $json.CountdownFontSize -ne 12 -or $json.UsageFontSize -ne 24 -or $json.Placement -ne 'free'){throw "Saved layout or fixed typography failed: $name"}
  $expectedFont=if($case.expanded){24}else{12}
  if([Math]::Abs($json.EffectiveFontSize-$expectedFont) -gt .01){throw 'Visual transforms scaled the text'}
  if([Math]::Abs($json.ActualBarWidth-($compactWidth-166)*.35) -gt .01){throw "Resized usage bar ratio changed: $name"}
  if($json.TrackWidth -ne $compactWidth-166){throw "Added width was not assigned to the bar: $name"}
  if($case.expanded -and ($json.ChartWidth -ne $expectedWidth-30 -or $json.ChartHeight -ne $expectedHeight-142)){throw 'Chart did not adapt to the resized panel'}
  if($json.GraphShapes -lt 10 -or $json.Topmost){throw "Graph or window layer changed: $name"}
  if($case.expanded -and $json.SummaryVisibility -ne 'Collapsed'){throw 'Compact bar visible in hover view'}
  if($case.expanded -and ($json.ScaleGripWidth -lt 12 -or $json.ScaleGripHeight -lt 12)){throw 'Resize grip has no usable hit target'}
  if($case.expanded -and ($json.GripLeft+$json.ScaleGripWidth -gt $json.WindowWidth -or $json.GripTop+$json.ScaleGripHeight -gt $json.WindowHeight)){throw "Resize grip is outside the window: $($json.GripLeft),$($json.GripTop)"}
 }
 $output=& powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File (Join-Path $repo 'UsageWidget.ps1') -Preview -VerifyInteractions -StateFile $statePath -PreviewPath (Join-Path $testRoot 'interactions.png')
 if($LASTEXITCODE -ne 0){throw ($output|Out-String)}
 Write-Output 'Widget UI checks passed: minimum dimensions, fixed typography and strip height, width assigned to bar, adaptive chart, both edge drag events, preset, hover guard, reset'
 Write-Output ('Synthetic previews: '+$testRoot)
} finally {$env:CHATGPT_USAGE_WIDGET_DATA_DIR=$previousData}
