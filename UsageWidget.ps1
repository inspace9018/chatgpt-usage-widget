param([switch]$Preview, [switch]$PreviewExpanded, [switch]$Verify, [switch]$VerifyInteractions, [string]$PreviewPath = '', [string]$StateFile = '')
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
  [DllImport("user32.dll")] static extern bool GetCursorPos(out Point p);
  public static Point Cursor() {Point p;GetCursorPos(out p);return p;}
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
$script:placementMode = 'dock'
$script:relativeX = .9
$script:relativeY = 0.0
$script:dockEdge = 'top'
$script:dockPosition = .9
$script:anchorReady = $false
$script:dragging = $false
$script:compactBox = $null
$script:hostBox = $null
$script:openingDirection = 'down'
$script:expandedHeight = 292.0
$script:evidenceHeight = 0.0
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
        Title="ChatGPT Work 사용량" Width="270" Height="20" MinWidth="240" MinHeight="20" WindowStyle="None"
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
    <Style TargetType="ContextMenu">
      <Setter Property="Background" Value="{StaticResource Surface}"/><Setter Property="Foreground" Value="{StaticResource Primary}"/>
      <Setter Property="BorderBrush" Value="{StaticResource SubtleBorder}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="4"/>
    </Style>
    <Style TargetType="MenuItem">
      <Setter Property="Foreground" Value="{StaticResource Primary}"/><Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
        <Grid>
          <Border x:Name="MenuBorder" Background="{TemplateBinding Background}" CornerRadius="5" Padding="10,6">
            <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="14"/></Grid.ColumnDefinitions>
              <ContentPresenter ContentSource="Header" RecognizesAccessKey="True"/>
              <Path x:Name="MenuArrow" Grid.Column="1" Data="M 0,0 L 4,4 L 0,8" Stroke="{StaticResource Secondary}" HorizontalAlignment="Right" VerticalAlignment="Center" Visibility="Collapsed"/>
            </Grid>
          </Border>
          <Popup x:Name="PART_Popup" Placement="Right" IsOpen="{Binding IsSubmenuOpen, RelativeSource={RelativeSource TemplatedParent}}" AllowsTransparency="True" Focusable="False">
            <Border Background="{StaticResource Surface}" BorderBrush="{StaticResource SubtleBorder}" BorderThickness="1" CornerRadius="6" Padding="4"><ItemsPresenter KeyboardNavigation.DirectionalNavigation="Cycle"/></Border>
          </Popup>
        </Grid>
        <ControlTemplate.Triggers>
          <Trigger Property="HasItems" Value="True"><Setter TargetName="MenuArrow" Property="Visibility" Value="Visible"/></Trigger>
          <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="MenuBorder" Property="Background" Value="{StaticResource SurfaceHover}"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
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
  <Grid>
  <Border x:Name="Shell" Background="#01000000" BorderBrush="Transparent"
          BorderThickness="0" CornerRadius="0" Padding="0">
    <Grid>
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Grid x:Name="SummaryBox">
      <Grid x:Name="Summary" Height="20" Background="Transparent" Focusable="True" Cursor="SizeAll"
            AutomationProperties.Name="주간 사용량. 드래그로 이동, 양쪽 끝 또는 Ctrl+휠로 막대 길이 조절. 최소 240 곱하기 20 픽셀">
        <Grid.ColumnDefinitions><ColumnDefinition Width="104"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
        <Grid x:Name="TrackArea" Height="11" VerticalAlignment="Center">
          <Border Background="{StaticResource Track}" Height="4" VerticalAlignment="Center" CornerRadius="2"/>
          <Border x:Name="Bar" Background="#A67DF2" Height="4" VerticalAlignment="Center" CornerRadius="2" HorizontalAlignment="Left" Width="0"/>
          <Border x:Name="RecommendationMarker" Background="{StaticResource Primary}" Width="2" Height="9" CornerRadius="1" HorizontalAlignment="Left" VerticalAlignment="Center"/>
        </Grid>
        <TextBlock x:Name="Countdown" Grid.Column="2" Text="사용량 연결 중" HorizontalAlignment="Right" VerticalAlignment="Center" FontSize="12" Margin="0,0,7,0"/>
        <Border x:Name="ResetPill" Grid.Column="2" HorizontalAlignment="Right" VerticalAlignment="Center" Height="18" Visibility="Collapsed" Background="#402E14" CornerRadius="7" Margin="0,0,7,0" Padding="6,0">
          <TextBlock x:Name="ResetPillText" VerticalAlignment="Center" FontSize="11" FontWeight="SemiBold" Foreground="#FFD18A"/>
        </Border>
      </Grid>
      </Grid>
      <Grid x:Name="DetailsBox" Grid.Row="0" Visibility="Collapsed">
      <Grid x:Name="Details">
        <Grid.RowDefinitions>
          <RowDefinition Height="26"/><RowDefinition Height="Auto"/><RowDefinition Height="32"/><RowDefinition Height="22"/>
          <RowDefinition Height="*"/><RowDefinition Height="23"/><RowDefinition Height="17"/>
        </Grid.RowDefinitions>
        <Grid x:Name="DetailDragArea" Background="Transparent" Cursor="SizeAll">
          <TextBlock Text="주간 사용 흐름" Foreground="{StaticResource Secondary}" VerticalAlignment="Center"/>
          <TextBlock x:Name="RecentReset" Visibility="Collapsed" Foreground="{StaticResource Secondary}" FontSize="11" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,34,0"/>
          <Border x:Name="ResetDetail" HorizontalAlignment="Right" VerticalAlignment="Center" Height="20" Visibility="Collapsed" Background="#402E14" CornerRadius="7" Margin="0,0,34,0" Padding="7,0">
            <TextBlock x:Name="ResetDetailText" VerticalAlignment="Center" FontSize="12" FontWeight="SemiBold" Foreground="#FFD18A"/>
          </Border>
          <Button x:Name="CloseButton" HorizontalAlignment="Right" ToolTip="위젯 닫기" AutomationProperties.Name="위젯 닫기">
            <Path Data="M 1,1 L 9,9 M 9,1 L 1,9" Stroke="{StaticResource Secondary}" StrokeThickness="1.2" Width="10" Height="10"/>
          </Button>
        </Grid>
        <Border x:Name="ResetEvidence" Grid.Row="1" Visibility="Collapsed" Height="82" Margin="0,3" Padding="11,0,6,4" Background="#302920" CornerRadius="8">
          <Grid>
            <Grid.RowDefinitions><RowDefinition Height="27"/><RowDefinition Height="*"/></Grid.RowDefinitions>
            <TextBlock x:Name="EvidenceSource" Foreground="#FFD18A" FontSize="11" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,86,0" TextTrimming="CharacterEllipsis"/>
            <Button x:Name="EvidenceLink" HorizontalAlignment="Right" Foreground="#FFD18A" FontSize="11" FontWeight="SemiBold" Content="원문 열기 ↗" AutomationProperties.Name="리셋 예고 원문 열기"/>
            <TextBlock x:Name="EvidenceQuote" Grid.Row="1" FontSize="12" LineHeight="16" LineStackingStrategy="BlockLineHeight" TextWrapping="Wrap" TextTrimming="CharacterEllipsis"/>
          </Grid>
        </Border>
        <Grid Grid.Row="2">
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock x:Name="Used" Text="조회 중" FontSize="24" FontWeight="SemiBold"/>
            <TextBlock x:Name="Remaining" Foreground="{StaticResource Secondary}" Margin="9,10,0,0"/>
          </StackPanel>
          <TextBlock x:Name="Comparison" FontSize="11" Foreground="{StaticResource Secondary}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
        </Grid>
        <StackPanel Grid.Row="3" Orientation="Horizontal" VerticalAlignment="Center">
          <Line X1="0" X2="14" Y1="6" Y2="6" Stroke="#A67DF2" StrokeThickness="2" Width="14"/>
          <TextBlock Text="현재 사용량" FontSize="11" Foreground="{StaticResource Secondary}" Margin="5,0,16,0"/>
          <Line X1="0" X2="14" Y1="6" Y2="6" Stroke="#9F9F9F" StrokeThickness="1.4" Width="14"/>
          <TextBlock x:Name="BaselineLegend" Text="균등 기준" FontSize="11" Foreground="{StaticResource Secondary}" Margin="5,0,0,0"/>
        </StackPanel>
        <Canvas x:Name="UsageChart" Grid.Row="4" Width="450" Height="150" HorizontalAlignment="Left"/>
        <TextBlock x:Name="ChartNote" Grid.Row="5" FontSize="11" Foreground="{StaticResource Secondary}" VerticalAlignment="Center"/>
        <Grid Grid.Row="6">
          <TextBlock x:Name="Status" FontSize="10" Foreground="{StaticResource Secondary}" TextTrimming="CharacterEllipsis"/>
          <TextBlock x:Name="Reset" HorizontalAlignment="Right" FontSize="10" Foreground="{StaticResource Secondary}"/>
        </Grid>
      </Grid>
      </Grid>
      <Thumb x:Name="LeftWidthGrip" Width="12" HorizontalAlignment="Left" Cursor="SizeWE" ToolTip="드래그로 막대 길이 조절 · 최소 240px" AutomationProperties.Name="막대 왼쪽 너비 조절">
        <Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#01000000"/></ControlTemplate></Thumb.Template>
      </Thumb>
      <Thumb x:Name="WidthGrip" Width="12" HorizontalAlignment="Right" Cursor="SizeWE" ToolTip="드래그로 막대 길이 조절 · 최소 240px" AutomationProperties.Name="막대 오른쪽 너비 조절">
        <Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#01000000"/></ControlTemplate></Thumb.Template>
      </Thumb>
    </Grid>
  </Border>
  <Thumb x:Name="ScaleGrip" Visibility="Collapsed" Width="20" Height="20" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,4,4" Cursor="SizeNWSE" ToolTip="상세 창 크기 조절 · 글자 크기 유지" AutomationProperties.Name="상세 창 크기 조절">
    <Thumb.Template><ControlTemplate TargetType="Thumb"><Canvas Background="Transparent" Width="18" Height="18"><Line X1="3" Y1="15" X2="15" Y2="3" Stroke="{StaticResource Secondary}"/><Line X1="9" Y1="15" X2="15" Y2="9" Stroke="{StaticResource Secondary}"/></Canvas></ControlTemplate></Thumb.Template>
  </Thumb>
  </Grid>
