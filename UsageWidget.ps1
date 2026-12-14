param([switch]$Preview, [switch]$PreviewExpanded, [switch]$Verify, [string]$PreviewPath = '', [string]$StateFile = '')
$ErrorActionPreference = 'Stop'
[AppContext]::SetSwitch('Switch.System.Windows.DoNotScaleForDpiChanges',$false)
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$nativeSource = @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
public static class UsageWindowNative {
  public delegate bool EnumProc(IntPtr h, IntPtr p);
  [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left,Top,Right,Bottom; }
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out Rect r);
  [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h,uint c);
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h,uint f);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f,IntPtr p);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct Point { public int X,Y; public Point(int x,int y){X=x;Y=y;} }
  [StructLayout(LayoutKind.Sequential)] public struct MonitorInfo {public int Size;public Rect Monitor,Work;public uint Flags;}
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,uint flags);
  [DllImport("user32.dll")] public static extern IntPtr MonitorFromPoint(Point p,uint flags);
  [DllImport("user32.dll")] public static extern bool GetMonitorInfo(IntPtr h,ref MonitorInfo info);
  [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h,int attr,out Rect r,int size);
  public static UsageWidget.Box Bounds(IntPtr h) {
    Rect r;if(DwmGetWindowAttribute(h,9,out r,Marshal.SizeOf(typeof(Rect)))!=0)GetWindowRect(h,out r);
    return new UsageWidget.Box(r.Left,r.Top,r.Right-r.Left,r.Bottom-r.Top);
  }
  public static UsageWidget.Box MonitorWork(double x,double y) {
    MonitorInfo m=new MonitorInfo();m.Size=Marshal.SizeOf(typeof(MonitorInfo));
    GetMonitorInfo(MonitorFromPoint(new Point((int)x,(int)y),2),ref m);
    return new UsageWidget.Box(m.Work.Left,m.Work.Top,m.Work.Right-m.Work.Left,m.Work.Bottom-m.Work.Top);
  }
  public static bool IsApp(IntPtr h) {
    if (h==IntPtr.Zero || !IsWindow(h)) return false;
    uint id; GetWindowThreadProcessId(h,out id);
    try { string n=Process.GetProcessById((int)id).ProcessName; return n.Equals("Codex",StringComparison.OrdinalIgnoreCase)||n.Equals("ChatGPT",StringComparison.OrdinalIgnoreCase); }
    catch { return false; }
  }
  public static IntPtr FindOwner(IntPtr previous) {
    IntPtr foreground=GetAncestor(GetForegroundWindow(),3);
    if (IsApp(foreground) && IsWindowVisible(foreground)) return foreground;
    if (IsApp(previous)) return previous;
    IntPtr found=IntPtr.Zero;
    EnumWindows((h,p)=> {
      Rect r;
      if (IsApp(h) && IsWindowVisible(h) && GetWindow(h,4)==IntPtr.Zero && GetWindowRect(h,out r) && r.Right-r.Left>400 && r.Bottom-r.Top>240) {found=h;return false;}
      return true;
    },IntPtr.Zero);
    return found;
  }
}
'@
Add-Type -TypeDefinition ($nativeSource+[Environment]::NewLine+[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'WidgetPlacement.cs')).Replace('using System;',''))
[void][UsageWindowNative]::SetThreadDpiAwarenessContext([IntPtr]::new(-4))
$root = $PSScriptRoot
$dataRoot=if($env:CHATGPT_USAGE_WIDGET_DATA_DIR){$env:CHATGPT_USAGE_WIDGET_DATA_DIR}else{$root}
if(-not(Test-Path -LiteralPath $dataRoot)){[void][IO.Directory]::CreateDirectory($dataRoot)}
$statePath = Join-Path $dataRoot 'usage-state.json'
if ($Preview -and $StateFile) { $statePath = $StateFile }
$settingsPath = Join-Path $dataRoot 'widget-settings.json'
$script:worker = $null
$script:lastState = $null
$script:isExpanded = $false
$script:expandUp = $false
$script:ownerHandle = [IntPtr]::Zero
$script:collapsedHeight = 20.0
$script:collapsedWidth = 270.0
$script:dockEdge = 'top'
$script:dockPosition = .9
$script:anchorReady = $false
$script:dragging = $false
$script:compactBox = $null
$script:hostBox = $null
$script:openingDirection = 'down'
$script:expandedHeight = 292.0
$script:expandedWidth = 480.0
$script:anchorLeft = 0.0
$script:anchorTop = 0.0
$script:mutex = New-Object Threading.Mutex($false, 'Local\CodexUsageWidget_20261028')
if (-not $Preview -and -not $script:mutex.WaitOne(0)) { exit }

