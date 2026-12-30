# Run on the WPF dispatcher. A short-lived Node process handles all network I/O.
$script:resetConfig=Join-Path $dataRoot 'reset-alerts.json'
$script:resetFile=Join-Path $dataRoot 'reset-scan.json'
$script:resetJob=$null
$script:resetBanner=$null
$script:resetNext=[DateTime]::MinValue
$script:resetPrefs=[pscustomobject]@{enabled=$true;seen=@();unread=$false;latest=$null}
try {
  $saved=Get-Content -LiteralPath $script:resetConfig -Raw -Encoding UTF8|ConvertFrom-Json
  if($saved.enabled -is [bool]){$script:resetPrefs=$saved}
}catch{}
foreach($field in 'history','notices'){
  if(!$script:resetPrefs.PSObject.Properties[$field]){
    $script:resetPrefs|Add-Member -NotePropertyName $field -NotePropertyValue @()
  }
}
function Format-ResetTime($at){
  [DateTimeOffset]::FromUnixTimeMilliseconds([long]$at).ToOffset([TimeSpan]::FromHours(9)).ToString('M/d HH:mm',[Globalization.CultureInfo]::InvariantCulture)
}
function Format-ResetEvent($eventRow){
  "$(Format-ResetTime $eventRow.at) · $($eventRow.before)% → $($eventRow.after)%"
}
function Test-ResetMatch($notice,$eventRow){
  if(!$notice -or !$notice.at -or $notice.banked){return $false}
  $start=[long]$notice.at
  if($notice.starts){$start=[Math]::Max($start,[long]$notice.starts)}
  elseif($notice.source -eq 'x' -and $notice.quote -match '\btomorrow\b'){
    $start=[Math]::Max($start,([long]$notice.expires-86400000))
  }
  return ($eventRow.at -ge $start -and $eventRow.at -le ([long]$notice.expires+3600000))
}
function Test-ResetApplied($notice){
  foreach($row in $script:resetPrefs.history){if(Test-ResetMatch $notice $row){return $true}}
  return $false
}
function Remember-ResetNotice($notice){
  if(!$notice.id){return}
  $prefs=$script:resetPrefs
  $prefs.notices=@((@($notice)+@($prefs.notices|Where-Object {$_.id -ne $notice.id}))|Sort-Object at -Descending|Select-Object -First 60)
}
function Add-ResetRecord($caption,$notice=$null){
  $entry=[Windows.Controls.MenuItem]::new()
  $entry.Header=$caption
  if($notice){
    $entry.Header+=' ↗'
    $entry.Tag=$notice
    $source=if($notice.source -eq 'x'){'X · @thsottiaux'}else{'OpenAI 개발자 커뮤니티'}
    $entry.ToolTip="$source · $(Format-ResetTime $notice.at) KST 게시"+[Environment]::NewLine+$notice.quote
    $entry.Add_Click({param($sender,$args) Open-ResetArticle $sender.Tag})
  }else{$entry.IsEnabled=$false}
  [void]$script:historyMenu.Items.Add($entry)
}
function Update-ResetRecords {
  $prefs=$script:resetPrefs
  $script:historyMenu.Items.Clear()
  if($prefs.enabled -and $prefs.latest){
    Add-ResetRecord ("예정 · "+(Get-ResetHeading $prefs.latest)) $prefs.latest
    [void]$script:historyMenu.Items.Add([Windows.Controls.Separator]::new())
  }
  Add-ResetRecord '비정기 리셋 · 사용량 관측 시각 (KST)'
  if(!$prefs.history.Count){Add-ResetRecord '확인된 리셋 없음'}
  foreach($row in $prefs.history){
    $caption=Format-ResetEvent $row
    $source=$prefs.notices|Where-Object {Test-ResetMatch $_ $row}|Select-Object -First 1
    if($source){$caption+=" · 예고 $(Format-ResetTime $source.at)"}
    Add-ResetRecord $caption $source
  }
  $now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $expired=@($prefs.notices|Where-Object {$_.expires -le $now -and !(Test-ResetApplied $_)}|Select-Object -First 5)
  if($expired.Count){
    [void]$script:historyMenu.Items.Add([Windows.Controls.Separator]::new())
    Add-ResetRecord '적용 미확인 · 예고 게시 시각'
    foreach($item in $expired){Add-ResetRecord "$(Format-ResetTime $item.at) · $(Get-ResetHeading $item)" $item}
  }
}
function Update-ResetHistory($state){
  if(!$state -or $state.status -ne 'ok' -or !$state.updatedAt -or $script:resetObservation -eq $state.updatedAt){return}
  $prefs=$script:resetPrefs
  $changed=$false
  $now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  foreach($row in $state.resetEvents){
    if(!$row.at -or $row.at -gt $now){continue}
    if($prefs.history|Where-Object {[Math]::Abs([long]$_.at-[long]$row.at) -lt 3600000}){continue}
    $prefs.history=@((@($row)+@($prefs.history))|Sort-Object at -Descending|Select-Object -First 30)
    $changed=$true
  }
  if($prefs.latest -and (Test-ResetApplied $prefs.latest)){
    Remember-ResetNotice $prefs.latest
    $prefs.latest=$null;$prefs.unread=$false
    Close-ResetBanner
    $script:resetSummary='리셋 적용 확인 · 5분 간격'
    $changed=$true
  }
  if($changed){Save-ResetPrefs;Update-ResetMenu}
  $script:resetObservation=$state.updatedAt
}
function Save-ResetPrefs {
  $tmp=$script:resetConfig+'.tmp'
  [IO.File]::WriteAllText($tmp,($script:resetPrefs|ConvertTo-Json -Depth 6),[Text.UTF8Encoding]::new($false))
  if([IO.File]::Exists($script:resetConfig)){[IO.File]::Replace($tmp,$script:resetConfig,($script:resetConfig+".bak"))}else{[IO.File]::Move($tmp,$script:resetConfig)}
}
function Close-ResetBanner {
  $script:resetDismiss.Stop()
  if($script:resetBanner){$script:resetBanner.Close();$script:resetBanner=$null}
}
function Read-ResetNews {
  $script:resetPrefs.unread=$false
  Close-ResetBanner
  Save-ResetPrefs
  Update-ResetMenu
}
function Open-ResetArticle($n) {
  if(!$n -or $n.id -notmatch '^[0-9]{1,20}$'){return}
  $url=if($n.source -eq 'x'){'https://x.com/thsottiaux/status/'+$n.id}else{'https://community.openai.com/t/'+$n.id}
  Start-Process -FilePath $url
}
function Open-ResetNews {
  Open-ResetArticle $script:resetPrefs.latest
  Read-ResetNews
}
function Get-ResetHeading($notice) {
  if(!$notice){return '테스트 · Codex 비정기 리셋 알림'}
  if($notice.banked){return 'Codex 무료 리셋권 지급 예고'}
  return 'Codex 비정기 한도 리셋 예고'
}
function Show-ResetBanner($notice) {
  Close-ResetBanner
  $card=[Windows.Markup.XamlReader]::Parse(@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" WindowStyle="None" AllowsTransparency="True" Background="Transparent" ShowActivated="False" ShowInTaskbar="False" ResizeMode="NoResize" Topmost="True" Width="382" Height="170" FontFamily="Segoe UI, Malgun Gothic">
  <Border Background="#FA212126" BorderThickness="1" BorderBrush="#51515A" CornerRadius="16" Padding="18,14">
    <Grid>
      <Grid.RowDefinitions><RowDefinition Height="30"/><RowDefinition/><RowDefinition Height="34"/></Grid.RowDefinitions>
      <TextBlock Name="TitleLabel" Foreground="White" FontWeight="SemiBold" FontSize="15"/>
      <TextBlock Grid.Row="1" Name="MessageLabel" Foreground="#ECECF1" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" FontSize="13" Margin="0,0,0,6"/>
      <TextBlock Grid.Row="2" Name="SourceLabel" Foreground="#C8B3FA" VerticalAlignment="Center" FontSize="12"/>
      <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right">
        <Button Name="DismissButton" Content="닫기" Padding="12,4" Margin="0,2,8,2"/>
        <Button Name="OpenButton" Content="원문 열기" Padding="12,4" Margin="0,2"/>
      </StackPanel>
    </Grid>
  </Border>
</Window>
'@)
  $card.FindName('TitleLabel').Text=Get-ResetHeading $notice
  $card.FindName('DismissButton').Add_Click({Close-ResetBanner})
  if($notice){
    $card.FindName('MessageLabel').Text=$notice.quote
    $card.FindName('SourceLabel').Text=if($notice.source -eq 'x'){'X · @thsottiaux'}else{'OpenAI 개발자 커뮤니티'}
    $card.FindName('OpenButton').Add_Click({Open-ResetNews})
    $script:resetDismiss.Interval=[TimeSpan]::FromSeconds(30)
  }else{
    $card.FindName('MessageLabel').Text='실제 공지가 아닙니다. 새 예고를 감지하면 이곳에서 원문을 열 수 있어요.'
    $card.FindName('OpenButton').Visibility='Collapsed'
    $script:resetDismiss.Interval=[TimeSpan]::FromSeconds(6)
  }
  $area=[Windows.SystemParameters]::WorkArea
  $card.Left=$area.Right-$card.Width-16;$card.Top=$area.Top+16
  $script:resetBanner=$card
  $card.Show()
  $script:resetDismiss.Start()
}
function Add-ResetMenuItem($caption,$handler){
  $entry=[Windows.Controls.MenuItem]::new()
  $entry.Header=$caption
  if($handler){$entry.Add_Click($handler)}else{$entry.IsEnabled=$false}
  [void]$script:resetMenu.Items.Add($entry)
  return $entry
}
function Update-ResetMenu {
  Update-ResetRecords
  $prefs=$script:resetPrefs
  $script:resetMenu.Header=if($prefs.unread){'● 비정기 리셋 알림'}else{'비정기 리셋 알림'}
  $script:resetToggle.Header=if($prefs.enabled){'사전 예고 알림 끄기'}else{'사전 예고 알림 켜기'}
  $script:resetStatus.Header=$script:resetSummary
  $script:resetSources.Header=$script:resetDetails
  $script:resetCheck.IsEnabled=($prefs.enabled -and !$script:resetJob)
  $script:resetTest.IsEnabled=$prefs.enabled
  $script:resetPost.Visibility=if($prefs.latest){'Visible'}else{'Collapsed'}
  $script:resetRead.Visibility=if($prefs.unread){'Visible'}else{'Collapsed'}
  if($prefs.latest){
    $script:resetPost.Header=(Get-ResetHeading $prefs.latest)+' ↗'
    $script:resetPost.ToolTip=$prefs.latest.quote
  }
}
function Accept-ResetScan($report) {
  $prefs=$script:resetPrefs
  $now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $stamp=[DateTimeOffset]::FromUnixTimeMilliseconds($report.checked).ToLocalTime().ToString('MM/dd HH:mm')
  $script:resetDetails="X $($report.x)/2 · 원문 $($report.verified)건 · 커뮤니티 $($report.community)/3"
  $fresh=$null
  $applied=$false
  $changed=$false
  foreach($n in $report.items){
    $matched=Test-ResetApplied $n
    if($matched){$applied=$true}
    if($n.expires -gt $now -and $prefs.seen -notcontains $n.id){
      Remember-ResetNotice $n
      $changed=$true
      if(!$fresh -and !$matched){$fresh=$n}
      $prefs.seen=@((@($prefs.seen)+$n.id)|Select-Object -Last 100)
    }
  }
  if($fresh){
    $prefs.latest=$fresh;$prefs.unread=$true
    Show-ResetBanner $fresh
  }
  if($changed){Save-ResetPrefs}
  $message=if($report.failed){'일부 확인 실패'}elseif($prefs.latest){'예고 확인'}elseif($applied){'리셋 적용 확인'}else{'새 예고 없음'}
  $script:resetSummary="$stamp · $message · 5분 간격"
  Update-ResetMenu
}
function Update-ResetNews {
  try {
    $prefs=$script:resetPrefs
    Update-ResetHistory $script:lastState
    if($prefs.latest -and $prefs.latest.expires -le [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()){
      Remember-ResetNotice $prefs.latest
      Close-ResetBanner
      $prefs.latest=$null;$prefs.unread=$false;Save-ResetPrefs;Update-ResetMenu
    }
    if(!$prefs.enabled){return}
    if($script:resetJob){
      if(!$script:resetJob.HasExited){return}
      $code=$script:resetJob.ExitCode;$script:resetJob.Dispose();$script:resetJob=$null
      if($code -ne 0){throw 'scan failed'}
      Accept-ResetScan (Get-Content -Raw -Encoding UTF8 -LiteralPath $script:resetFile|ConvertFrom-Json)
    }
    if([DateTime]::UtcNow -lt $script:resetNext){return}
    $script:resetNext=[DateTime]::UtcNow.AddMinutes(5)
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=(Get-Command node.exe -ErrorAction Stop).Source
    $info.Arguments='"'+(Join-Path $root 'reset-scan.cjs')+'"'
    $info.WorkingDirectory=$root;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
    $info.EnvironmentVariables['CHATGPT_USAGE_WIDGET_DATA_DIR']=$dataRoot
    $script:resetJob=[Diagnostics.Process]::Start($info)
    $script:resetSummary='공지 확인 중…'
    Update-ResetMenu
  }catch{
    $script:resetSummary='확인 실패 · 다음 주기에 재시도'
    $script:resetMenu.ToolTip=$_.Exception.Message
    Update-ResetMenu
  }
}
function Stop-ResetScan {
  Close-ResetBanner
  if($script:resetJob){
    if(!$script:resetJob.HasExited){try{$script:resetJob.Kill()}catch{}}
    $script:resetJob.Dispose();$script:resetJob=$null
  }
}
$script:resetDismiss=[Windows.Threading.DispatcherTimer]::new()
$script:resetDismiss.Add_Tick({Close-ResetBanner})
$script:resetMenu=[Windows.Controls.MenuItem]::new()
[void]$script:widgetMenu.Items.Add($script:resetMenu)
$script:historyMenu=[Windows.Controls.MenuItem]::new()
$script:historyMenu.Header='리셋 히스토리'
[void]$script:widgetMenu.Items.Add($script:historyMenu)
if($script:resetPrefs.latest){Remember-ResetNotice $script:resetPrefs.latest}
$script:resetSummary='첫 확인 대기 중'
$script:resetDetails='X · @thsottiaux 및 OpenAI 커뮤니티'
$script:resetToggle=Add-ResetMenuItem '알림 설정' {
  $script:resetPrefs.enabled=!$script:resetPrefs.enabled
  if(!$script:resetPrefs.enabled){
    Stop-ResetScan
    $script:resetPrefs.unread=$false;$script:resetSummary='알림 꺼짐'
  }
  Save-ResetPrefs
  $script:resetNext=[DateTime]::MinValue
  Update-ResetMenu
}
$script:resetStatus=Add-ResetMenuItem '확인 상태' $null
$script:resetSources=Add-ResetMenuItem '출처' $null
$script:resetPost=Add-ResetMenuItem '원문 열기' {Open-ResetNews}
$script:resetRead=Add-ResetMenuItem '읽음으로 표시' {Read-ResetNews}
$script:resetCheck=Add-ResetMenuItem '지금 확인' {$script:resetNext=[DateTime]::MinValue;Update-ResetNews}
$script:resetTest=Add-ResetMenuItem '테스트 알림 보기' {Show-ResetBanner $null}
Update-ResetMenu
