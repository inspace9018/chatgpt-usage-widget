$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
$root=$PSScriptRoot
if(!(Test-Path "$root\ResetAlerts.ps1")){$root=Split-Path $root -Parent}
$dataRoot=Join-Path $env:TEMP ('reset-test-'+[guid]::NewGuid().ToString())
[void][IO.Directory]::CreateDirectory($dataRoot)
$script:widgetMenu=[Windows.Controls.ContextMenu]::new()
. "$root\ResetAlerts.ps1"
function Assert-Alert($value,$message){if(!$value){throw $message}}
function Perform-Action($item){$item.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.MenuItem]::ClickEvent))}
Perform-Action $script:resetTest
Assert-Alert ($script:resetBanner.IsVisible) 'preview missing'
Close-ResetBanner
$now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$fake=[pscustomobject]@{checked=$now;failed=0;x=2;verified=1;community=3;items=@([pscustomobject]@{quote='Preview only';id='2136595292728484104';expires=($now+60000);source='x';banked=$false})}
Accept-ResetScan $fake
Assert-Alert ($script:resetBanner.IsVisible -and $script:resetPrefs.unread -and $script:resetBanner.FindName('SourceLabel').Text -match 'thsottiaux') 'banner missing'
Perform-Action $script:resetRead
Accept-ResetScan $fake
Assert-Alert (!$script:resetBanner -and !$script:resetPrefs.unread) 'duplicate alert'
Perform-Action $script:resetToggle
Assert-Alert (!$script:resetPrefs.enabled) 'disable failed'
Perform-Action $script:resetToggle
Assert-Alert ($script:resetPrefs.enabled) 'enable failed'
'Windows WPF banner, source, read, deduplication, toggles passed'
$scheduled=[pscustomobject]@{id='100';at=$now-600000;starts=$now-60000;expires=$now+100000;source='x';quote='Tomorrow';banked=$false}
$eventRow=[pscustomobject]@{at=$now-120000;before=5;after=0}
Assert-Alert (!(Test-ResetMatch $scheduled $eventRow)) 'Premature reset'
$scheduled.starts=$now-500000
$scheduled.banked=$true
Assert-Alert (!(Test-ResetMatch $scheduled $eventRow)) 'Banked credit is not a reset'
$scheduled.banked=$false
$fake.items=@($scheduled)
Accept-ResetScan $fake
Assert-Alert ($script:resetPrefs.unread -and $script:resetBanner) 'New notice not shown'
Update-ResetHistory ([pscustomobject]@{status='ok';updatedAt='1';resetEvents=@($eventRow)})
Assert-Alert (!$script:resetPrefs.unread -and !$script:resetPrefs.latest -and !$script:resetBanner) 'Applied alert not dismissed'
Accept-ResetScan $fake
Assert-Alert (!$script:resetPrefs.latest -and $script:resetPrefs.history.Count -eq 1 -and $script:historyMenu.Items[1].Tag.id -eq '100') 'Duplicate or missing history source'
$fake.items=@([pscustomobject]@{id='101';at=$now;expires=$now+300000;banked=$false;source='x';quote='New notice'})
Accept-ResetScan $fake
Assert-Alert ($script:resetPrefs.latest.id -eq '101') 'Future notice suppressed'
Close-ResetBanner
'Windows history, dismissal, source, no repeats and next notice passed'