</Window>
'@
$window = [Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xaml))
$script:controls = @{}
@('Shell','Summary','SummaryBox','LeftWidthGrip','WidthGrip','ScaleGrip','TrackArea','Bar','RecommendationMarker','Countdown','ResetPill','ResetPillText','ResetDetail','ResetDetailText','ResetEvidence','EvidenceSource','EvidenceLink','EvidenceQuote','Details','DetailsBox','Used','Remaining','Reset','Daily','Pace','Status','CloseButton','DetailDragArea','Comparison','BaselineLegend','UsageChart','ChartNote') | ForEach-Object { $script:controls[$_] = $window.FindName($_) }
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
  if($saved.placement -eq 'free'){$script:placementMode='free'}
  foreach($pair in @(@('relativeX','relativeX',0,1),@('relativeY','relativeY',0,1))) {
    $value=$saved.($pair[0])
    if($null -ne $value -and -not [double]::IsNaN([double]$value) -and -not [double]::IsInfinity([double]$value)) {
      Set-Variable -Name $pair[1] -Value ([Math]::Max([double]$pair[2],[Math]::Min([double]$pair[3],[double]$value))) -Scope Script
    }
  }
  $oldScale=1.0
  if($saved.version -lt 4 -and $saved.uiScale -gt 0){$oldScale=[Math]::Max(.75,[Math]::Min(2.0,[double]$saved.uiScale))}
  if($null -ne $saved.compactWidth){$script:collapsedWidth=[UsageWidget.Sizing]::CompactWidth([double]$saved.compactWidth*$oldScale)}
  $script:expandedWidth=[UsageWidget.Sizing]::DetailWidth($(if($saved.expandedWidth){[double]$saved.expandedWidth}else{480*$oldScale}))
  $script:expandedHeight=[UsageWidget.Sizing]::DetailHeight($(if($saved.expandedHeight){[double]$saved.expandedHeight}else{292*$oldScale}))
} catch {}