# Palette and font from the installed ChatGPT desktop CSS: gray-fixed-800,
# gray-fixed-700, gray-fixed-150, gray-fixed-300, Segoe UI (Windows default).
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ChatGPT Work 사용량" Width="270" Height="20" WindowStyle="None"
        ResizeMode="NoResize" AllowsTransparency="True" Background="Transparent"
        Topmost="False" ShowInTaskbar="False" ShowActivated="False" FontFamily="Segoe UI, Malgun Gothic"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
  <Window.Resources>
    <SolidColorBrush x:Key="Surface" Color="#212121"/>
    <SolidColorBrush x:Key="SurfaceHover" Color="#303030"/>
    <SolidColorBrush x:Key="Primary" Color="#DFDFDF"/>
    <SolidColorBrush x:Key="Secondary" Color="#AFAFAF"/>
    <SolidColorBrush x:Key="SubtleBorder" Color="#3D3D3D"/>
    <SolidColorBrush x:Key="Track" Color="#414141"/>
    <Style TargetType="TextBlock"><Setter Property="Foreground" Value="{StaticResource Primary}"/><Setter Property="FontSize" Value="12"/></Style>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="{StaticResource Secondary}"/><Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="MinHeight" Value="26"/><Setter Property="MinWidth" Value="26"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="ButtonBorder" Background="{TemplateBinding Background}" CornerRadius="8" Padding="6">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border><ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="ButtonBorder" Property="Background" Value="{StaticResource SurfaceHover}"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="ButtonBorder" Property="Background" Value="{StaticResource Track}"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Border x:Name="Shell" Background="#01000000" BorderBrush="Transparent"
          BorderThickness="0" CornerRadius="0" Padding="0">
    <Grid>
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Grid x:Name="Summary" Height="20" Background="Transparent" Focusable="True" Cursor="SizeAll"
            AutomationProperties.Name="주간 사용량. 마우스를 올리거나 Enter를 눌러 상세 정보 표시">
        <Grid.ColumnDefinitions><ColumnDefinition Width="104"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <Grid x:Name="TrackArea" Height="11" VerticalAlignment="Center">
          <Border Background="{StaticResource Track}" Height="4" VerticalAlignment="Center" CornerRadius="2"/>
          <Border x:Name="Bar" Background="#A67DF2" Height="4" VerticalAlignment="Center" CornerRadius="2" HorizontalAlignment="Left" Width="0"/>
          <Border x:Name="RecommendationMarker" Background="{StaticResource Primary}" Width="2" Height="9" CornerRadius="1" HorizontalAlignment="Left" VerticalAlignment="Center"/>
        </Grid>
        <TextBlock x:Name="Countdown" Grid.Column="2" Text="사용량 연결 중" HorizontalAlignment="Right" VerticalAlignment="Center" FontSize="12"/>
      </Grid>
      <Viewbox x:Name="DetailsBox" Grid.Row="0" Visibility="Collapsed" Stretch="Uniform">
      <Grid x:Name="Details" Width="450" Height="270">
        <Grid.RowDefinitions>
          <RowDefinition Height="26"/><RowDefinition Height="32"/><RowDefinition Height="22"/>
          <RowDefinition Height="150"/><RowDefinition Height="23"/><RowDefinition Height="17"/>
        </Grid.RowDefinitions>
        <Grid x:Name="DetailDragArea" Background="Transparent" Cursor="SizeAll">
          <TextBlock Text="주간 사용 흐름" Foreground="{StaticResource Secondary}" VerticalAlignment="Center"/>
          <Button x:Name="CloseButton" HorizontalAlignment="Right" ToolTip="위젯 닫기" AutomationProperties.Name="위젯 닫기">
            <Path Data="M 1,1 L 9,9 M 9,1 L 1,9" Stroke="{StaticResource Secondary}" StrokeThickness="1.2" Width="10" Height="10"/>
          </Button>
        </Grid>
        <Grid Grid.Row="1">
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock x:Name="Used" Text="조회 중" FontSize="24" FontWeight="SemiBold"/>
            <TextBlock x:Name="Remaining" Foreground="{StaticResource Secondary}" Margin="9,10,0,0"/>
          </StackPanel>
          <TextBlock x:Name="Comparison" FontSize="11" Foreground="{StaticResource Secondary}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
        </Grid>
        <StackPanel Grid.Row="2" Orientation="Horizontal" VerticalAlignment="Center">
          <Line X1="0" X2="14" Y1="6" Y2="6" Stroke="#A67DF2" StrokeThickness="2" Width="14"/>
          <TextBlock Text="현재 사용량" FontSize="11" Foreground="{StaticResource Secondary}" Margin="5,0,16,0"/>
          <Line X1="0" X2="14" Y1="6" Y2="6" Stroke="#9F9F9F" StrokeThickness="1.4" Width="14"/>
          <TextBlock x:Name="BaselineLegend" Text="균등 기준" FontSize="11" Foreground="{StaticResource Secondary}" Margin="5,0,0,0"/>
        </StackPanel>
        <Canvas x:Name="UsageChart" Grid.Row="3" Width="450" Height="150" HorizontalAlignment="Left"/>
        <TextBlock x:Name="ChartNote" Grid.Row="4" FontSize="11" Foreground="{StaticResource Secondary}" VerticalAlignment="Center"/>
        <Grid Grid.Row="5">
          <TextBlock x:Name="Status" FontSize="10" Foreground="{StaticResource Secondary}" TextTrimming="CharacterEllipsis"/>
          <TextBlock x:Name="Reset" HorizontalAlignment="Right" FontSize="10" Foreground="{StaticResource Secondary}"/>
        </Grid>
      </Grid>
      </Viewbox>
    </Grid>
  </Border>
