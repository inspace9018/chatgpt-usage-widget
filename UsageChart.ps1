function Add-ChartLabel($text,[double]$x,[double]$y,$color='#AFAFAF',[double]$size=10) {
  $label=[Windows.Controls.TextBlock]::new();$label.Text=$text;$label.FontSize=$size;$label.Foreground=$color
  [Windows.Controls.Canvas]::SetLeft($label,$x);[Windows.Controls.Canvas]::SetTop($label,$y)
  [void]$script:controls.UsageChart.Children.Add($label)
}
function Add-ChartLine([double]$x1,[double]$y1,[double]$x2,[double]$y2,$color,[double]$thickness=1,[bool]$dashed=$false) {
  $line=[Windows.Shapes.Line]::new();$line.X1=$x1;$line.Y1=$y1;$line.X2=$x2;$line.Y2=$y2
  $line.Stroke=$color;$line.StrokeThickness=$thickness
  if($dashed){$line.StrokeDashArray=[Windows.Media.DoubleCollection]::new([double[]]@(3,3))}
  [void]$script:controls.UsageChart.Children.Add($line)
}
function Add-ChartSteps($rows,$chart,$color,[double]$thickness,[bool]$baseline=$false) {
  $line=[Windows.Shapes.Polyline]::new();$line.Stroke=$color;$line.StrokeThickness=$thickness
  $previous=$null
  foreach($row in $rows) {
    if($baseline){$fraction=[double]$row.progress}else{$fraction=([double]$row.at-$chart.periodStart)/604800.0}
    $x=34.0+$script:plotWidth*[Math]::Max(0.0,[Math]::Min(1.0,$fraction))
    $y=$script:plotBottom-$script:plotHeight*[double]$row.usedPercent/100.0
    if($null -ne $previous){$line.Points.Add([Windows.Point]::new($x,$previous))}
    $line.Points.Add([Windows.Point]::new($x,$y));$previous=$y
  }
  [void]$script:controls.UsageChart.Children.Add($line)
}
function Update-UsageChart($state) {
  $chart=$state.chart
  if(-not $chart){return}
  $isStale=($state.status -ne 'ok' -or ([DateTimeOffset]::UtcNow-[DateTimeOffset]::Parse($state.updatedAt)).TotalSeconds -gt 150)
  $canvas=$script:controls.UsageChart
  $script:plotWidth=[Math]::Max(100.0,$canvas.Width-54)
  $script:plotHeight=[Math]::Max(10.0,$canvas.Height-50)
  $script:plotBottom=20.0+$script:plotHeight
  $right=34.0+$script:plotWidth
  $version=[string]$state.updatedAt+'|'+$isStale+'|'+$canvas.Width+'|'+$canvas.Height
  if($script:lastChartVersion -eq $version){return}
  $script:lastChartVersion=$version
  $canvas.Children.Clear()
  $purple='#A67DF2';$gray='#9F9F9F'
  foreach($value in @(0,50,100)) {
    $y=$script:plotBottom-$script:plotHeight*$value/100.0
    Add-ChartLine 34 $y $right $y '#383838'
    Add-ChartLabel ($value.ToString()+'%') 0 ($y-7) '#9F9F9F' 10
  }
  Add-ChartLabel '주간 한도' 0 0 '#9F9F9F' 9
  $fraction=[Math]::Max(0.0,[Math]::Min(1.0,([double]$chart.observedAt-$chart.periodStart)/604800.0))
  $nowX=34.0+$script:plotWidth*$fraction
  Add-ChartLine $nowX 14 $nowX $script:plotBottom '#686868' 1 $true
  Add-ChartSteps $chart.baseline $chart $gray 1.4 $true
  Add-ChartSteps $chart.actual $chart $purple 2.0
  $actual=@($chart.actual)[-1].usedPercent
  $nowY=$script:plotBottom-$script:plotHeight*[double]$actual/100.0
  $dot=[Windows.Shapes.Ellipse]::new();$dot.Width=7;$dot.Height=7;$dot.Fill=$purple;$dot.Stroke='#212121';$dot.StrokeThickness=1.5
  [Windows.Controls.Canvas]::SetLeft($dot,$nowX-3.5);[Windows.Controls.Canvas]::SetTop($dot,$nowY-3.5)
  [void]$canvas.Children.Add($dot)
  $markerLabel=if($isStale){'마지막 조회'}else{'현재'}
  Add-ChartLabel $markerLabel ([Math]::Min($right-45,[Math]::Max(34.0,$nowX-10))) 1 '#DFDFDF' 10
  $labelX=[Math]::Min($right-41,$nowX+7)
  Add-ChartLabel ('{0:0.#}%' -f $actual) $labelX ([Math]::Max(15.0,$nowY-18)) $purple 11
  $kst=[TimeZoneInfo]::FindSystemTimeZoneById('Korea Standard Time')
  foreach($fraction in @(0.0,.5,1.0)) {
    $timestamp=[long]($chart.periodStart+604800.0*$fraction)
    $date=[TimeZoneInfo]::ConvertTime([DateTimeOffset]::FromUnixTimeSeconds($timestamp),$kst)
    $dateX=if($fraction -eq 1){$right-24}else{26.0+$script:plotWidth*$fraction}
    Add-ChartLabel ($date.ToString('M/d',[Globalization.CultureInfo]::InvariantCulture)) $dateX ($script:plotBottom+10) '#AFAFAF' 10
  }
  $script:controls.BaselineLegend.Text=$chart.baselineLabel
  $script:controls.ChartNote.Text=$chart.note
  $script:controls.ChartNote.ToolTip='현재선: 이 PC에서 관측한 실제 주간 사용률. 기준선: '+$chart.note
  $difference=[double]$chart.differencePp
  if($isStale){$script:controls.Comparison.Text='마지막 조회 기준 · 재연결 중'}
  elseif([Math]::Abs($difference) -lt .1){$script:controls.Comparison.Text='기준과 비슷하게 사용 중'}
  elseif($difference -gt 0){$script:controls.Comparison.Text=('기준보다 {0:0.#}%p 더 사용' -f $difference)}
  else{$script:controls.Comparison.Text=('기준보다 {0:0.#}%p 덜 사용' -f -$difference)}
}