function Get-DeviceScale {
  if($Preview){return 1.0}
  $source=[Windows.Interop.HwndSource]::FromHwnd($script:windowHandle)
  if($source -and $source.CompositionTarget){return [double]$source.CompositionTarget.TransformToDevice.M11}
  return 1.0
}
function Save-DockAnchor {
  if($Preview){return}
  @{version=4;edge=$script:dockEdge;position=$script:dockPosition;placement=$script:placementMode;relativeX=$script:relativeX;relativeY=$script:relativeY;compactWidth=$script:collapsedWidth;expandedWidth=$script:expandedWidth;expandedHeight=$script:expandedHeight} | ConvertTo-Json | Set-Content -LiteralPath $settingsPath -Encoding UTF8
}
function Update-CompactMetrics {
  $width=if($script:isExpanded){$script:collapsedWidth}else{$window.Width}
  $trackWidth=[Math]::Max(40.0,$width-166.0)
  $script:controls.Summary.ColumnDefinitions[0].Width=[Windows.GridLength]::new($trackWidth)
  $quota=@($script:lastState.windows | Where-Object { $_.windowDurationMins -eq 10080 }) | Select-Object -First 1
  if($quota) {
    $script:controls.Bar.Width=$trackWidth*[Math]::Max(0.0,[Math]::Min(100.0,[double]$quota.usedPercent))/100
    $progress=[Math]::Max(0.0,[Math]::Min(1.0,1.0-([double]$quota.resetsAt-[DateTimeOffset]::UtcNow.ToUnixTimeSeconds())/604800.0))
    $script:controls.RecommendationMarker.Margin=[Windows.Thickness]::new([Math]::Max(0.0,[Math]::Min($trackWidth-2,$trackWidth*$progress-1)),0,0,0)
  }
}
function Update-WidgetSkin {
  if($script:isExpanded) {
    $script:controls.Shell.Padding=[Windows.Thickness]::new(14,10,14,10)
    $script:controls.Shell.BorderThickness=[Windows.Thickness]::new(1)
    $script:controls.Shell.CornerRadius=[Windows.CornerRadius]::new(12)
    $script:controls.UsageChart.Width=[Math]::Max(200.0,$window.Width-30)
    $script:controls.UsageChart.Height=[Math]::Max(60.0,$window.Height-142-$script:evidenceHeight)
    if($script:lastState){Update-UsageChart $script:lastState}
  }
  Update-CompactMetrics
}
function Set-WindowBox($box,[double]$scale) {
  $window.Width=$box.Width/$scale; $window.Height=$box.Height/$scale
  $current=[UsageWindowNative]::Bounds($script:windowHandle)
  if([Math]::Abs($current.Left-$box.Left) -ge .5 -or [Math]::Abs($current.Top-$box.Top) -ge .5) {
    [void][UsageWindowNative]::SetWindowPos($script:windowHandle,[IntPtr]::Zero,[int][Math]::Round($box.Left),[int][Math]::Round($box.Top),0,0,21)
  }
}
function Apply-WidgetLayout {
  $window.MinWidth=if($script:isExpanded){420.0}else{240.0}
  $window.MinHeight=if($script:isExpanded){292.0}else{20.0}
  if(-not $Preview -and $script:hostBox){$device=Get-DeviceScale;$window.MinWidth=[Math]::Min($window.MinWidth,$script:hostBox.Width/$device);$window.MinHeight=[Math]::Min($window.MinHeight,$script:hostBox.Height/$device)}
  if($script:skinExpanded -ne $script:isExpanded) {
   if($script:isExpanded) {
    $script:controls.Shell.Background=$window.Resources['Surface']; $script:controls.Shell.BorderBrush=$window.Resources['SubtleBorder']
    $script:controls.Shell.BorderThickness=[Windows.Thickness]::new(1); $script:controls.Shell.CornerRadius=[Windows.CornerRadius]::new(12)
    $script:controls.Shell.Padding=[Windows.Thickness]::new(14,10,14,10)
    $script:controls.SummaryBox.Visibility='Collapsed'; $script:controls.DetailsBox.Visibility='Visible';$script:controls.ScaleGrip.Visibility='Visible';$script:controls.WidthGrip.Visibility='Collapsed';$script:controls.LeftWidthGrip.Visibility='Collapsed'
   } else {
    # Alpha 1 keeps the invisible 20px input strip easy to hover and drag.
    $script:controls.Shell.Background='#01000000'; $script:controls.Shell.BorderBrush='Transparent'
    $script:controls.Shell.BorderThickness=[Windows.Thickness]::new(0); $script:controls.Shell.CornerRadius=[Windows.CornerRadius]::new(0)
    $script:controls.Shell.Padding=[Windows.Thickness]::new(0)
    $script:controls.DetailsBox.Visibility='Collapsed'; $script:controls.SummaryBox.Visibility='Visible';$script:controls.ScaleGrip.Visibility='Collapsed';$script:controls.WidthGrip.Visibility='Visible';$script:controls.LeftWidthGrip.Visibility='Visible'
   }
   $script:skinExpanded=$script:isExpanded
  }
  if($Preview) {
    if($script:isExpanded){$window.Width=$script:expandedWidth;$window.Height=$script:expandedHeight+$script:evidenceHeight}
    else{$window.Width=$script:collapsedWidth;$window.Height=$script:collapsedHeight}
    Update-WidgetSkin
    return
  }
  if(-not $script:hostBox -or $script:dragging){return}
  $scale=Get-DeviceScale
  $w=[Math]::Min($script:hostBox.Width,$script:collapsedWidth*$scale)
  $h=[Math]::Min($script:hostBox.Height,$script:collapsedHeight*$scale)
  if($script:placementMode -eq 'free') {
    $small=[UsageWidget.Placement]::Free($script:hostBox,$w,$h,$script:relativeX,$script:relativeY,10*$scale)
    $script:dockEdge=([UsageWidget.Placement]::Infer($script:hostBox,$small)).Edge
  } else {$small=[UsageWidget.Placement]::Dock($script:hostBox,$w,$h,$script:dockEdge,$script:dockPosition,10*$scale)}
  $work=[UsageWindowNative]::MonitorWork($small.Left+$small.Width/2,$small.Top+$small.Height/2)
  $safe=[UsageWidget.Placement]::Intersect($script:hostBox,$work)
  if($safe.Width -ge $small.Width -and $safe.Height -ge $small.Height){$small=[UsageWidget.Placement]::Fit($small,$safe)}
  $script:compactBox=$small
  if($script:isExpanded) {
    $big=[UsageWidget.Placement]::Hover($script:hostBox,$work,$small,$script:expandedWidth*$scale,($script:expandedHeight+$script:evidenceHeight)*$scale,$script:dockEdge)
    $script:openingDirection=$big.Direction
    if($script:hoverPoint){$big=[UsageWidget.Placement]::KeepPointer($big,$safe,$script:hoverPoint.X,$script:hoverPoint.Y)}
    if($script:expandedAnchor){$big=[UsageWidget.Placement]::Free($safe,$big.Width,$big.Height,$script:expandedAnchor.X,$script:expandedAnchor.Y,0)}
    Set-WindowBox $big $scale
  } else {Set-WindowBox $small $scale}
  Update-WidgetSkin
}
function Set-Expanded([bool]$value) {
  if($script:dragging -or ($script:widgetMenu -and $script:widgetMenu.IsOpen)){return}
  if($value -eq $script:isExpanded){return}
  $script:hoverPoint=$null
  $script:expandedAnchor=$null
  if($value -and -not $Preview -and $window.IsVisible -and $window.IsMouseOver){$script:hoverPoint=$window.PointToScreen([Windows.Input.Mouse]::GetPosition($window))}
  $script:isExpanded=$value; Apply-WidgetLayout
}
# Never enter the native DragMove message loop. A queued press can arrive
# after the user has released the button, especially during hover expansion.
$script:moveState=$null
function Start-WidgetMove($surface,$point) {
  if($script:dragging -or !$script:hostBox -or !$window.IsVisible){return}
  $before=[UsageWindowNative]::Bounds($script:windowHandle)
  $state=@{surface=$surface;point=$point;before=$before;moved=$false;scale=(Get-DeviceScale)}
  # A remote desktop can decline WPF capture. Track the pointer only
  # during this press in that case, and finish on release as usual.
  if(!$surface.CaptureMouse()){$moveTimer.Start()}
  $enterTimer.Stop();$leaveTimer.Stop()
  $script:moveState=$state
  $script:dragging=$true
}
function Step-WidgetMove($point) {
  $move=$script:moveState
  if(!$move){return}
  $dx=$point.X-$move.point.X;$dy=$point.Y-$move.point.Y
  if(!$move.moved){
    if([Math]::Abs($dx) -lt [Windows.SystemParameters]::MinimumHorizontalDragDistance*$move.scale -and
       [Math]::Abs($dy) -lt [Windows.SystemParameters]::MinimumVerticalDragDistance*$move.scale){return}
    $move.moved=$true
  }
  $start=$move.before
  $desired=[UsageWidget.Box]::new($start.Left+$dx,$start.Top+$dy,$start.Width,$start.Height)
  $work=[UsageWindowNative]::MonitorWork($point.X,$point.Y)
  $area=[UsageWidget.Placement]::Intersect($script:hostBox,$work)
  if($area.Width -lt $start.Width -or $area.Height -lt $start.Height){$area=$script:hostBox}
  $box=[UsageWidget.Placement]::Fit($desired,$area)
  [void][UsageWindowNative]::SetWindowPos($script:windowHandle,[IntPtr]::Zero,[int][Math]::Round($box.Left),[int][Math]::Round($box.Top),0,0,21)
}
function Complete-WidgetMove([bool]$cancel=$false) {
  $move=$script:moveState
  if(!$move){return}
  # Clear first: ReleaseMouseCapture synchronously raises LostMouseCapture.
  $script:moveState=$null
  $moveTimer.Stop()
  $script:dragging=$false
  if($move.surface.IsMouseCaptured){$move.surface.ReleaseMouseCapture()}
  if(!$window.IsMouseOver){$leaveTimer.Start()}
  if(!$move.moved){return}
  if($cancel -or !$script:hostBox){Apply-WidgetLayout;return}
  $after=[UsageWindowNative]::Bounds($script:windowHandle)
  $box=$after
  if($script:isExpanded -and $script:compactBox) {
    $before=$move.before
    $box=[UsageWidget.Box]::new($script:compactBox.Left+$after.Left-$before.Left,$script:compactBox.Top+$after.Top-$before.Top,$script:compactBox.Width,$script:compactBox.Height)
    $work=[UsageWindowNative]::MonitorWork($after.Left,$after.Top)
    $script:expandedAnchor=[UsageWidget.Placement]::InferFree([UsageWidget.Placement]::Intersect($script:hostBox,$work),$after,0)
    $script:hoverPoint=$null
  }
  $anchor=[UsageWidget.Placement]::InferFree($script:hostBox,$box,10*(Get-DeviceScale))
  $script:placementMode='free';$script:relativeX=$anchor.X;$script:relativeY=$anchor.Y;$script:anchorReady=$true
  Apply-WidgetLayout;Save-DockAnchor
}
$moveTimer=[Windows.Threading.DispatcherTimer]::new()
$moveTimer.Interval=[TimeSpan]::FromMilliseconds(16)
$moveTimer.Add_Tick({
  if(!$script:moveState){$moveTimer.Stop();return}
  if([Windows.Input.Mouse]::LeftButton -ne 'Pressed'){Complete-WidgetMove;return}
  Step-WidgetMove ([UsageWindowNative]::Cursor())
})
$enterTimer=[Windows.Threading.DispatcherTimer]::new()
$enterTimer.Interval=[TimeSpan]::FromMilliseconds(180)
$enterTimer.Add_Tick({ $enterTimer.Stop(); if ($window.IsMouseOver -and -not (Test-ResizeEdgeHovered)) { Set-Expanded $true } })
$leaveTimer=[Windows.Threading.DispatcherTimer]::new()
$leaveTimer.Interval=[TimeSpan]::FromMilliseconds(280)
$leaveTimer.Add_Tick({ $leaveTimer.Stop(); if (-not $window.IsMouseOver) { Set-Expanded $false } })
$window.Add_MouseEnter({ $leaveTimer.Stop(); $enterTimer.Start() })
$window.Add_MouseLeave({ $enterTimer.Stop(); $leaveTimer.Start() })
foreach($surface in @($script:controls.Summary,$script:controls.DetailDragArea)){
  $surface.Add_MouseLeftButtonDown({
    param($sender,$e)
    if($Preview -or $script:controls.CloseButton.IsMouseOver -or $e.LeftButton -ne 'Pressed'){return}
    Start-WidgetMove $sender ([UsageWindowNative]::Cursor())
    if($script:moveState){$e.Handled=$true}
  })
  $surface.Add_MouseMove({
    param($sender,$e)
    if(!$script:moveState){return}
    if($e.LeftButton -ne 'Pressed'){Complete-WidgetMove;return}
    Step-WidgetMove ([UsageWindowNative]::Cursor())
  })
  $surface.Add_MouseLeftButtonUp({
    param($sender,$e)
    if($script:moveState){$e.Handled=$true;Complete-WidgetMove}
  })
  $surface.Add_LostMouseCapture({if($script:moveState){Complete-WidgetMove $true}})
}
$script:controls.CloseButton.Add_Click({
  if($Preview){return}
  # Tell the watcher to respect an explicit close for the current host.
  try{
    $signal=[Threading.EventWaitHandle]::OpenExisting('Local\ChatGPTUsageWidgetUserClose')
    try{[void]$signal.Set()}finally{$signal.Dispose()}
  }catch [Threading.WaitHandleCannotBeOpenedException]{}
  $window.Close()
})
function Set-WidgetWidth([double]$value) {
  if([double]::IsNaN($value) -or [double]::IsInfinity($value)){return}
  $next=[UsageWidget.Sizing]::CompactWidth($value)
  $script:expandedWidth=[UsageWidget.Sizing]::DetailWidth($script:expandedWidth+$next-$script:collapsedWidth)
  $script:collapsedWidth=$next
  Apply-WidgetLayout;Save-DockAnchor
}
function Set-WidgetPreset([double]$width) {
  $script:collapsedWidth=[UsageWidget.Sizing]::CompactWidth($width)
  $script:expandedWidth=if($width -le 240){420.0}else{[UsageWidget.Sizing]::DetailWidth($width+210)}
  $script:expandedHeight=292.0;$script:expandedAnchor=$null
  Apply-WidgetLayout;Save-DockAnchor
}
function Test-ResizeEdgeHovered {return ($script:controls.WidthGrip.IsMouseOver -or $script:controls.LeftWidthGrip.IsMouseOver)}
function Start-WidgetResize([bool]$left=$false) {
  $enterTimer.Stop();$leaveTimer.Stop();$script:dragging=$true
  $script:resizeLeft=$left;$script:resizeWidth=$script:collapsedWidth
  $script:resizeDetailWidth=$window.Width;$script:resizeDetailHeight=$window.Height-$script:evidenceHeight
  $script:resizeX=0.0;$script:resizeY=0.0
  if(-not $Preview){$script:resizePointer=[UsageWindowNative]::Cursor();$script:resizeBox=[UsageWindowNative]::Bounds($script:windowHandle)}
}
function Resize-Widget([double]$dx,[double]$dy,[bool]$whole) {
  if($Preview){$script:resizeX+=$dx;$script:resizeY+=$dy}
  else{
    $pointer=[UsageWindowNative]::Cursor();$device=Get-DeviceScale
    $script:resizeX=($pointer.X-$script:resizePointer.X)/$device;$script:resizeY=($pointer.Y-$script:resizePointer.Y)/$device
  }
  if($whole) {
    $script:expandedWidth=[UsageWidget.Sizing]::DetailWidth($script:resizeDetailWidth+$script:resizeX)
    $script:expandedHeight=[UsageWidget.Sizing]::DetailHeight($script:resizeDetailHeight+$script:resizeY)
    $script:collapsedWidth=[UsageWidget.Sizing]::CompactWidth($script:resizeWidth+$script:resizeX)
    $width=$script:expandedWidth;$height=$script:expandedHeight+$script:evidenceHeight
  } else {
    $delta=if($script:resizeLeft){-$script:resizeX}else{$script:resizeX}
    $script:collapsedWidth=[UsageWidget.Sizing]::CompactWidth($script:resizeWidth+$delta)
    $width=$script:collapsedWidth;$height=20.0
  }
  if($Preview){$window.Width=$width;$window.Height=$height}
  else{
    $device=Get-DeviceScale
    $x=if($script:resizeLeft -and -not $whole){$script:resizeBox.Right-$width*$device}else{$script:resizeBox.Left}
    $box=[UsageWidget.Box]::new($x,$script:resizeBox.Top,$width*$device,$height*$device)
    if($script:hostBox){$box=[UsageWidget.Placement]::Fit($box,$script:hostBox)}
    Set-WindowBox $box $device
  }
  Update-WidgetSkin
}
function Complete-WidgetResize {
  $script:dragging=$false
  if(-not $Preview -and $script:hostBox -and $script:compactBox) {
    $scale=Get-DeviceScale
    $actual=[UsageWindowNative]::Bounds($script:windowHandle)
    $box=if($script:isExpanded){[UsageWidget.Box]::new($script:compactBox.Left,$script:compactBox.Top,$script:collapsedWidth*$scale,20*$scale)}else{$actual}
    $anchor=[UsageWidget.Placement]::InferFree($script:hostBox,$box,10*$scale)
    $script:placementMode='free';$script:relativeX=$anchor.X;$script:relativeY=$anchor.Y
    if($script:isExpanded){
      $work=[UsageWindowNative]::MonitorWork($actual.Left,$actual.Top)
      $script:expandedAnchor=[UsageWidget.Placement]::InferFree([UsageWidget.Placement]::Intersect($script:hostBox,$work),$actual,0)
      $script:hoverPoint=$null
    }
  }
  Apply-WidgetLayout;Save-DockAnchor
  if(-not $window.IsMouseOver){$leaveTimer.Start()}
}
foreach($name in @('WidthGrip','LeftWidthGrip','ScaleGrip')) {
  $script:controls[$name].Add_DragStarted({param($sender,$e) Start-WidgetResize ($sender.Name -eq 'LeftWidthGrip')})
  $script:controls[$name].Add_DragCompleted({Complete-WidgetResize})
}
foreach($name in @('WidthGrip','LeftWidthGrip')) {
  $script:controls[$name].Add_MouseEnter({$enterTimer.Stop()})
  $script:controls[$name].Add_MouseLeave({if($window.IsMouseOver -and -not $script:dragging){$enterTimer.Start()}})
}
$script:controls.WidthGrip.Add_DragDelta({Resize-Widget $_.HorizontalChange $_.VerticalChange $false})
$script:controls.LeftWidthGrip.Add_DragDelta({Resize-Widget $_.HorizontalChange $_.VerticalChange $false})
$script:controls.ScaleGrip.Add_DragDelta({Resize-Widget $_.HorizontalChange $_.VerticalChange $true})
$window.Add_PreviewMouseWheel({
  if(([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control) -and -not $script:dragging) {
    $enterTimer.Stop();$leaveTimer.Stop();Set-WidgetWidth ($script:collapsedWidth+[Math]::Sign($_.Delta)*20);$_.Handled=$true
  }
})
$script:widgetMenu=[Windows.Controls.ContextMenu]::new()
$sizes=[Windows.Controls.MenuItem]::new();$sizes.Header='막대 길이';[void]$script:widgetMenu.Items.Add($sizes)
foreach($preset in @(@(240,'최소 크기 (240 × 20)'),@(270,'기본 (270px)'),@(360,'넓게 (360px)'),@(480,'480px'),@(640,'최대 (640px)'))) {
  $item=[Windows.Controls.MenuItem]::new();$item.Header=$preset[1];$item.Tag=$preset[0]
  $item.Add_Click({param($sender,$eventArgs) Set-WidgetPreset ([double]$sender.Tag)})
  [void]$sizes.Items.Add($item)
}
foreach($edge in @(@('left','왼쪽에 붙이기'),@('right','오른쪽에 붙이기'),@('top','위에 붙이기'),@('bottom','아래에 붙이기'))) {
  $item=[Windows.Controls.MenuItem]::new();$item.Header=$edge[1];$item.Tag=$edge[0]
  $item.Add_Click({param($sender,$eventArgs) $script:placementMode='dock';$script:dockEdge=[string]$sender.Tag;$script:dockPosition=.5;Apply-WidgetLayout;Save-DockAnchor})
  [void]$script:widgetMenu.Items.Add($item)
}
$resetItem=[Windows.Controls.MenuItem]::new();$resetItem.Header='크기와 위치 초기화'
$resetItem.Add_Click({$script:collapsedWidth=270.0;$script:expandedWidth=480.0;$script:expandedHeight=292.0;$script:expandedAnchor=$null;$script:placementMode='dock';$script:dockEdge='top';$script:dockPosition=.9;Apply-WidgetLayout;Save-DockAnchor})
[void]$script:widgetMenu.Items.Add($resetItem)
. (Join-Path $root 'ResetAlerts.ps1')
$script:controls.RecentReset=$window.FindName('RecentReset')
$window.ContextMenu=$script:widgetMenu
$script:widgetMenu.Add_Opened({$enterTimer.Stop();$leaveTimer.Stop()})
$script:widgetMenu.Add_Closed({if(-not $window.IsMouseOver){$leaveTimer.Start()}})
$window.Add_KeyDown({
  if ($_.Key -eq 'Escape') { Complete-WidgetMove $true;Set-Expanded $false; [Windows.Input.Keyboard]::ClearFocus() }
  elseif ($_.Key -eq 'Enter' -or $_.Key -eq 'Space') { Set-Expanded (-not $script:isExpanded) }
})

# The compact text and the chart header share the announcement, independently
# of whether its temporary banner has been dismissed or marked as read.
$script:controls.EvidenceLink.Add_Click({
  if($script:resetPrefs.enabled -and $script:resetPrefs.latest.expires -gt [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()){Open-ResetNews}
})
function Update-ResetIndicator {
  $notice=$script:resetPrefs.latest
  $visible=$script:resetPrefs.enabled -and $notice -and $notice.expires -gt [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  if($visible){
    $text=if($notice.banked){'리셋권 지급 예고'}else{'비정기 리셋 예고'}
    if($notice.quote -match '^한국 (\d{1,2}/\d{1,2}(?: \d{2}:\d{2}(?:까지|경)?|~\d{1,2}/\d{1,2})) · '){
      $kind=if($notice.banked){'리셋권 예고'}else{'리셋 예고'}
      $text="$kind $($Matches[1])"
    }
    $script:controls.ResetPillText.Text=$text
    $script:controls.ResetDetailText.Text=$text
    $source=if($notice.source -eq 'x'){'X · @thsottiaux'}else{'OpenAI 개발자 커뮤니티'}
    $published=[DateTimeOffset]::FromUnixTimeMilliseconds([long]$notice.at).ToOffset([TimeSpan]::FromHours(9)).ToString('M/d HH:mm',[Globalization.CultureInfo]::InvariantCulture)
    $script:controls.EvidenceSource.Text="$source · $published KST 게시"
    $timing='시각 미정'
    $excerpt=$notice.quote
    if($notice.quote -match '^(한국 [^·]+(?: · 시각 미정 [^·]+)?) · (.+)$'){
      $timing=$Matches[1];$excerpt=$Matches[2]
    }
    if($notice.evidence){$excerpt=$notice.evidence}
    $script:controls.EvidenceQuote.Text=$timing+[Environment]::NewLine+[char]0x201C+$excerpt+[char]0x201D
    $script:controls.EvidenceQuote.ToolTip=$excerpt
    $script:controls.ResetDetail.ToolTip=$notice.quote
  }
  $script:controls.ResetPill.Visibility=if($visible){'Visible'}else{'Collapsed'}
  if(!$visible -and $script:resetPrefs.history.Count){
    $script:controls.RecentReset.Text='최근 리셋 '+(Format-ResetEvent $script:resetPrefs.history[0])
    $script:controls.RecentReset.Visibility='Visible'
  }else{$script:controls.RecentReset.Visibility='Collapsed'}
  $script:controls.ResetDetail.Visibility=$script:controls.ResetPill.Visibility
  $script:controls.ResetEvidence.Visibility=$script:controls.ResetPill.Visibility
  $script:evidenceHeight=if($visible){88.0}else{0.0}
  $script:controls.Countdown.Visibility=if($visible){'Collapsed'}else{'Visible'}
}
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
  Update-CompactMetrics
  $script:controls.Bar.Background='#A67DF2'
  $recommended=[Math]::Max(0.0,[Math]::Min(100.0,(1.0-$secondsLeft/604800.0)*100.0))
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
  $script:controls.Reset.Text='주간 초기화 '+$resetKst.ToString('M/d HH:mm',[Globalization.CultureInfo]::InvariantCulture)+' KST'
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
  if($Preview){return}
  if($script:moveState -and [Windows.Input.Mouse]::LeftButton -ne 'Pressed'){Complete-WidgetMove}
  if($script:dragging){return}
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
  Update-ResetIndicator
  Update-Usage
  Apply-WidgetLayout
  if($VerifyInteractions) {
    function Assert-UI($condition,$message){if(-not $condition){throw $message}}
    Set-WidgetPreset 270
    $script:controls.WidthGrip.RaiseEvent([Windows.Controls.Primitives.DragStartedEventArgs]::new(0,0))
    $script:controls.WidthGrip.RaiseEvent([Windows.Controls.Primitives.DragDeltaEventArgs]::new(130,0))
    $script:controls.WidthGrip.RaiseEvent([Windows.Controls.Primitives.DragCompletedEventArgs]::new(130,0,$false))
    Assert-UI ($window.Width -eq 400 -and $window.Height -eq 20 -and $script:controls.Summary.ColumnDefinitions[0].Width.Value -eq 234) 'Width grip did not give the added width to the bar'
    Assert-UI ($script:controls.Countdown.FontSize -eq 12) 'Resizing changed the countdown font'
    $sizes.Items[0].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.MenuItem]::ClickEvent))
    Assert-UI ($window.Width -eq 240 -and $window.Height -eq 20 -and $window.MinWidth -eq 240) 'Minimum-size preset failed'
    $originalPrefs=$script:resetPrefs
    $sample=[pscustomobject]@{expires=([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()+60000);banked=$false;quote='한국 12/31 23:59까지 · Demo'}
    $script:resetPrefs=[pscustomobject]@{enabled=$true;latest=$sample;unread=$false}
    Update-ResetIndicator
    $script:controls.ResetPillText.Measure([Windows.Size]::new(500,20))
    Assert-UI ($script:controls.ResetPillText.DesiredSize.Width -le 133) 'Long time label clipped'
    Assert-UI ($script:controls.ResetPillText.Text -eq '리셋 예고 12/31 23:59까지' -and $script:controls.Countdown.Visibility -eq 'Collapsed' -and $script:controls.ResetDetail.Visibility -eq 'Visible') 'Read notice should remain on strip and chart'
    $sample.quote='한국 12/29~12/30 · 시각 미정 (미 서부 12/29) · We will reset again tomorrow'
    $sample|Add-Member -NotePropertyMembers @{source='x';at=1798505885000;evidence='@user We will reset again tomorrow'}
    Update-ResetIndicator
    Assert-UI ($script:controls.ResetPillText.Text -eq '리셋 예고 12/29~12/30') 'Day-only reset range missing'
    Set-Expanded $true
    $window.UpdateLayout()
    Assert-UI ($window.Height -eq 380 -and $script:controls.UsageChart.Height -eq 150 -and $script:controls.ResetEvidence.Visibility -eq 'Visible') 'Evidence changed chart height'
    Assert-UI ($script:controls.EvidenceSource.Text -eq 'X · @thsottiaux · 12/29 09:58 KST 게시' -and $script:controls.EvidenceQuote.Text.Contains('@user We will reset again tomorrow') -and $script:controls.EvidenceQuote.Text.Contains('시각 미정')) 'Missing evidence'
    Set-Expanded $false
    $sample.quote='No deadline';$sample.banked=$true
    Update-ResetIndicator
    Assert-UI ($script:controls.ResetPillText.Text -eq '리셋권 지급 예고') 'Retention time leaked into badge'
    $script:resetPrefs.enabled=$false;Update-ResetIndicator
    Assert-UI ($script:controls.ResetPill.Visibility -eq 'Collapsed') 'Disabled notice still visible'
    $script:resetPrefs.enabled=$true;$sample.expires=0;Update-ResetIndicator
    Assert-UI ($script:controls.ResetDetail.Visibility -eq 'Collapsed' -and $script:controls.Countdown.Visibility -eq 'Visible') 'Weekly countdown missing after expiry'
    $script:resetPrefs=$originalPrefs;Update-ResetIndicator
    $script:controls.LeftWidthGrip.RaiseEvent([Windows.Controls.Primitives.DragStartedEventArgs]::new(0,0))
    $script:controls.LeftWidthGrip.RaiseEvent([Windows.Controls.Primitives.DragDeltaEventArgs]::new(-100,40))
    $script:controls.LeftWidthGrip.RaiseEvent([Windows.Controls.Primitives.DragCompletedEventArgs]::new(-100,40,$false))
    Assert-UI ($window.Width -eq 340 -and $window.Height -eq 20) 'Left grip failed or changed the strip height'
    Set-WidgetPreset 270
    Set-Expanded $true
    $script:controls.ScaleGrip.RaiseEvent([Windows.Controls.Primitives.DragStartedEventArgs]::new(0,0))
    Set-Expanded $false
    Assert-UI $script:isExpanded 'Hover collapsed during resize'
    $script:controls.ScaleGrip.RaiseEvent([Windows.Controls.Primitives.DragDeltaEventArgs]::new(240,146))
    $script:controls.ScaleGrip.RaiseEvent([Windows.Controls.Primitives.DragCompletedEventArgs]::new(240,146,$false))
    Assert-UI ($window.Width -eq 720 -and $window.Height -eq 438 -and $script:controls.Used.FontSize -eq 24) 'Corner resizing changed typography or failed to resize the graph'
    Assert-UI ($script:controls.UsageChart.Width -eq 690 -and $script:controls.UsageChart.Height -eq 296) 'Chart did not fill the resized panel'
    Set-Expanded $false
    Assert-UI ($window.Width -eq 510 -and $window.Height -eq 20) 'Panel resizing did not adjust the bar width with a fixed height'
    Set-WidgetWidth 9999
    Assert-UI ($window.Width -eq 640 -and $window.Height -eq 20) 'Maximum width was not clamped'
    Set-WidgetWidth 1
    Assert-UI ($window.Width -eq 240 -and $window.Height -eq 20) 'Minimum width was not clamped'
    $resetItem.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.MenuItem]::ClickEvent))
    Assert-UI ($window.Width -eq 270 -and $window.Height -eq 20 -and $script:placementMode -eq 'dock') 'Reset menu did not restore defaults'
    Write-Output 'Widget interaction checks passed: read notice, time, banked, expiry, disable, both edge grips, fixed fonts and height, bar growth, minimum preset, panel resizing, width bounds, hover guard, reset'
  }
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
    $checks=@{RecommendationX=$script:controls.RecommendationMarker.Margin.Left;ActualBarWidth=$script:controls.Bar.Width;TrackWidth=$script:controls.Summary.ColumnDefinitions[0].Width.Value;CountdownFontSize=$script:controls.Countdown.FontSize;UsageFontSize=$script:controls.Used.FontSize;ChartWidth=$script:controls.UsageChart.Width;ChartHeight=$script:controls.UsageChart.Height;Placement=$script:placementMode;SummaryVisibility=[string]$script:controls.SummaryBox.Visibility;GraphShapes=$script:controls.UsageChart.Children.Count;Topmost=$window.Topmost;Expanded=$script:isExpanded;WindowWidth=$window.Width;WindowHeight=$window.Height;MinimumWidth=$window.MinWidth;MinimumHeight=$window.MinHeight;ShellBackground=[string]$script:controls.Shell.Background;ShellPadding=[string]$script:controls.Shell.Padding;DetailsVisibility=[string]$script:controls.DetailsBox.Visibility;ScaleGripWidth=$script:controls.ScaleGrip.ActualWidth;ScaleGripHeight=$script:controls.ScaleGrip.ActualHeight}
    foreach ($name in @('Countdown','Used','Remaining','Reset','Comparison','ChartNote','Status')) {
      $c=$script:controls[$name]; $checks[$name]=@{text=$c.Text;width=$c.ActualWidth;height=$c.ActualHeight}
    }
    if($script:isExpanded){$gripPoint=$script:controls.ScaleGrip.TranslatePoint([Windows.Point]::new(0,0),$visual);$checks.GripLeft=$gripPoint.X;$checks.GripTop=$gripPoint.Y}
    $fontControl=if($script:isExpanded){$script:controls.Used}else{$script:controls.Countdown}
    $origin=$fontControl.TranslatePoint([Windows.Point]::new(0,0),$visual);$unit=$fontControl.TranslatePoint([Windows.Point]::new(1,0),$visual)
    $checks.EffectiveFontSize=$fontControl.FontSize*[Math]::Abs($unit.X-$origin.X)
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
$timer.Add_Tick({ Ensure-UsageWorker; Update-Usage; Update-ResetNews; Update-ResetIndicator })
$placementTimer=[Windows.Threading.DispatcherTimer]::new()
$placementTimer.Interval=[TimeSpan]::FromMilliseconds(100)
$placementTimer.Add_Tick({ Update-Owner })
$window.Add_Closed({
  Stop-ResetScan
  $timer.Stop(); $moveTimer.Stop(); $placementTimer.Stop(); $enterTimer.Stop(); $leaveTimer.Stop()
  Save-DockAnchor
  if ($script:worker -and -not $script:worker.HasExited) { $script:worker.StandardInput.Close() }
  try { $script:mutex.ReleaseMutex() } catch {}
})
Update-Usage
Update-ResetIndicator
$application=[Windows.Application]::new()
$application.ShutdownMode=[Windows.ShutdownMode]::OnMainWindowClose
$application.MainWindow=$window
$script:windowHandle=[Windows.Interop.WindowInteropHelper]::new($window).EnsureHandle()
Update-Owner
Save-DockAnchor
$timer.Start();$placementTimer.Start()
[void]$application.Run()