</Window>
'@
$window = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
$script:controls = @{}
@('Shell','Summary','TrackArea','Bar','RecommendationMarker','Countdown','Details','DetailsBox','Used','Remaining','Reset','Daily','Pace','Status','CloseButton','DetailDragArea','Comparison','BaselineLegend','UsageChart','ChartNote') | ForEach-Object { $script:controls[$_] = $window.FindName($_) }
foreach ($name in @('Daily','Pace')) { $script:controls[$name]=[Windows.Controls.TextBlock]::new() }
. (Join-Path $root 'UsageChart.ps1')
$area = [Windows.SystemParameters]::WorkArea
$window.Left=$area.Right-$window.Width-24; $window.Top=$area.Top+56
try {
  $saved=Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
  if($saved.edge -in @('left','right','top','bottom')) {
    $script:dockEdge=[string]$saved.edge; $script:dockPosition=[double]$saved.position; $script:anchorReady=$true
  } elseif($null -ne $saved.left -and $null -ne $saved.top) {
    $window.Left=[double]$saved.left; $window.Top=[double]$saved.top
  }
} catch {}

function Get-DeviceScale {
  if($Preview){return 1.0}
  $source=[Windows.Interop.HwndSource]::FromHwnd($script:windowHandle)
  if($source -and $source.CompositionTarget){return [double]$source.CompositionTarget.TransformToDevice.M11}
  return 1.0
}
function Save-DockAnchor {
  @{version=2;edge=$script:dockEdge;position=$script:dockPosition} | ConvertTo-Json | Set-Content -LiteralPath $settingsPath -Encoding UTF8
}
function Set-WindowBox($box,[double]$scale) {
  $window.Width=$box.Width/$scale; $window.Height=$box.Height/$scale
  $current=[UsageWindowNative]::Bounds($script:windowHandle)
  if([Math]::Abs($current.Left-$box.Left) -ge .5 -or [Math]::Abs($current.Top-$box.Top) -ge .5) {
    [void][UsageWindowNative]::SetWindowPos($script:windowHandle,[IntPtr]::Zero,[int][Math]::Round($box.Left),[int][Math]::Round($box.Top),0,0,21)
  }
}
function Apply-WidgetLayout {
  if($script:skinExpanded -ne $script:isExpanded) {
   if($script:isExpanded) {
    $script:controls.Shell.Background=$window.Resources['Surface']; $script:controls.Shell.BorderBrush=$window.Resources['SubtleBorder']
    $script:controls.Shell.BorderThickness=[Windows.Thickness]::new(1); $script:controls.Shell.CornerRadius=[Windows.CornerRadius]::new(12)
    $script:controls.Shell.Padding=[Windows.Thickness]::new(14,10,14,10)
    $script:controls.Summary.Visibility='Collapsed'; $script:controls.DetailsBox.Visibility='Visible'
   } else {
    # Alpha 1 keeps the invisible 20px input strip easy to hover and drag.
    $script:controls.Shell.Background='#01000000'; $script:controls.Shell.BorderBrush='Transparent'
    $script:controls.Shell.BorderThickness=[Windows.Thickness]::new(0); $script:controls.Shell.CornerRadius=[Windows.CornerRadius]::new(0)
    $script:controls.Shell.Padding=[Windows.Thickness]::new(0)
    $script:controls.DetailsBox.Visibility='Collapsed'; $script:controls.Summary.Visibility='Visible'
   }
   $script:skinExpanded=$script:isExpanded
  }
  if($Preview) {
    if($script:isExpanded){$window.Width=$script:expandedWidth;$window.Height=$script:expandedHeight}
    else{$window.Width=$script:collapsedWidth;$window.Height=$script:collapsedHeight}
    return
  }
  if(-not $script:hostBox -or $script:dragging){return}
  $scale=Get-DeviceScale
  $small=[UsageWidget.Placement]::Dock($script:hostBox,$script:collapsedWidth*$scale,$script:collapsedHeight*$scale,$script:dockEdge,$script:dockPosition,10*$scale)
  $work=[UsageWindowNative]::MonitorWork($small.Left+$small.Width/2,$small.Top+$small.Height/2)
  $safe=[UsageWidget.Placement]::Intersect($script:hostBox,$work)
  if($safe.Width -ge $small.Width -and $safe.Height -ge $small.Height){$small=[UsageWidget.Placement]::Fit($small,$safe)}
  $script:compactBox=$small
  if($script:isExpanded) {
    $big=[UsageWidget.Placement]::Hover($script:hostBox,$work,$small,$script:expandedWidth*$scale,$script:expandedHeight*$scale,$script:dockEdge)
    $script:openingDirection=$big.Direction; Set-WindowBox $big $scale
  } else {Set-WindowBox $small $scale}
}
function Set-Expanded([bool]$value) {
  if($value -eq $script:isExpanded){return}
  $script:isExpanded=$value; Apply-WidgetLayout
}
function Move-Widget {
  if($Preview){return}
  $before=[UsageWindowNative]::Bounds($script:windowHandle)
  $script:dragging=$true
  try{$window.DragMove()}finally{$script:dragging=$false}
  $after=[UsageWindowNative]::Bounds($script:windowHandle)
  if($script:hostBox) {
    $box=$after
    if($script:isExpanded -and $script:compactBox) {
      $box=[UsageWidget.Box]::new($script:compactBox.Left+$after.Left-$before.Left,$script:compactBox.Top+$after.Top-$before.Top,$script:compactBox.Width,$script:compactBox.Height)
    }
    $anchor=[UsageWidget.Placement]::Infer($script:hostBox,$box)
    $script:dockEdge=$anchor.Edge; $script:dockPosition=$anchor.Position; $script:anchorReady=$true
    Save-DockAnchor; Apply-WidgetLayout
  }
}
$enterTimer=[Windows.Threading.DispatcherTimer]::new()
$enterTimer.Interval=[TimeSpan]::FromMilliseconds(180)
$enterTimer.Add_Tick({ $enterTimer.Stop(); if ($window.IsMouseOver) { Set-Expanded $true } })
$leaveTimer=[Windows.Threading.DispatcherTimer]::new()
$leaveTimer.Interval=[TimeSpan]::FromMilliseconds(280)
$leaveTimer.Add_Tick({ $leaveTimer.Stop(); if (-not $window.IsMouseOver) { Set-Expanded $false } })
$window.Add_MouseEnter({ $leaveTimer.Stop(); $enterTimer.Start() })
$window.Add_MouseLeave({ $enterTimer.Stop(); $leaveTimer.Start() })
$script:controls.Summary.Add_MouseLeftButtonDown({ Move-Widget })
$script:controls.DetailDragArea.Add_MouseLeftButtonDown({ if($_.OriginalSource -isnot [Windows.Controls.Button] -and $_.OriginalSource -isnot [Windows.Shapes.Path]) { Move-Widget } })
$script:controls.CloseButton.Add_Click({ $window.Close() })
$window.Add_KeyDown({
  if ($_.Key -eq 'Escape') { Set-Expanded $false; [Windows.Input.Keyboard]::ClearFocus() }
  elseif ($_.Key -eq 'Enter' -or $_.Key -eq 'Space') { Set-Expanded (-not $script:isExpanded) }
})

function Update-Usage {
  try { $script:lastState = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
  $s=$script:lastState
  if (-not $s -or -not $s.windows) {
    if ($s.error) { $script:controls.Status.Text=$s.error; $script:controls.Countdown.Text='사용량 연결 확인' }
    return
  }
  $quota=@($s.windows | Where-Object { $_.windowDurationMins -eq 10080 }) | Select-Object -First 1
  if (-not $quota) { $script:controls.Countdown.Text='주간 한도 정보 없음'; $script:controls.Status.Text='계정에서 주간 한도를 제공하지 않습니다.'; return }
  $secondsLeft=[double]$quota.resetsAt-[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  $used=[double]$quota.usedPercent
  $remaining=[Math]::Max(0.0,100.0-$used)
  $updated=[DateTimeOffset]::Parse($s.updatedAt)
  $age=([DateTimeOffset]::UtcNow-$updated).TotalSeconds
  $stale=($s.status -ne 'ok' -or $age -gt 150)
  $script:controls.Used.Text=('{0:0.#}%' -f $used)
  $script:controls.Remaining.Text=('사용 · {0:0.#}% 남음' -f $remaining)
  $script:controls.Bar.Width=104.0*$used/100.0
  $script:controls.Bar.Background='#A67DF2'
  $recommended=[Math]::Max(0.0,[Math]::Min(100.0,(1.0-$secondsLeft/604800.0)*100.0))
  $script:controls.RecommendationMarker.Margin=[Windows.Thickness]::new([Math]::Max(0.0,[Math]::Min(102.0,104.0*$recommended/100.0-1.0)),0,0,0)
  $script:controls.TrackArea.ToolTip=('현재 {0:0.#}% · 오늘 이 시점까지 권장 {1:0.#}% (주간 균등 기준)' -f $used,$recommended)
  [Windows.Automation.AutomationProperties]::SetName($script:controls.Summary,('실제 사용 {0:0.#}%. 오늘 이 시점까지 권장 누적 {1:0.#}%. 상세 그래프 보기.' -f $used,$recommended))
  $days=$secondsLeft/86400.0
  if ($secondsLeft -le 0) { $script:controls.Countdown.Text='초기화 확인 중' }
  elseif ($secondsLeft -ge 86400) {
    $d=[Math]::Floor($secondsLeft/86400.0); $h=[Math]::Floor(($secondsLeft%86400)/3600.0)
    $script:controls.Countdown.Text=('초기화까지 {0}일 {1}시간' -f $d,$h)
  } elseif ($secondsLeft -ge 3600) {
    $h=[Math]::Floor($secondsLeft/3600.0); $m=[Math]::Floor(($secondsLeft%3600)/60.0)
    $script:controls.Countdown.Text=('초기화까지 {0}시간 {1}분' -f $h,$m)
  } else { $script:controls.Countdown.Text=('초기화까지 {0}분' -f [Math]::Ceiling($secondsLeft/60.0)) }
  $kst=[TimeZoneInfo]::FindSystemTimeZoneById('Korea Standard Time')
  $resetKst=[TimeZoneInfo]::ConvertTime([DateTimeOffset]::FromUnixTimeSeconds([long]$quota.resetsAt),$kst)
  $script:controls.Reset.Text='초기화 '+$resetKst.ToString('M/d HH:mm',[Globalization.CultureInfo]::InvariantCulture)+' KST'
  $script:controls.Pace.Foreground=$window.Resources['Secondary']
  if ($secondsLeft -le 0) {
    $script:controls.Daily.Text='갱신 대기'; $script:controls.Pace.Text='새 주간 한도를 확인하고 있습니다.'
  } else {
    if ($days -lt 1) { $script:controls.Daily.Text=('남은 시간에 {0:0.#}%p' -f $remaining) }
    else { $script:controls.Daily.Text=('약 {0:0.#}%p / 일' -f ($remaining/$days)) }
    $elapsed=[Math]::Min(1.0,[Math]::Max(0.0,1.0-$secondsLeft/604800.0))
    $gap=$used-$elapsed*100.0
    if ($stale) { $script:controls.Pace.Text='마지막 조회값 · 현재 페이스 확인 필요' }
    elseif ($gap -gt 3) { $script:controls.Pace.Text=('균등 기준보다 {0:0.#}%p 빠르게 사용 중' -f $gap) }
    else { $script:controls.Pace.Text='균등 사용 기준 이내 · 여유 있는 페이스' }
  }
  Update-UsageChart $s
  $timeKst=[TimeZoneInfo]::ConvertTime($updated,$kst).ToString('HH:mm:ss')
  if ($stale) {
    $script:controls.Status.Text='연결 확인 필요 · 마지막 조회 '+$timeKst
    $script:controls.Status.ToolTip=$s.error
    $script:controls.Bar.Background='#F1A275'
    $script:controls.Countdown.Text='연결 확인 · '+$script:controls.Countdown.Text.Replace('초기화까지 ','')
  } else {
    $script:controls.Status.Text='1분마다 갱신 · '+$timeKst+' 조회'
    $script:controls.Status.ToolTip='출처: Codex / ChatGPT Work 계정 한도. 일반 ChatGPT 대화 전체의 사용률은 아닙니다.'
  }
}

function Update-Owner {
  if($Preview -or $script:dragging){return}
  $owner=[UsageWindowNative]::FindOwner($script:ownerHandle)
  if($owner -eq [IntPtr]::Zero){if($window.IsVisible){$window.Hide()};return}
  if($owner -ne $script:ownerHandle) {
    $helper=[Windows.Interop.WindowInteropHelper]::new($window);$helper.Owner=$owner
    $script:ownerHandle=$owner
  }
  $script:hostBox=[UsageWindowNative]::Bounds($owner)
  if(-not $script:anchorReady) {
    $existing=[UsageWindowNative]::Bounds($script:windowHandle)
    $anchor=[UsageWidget.Placement]::Infer($script:hostBox,$existing)
    $script:dockEdge=$anchor.Edge;$script:dockPosition=$anchor.Position;$script:anchorReady=$true
    Save-DockAnchor
  }
  if([UsageWindowNative]::IsIconic($owner) -or -not [UsageWindowNative]::IsWindowVisible($owner)) {
    if($window.IsVisible){Set-Expanded $false;$window.Hide()}
  } else {
    Apply-WidgetLayout
    if(-not $window.IsVisible){$window.Show()}
  }
}

if ($Preview) {
  Update-Usage
  if ($PreviewExpanded) { Set-Expanded $true }
  $visual=$window.Content
  $visual.Measure([Windows.Size]::new($window.Width,$window.Height))
  $visual.Arrange([Windows.Rect]::new(0,0,$window.Width,$window.Height))
  $visual.UpdateLayout()
  if (-not $PreviewPath) { $PreviewPath=Join-Path $root 'preview.png' }
  $bitmap=[Windows.Media.Imaging.RenderTargetBitmap]::new([int]$window.Width*2,[int]$window.Height*2,192,192,[Windows.Media.PixelFormats]::Pbgra32)
  $bitmap.Render($visual)
  $encoder=[Windows.Media.Imaging.PngBitmapEncoder]::new()
  $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
  $stream=[IO.File]::Create($PreviewPath)
  try { $encoder.Save($stream) } finally { $stream.Dispose() }
  Write-Output ('Preview: '+$PreviewPath)
  if ($Verify) {
    $checks=@{RecommendationX=$script:controls.RecommendationMarker.Margin.Left;ActualBarWidth=$script:controls.Bar.Width;SummaryVisibility=[string]$script:controls.Summary.Visibility;GraphShapes=$script:controls.UsageChart.Children.Count;Topmost=$window.Topmost;Expanded=$script:isExpanded;WindowWidth=$window.Width;WindowHeight=$window.Height;ShellBackground=[string]$script:controls.Shell.Background;ShellPadding=[string]$script:controls.Shell.Padding;DetailsVisibility=[string]$script:controls.DetailsBox.Visibility}
    foreach ($name in @('Countdown','Used','Remaining','Reset','Comparison','ChartNote','Status')) {
      $c=$script:controls[$name]; $checks[$name]=@{text=$c.Text;width=$c.ActualWidth;height=$c.ActualHeight}
    }
    $checks | ConvertTo-Json -Depth 4
  }
  exit
}
$script:workerRetryAt=[DateTime]::MinValue
function Ensure-UsageWorker {
  if($script:worker -and -not $script:worker.HasExited){return}
  if([DateTime]::UtcNow -lt $script:workerRetryAt){return}
  if($script:worker){$script:worker.Dispose();$script:worker=$null}
  $script:workerRetryAt=[DateTime]::UtcNow.AddSeconds(10)
  try {
    $node=(Get-Command node.exe -ErrorAction Stop).Source
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=$node; $info.Arguments='"'+(Join-Path $root 'usage-reader.cjs')+'"'
    $info.WorkingDirectory=$root; $info.UseShellExecute=$false; $info.CreateNoWindow=$true; $info.RedirectStandardInput=$true
    $script:worker=[Diagnostics.Process]::Start($info)
  } catch { $script:controls.Status.Text='사용량 갱신 프로그램을 다시 연결하고 있습니다.' }
}
Ensure-UsageWorker
$timer=[Windows.Threading.DispatcherTimer]::new()
$timer.Interval=[TimeSpan]::FromSeconds(1)
$timer.Add_Tick({ Ensure-UsageWorker; Update-Usage })
$placementTimer=[Windows.Threading.DispatcherTimer]::new()
$placementTimer.Interval=[TimeSpan]::FromMilliseconds(100)
$placementTimer.Add_Tick({ Update-Owner })
$window.Add_Closed({
  $timer.Stop(); $placementTimer.Stop(); $enterTimer.Stop(); $leaveTimer.Stop()
  Save-DockAnchor
  if ($script:worker -and -not $script:worker.HasExited) { $script:worker.StandardInput.Close() }
  try { $script:mutex.ReleaseMutex() } catch {}
})
Update-Usage
$application=[Windows.Application]::new()
$application.ShutdownMode=[Windows.ShutdownMode]::OnMainWindowClose
$application.MainWindow=$window
$script:windowHandle=[Windows.Interop.WindowInteropHelper]::new($window).EnsureHandle()
Update-Owner
$timer.Start();$placementTimer.Start()
[void]$application.Run()
