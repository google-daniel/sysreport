<#
.SYNOPSIS
    Dark-themed WPF system monitor GUI (full edition).
.DESCRIPTION
    Live-updating WPF window fed by the SysReport .NET engine:
    - Cards: computer, CPU, memory + 5-minute history sparkline charts
    - Tabs: Disks, Network (with live throughput), Processes (searchable,
      per-process CPU %), Events (system log errors/warnings), Services,
      Startup programs, Hardware Health, About
    - Auto-refresh every 5 s; slow sections (health/events/services/startup)
      refresh at most once per 30-60 s
.EXAMPLE
    .\Show-SysReportGui.ps1
.EXAMPLE
    .\Show-SysReportGui.ps1 -Demo   # fake machine identity for screenshots
#>
param([switch]$Demo)

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$scriptDir = $PSScriptRoot
$exe = Join-Path $scriptDir 'SysReport\bin\publish\SysReport.exe'

# --- Build the .NET engine if needed ----------------------------------------
if (-not (Test-Path $exe)) {
    Push-Location $scriptDir
    try {
        dotnet publish SysReport -c Release -o SysReport\bin\publish --nologo | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed ($LASTEXITCODE)" }
    } finally { Pop-Location }
}

# --- XAML layout --------------------------------------------------------------
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="SysReport - System Monitor" Height="780" Width="1220" MinWidth="1080" MinHeight="680"
        Background="{DynamicResource Brush.WindowBg}" WindowStartupLocation="CenterScreen"
        FontFamily="Roboto, Segoe UI" FontSize="14">
  <Window.Resources>
    <!-- Material 3 buttons -->
    <Style x:Key="AccentButton" TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource Brush.Primary}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.OnPrimary}"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="20,8"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="20"
                    Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.PrimaryHover}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.PrimaryPress}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="TonalButton" TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource Brush.ButtonTonal}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="18,8"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="20"
                    Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.ButtonTonalHover}"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.ButtonTonalPress}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="DangerButton" TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource Brush.Danger}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.DangerText}"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="18,8"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="20"
                    Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.DangerHover}"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Card with soft elevation -->
    <Style x:Key="ModernCard" TargetType="Border">
      <Setter Property="Background" Value="{DynamicResource Brush.Card}"/>
      <Setter Property="CornerRadius" Value="16"/>
      <Setter Property="Padding" Value="20"/>
      <Setter Property="Effect">
        <Setter.Value>
          <DropShadowEffect BlurRadius="18" ShadowDepth="3" Direction="270"
                            Opacity="0.12" Color="#000000"/>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="CardTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.TextMuted}"/>
      <Setter Property="Margin" Value="0,0,0,10"/>
    </Style>

    <!-- Sidebar navigation radio -->
    <Style x:Key="NavRadio" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{DynamicResource Brush.TextSecondary}"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,2"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="pill" CornerRadius="18" Background="Transparent" Padding="12,9">
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="15"
                           Margin="0,1,12,0" VerticalAlignment="Center"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="pill" Property="Background" Value="{DynamicResource Brush.TabHover}"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="pill" Property="Background" Value="{DynamicResource Brush.TabPill}"/>
                <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Rounded progress bar -->
    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="10"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" Background="{DynamicResource Brush.ProgressTrack}" CornerRadius="5"/>
              <Border x:Name="PART_Indicator" Background="{TemplateBinding Foreground}"
                      CornerRadius="5" HorizontalAlignment="Left"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Pill inputs -->
    <Style x:Key="DarkSearch" TargetType="TextBox">
      <Setter Property="Background" Value="{DynamicResource Brush.InputBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="14,9"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="20"
                    BorderBrush="{DynamicResource Brush.SearchBorder}" BorderThickness="1">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}"
                            VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocusWithin" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Tables -->
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.TextMuted}"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="12,10"/>
      <Setter Property="BorderThickness" Value="0"/>
    </Style>
    <Style TargetType="DataGridRow">
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="{DynamicResource Brush.CardAlt}"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="DataGridCell">
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Padding" Value="12,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="DataGridCell">
            <Border Padding="{TemplateBinding Padding}" Background="{TemplateBinding Background}">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsSelected" Value="True">
          <Setter Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
          <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="DarkGrid" TargetType="DataGrid">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="RowBackground" Value="Transparent"/>
      <Setter Property="AlternatingRowBackground" Value="{DynamicResource Brush.CardAlt}"/>
      <Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="HorizontalGridLinesBrush" Value="{DynamicResource Brush.GridLine}"/>
      <Setter Property="RowHeight" Value="34"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="AutoGenerateColumns" Value="False"/>
      <Setter Property="CanUserSortColumns" Value="True"/>
    </Style>

    <!-- Dark combo box -->
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton Focusable="False" ClickMode="Press"
                            IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="bd" Background="{DynamicResource Brush.InputBg}" CornerRadius="10"/>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True">
                        <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
                      </Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter Content="{TemplateBinding SelectionBoxItem}"
                                ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                Margin="14,8,34,8" VerticalAlignment="Center" IsHitTestVisible="False"/>
              <Path Data="M0,0 L4,4 L8,0" Stroke="{DynamicResource Brush.TextMuted}" StrokeThickness="1.5"
                    HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,13,0"
                    IsHitTestVisible="False"/>
              <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom"
                     AllowsTransparency="True" PopupAnimation="Fade">
                <Border Background="{DynamicResource Brush.Elevated}" BorderBrush="{DynamicResource Brush.Outline}"
                        BorderThickness="1" CornerRadius="10" Margin="0,4,0,0"
                        MinWidth="{TemplateBinding ActualWidth}" MaxHeight="260">
                  <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <ItemsPresenter/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="bd" Background="Transparent" CornerRadius="8" Margin="4,2" Padding="12,8">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsHighlighted" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Material checkbox -->
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource Brush.TextSecondary}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="box" Width="18" Height="18" CornerRadius="4"
                      BorderBrush="{DynamicResource Brush.TextMuted}" BorderThickness="2"
                      Background="Transparent" VerticalAlignment="Center">
                <Path x:Name="check" Data="M4,9 L7.5,12.5 L14,5" Stroke="{DynamicResource Brush.OnPrimary}"
                      StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                      Visibility="Hidden" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <ContentPresenter Margin="8,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="box" Property="Background" Value="{DynamicResource Brush.Primary}"/>
                <Setter TargetName="box" Property="BorderBrush" Value="{DynamicResource Brush.Primary}"/>
                <Setter TargetName="check" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="box" Property="BorderBrush" Value="{DynamicResource Brush.Text}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Dark slim scrollbars -->
    <ControlTemplate x:Key="VScrollBar" TargetType="ScrollBar">
      <Grid Background="Transparent">
        <Track x:Name="PART_Track" IsDirectionReversed="True">
          <Track.Thumb>
            <Thumb>
              <Thumb.Template>
                <ControlTemplate TargetType="Thumb">
                  <Border Background="{DynamicResource Brush.ScrollThumb}" CornerRadius="4" MinHeight="24"/>
                </ControlTemplate>
              </Thumb.Template>
            </Thumb>
          </Track.Thumb>
        </Track>
      </Grid>
    </ControlTemplate>
    <ControlTemplate x:Key="HScrollBar" TargetType="ScrollBar">
      <Grid Background="Transparent">
        <Track x:Name="PART_Track">
          <Track.Thumb>
            <Thumb>
              <Thumb.Template>
                <ControlTemplate TargetType="Thumb">
                  <Border Background="{DynamicResource Brush.ScrollThumb}" CornerRadius="4" MinWidth="24"/>
                </ControlTemplate>
              </Thumb.Template>
            </Thumb>
          </Track.Thumb>
        </Track>
      </Grid>
    </ControlTemplate>
    <Style TargetType="ScrollBar">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Width" Value="8"/>
      <Setter Property="Template" Value="{StaticResource VScrollBar}"/>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Template" Value="{StaticResource HScrollBar}"/>
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="Height" Value="8"/>
        </Trigger>
      </Style.Triggers>
    </Style>

    <!-- Dark tooltip -->
    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="{DynamicResource Brush.Elevated}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource Brush.Outline}"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToolTip">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="8" Padding="10,6">
              <ContentPresenter/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <Border Grid.Row="0" Background="{DynamicResource Brush.Card}" CornerRadius="20"
            Padding="20,10" Margin="16,14,16,6" Style="{StaticResource ModernCard}">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Button x:Name="btnNavToggle" Grid.Column="0" Style="{StaticResource TonalButton}"
                Padding="9,6" Margin="0,0,14,0" ToolTipService.ToolTip="Toggle navigation (Ctrl+B)">
          <TextBlock x:Name="txtNavToggleIcon" FontFamily="Segoe MDL2 Assets" Text="&#xE700;" FontSize="13"/>
        </Button>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="SysReport" FontSize="20" FontWeight="Medium" Foreground="{DynamicResource Brush.Text}"/>
          <StackPanel Orientation="Horizontal" Margin="10,3,0,0">
            <Rectangle Width="6" Height="6" RadiusX="3" RadiusY="3" Fill="#4285F4" Margin="0,0,3,0"/>
            <Rectangle Width="6" Height="6" RadiusX="3" RadiusY="3" Fill="#EA4335" Margin="0,0,3,0"/>
            <Rectangle Width="6" Height="6" RadiusX="3" RadiusY="3" Fill="#FBBC04" Margin="0,0,3,0"/>
            <Rectangle Width="6" Height="6" RadiusX="3" RadiusY="3" Fill="#34A853"/>
          </StackPanel>
          <TextBlock x:Name="txtStatus" Text="Starting..." VerticalAlignment="Center" Margin="18,3,0,0"
                     Foreground="{DynamicResource Brush.TextMuted}" FontSize="13"/>
          <TextBlock x:Name="txtClock" VerticalAlignment="Center" Margin="18,3,0,0"
                     Foreground="{DynamicResource Brush.TextMuted}" FontSize="13"/>
        </StackPanel>
        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
          <Button x:Name="btnTheme" Style="{StaticResource TonalButton}" Margin="0,0,8,0" Padding="10,6"
                  ToolTipService.ToolTip="Switch dark / light theme">
            <TextBlock x:Name="txtThemeIcon" FontFamily="Segoe MDL2 Assets" Text="&#xE793;" FontSize="13"/>
          </Button>
          <CheckBox x:Name="chkAuto" Content="Auto-refresh (5s)" IsChecked="True" VerticalAlignment="Center"
                    Margin="0,0,14,0" ToolTipService.ToolTip="Toggle automatic 5-second data refresh"/>
          <Button x:Name="btnRefresh" Style="{StaticResource TonalButton}" Margin="0,0,8,0"
                  ToolTipService.ToolTip="Reload data now">
            <StackPanel Orientation="Horizontal">
              <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE72C;" FontSize="13" Margin="0,1,7,0"/>
              <TextBlock Text="Refresh" VerticalAlignment="Center"/>
            </StackPanel>
          </Button>
          <Button x:Name="btnExport" Style="{StaticResource AccentButton}"
                  ToolTipService.ToolTip="Save a full HTML report next to this script">
            <StackPanel Orientation="Horizontal">
              <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE896;" FontSize="13" Margin="0,1,7,0"/>
              <TextBlock Text="Export HTML" VerticalAlignment="Center"/>
            </StackPanel>
          </Button>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Body: sidebar + pages -->
    <Grid Grid.Row="1" Margin="16,4,16,16">
      <Grid.ColumnDefinitions>
        <ColumnDefinition x:Name="navColumn" Width="200"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- Sidebar -->
      <StackPanel x:Name="navPanel" Grid.Column="0" Margin="0,6,10,0">
        <TextBlock Text="NAVIGATION" Style="{StaticResource CardTitle}" Margin="14,6,0,8"/>
        <RadioButton x:Name="rbOverview" Style="{StaticResource NavRadio}" Tag="&#xE80F;" Content="Overview" IsChecked="True"/>
        <RadioButton x:Name="rbDisks" Style="{StaticResource NavRadio}" Tag="&#xE8F1;" Content="Disks"/>
        <RadioButton x:Name="rbNetwork" Style="{StaticResource NavRadio}" Tag="&#xE701;" Content="Network"/>
        <RadioButton x:Name="rbProcesses" Style="{StaticResource NavRadio}" Tag="&#xE9D9;" Content="Processes"/>
        <RadioButton x:Name="rbEvents" Style="{StaticResource NavRadio}" Tag="&#xE7C3;" Content="Events"/>
        <RadioButton x:Name="rbServices" Style="{StaticResource NavRadio}" Tag="&#xE713;" Content="Services"/>
        <RadioButton x:Name="rbStartup" Style="{StaticResource NavRadio}" Tag="&#xE7E8;" Content="Startup"/>
        <RadioButton x:Name="rbHealth" Style="{StaticResource NavRadio}" Tag="&#xE95E;" Content="Health"/>
        <RadioButton x:Name="rbChat" Style="{StaticResource NavRadio}" Tag="&#xE8BD;" Content="AI Chat"/>
        <RadioButton x:Name="rbAbout" Style="{StaticResource NavRadio}" Tag="&#xE946;" Content="About"/>
      </StackPanel>

      <!-- Page host -->
      <Grid Grid.Column="1">
        <!-- Overview -->
        <Grid x:Name="pageOverview">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="340"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <StackPanel Grid.Column="0" Margin="0,6,14,0">
            <Border Style="{StaticResource ModernCard}" Margin="0,0,0,12">
              <StackPanel>
                <TextBlock Text="COMPUTER" Style="{StaticResource CardTitle}"/>
                <TextBlock x:Name="txtCompName" FontSize="18" FontWeight="Medium" Foreground="{DynamicResource Brush.Text}"/>
                <TextBlock x:Name="txtCompOs" Foreground="{DynamicResource Brush.TextSecondary}" FontSize="13" Margin="0,8,0,0" TextWrapping="Wrap"/>
                <TextBlock x:Name="txtCompUser" Foreground="{DynamicResource Brush.TextMuted}" FontSize="13" Margin="0,4,0,0"/>
                <TextBlock x:Name="txtUptime" Foreground="{DynamicResource Brush.TextMuted}" FontSize="13" Margin="0,4,0,0"/>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource ModernCard}" Margin="0,0,0,12">
              <StackPanel>
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="CPU" Style="{StaticResource CardTitle}" Margin="0" VerticalAlignment="Center"/>
                  <Border x:Name="chipCpu" Background="{DynamicResource Brush.BannerOk}" CornerRadius="9"
                          Padding="9,2" HorizontalAlignment="Right">
                    <TextBlock x:Name="chipCpuText" Text="Normal" FontSize="11" FontWeight="Medium"
                               Foreground="{DynamicResource Brush.SuccessText}"/>
                  </Border>
                </Grid>
                <TextBlock x:Name="txtCpuPct" FontSize="28" FontWeight="Medium" Foreground="{DynamicResource Brush.AccentBlue}"/>
                <ProgressBar x:Name="barCpu" Minimum="0" Maximum="100" Foreground="{DynamicResource Brush.AccentBlue}" Margin="0,10,0,0"/>
                <TextBlock x:Name="txtCpuCores" Foreground="{DynamicResource Brush.TextMuted}" FontSize="13" Margin="0,10,0,0"/>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource ModernCard}" Margin="0,0,0,12">
              <StackPanel>
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="GPU" Style="{StaticResource CardTitle}" Margin="0" VerticalAlignment="Center"/>
                  <Border x:Name="chipGpu" Background="{DynamicResource Brush.BannerOk}" CornerRadius="9"
                          Padding="9,2" HorizontalAlignment="Right">
                    <TextBlock x:Name="chipGpuText" Text="n/a" FontSize="11" FontWeight="Medium"
                               Foreground="{DynamicResource Brush.TextMuted}"/>
                  </Border>
                </Grid>
                <TextBlock x:Name="txtGpuPct" FontSize="28" FontWeight="Medium" Foreground="{DynamicResource Brush.TextSecondary}">n/a</TextBlock>
                <ProgressBar x:Name="barGpu" Minimum="0" Maximum="100" Foreground="{DynamicResource Brush.TextSecondary}" Margin="0,10,0,0"/>
                <TextBlock x:Name="txtGpuModel" Text="GPU" Foreground="{DynamicResource Brush.TextMuted}" FontSize="13" Margin="0,10,0,0"/>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource ModernCard}" Margin="0,0,0,12">
              <StackPanel>
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="MEMORY" Style="{StaticResource CardTitle}" Margin="0" VerticalAlignment="Center"/>
                  <Border x:Name="chipMem" Background="{DynamicResource Brush.BannerOk}" CornerRadius="9"
                          Padding="9,2" HorizontalAlignment="Right">
                    <TextBlock x:Name="chipMemText" Text="Normal" FontSize="11" FontWeight="Medium"
                               Foreground="{DynamicResource Brush.SuccessText}"/>
                  </Border>
                </Grid>
                <TextBlock x:Name="txtMemInfo" FontSize="28" FontWeight="Medium" Foreground="{DynamicResource Brush.AccentGreen}"/>
                <ProgressBar x:Name="barMem" Minimum="0" Maximum="100" Foreground="{DynamicResource Brush.AccentGreen}" Margin="0,10,0,0"/>
                <TextBlock x:Name="txtMemDetail" Foreground="{DynamicResource Brush.TextMuted}" FontSize="13" Margin="0,10,0,0"/>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource ModernCard}">
              <StackPanel>
                <TextBlock Text="HISTORY (LAST 5 MINUTES)" Style="{StaticResource CardTitle}"/>
                <Border Background="{DynamicResource Brush.CardAlt}" CornerRadius="10" Padding="4" Margin="0,0,0,8">
                  <Canvas x:Name="chartCpu" Height="60"/>
                </Border>
                <Border Background="{DynamicResource Brush.CardAlt}" CornerRadius="10" Padding="4">
                  <Canvas x:Name="chartMem" Height="60"/>
                </Border>
                <StackPanel Orientation="Horizontal" Margin="0,10,0,0">
                  <Rectangle Width="10" Height="10" RadiusX="5" RadiusY="5" Fill="{DynamicResource Brush.AccentBlue}" Margin="0,1,5,0"/>
                  <TextBlock Text="CPU" Foreground="{DynamicResource Brush.TextMuted}" FontSize="12" Margin="0,0,14,0"/>
                  <Rectangle Width="10" Height="10" RadiusX="5" RadiusY="5" Fill="{DynamicResource Brush.AccentGreen}" Margin="0,1,5,0"/>
                  <TextBlock Text="MEMORY" Foreground="{DynamicResource Brush.TextMuted}" FontSize="12"/>
                </StackPanel>
              </StackPanel>
            </Border>
          </StackPanel>
          <StackPanel Grid.Column="1" Margin="2,6,0,0">
            <Border Style="{StaticResource ModernCard}" Margin="0,0,0,12" Cursor="Hand"
                    x:Name="cardTopProcs">
              <StackPanel>
                <TextBlock Text="TOP PROCESSES (CPU)" Style="{StaticResource CardTitle}"/>
                <TextBlock x:Name="txtTopProcs" Foreground="{DynamicResource Brush.Text}" FontSize="13" LineHeight="22"/>
                <TextBlock Text="Click to open Processes" Foreground="{DynamicResource Brush.TextMuted}" FontSize="11" Margin="0,8,0,0"/>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource ModernCard}" Margin="0,0,0,12" Cursor="Hand" x:Name="cardDisks">
              <StackPanel>
                <TextBlock Text="DISKS" Style="{StaticResource CardTitle}"/>
                <TextBlock x:Name="txtDiskMini" Foreground="{DynamicResource Brush.Text}" FontSize="13" LineHeight="22"/>
                <TextBlock Text="Click to open Disks" Foreground="{DynamicResource Brush.TextMuted}" FontSize="11" Margin="0,8,0,0"/>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource ModernCard}" Cursor="Hand" x:Name="cardHealth">
              <StackPanel>
                <TextBlock Text="HEALTH" Style="{StaticResource CardTitle}"/>
                <TextBlock x:Name="txtHealthBrief" Foreground="{DynamicResource Brush.SuccessText}"
                           FontSize="14" FontWeight="Medium"/>
                <TextBlock Text="Click to open Health" Foreground="{DynamicResource Brush.TextMuted}" FontSize="11" Margin="0,8,0,0"/>
              </StackPanel>
            </Border>
          </StackPanel>
        </Grid>

        <!-- Disks -->
        <Grid x:Name="pageDisks" Visibility="Collapsed" Margin="0,6,0,0">
          <DockPanel>
            <Border DockPanel.Dock="Top" Background="{DynamicResource Brush.Card}" CornerRadius="12"
                    Padding="16,10" Margin="0,0,0,10">
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="DISK I/O" Style="{StaticResource CardTitle}" Margin="0,0,14,0" VerticalAlignment="Center"/>
                <TextBlock x:Name="txtDiskIo" Text="read 0 MB/s   write 0 MB/s"
                           Foreground="{DynamicResource Brush.AccentBlue}" FontSize="14" FontWeight="Medium"
                           VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <Border Background="{DynamicResource Brush.Surface}" CornerRadius="12">
            <DataGrid x:Name="gridDisks" Style="{StaticResource DarkGrid}">
              <DataGrid.Columns>
                <DataGridTextColumn Header="Drive" Binding="{Binding name}" Width="90"/>
                <DataGridTextColumn Header="Type" Binding="{Binding type}" Width="90"/>
                <DataGridTextColumn Header="Total (GB)" Binding="{Binding totalGB}" Width="*"/>
                <DataGridTextColumn Header="Free (GB)" Binding="{Binding freeGB}" Width="*"/>
                <DataGridTextColumn Header="Used %" Binding="{Binding usedPct}" Width="90"/>
              </DataGrid.Columns>
            </DataGrid>
            </Border>
          </DockPanel>
        </Grid>

        <!-- Network -->
        <Grid x:Name="pageNetwork" Visibility="Collapsed" Margin="0,6,0,0">
          <Border Background="{DynamicResource Brush.Surface}" CornerRadius="12">
            <DataGrid x:Name="gridNet" Style="{StaticResource DarkGrid}">
              <DataGrid.Columns>
                <DataGridTextColumn Header="Adapter" Binding="{Binding name}" Width="*"/>
                <DataGridTextColumn Header="Type" Binding="{Binding type}" Width="100"/>
                <DataGridTextColumn Header="Speed (Mbps)" Binding="{Binding speedMbps}" Width="100"/>
                <DataGridTextColumn Header="Recv MB/s" Binding="{Binding recv}" Width="90"/>
                <DataGridTextColumn Header="Send MB/s" Binding="{Binding send}" Width="90"/>
                <DataGridTextColumn Header="IPv4" Binding="{Binding ipv4}" Width="*"/>
              </DataGrid.Columns>
            </DataGrid>
          </Border>
        </Grid>

        <!-- Processes -->
        <Grid x:Name="pageProcesses" Visibility="Collapsed" Margin="0,6,0,0">
          <DockPanel>
            <TextBox x:Name="txtProcSearch" DockPanel.Dock="Top" Margin="0,0,0,10" Style="{StaticResource DarkSearch}"/>
            <Border Background="{DynamicResource Brush.Surface}" CornerRadius="12">
              <DataGrid x:Name="gridProc" Style="{StaticResource DarkGrid}">
                <DataGrid.ContextMenu>
                  <ContextMenu>
                    <MenuItem x:Name="menuKillProc" Header="End process"/>
                  </ContextMenu>
                </DataGrid.ContextMenu>
                <DataGrid.Columns>
                  <DataGridTextColumn Header="PID" Binding="{Binding pid}" Width="80"/>
                  <DataGridTextColumn Header="Name" Binding="{Binding name}" Width="*"/>
                  <DataGridTextColumn Header="CPU %" Binding="{Binding cpuPercent}" Width="90"/>
                  <DataGridTextColumn Header="Memory (MB)" Binding="{Binding memoryMB}" Width="120"/>
                </DataGrid.Columns>
              </DataGrid>
            </Border>
          </DockPanel>
        </Grid>

        <!-- Events -->
        <Grid x:Name="pageEvents" Visibility="Collapsed" Margin="0,6,0,0">
          <Border Background="{DynamicResource Brush.Surface}" CornerRadius="12">
            <DataGrid x:Name="gridEvents" Style="{StaticResource DarkGrid}">
              <DataGrid.Columns>
                <DataGridTextColumn Header="Time" Binding="{Binding time}" Width="110"/>
                <DataGridTextColumn Header="Level" Binding="{Binding level}" Width="80"/>
                <DataGridTextColumn Header="Source" Binding="{Binding source}" Width="150"/>
                <DataGridTextColumn Header="Id" Binding="{Binding id}" Width="60"/>
                <DataGridTextColumn Header="Message" Binding="{Binding msg}" Width="*"/>
              </DataGrid.Columns>
            </DataGrid>
          </Border>
        </Grid>

        <!-- Services -->
        <Grid x:Name="pageServices" Visibility="Collapsed" Margin="0,6,0,0">
          <DockPanel>
            <CheckBox x:Name="chkSvcRunning" DockPanel.Dock="Top" Content="Running only" Margin="0,0,0,10"/>
            <Border Background="{DynamicResource Brush.Surface}" CornerRadius="12">
              <DataGrid x:Name="gridServices" Style="{StaticResource DarkGrid}">
                <DataGrid.Columns>
                  <DataGridTextColumn Header="Name" Binding="{Binding name}" Width="170"/>
                  <DataGridTextColumn Header="Display Name" Binding="{Binding display}" Width="*"/>
                  <DataGridTextColumn Header="Status" Binding="{Binding status}" Width="90"/>
                  <DataGridTextColumn Header="Start Type" Binding="{Binding start}" Width="100"/>
                </DataGrid.Columns>
              </DataGrid>
            </Border>
          </DockPanel>
        </Grid>

        <!-- Startup -->
        <Grid x:Name="pageStartup" Visibility="Collapsed" Margin="0,6,0,0">
          <Border Background="{DynamicResource Brush.Surface}" CornerRadius="12">
            <DataGrid x:Name="gridStartup" Style="{StaticResource DarkGrid}">
              <DataGrid.Columns>
                <DataGridTextColumn Header="Name" Binding="{Binding name}" Width="170"/>
                <DataGridTextColumn Header="Command" Binding="{Binding command}" Width="*"/>
                <DataGridTextColumn Header="Location" Binding="{Binding location}" Width="240"/>
              </DataGrid.Columns>
            </DataGrid>
          </Border>
        </Grid>

        <!-- Health -->
        <Grid x:Name="pageHealth" Visibility="Collapsed" Margin="0,6,0,0">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <Border x:Name="healthBanner" Background="{DynamicResource Brush.BannerOk}" CornerRadius="16"
                      Padding="18,12" Margin="0,0,0,12">
                <TextBlock x:Name="txtHealthVerdict" Foreground="{DynamicResource Brush.SuccessText}"
                           FontSize="15" FontWeight="Medium"/>
              </Border>
              <Border Style="{StaticResource ModernCard}" Margin="0,0,0,12">
                <StackPanel>
                  <TextBlock Text="STORAGE DEVICES" Style="{StaticResource CardTitle}"/>
                  <DataGrid x:Name="gridHealthDisks" Height="170" Style="{StaticResource DarkGrid}">
                    <DataGrid.Columns>
                      <DataGridTextColumn Header="Device" Binding="{Binding device}" Width="90"/>
                      <DataGridTextColumn Header="Model" Binding="{Binding model}" Width="*"/>
                      <DataGridTextColumn Header="Media" Binding="{Binding media}" Width="110"/>
                      <DataGridTextColumn Header="Health" Binding="{Binding health}" Width="90"/>
                      <DataGridTextColumn Header="Status" Binding="{Binding status}" Width="110"/>
                    </DataGrid.Columns>
                  </DataGrid>
                </StackPanel>
              </Border>
              <Border Style="{StaticResource ModernCard}">
                <StackPanel>
                  <TextBlock Text="SENSORS, POWER AND FIRMWARE" Style="{StaticResource CardTitle}"/>
                  <TextBlock x:Name="txtHealthInfo" Foreground="{DynamicResource Brush.TextSecondary}"
                             FontSize="13" TextWrapping="Wrap"/>
                </StackPanel>
              </Border>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- AI Chat -->
        <Grid x:Name="pageChat" Visibility="Collapsed" Margin="0,6,0,0">
          <DockPanel>
            <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,10">
              <TextBlock Text="Model" Foreground="{DynamicResource Brush.TextMuted}" VerticalAlignment="Center" Margin="0,0,8,0" FontSize="13"/>
              <ComboBox x:Name="cmbModel" Width="260"/>
              <Button x:Name="btnNewChat" Style="{StaticResource TonalButton}" Margin="8,0,0,0" Padding="14,6"
                      ToolTipService.ToolTip="Clear conversation history">
                <StackPanel Orientation="Horizontal">
                  <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE892;" FontSize="13" Margin="0,1,7,0"/>
                  <TextBlock Text="New chat" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
              <Button x:Name="btnEndpoints" Style="{StaticResource TonalButton}" Margin="8,0,0,0" Padding="14,6"
                      ToolTipService.ToolTip="Register custom AI endpoints and API keys">
                <StackPanel Orientation="Horizontal">
                  <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE713;" FontSize="13" Margin="0,1,7,0"/>
                  <TextBlock Text="Endpoints..." VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
              <TextBlock x:Name="txtChatStatus" Text="" Foreground="{DynamicResource Brush.TextMuted}"
                         VerticalAlignment="Center" Margin="12,0,0,0" FontSize="13"/>
            </StackPanel>
            <Grid DockPanel.Dock="Bottom">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
              </Grid.ColumnDefinitions>
              <TextBox x:Name="txtChatInput" Grid.Column="0" Style="{StaticResource DarkSearch}" MinHeight="38"
                       TextWrapping="Wrap" AcceptsReturn="True"/>
              <Button x:Name="btnChatSend" Grid.Column="1" Style="{StaticResource AccentButton}" Margin="10,0,0,0"
                      Padding="20,8" ToolTipService.ToolTip="Send (Enter)">
                <StackPanel Orientation="Horizontal">
                  <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE724;" FontSize="13" Margin="0,1,7,0"/>
                  <TextBlock Text="Send" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
            </Grid>
            <ScrollViewer x:Name="chatScroll" VerticalScrollBarVisibility="Auto" Margin="0,10,0,0">
              <StackPanel x:Name="chatList" Margin="4"/>
            </ScrollViewer>
          </DockPanel>
        </Grid>

        <!-- About -->
        <Grid x:Name="pageAbout" Visibility="Collapsed" Margin="0,6,0,0">
          <Border Style="{StaticResource ModernCard}">
            <TextBlock x:Name="txtAbout" Foreground="{DynamicResource Brush.TextSecondary}" FontSize="13" TextWrapping="Wrap"/>
          </Border>
        </Grid>
      </Grid>
    </Grid>
    <!-- Alert toast overlay -->
    <Border x:Name="alertToast" Grid.Row="0" Visibility="Collapsed" HorizontalAlignment="Right"
            VerticalAlignment="Top" Margin="0,10,10,0" Background="{DynamicResource Brush.ChatBubbleErr}"
            CornerRadius="12" Padding="16,10" MaxWidth="420" Panel.ZIndex="99">
      <Border.Effect>
        <DropShadowEffect BlurRadius="16" ShadowDepth="2" Opacity="0.35"/>
      </Border.Effect>
      <StackPanel Orientation="Horizontal">
        <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE7BA;" FontSize="16"
                   Foreground="{DynamicResource Brush.ChatErrText}" VerticalAlignment="Center" Margin="0,0,10,0"/>
        <TextBlock x:Name="alertToastText" Foreground="{DynamicResource Brush.ChatErrText}"
                   FontSize="13" FontWeight="Medium" TextWrapping="Wrap" VerticalAlignment="Center"/>
      </StackPanel>
    </Border>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Parse($xaml)

# --- UI preferences (persisted) ------------------------------------------------
$script:prefFile = Join-Path $scriptDir 'ui-prefs.json'

function Load-Prefs {
    if (Test-Path $script:prefFile) {
        try {
            $p = Get-Content -Raw -Path $script:prefFile | ConvertFrom-Json
            return [pscustomobject]@{
                theme        = [string]$p.theme
                sidebarShown = [bool]$p.sidebarShown
            }
        } catch { }
    }
    return [pscustomobject]@{ theme = 'Dark'; sidebarShown = $true }
}

function Save-Prefs {
    try {
        [pscustomobject]@{
            theme        = $script:theme
            sidebarShown = $script:sidebarShown
        } | ConvertTo-Json | Set-Content -Path $script:prefFile -Encoding UTF8
    } catch { }
}

$prefs = Load-Prefs
$script:theme = if ($prefs.theme -in @('Dark', 'Light')) { $prefs.theme } else { 'Dark' }
$script:sidebarShown = $prefs.sidebarShown

# --- Theme system: Material 3 dark / light -------------------------------------
$script:theme = 'Dark'
$script:demo = [bool]$Demo

function New-ThemeDictionary([string]$mode) {
    $d = New-Object Windows.ResourceDictionary
    $t = @{
        'WindowBg'       = @('131314', 'E9EEF6')
        'Card'           = @('1E1F20', 'FFFFFF')
        'Surface'        = @('1E1F20', 'E9EEF6')
        'CardAlt'        = @('232527', 'ECEDF1')
        'Elevated'       = @('282A2C', 'FFFFFF')
        'InputBg'        = @('303134', 'FFFFFF')
        'InputBgHover'   = @('3C4043', 'ECEDF1')
        'ButtonTonal'    = @('333537', 'E8EAED')
        'ButtonTonalHover' = @('3C4043', 'DADCE0')
        'ButtonTonalPress' = @('46484B', 'C6CBCE')
        'TabPill'        = @('333537', 'D3E3FD')
        'TabHover'       = @('232527', 'DDE1E6')
        'Text'           = @('E3E3E3', '1F1F1F')
        'TextSecondary'  = @('C4C7C5', '444746')
        'TextMuted'      = @('9AA0A6', '5F6368')
        'Outline'        = @('444746', 'BFC3C8')
        'GridLine'       = @('2A2D31', 'D5D9DE')
        'ProgressTrack'  = @('37393B', 'D2D5D9')
        'Primary'        = @('A8C7FA', '0B57D0')
        'PrimaryHover'   = @('B7D1FB', '1A73E8')
        'PrimaryPress'   = @('93BDF9', '174EA6')
        'OnPrimary'      = @('062E6F', 'FFFFFF')
        'AccentBlue'     = @('8AB4F8', '0B57D0')
        'AccentGreen'    = @('81C995', '188038')
        'ChatBubbleAi'   = @('303134', 'E4E7EA')
        'ChatBubbleSys'  = @('232427', 'E4E7EA')
        'ChatBubbleErr'  = @('3E2426', 'FCE8E6')
        'ChatBubbleUser' = @('0B57D0', '0B57D0')
        'ChatErrText'    = @('F2B8B5', 'C5221F')
        'BannerOk'       = @('0F2B1E', 'E6F4EA')
        'BannerWarn'     = @('3E2C04', 'FEF7E0')
        'Danger'         = @('601410', 'FCE8E6')
        'DangerHover'    = @('6E1E1A', 'F6D9D6')
        'DangerText'     = @('F2B8B5', 'C5221F')
        'SuccessText'    = @('6DD58C', '188038')
        'ScrollThumb'    = @('444746', 'B9BDC2')
        'SearchBorder'   = @('303134', 'C9CDD2')
        'ChartGrid'      = @('3C4043', 'CFD3D7')
        'White'          = @('FFFFFF', 'FFFFFF')
    }
    $idx = if ($mode -eq 'Dark') { 0 } else { 1 }
    foreach ($k in $t.Keys) {
        $hex = [string]$t[$k][$idx]
        $brush = New-Object Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#' + $hex))
        $brush.Freeze()
        $d.Add(('Brush.' + $k), $brush)
    }
    return $d
}

function Update-ThemeBrushes {
    # PS-side brushes that follow the theme
    $dark = $script:theme -eq 'Dark'
    function RB([string]$hex) {
        $b = New-Object Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($hex))
        $b.Freeze()
        return $b
    }
    if ($dark) {
        $script:brushBannerOk   = RB('#0F2B1E')
        $script:brushBannerWarn = RB('#3E2C04')
        $script:brushCpuLine    = RB('#8AB4F8')
        $script:brushCpuFill    = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromArgb(60, 138, 180, 248))
        $script:brushMemLine    = RB('#81C995')
        $script:brushMemFill    = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromArgb(60, 129, 201, 149))
        $script:brushOk         = RB('#6DD58C')
        $script:brushErr        = RB('#F28B82')
        $script:brushInfo       = RB('#8AB4F8')
        $script:brushWarnY      = RB('#FDD663')
        $script:brushVerdictOk  = RB('#6DD58C')
        $script:brushVerdictWarn = RB('#FDD663')
        $script:brushChartGrid  = RB('#3C4043')
    }
    else {
        $script:brushBannerOk   = RB('#E6F4EA')
        $script:brushBannerWarn = RB('#FEF7E0')
        $script:brushCpuLine    = RB('#1A73E8')
        $script:brushCpuFill    = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromArgb(40, 26, 115, 232))
        $script:brushMemLine    = RB('#188038')
        $script:brushMemFill    = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromArgb(40, 24, 128, 56))
        $script:brushOk         = RB('#188038')
        $script:brushErr        = RB('#B3261E')
        $script:brushInfo       = RB('#1A73E8')
        $script:brushWarnY      = RB('#E37402')
        $script:brushVerdictOk  = RB('#188038')
        $script:brushVerdictWarn = RB('#E37402')
        $script:brushChartGrid  = RB('#DADCE0')
    }
}

function Set-Sidebar([bool]$shown) {
    $script:sidebarShown = $shown
    $navColumn.Width = if ($shown) { [System.Windows.GridLength]::new(200) } else { [System.Windows.GridLength]::new(0) }
    $navPanel.Visibility = if ($shown) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    Save-Prefs
}

function Toggle-Sidebar {
    Set-Sidebar (-not $script:sidebarShown)
}

function Set-Theme([string]$mode) {
    $script:theme = $mode
    $d = New-ThemeDictionary $mode
    # NB: Clear()+Add() on merged dictionaries that are in use blackens the
    # WPF render; replace the first dictionary in place instead.
    if ($window.Resources.MergedDictionaries.Count -gt 0) {
        $window.Resources.MergedDictionaries[0] = $d
    } else {
        $window.Resources.MergedDictionaries.Add($d)
    }
    if ($dlg.Resources.MergedDictionaries.Count -gt 0) {
        $dlg.Resources.MergedDictionaries[0] = (New-ThemeDictionary $mode)
    } else {
        $dlg.Resources.MergedDictionaries.Add((New-ThemeDictionary $mode))
    }
    Update-ThemeBrushes
    $txtThemeIcon.Text = if ($mode -eq 'Dark') { [string][char]0xE793 } else { [string][char]0xE706 }
    # bar colors are re-applied on the next Update-Data tick; force now:
    Save-Prefs
    Update-Data
    if ($script:chat.Count -gt 0) { Refresh-Chat }
}

# --- Crash diagnostics: log unhandled UI-thread exceptions ---------------------
$script:errorLog = Join-Path $env:TEMP 'sysreport-gui-errors.log'
$window.Dispatcher.Add_UnhandledException({
    param($sender, $e)
    try {
        $msg = (Get-Date).ToString('HH:mm:ss') + ' ' + [string]$e.Exception.ToString() + "`n----`n"
        Add-Content -Path $script:errorLog -Value $msg -Encoding UTF8
    } catch { }
    $e.Handled = $true
})

# --- Control references --------------------------------------------------------
$btnRefresh   = $window.FindName('btnRefresh')
$btnTheme     = $window.FindName('btnTheme')
$txtThemeIcon = $window.FindName('txtThemeIcon')
$btnNavToggle = $window.FindName('btnNavToggle')
$cardTopProcs = $window.FindName('cardTopProcs')
$cardDisks    = $window.FindName('cardDisks')
$cardHealth   = $window.FindName('cardHealth')
$navPanel     = $window.FindName('navPanel')
$navColumn    = $window.FindName('navColumn')
$txtTopProcs  = $window.FindName('txtTopProcs')
$txtDiskMini  = $window.FindName('txtDiskMini')
$txtDiskIo    = $window.FindName('txtDiskIo')
$txtHealthBrief = $window.FindName('txtHealthBrief')
$chipCpu      = $window.FindName('chipCpu')
$chipCpuText  = $window.FindName('chipCpuText')
$barGpu       = $window.FindName('barGpu')
$txtGpuPct    = $window.FindName('txtGpuPct')
$chipGpu      = $window.FindName('chipGpu')
$chipGpuText  = $window.FindName('chipGpuText')
$txtGpuModel  = $window.FindName('txtGpuModel')
$alertToast     = $window.FindName('alertToast')
$alertToastText = $window.FindName('alertToastText')
$rbOverview   = $window.FindName('rbOverview')
$rbDisks      = $window.FindName('rbDisks')
$rbNetwork    = $window.FindName('rbNetwork')
$rbProcesses  = $window.FindName('rbProcesses')
$rbEvents     = $window.FindName('rbEvents')
$rbServices   = $window.FindName('rbServices')
$rbStartup    = $window.FindName('rbStartup')
$rbHealth     = $window.FindName('rbHealth')
$rbChat       = $window.FindName('rbChat')
$rbAbout      = $window.FindName('rbAbout')
$chipMem      = $window.FindName('chipMem')
$chipMemText  = $window.FindName('chipMemText')
$btnEndpoints = $window.FindName('btnEndpoints')
$btnNewChat   = $window.FindName('btnNewChat')
$btnExport    = $window.FindName('btnExport')
$chkAuto      = $window.FindName('chkAuto')
$txtStatus    = $window.FindName('txtStatus')
$txtClock     = $window.FindName('txtClock')
$txtCompName  = $window.FindName('txtCompName')
$txtCompOs    = $window.FindName('txtCompOs')
$txtCompUser  = $window.FindName('txtCompUser')
$txtUptime    = $window.FindName('txtUptime')
$barCpu       = $window.FindName('barCpu')
$txtCpuPct    = $window.FindName('txtCpuPct')
$txtCpuCores  = $window.FindName('txtCpuCores')
$barMem       = $window.FindName('barMem')
$txtMemInfo   = $window.FindName('txtMemInfo')
$txtMemDetail = $window.FindName('txtMemDetail')
$chartCpu     = $window.FindName('chartCpu')
$chartMem     = $window.FindName('chartMem')
$gridDisks    = $window.FindName('gridDisks')
$gridNet      = $window.FindName('gridNet')
$txtProcSearch = $window.FindName('txtProcSearch')
$menuKillProc  = $window.FindName('menuKillProc')
$gridProc     = $window.FindName('gridProc')
$gridEvents   = $window.FindName('gridEvents')
$chkSvcRunning = $window.FindName('chkSvcRunning')
$gridServices = $window.FindName('gridServices')
$gridStartup  = $window.FindName('gridStartup')
$healthBanner = $window.FindName('healthBanner')
$txtHealthVerdict = $window.FindName('txtHealthVerdict')
$gridHealthDisks  = $window.FindName('gridHealthDisks')
$txtHealthInfo    = $window.FindName('txtHealthInfo')
$txtAbout    = $window.FindName('txtAbout')
$cmbModel    = $window.FindName('cmbModel')
$txtChatStatus = $window.FindName('txtChatStatus')
$txtChatInput  = $window.FindName('txtChatInput')
$btnChatSend   = $window.FindName('btnChatSend')
$chatList      = $window.FindName('chatList')
$chatScroll    = $window.FindName('chatScroll')

# PS-side brushes are theme-dependent: initialized by Update-ThemeBrushes
Update-ThemeBrushes

# --- State ----------------------------------------------------------------------
$script:cpuHist = New-Object 'System.Collections.Generic.List[double]'
$script:memHist = New-Object 'System.Collections.Generic.List[double]'
$script:procSource = @()
$script:lastHealth = [datetime]::MinValue
$script:lastSlow = [datetime]::MinValue

# Chat state / caches for LLM context
$script:lastData = $null
$script:healthInfo = @()
$script:healthWarnings = @()
$script:eventRows = @()
$script:chat = New-Object 'System.Collections.Generic.List[object]'
$script:chatJob = $null
$script:chatPendingIdx = -1

# --- Custom AI endpoints (config file, DPAPI-encrypted keys) ------------------
$script:endpointFile = Join-Path $scriptDir 'ai-endpoints.json'

function Get-PlainKey([string]$enc) {
    if (-not $enc) { return '' }
    try {
        $sec = ConvertTo-SecureString -String $enc
        $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
        return $plain
    }
    catch { return '' }
}

function Protect-Key([string]$plain) {
    if (-not $plain) { return '' }
    return (ConvertTo-SecureString $plain -AsPlainText -Force | ConvertFrom-SecureString)
}

function Load-Endpoints {
    if (Test-Path $script:endpointFile) {
        try {
            $raw = Get-Content -Raw -Path $script:endpointFile
            if (-not $raw.Trim()) { return @() }
            $loaded = $raw | ConvertFrom-Json
            if ($loaded -is [System.Array]) { return @($loaded) }
            return @($loaded)   # single object (JSON without array wrapper)
        } catch { return @() }
    }
    return @()
}

function Save-Endpoints {
    try {
        $script:endpoints | ConvertTo-Json -Depth 4 | Set-Content -Path $script:endpointFile -Encoding UTF8
    } catch { }
}

$script:endpoints = Load-Endpoints

# Chat request job: type determines URL/headers/response shape
$script:chatJobScript = {
    param($uri, $headers, $body, $parse)
    try {
        # NB: PS 5.1's Invoke-RestMethod mangles UTF-8 in BOTH directions:
        # string bodies are sent as ISO-8859-1 (Japanese -> '?????') and
        # responses without an explicit charset header are decoded as
        # Latin-1 (Japanese answer -> mojibake). Use raw UTF-8 bytes.
        $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($body)
        $req = [System.Net.HttpWebRequest]::Create($uri)
        $req.Method = 'POST'
        $req.ContentType = 'application/json; charset=utf-8'
        $req.Timeout = 300000
        $req.ReadWriteTimeout = 300000
        if ($headers) {
            foreach ($k in @($headers.Keys)) { $req.Headers.Add($k, [string]$headers[$k]) }
        }
        $rs = $req.GetRequestStream()
        $rs.Write($bodyBytes, 0, $bodyBytes.Length)
        $rs.Close()
        $resp = $req.GetResponse()
        $stream = $resp.GetResponseStream()
        $ms = New-Object System.IO.MemoryStream
        $stream.CopyTo($ms)
        $resp.Close()
        $raw = [System.Text.Encoding]::UTF8.GetString($ms.ToArray())
        # NDJSON streams: keep the last complete JSON line
        $lines = @($raw -split "`n" | Where-Object { $_.Trim().StartsWith('{') })
        $obj = $lines[$lines.Count - 1].Trim() | ConvertFrom-Json
        if ($parse -eq 'openai') {
            $text = [string]$obj.choices[0].message.content
        } else {
            $text = [string]$obj.message.content
        }
        [pscustomobject]@{ ok = $true; text = $text }
    }
    catch {
        $msg = $_.Exception.Message
        try {
            if ($_.Exception -is [System.Net.WebException] -and $_.Exception.Response) {
                $es = $_.Exception.Response.GetResponseStream()
                $sr = New-Object System.IO.StreamReader($es, [System.Text.Encoding]::UTF8)
                $eb = $sr.ReadToEnd()
                if ($eb) { $msg = $msg + ' - ' + $eb.Substring(0, [Math]::Min(300, $eb.Length)) }
            }
        } catch { }
        [pscustomobject]@{ ok = $false; text = $msg }
    }
}

# --- Helpers --------------------------------------------------------------------
function Set-Status([string]$text, $brush) {
    $txtStatus.Text = $text
    $txtStatus.Foreground = $brush
}

function Add-HistPoint($list, [double]$val) {
    $list.Add($val)
    while ($list.Count -gt 60) { $list.RemoveAt(0) }
}

function Draw-Chart($canvas, $list, $stroke, $fill) {
    $canvas.Children.Clear()
    $w = $canvas.ActualWidth
    $h = $canvas.ActualHeight
    if ($w -lt 10 -or $h -lt 10 -or $list.Count -lt 2) { return }
    # dashed 50% reference line (Material gridline)
    $mid = New-Object System.Windows.Shapes.Line
    $mid.X1 = 0
    $mid.X2 = $w
    $mid.Y1 = $h / 2
    $mid.Y2 = $h / 2
    $mid.Stroke = $script:brushChartGrid
    $mid.StrokeThickness = 1
    $dash = New-Object Windows.Media.DoubleCollection
    $dash.Add(3)
    $mid.StrokeDashArray = $dash
    $canvas.Children.Add($mid)
    $n = 60
    $linePts = New-Object System.Windows.Media.PointCollection
    $fillPts = New-Object System.Windows.Media.PointCollection
    for ($i = 0; $i -lt $list.Count; $i++) {
        $x = $i / ($n - 1) * $w
        $y = $h - [math]::Min(100.0, $list[$i]) / 100.0 * $h
        $pt = New-Object Windows.Point($x, $y)
        $linePts.Add($pt)
        $fillPts.Add($pt)
    }
    $fillPts.Add((New-Object Windows.Point($linePts[$linePts.Count - 1].X, $h)))
    $fillPts.Add((New-Object Windows.Point($linePts[0].X, $h)))
    $polyFill = New-Object System.Windows.Shapes.Polygon
    $polyFill.Points = $fillPts
    $polyFill.Fill = $fill
    $canvas.Children.Add($polyFill)
    $poly = New-Object System.Windows.Shapes.Polyline
    $poly.Points = $linePts
    $poly.Stroke = $stroke
    $poly.StrokeThickness = 2
    $canvas.Children.Add($poly)
}

function Draw-AllCharts {
    Draw-Chart $chartCpu $script:cpuHist $brushCpuLine $brushCpuFill
    Draw-Chart $chartMem $script:memHist $brushMemLine $brushMemFill
}

function Apply-ProcFilter {
    $q = $txtProcSearch.Text
    if ($q) {
        $gridProc.ItemsSource = @($script:procSource | Where-Object { $_.name -like ('*' + $q + '*') })
    } else {
        $gridProc.ItemsSource = @($script:procSource)
    }
}

# --- Slow sections: events / services / startup --------------------------------
function Populate-Events {
    try {
        $ev = @(Get-WinEvent -FilterHashtable @{
            LogName   = 'System'
            Level     = 1, 2, 3
            StartTime = (Get-Date).AddHours(-24)
        } -MaxEvents 150 -ErrorAction Stop)
        $rows = @($ev | ForEach-Object {
            $msg = ($_.Message -replace "\r?\n", ' ')
            if ($msg -and $msg.Length -gt 140) { $msg = $msg.Substring(0, 140) + '...' }
            [pscustomobject]@{
                time   = $_.TimeCreated.ToString('MM-dd HH:mm')
                level  = $_.LevelDisplayName
                source = $_.ProviderName
                id     = $_.Id
                msg    = $msg
            }
        })
        $gridEvents.ItemsSource = $rows
        $script:eventRows = $rows
    }
    catch {
        $gridEvents.ItemsSource = @()
        $script:eventRows = @()
    }
}

function Populate-Services {
    try {
        $svcs = @(Get-Service | ForEach-Object {
            [pscustomobject]@{
                name    = $_.Name
                display = $_.DisplayName
                status  = [string]$_.Status
                start   = [string]$_.StartType
            }
        })
        if ($chkSvcRunning.IsChecked) {
            $svcs = @($svcs | Where-Object { $_.status -eq 'Running' })
        }
        $gridServices.ItemsSource = @($svcs | Sort-Object @{ E = { if ($_.status -eq 'Running') { 0 } else { 1 } } }, display)
    }
    catch {
        $gridServices.ItemsSource = @()
    }
}

function Populate-Startup {
    $rows = @()
    $runKeys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    )
    foreach ($key in $runKeys) {
        $props = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
        if ($props) {
            $props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object {
                $loc = $key -replace 'HKLM:', 'HKEY_LOCAL_MACHINE\'
                $loc = $loc -replace 'HKCU:', 'HKEY_CURRENT_USER\'
                $rows += [pscustomobject]@{ name = $_.Name; command = $_.Value; location = $loc }
            }
        }
    }
    foreach ($folder in @([Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('CommonStartup'))) {
        Get-ChildItem -Path $folder -ErrorAction SilentlyContinue | ForEach-Object {
            $rows += [pscustomobject]@{ name = $_.BaseName; command = $_.FullName; location = 'Startup folder' }
        }
    }
    $gridStartup.ItemsSource = @($rows)
}

# --- Hardware health ------------------------------------------------------------
function Update-Health {
    $script:lastHealth = Get-Date
    $info = @()
    $warnings = @()

    # Storage devices (SMART health via Storage module)
    try {
        $disks = @(Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
            [pscustomobject]@{
                device = $_.DeviceId
                model  = $_.FriendlyName
                media  = [string]$_.MediaType
                health = [string]$_.HealthStatus
                status = [string]$_.OperationalStatus
            }
        })
        $gridHealthDisks.ItemsSource = $disks
        foreach ($d in $disks) {
            if ($d.health -ne 'Healthy') {
                $warnings += ('Storage: ' + $d.model + ' health = ' + $d.health)
            }
        }
        if ($disks.Count -eq 0) { $info += 'Storage: no physical disk information available' }
    }
    catch {
        $gridHealthDisks.ItemsSource = @()
        $info += 'Storage: unavailable'
    }

    # Battery
    try {
        $bat = Get-CimInstance Win32_Battery -ErrorAction Stop | Select-Object -First 1
        if ($bat) {
            $statusMap = @{ 1 = 'Discharging'; 2 = 'On AC'; 3 = 'Fully charged'; 4 = 'Low';
                            5 = 'Critical'; 6 = 'Charging'; 7 = 'Charging high'; 8 = 'Charging low';
                            9 = 'Charging critical'; 10 = 'Undefined'; 11 = 'Partially charged' }
            $statusText = if ($statusMap.ContainsKey([int]$bat.BatteryStatus)) { $statusMap[[int]$bat.BatteryStatus] } else { 'Unknown' }
            $info += ('Battery: ' + $bat.EstimatedChargeRemaining + '% - ' + $statusText)
            if ([int]$bat.BatteryStatus -eq 5) { $warnings += 'Battery: critical level' }
        }
        else {
            $info += 'Battery: none detected (desktop / laptop without battery)'
        }
    }
    catch {
        $info += 'Battery: query failed'
    }

    # Thermal zones (CPU temperature, tenths of Kelvin)
    try {
        $zones = @(Get-CimInstance -Namespace root\WMI -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
        $temps = @($zones |
            ForEach-Object { [math]::Round($_.CurrentTemperature / 10.0 - 273.15, 1) } |
            Where-Object { $_ -gt 5 -and $_ -lt 120 })
        if ($temps.Count -gt 0) {
            $maxT = ($temps | Measure-Object -Maximum).Maximum
            $avgT = [math]::Round(($temps | Measure-Object -Average).Average, 1)
            $info += ('CPU temperature: ' + $avgT + ' C (max ' + $maxT + ' C over ' + $temps.Count + ' zones)')
            if ($maxT -gt 85) { $warnings += ('Temperature: max ' + $maxT + ' C') }
        }
        else {
            $info += 'CPU temperature: sensor not exposed by firmware'
        }
    }
    catch {
        $info += 'CPU temperature: unavailable'
    }

    # WHEA hardware error events (last 30 days)
    try {
        $whea = @(Get-WinEvent -FilterHashtable @{
            LogName      = 'System'
            ProviderName = 'Microsoft-Windows-WHEA-Logger'
            StartTime    = (Get-Date).AddDays(-30)
        } -ErrorAction Stop)
        $info += ('WHEA hardware errors (30 days): ' + $whea.Count)
        if ($whea.Count -gt 0) {
            $warnings += ('WHEA: ' + $whea.Count + ' hardware error events in the last 30 days')
        }
    }
    catch {
        $info += 'WHEA hardware errors (30 days): 0'
    }

    # TPM
    try {
        $tpm = Get-Tpm -ErrorAction Stop
        $present = if ($null -ne $tpm.TpmPresent) { $tpm.TpmPresent } else { 'n/a' }
        $ready   = if ($null -ne $tpm.TpmReady)   { $tpm.TpmReady }   else { 'n/a' }
        $info += ('TPM: present = ' + $present + ', ready = ' + $ready)
    }
    catch {
        $info += 'TPM: unavailable (may require admin rights)'
    }

    # BIOS / board / CPU model
    try {
        $bios  = Get-CimInstance Win32_BIOS -ErrorAction Stop
        $board = Get-CimInstance Win32_BaseBoard -ErrorAction Stop
        $cpu   = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $biosDate = 'n/a'
        try {
            if ($bios.ReleaseDate -is [string]) {
                $biosDate = [System.Management.ManagementDateTimeConverter]::ToDateTime($bios.ReleaseDate).ToString('yyyy-MM-dd')
            }
            elseif ($bios.ReleaseDate -is [DateTime]) {
                $biosDate = $bios.ReleaseDate.ToString('yyyy-MM-dd')
            }
        }
        catch { $biosDate = 'n/a' }
        $info += ('CPU: ' + $cpu.Name.Trim())
        $info += ('Board: ' + $board.Manufacturer + ' ' + $board.Product)
        $info += ('BIOS: ' + $bios.SMBIOSBIOSVersion + ' (' + $biosDate + ')')
    }
    catch {
        $info += 'Firmware info: unavailable'
    }

    # Verdict banner
    if ($warnings.Count -eq 0) {
        $healthBanner.Background = $brushBannerOk
        $txtHealthVerdict.Foreground = $brushOk
        $txtHealthVerdict.Text = 'ALL HARDWARE CHECKS PASSED'
        $txtHealthBrief.Foreground = $brushOk
        $txtHealthBrief.Text = 'All hardware checks passed. No storage, thermal, or firmware warnings.'
    }
    else {
        $healthBanner.Background = $brushBannerWarn
        $txtHealthVerdict.Foreground = $brushWarnY
        $txtHealthVerdict.Text = ($warnings.Count.ToString() + ' WARNING(S) DETECTED')
        $txtHealthBrief.Foreground = $brushWarnY
        $txtHealthBrief.Text = ($warnings[0])
    }

    # Info text: warnings first, then details
    $lines = @()
    if ($warnings.Count -gt 0) { $lines += ($warnings | ForEach-Object { '! ' + $_ }) }
    $lines += $info
    $txtHealthInfo.Text = ($lines -join "`n")

    # Cache for AI chat context
    $script:healthInfo = $info
    $script:healthWarnings = $warnings
}

# --- AI chat (registered endpoints) --------------------------------------------
function Set-ChatStatus([string]$text) {
    $txtChatStatus.Text = $text
}

# Lightweight markdown -> WPF rendering for chat bubbles
function Add-MdInlineRuns([System.Windows.Controls.TextBlock]$tb, [string]$text, [System.Windows.Media.Brush]$fg) {
    # inline markdown: **bold**, *italic*, `code`
    $pattern = '\*\*(.+?)\*\*|\`(.+?)\`|\*([^*]+)\*'
    $tb.Inlines.Clear()
    $pos = 0
    foreach ($m in [regex]::Matches($text, $pattern)) {
        if ($m.Index -gt $pos) {
            $r = New-Object Windows.Documents.Run ([string]$text.Substring($pos, $m.Index - $pos))
            $r.Foreground = $fg
            $tb.Inlines.Add($r) | Out-Null
        }
        if ($m.Groups[1].Success) {
            $r = New-Object Windows.Documents.Run ([string]$m.Groups[1].Value)
            $r.FontWeight = [System.Windows.FontWeights]::Bold
            $r.Foreground = $fg
            $tb.Inlines.Add($r) | Out-Null
        }
        elseif ($m.Groups[2].Success) {
            $r = New-Object Windows.Documents.Run ([string]$m.Groups[2].Value)
            $r.FontFamily = New-Object Windows.Media.FontFamily ("Consolas, Courier New")
            $r.FontSize = 12
            $r.Background = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromArgb(40, 128, 128, 128))
            $r.Foreground = $fg
            $tb.Inlines.Add($r) | Out-Null
        }
        elseif ($m.Groups[3].Success) {
            $r = New-Object Windows.Documents.Run ([string]$m.Groups[3].Value)
            $r.FontStyle = [System.Windows.FontStyles]::Italic
            $r.Foreground = $fg
            $tb.Inlines.Add($r) | Out-Null
        }
        $pos = $m.Index + $m.Length
    }
    if ($pos -lt $text.Length) {
        $r = New-Object Windows.Documents.Run ([string]$text.Substring($pos))
        $r.Foreground = $fg
        $tb.Inlines.Add($r)
    }
}

function New-ChatTextBlock {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.TextWrapping = [System.Windows.TextWrapping]::Wrap
    $tb.FontSize = 13
    return ,[Windows.Controls.TextBlock]$tb
}

function New-ChatBubble([string]$role, [string]$text) {
    $host2 = New-Object Windows.Controls.StackPanel
    $fg = $window.TryFindResource("Brush.Text")
    if ($role -eq 'user') { $fg = $window.TryFindResource("Brush.White") }
    if ($role -eq 'error') { $fg = $window.TryFindResource("Brush.ChatErrText") }
    if ($role -eq 'sys') { $fg = $window.TryFindResource("Brush.TextMuted") }
    $lines = [string]$text -split "`n"
    $inCode = $false
    $codeText = New-Object System.Text.StringBuilder
    foreach ($line in $lines) {
        if ($line.TrimStart().StartsWith('```')) {
            if ($inCode) {
                # close code block
                $cb = New-Object Windows.Controls.Border
                $cb.CornerRadius = New-Object Windows.CornerRadius 6
                $cb.Background = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromArgb(45, 128, 128, 128))
                $cb.Padding = New-Object Windows.Thickness 10, 6, 10, 6
                $cb.Margin = New-Object Windows.Thickness 0, 4, 0, 4
                $ctb = New-ChatTextBlock
                $ctb.FontFamily = New-Object Windows.Media.FontFamily ("Consolas, Courier New")
                $ctb.FontSize = 12
                $ctb.Text = [string]$codeText.ToString()
                $ctb.Foreground = $fg
                $cb.Child = $ctb
                $host2.Children.Add($cb) | Out-Null
                $codeText.Clear() | Out-Null
                $inCode = $false
            } else {
                $inCode = $true
            }
            continue
        }
        if ($inCode) { [void]$codeText.AppendLine($line); continue }
        $tb = New-ChatTextBlock
        $trim = $line.TrimStart()
        if ($trim -match '^(#{1,3})\s+(.*)') {
            $level = $matches[1].Length
            $tb.FontSize = switch ($level) { 1 { 16 } 2 { 15 } default { 14 } }
            $tb.FontWeight = [System.Windows.FontWeights]::Bold
            Add-MdInlineRuns $tb ([string]$matches[2]) $fg
            $tb.Margin = New-Object Windows.Thickness 0, 6, 0, 2
        }
        elseif ($trim -match '^[-*]\s+(.*)') {
            $tb.Text = ""
            $bullet = New-Object Windows.Documents.Run ([string]("  -  "))
            $bullet.Foreground = $fg
            $tb.Inlines.Add($bullet)
            Add-MdInlineRuns $tb ([string]$matches[1]) $fg
        }
        elseif ($trim -match '^\d+\.\s+(.*)') {
            $tb.Text = ""
            $num = New-Object Windows.Documents.Run ([string]($matches[0].Split(".")[0] + ".  "))
            $num.Foreground = $fg
            $tb.Inlines.Add($num)
            Add-MdInlineRuns $tb ([string]$matches[1]) $fg
        }
        elseif ($trim -eq "") {
            $tb.Text = ""
            $tb.Margin = New-Object Windows.Thickness 0, 3, 0, 3
        }
        else {
            Add-MdInlineRuns $tb $line $fg
        }
        $host2.Children.Add($tb) | Out-Null
    }
    if ($inCode -and $codeText.Length -gt 0) {
        $cb = New-Object Windows.Controls.Border
        $cb.CornerRadius = New-Object Windows.CornerRadius 6
        $cb.Background = New-Object Windows.Media.SolidColorBrush ([Windows.Media.Color]::FromArgb(45, 128, 128, 128))
        $cb.Padding = New-Object Windows.Thickness 10, 6, 10, 6
        $cb.Margin = New-Object Windows.Thickness 0, 4, 0, 4
        $ctb = New-ChatTextBlock
        $ctb.FontFamily = New-Object Windows.Media.FontFamily ("Consolas, Courier New")
        $ctb.FontSize = 12
        $ctb.Text = [string]$codeText.ToString()
        $ctb.Foreground = $fg
        $cb.Child = $ctb
        $host2.Children.Add($cb) | Out-Null
    }

    $bubble = New-Object Windows.Controls.Border
    $radius = if ($role -eq 'user') { New-Object Windows.CornerRadius 20, 20, 4, 20 } else { New-Object Windows.CornerRadius 20, 20, 20, 4 }
    $bubble.CornerRadius = $radius
    $bubble.Padding = New-Object Windows.Thickness 14, 9, 14, 9
    $bubble.Margin = New-Object Windows.Thickness 0, 4, 0, 4
    $bubble.MaxWidth = 820
    $bubble.Child = $host2
    $bubble.HorizontalAlignment = if ($role -eq 'user') { [System.Windows.HorizontalAlignment]::Right } else { [System.Windows.HorizontalAlignment]::Left }
    $bubble.Background = switch ($role) {
        'user'  { $window.TryFindResource("Brush.ChatBubbleUser") }
        'error' { $window.TryFindResource("Brush.ChatBubbleErr") }
        'sys'   { $window.TryFindResource("Brush.ChatBubbleSys") }
        default { $window.TryFindResource("Brush.ChatBubbleAi") }
    }
    return ,[Windows.Controls.Border]$bubble
}

function Refresh-Chat {
    # NB: @($script:chat) crashes PS 5.1's dynamic binder here; rebuild UI manually
    $chatList.Children.Clear()
    foreach ($msg in $script:chat) {
        $bubble = New-ChatBubble ([string]$msg.Role) ([string]$msg.Text)
        $chatList.Children.Add([System.Windows.UIElement]$bubble)
    }
    $chatScroll.UpdateLayout()
    $chatScroll.ScrollToEnd()
}

function Add-ChatBubble([string]$role, [string]$text) {
    $script:chat.Add([pscustomobject]@{
        Text  = $text
        Role  = $role
    })
    Refresh-Chat
}

function Populate-Models {
    # Local Ollama is intentionally not used as a backend; only the endpoints
    # registered in ai-endpoints.json are offered.
    $choices = New-Object 'System.Collections.Generic.List[object]'
    foreach ($e in $script:endpoints) {
        $choices.Add([pscustomobject]@{
            label = $e.name + ': ' + $e.model
            type = [string]$e.type
            baseUrl = [string]$e.baseUrl
            model = [string]$e.model
            keyEnc = [string]$e.keyEnc
        })
    }
    if ($choices.Count -gt 0) {
        $cmbModel.ItemsSource = $choices.ToArray()
        # NB: DisplayMemberPath does not generate SelectionBoxItemTemplate under
        # a custom ComboBox template -> the selection box would show '@{label=...}'.
        # An explicit ItemTemplate works for both the popup and the selection box.
        $itemTmpl = [Windows.Markup.XamlReader]::Parse(@'
<DataTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
  <TextBlock Text="{Binding label}"/>
</DataTemplate>
'@)
        $cmbModel.ItemTemplate = $itemTmpl
        $cmbModel.SelectedIndex = 0
    } else {
        $cmbModel.ItemsSource = $null
        Set-ChatStatus 'No AI backend available - register an endpoint'
    }
}

function Get-ChatContext {
    $d = $script:lastData
    if (-not $d) { return 'No snapshot available yet.' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('Host: ' + $d.computer.name + ' | user ' + $d.computer.user + ' | ' + $d.computer.os + ' | uptime ' + $d.computer.uptime)
    [void]$sb.AppendLine('CPU: ' + $d.cpu.cores + ' cores, load ' + $d.cpu.loadPercent + '%')
    [void]$sb.AppendLine('Memory: ' + $d.memory.totalGB + ' GB total, ' + $d.memory.availableGB + ' GB free, ' + $d.memory.usedPercent + '% used')
    $diskParts = @($d.disks | ForEach-Object { $_.name + ' ' + [math]::Round((1 - $_.freeGB / $_.totalGB) * 100) + '% used (' + $_.freeGB + ' GB free of ' + $_.totalGB + ' GB)' })
    [void]$sb.AppendLine('Disks: ' + ($diskParts -join '; '))
    $cpuProcs = @($d.processCpu | Select-Object -First 5 | ForEach-Object { $_.name + ' ' + $_.cpuPercent + '% cpu, ' + $_.memoryMB + ' MB' })
    [void]$sb.AppendLine('Top CPU processes: ' + ($cpuProcs -join '; '))
    $memProcs = @($d.topProcesses | Select-Object -First 5 | ForEach-Object { $_.name + ' ' + $_.memoryMB + ' MB' })
    [void]$sb.AppendLine('Top memory processes: ' + ($memProcs -join '; '))
    $netParts = @($d.network | ForEach-Object { $_.name + ' ' + $_.speedMbps + ' Mbps ' + ($_.ipv4 -join ',') })
    [void]$sb.AppendLine('Network: ' + ($netParts -join '; '))
    if ($script:healthWarnings.Count -gt 0) {
        [void]$sb.AppendLine('Health warnings: ' + ($script:healthWarnings -join '; '))
    } else {
        [void]$sb.AppendLine('Health: all checks passed')
    }
    [void]$sb.AppendLine('Health facts: ' + ($script:healthInfo -join ' | '))
    $ev = @($script:eventRows | Select-Object -First 5 | ForEach-Object { $_.time + ' ' + $_.level + ' ' + $_.source + ' #' + $_.id + ' ' + $_.msg })
    if ($ev.Count -gt 0) { [void]$sb.AppendLine('Recent system log entries (24h): ' + ($ev -join ' || ')) }
    return $sb.ToString()
}

function Send-Chat {
    if ($script:chatJob) { return }
    $q = $txtChatInput.Text.Trim()
    if (-not $q) { return }
    $choice = $cmbModel.SelectedItem
    if (-not $choice) {
        Add-ChatBubble 'error' 'No model selected. Register an endpoint in Endpoints...'
        return
    }
    $txtChatInput.Text = ''
    Add-ChatBubble 'user' $q
    $script:chatPendingIdx = $script:chat.Count
    Add-ChatBubble 'sys' 'Thinking...'

    $prompt = "You are an assistant embedded in a Windows System Monitor. Answer the user's question about THIS machine using only the snapshot below. If the snapshot lacks the answer, say what is missing. Be concise. Reply in the same language the user writes in." + "`n`nSNAPSHOT:`n" + (Get-ChatContext)

    # Conversation history: include the last 8 user/assistant turns so the model
    # keeps context across questions (sys/error/thinking bubbles are excluded)
    $history = New-Object 'System.Collections.Generic.List[object]'
    foreach ($msg in $script:chat) {
        if ($msg.Role -eq 'user') { $history.Add(@{ role = 'user'; content = [string]$msg.Text }) }
        elseif ($msg.Role -eq 'ai') { $history.Add(@{ role = 'assistant'; content = [string]$msg.Text }) }
    }
    while ($history.Count -gt 8) { $history.RemoveAt(0) }

    $messages = New-Object 'System.Collections.Generic.List[object]'
    $messages.Add(@{ role = 'system'; content = $prompt })
    foreach ($h in $history) { $messages.Add($h) }

    $body = @{
        model    = $choice.model
        messages = $messages.ToArray()
        stream   = $false
    } | ConvertTo-Json -Depth 6

    $headers = $null
    if ($choice.type -eq 'openai') {
        $uri = $choice.baseUrl.TrimEnd('/') + '/chat/completions'
        $key = Get-PlainKey $choice.keyEnc
        if ($key) { $headers = @{ Authorization = 'Bearer ' + $key } }
        $parse = 'openai'
    }
    else {
        $uri = $choice.baseUrl.TrimEnd('/') + '/api/chat'
        $parse = 'ollama'
    }

    Set-ChatStatus 'Thinking...'
    $btnChatSend.IsEnabled = $false
    $script:chatJob = Start-Job -ScriptBlock $script:chatJobScript -ArgumentList $uri, $headers, $body, $parse
}

# --- Endpoint settings dialog --------------------------------------------------
$dlgXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI Endpoints" Height="500" Width="620" Background="{DynamicResource Brush.WindowBg}"
        WindowStartupLocation="CenterScreen" FontFamily="Roboto, Segoe UI" FontSize="14">
  <Window.Resources>
    <Style x:Key="AccentButton" TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource Brush.Primary}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.OnPrimary}"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="20,8"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="20" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.PrimaryHover}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="DangerButton" TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource Brush.Danger}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.DangerText}"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="20,8"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="20" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.DangerHover}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="TonalButton" TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource Brush.ButtonTonal}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="20,8"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="20" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="FieldLabel" TargetType="TextBlock">
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.TextMuted}"/>
      <Setter Property="Margin" Value="0,0,0,5"/>
    </Style>
    <Style x:Key="DarkInput" TargetType="TextBox">
      <Setter Property="Background" Value="{DynamicResource Brush.InputBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="12,9"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="10">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocusWithin" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="DarkPassword" TargetType="PasswordBox">
      <Setter Property="Background" Value="{DynamicResource Brush.InputBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="12,9"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="PasswordBox">
            <Border x:Name="bd" Background="{TemplateBinding Background}" CornerRadius="10">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocusWithin" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton Focusable="False" ClickMode="Press"
                            IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="bd" Background="{DynamicResource Brush.InputBg}" CornerRadius="10"/>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True">
                        <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
                      </Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter Content="{TemplateBinding SelectionBoxItem}"
                                ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"
                                Margin="12,8,34,8" VerticalAlignment="Center" IsHitTestVisible="False"/>
              <Path Data="M0,0 L4,4 L8,0" Stroke="{DynamicResource Brush.TextMuted}" StrokeThickness="1.5"
                    HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,12,0"
                    IsHitTestVisible="False"/>
              <Popup IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom"
                     AllowsTransparency="True" PopupAnimation="Fade">
                <Border Background="{DynamicResource Brush.Elevated}" BorderBrush="{DynamicResource Brush.Outline}" BorderThickness="1"
                        CornerRadius="10" Margin="0,4,0,0"
                        MinWidth="{TemplateBinding ActualWidth}" MaxHeight="220">
                  <ScrollViewer VerticalScrollBarVisibility="Auto">
                    <ItemsPresenter/>
                  </ScrollViewer>
                </Border>
              </Popup>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="{DynamicResource Brush.Text}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="bd" Background="Transparent" CornerRadius="8" Margin="4,2" Padding="12,8">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsHighlighted" Value="True">
                <Setter TargetName="bd" Property="Background" Value="{DynamicResource Brush.InputBgHover}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <StackPanel Margin="20">
    <TextBlock Text="AI ENDPOINTS" FontSize="15" FontWeight="Medium" Foreground="{DynamicResource Brush.Text}" Margin="0,0,0,4"/>
    <TextBlock Text="Register OpenAI-compatible or Ollama endpoints" FontSize="12" Foreground="{DynamicResource Brush.TextMuted}" Margin="0,0,0,14"/>
    <TextBlock Text="SAVED ENDPOINTS" Style="{StaticResource FieldLabel}"/>
    <ComboBox x:Name="cboExisting" Margin="0,0,0,14"/>
    <TextBlock Text="NAME" Style="{StaticResource FieldLabel}"/>
    <TextBox x:Name="txtDName" Style="{StaticResource DarkInput}" Margin="0,0,0,12"/>
    <TextBlock Text="TYPE" Style="{StaticResource FieldLabel}"/>
    <ComboBox x:Name="cboType" Margin="0,0,0,12"/>
    <TextBlock Text="BASE URL" Style="{StaticResource FieldLabel}"/>
    <TextBox x:Name="txtDUrl" Style="{StaticResource DarkInput}" Margin="0,0,0,12"/>
    <TextBlock Text="MODEL" Style="{StaticResource FieldLabel}"/>
    <TextBox x:Name="txtDModel" Style="{StaticResource DarkInput}" Margin="0,0,0,12"/>
    <TextBlock Text="API KEY (STORED DPAPI-ENCRYPTED FOR THIS WINDOWS USER)" Style="{StaticResource FieldLabel}"/>
    <PasswordBox x:Name="pbKey" Style="{StaticResource DarkPassword}" Margin="0,0,0,18"/>
    <StackPanel Orientation="Horizontal">
      <Button x:Name="btnDSave" Content="Save" Style="{StaticResource AccentButton}" Margin="0,0,8,0"/>
      <Button x:Name="btnDDelete" Content="Delete" Style="{StaticResource DangerButton}" Margin="0,0,8,0"/>
      <Button x:Name="btnDClose" Content="Close" Style="{StaticResource TonalButton}"/>
      <TextBlock x:Name="txtDStatus" VerticalAlignment="Center" Margin="14,0,0,0" Foreground="{DynamicResource Brush.SuccessText}" FontSize="13"/>
    </StackPanel>
  </StackPanel>
</Window>
'@

$dlg = [Windows.Markup.XamlReader]::Parse($dlgXaml)
$dlgExisting = $dlg.FindName('cboExisting')
$dlgType     = $dlg.FindName('cboType')
$txtDName    = $dlg.FindName('txtDName')
$txtDUrl     = $dlg.FindName('txtDUrl')
$txtDModel   = $dlg.FindName('txtDModel')
$pbKey       = $dlg.FindName('pbKey')
$btnDSave    = $dlg.FindName('btnDSave')
$btnDDelete  = $dlg.FindName('btnDDelete')
$btnDClose   = $dlg.FindName('btnDClose')
$txtDStatus  = $dlg.FindName('txtDStatus')

$dlgType.ItemsSource = @('ollama', 'openai')

function Wire-EndpointDialog {
    $dlgExisting.Add_SelectionChanged({
        $sel = $dlgExisting.SelectedItem
        if ($sel) {
            $txtDName.Text = $sel.name
            $dlgType.SelectedItem = [string]$sel.type
            $txtDUrl.Text = $sel.baseUrl
            $txtDModel.Text = $sel.model
            $pbKey.Password = Get-PlainKey $sel.keyEnc
        }
    })

    $btnDSave.Add_Click({
    $name = $txtDName.Text.Trim()
    if (-not $name) { Show-DlgStatus 'Name is required' $false; return }
    $type = $dlgType.SelectedItem
    if (-not $type) { Show-DlgStatus 'Type is required' $false; return }
    $url = $txtDUrl.Text.Trim()
    if (-not $url) { Show-DlgStatus 'Base URL is required' $false; return }
    $mdl = $txtDModel.Text.Trim()
    if (-not $mdl) { Show-DlgStatus 'Model is required' $false; return }

    $keyEnc = ''
    if ($pbKey.Password) {
        $keyEnc = Protect-Key $pbKey.Password
    }
    else {
        $prev = $script:endpoints | Where-Object { $_.name -eq $name } | Select-Object -First 1
        if ($prev) { $keyEnc = [string]$prev.keyEnc }
    }

    $kept = @($script:endpoints | Where-Object { $_.name -ne $name })
    $kept += [pscustomobject]@{ name = $name; type = $type; baseUrl = $url; model = $mdl; keyEnc = $keyEnc }
    $script:endpoints = $kept
    Save-Endpoints
    Populate-EndpointList
    Populate-Models
    Show-DlgStatus 'Saved'
    })

    $btnDDelete.Add_Click({
    $sel = $dlgExisting.SelectedItem
    if (-not $sel) { Show-DlgStatus 'Select an endpoint to delete' $false; return }
    $script:endpoints = @($script:endpoints | Where-Object { $_.name -ne $sel.name })
    Save-Endpoints
    Populate-EndpointList
    Populate-Models
    $txtDName.Text = ''; $txtDUrl.Text = ''; $txtDModel.Text = ''; $pbKey.Password = ''
    Show-DlgStatus 'Deleted'
    })

    $btnDClose.Add_Click({ $dlg.Close() })
}

function Show-DlgStatus([string]$msg, [bool]$ok = $true) {
    $txtDStatus.Text = $msg
    $txtDStatus.Foreground = if ($ok) { $brushOk } else { $brushErr }
}

function Populate-EndpointList {
    $list = New-Object 'System.Collections.Generic.List[object]'
    foreach ($e in $script:endpoints) { $list.Add($e) }
    $dlgExisting.ItemsSource = $list.ToArray()
    $dlgItemTmpl = [Windows.Markup.XamlReader]::Parse(@'
<DataTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">
  <TextBlock Text="{Binding name}"/>
</DataTemplate>
'@)
    $dlgExisting.ItemTemplate = $dlgItemTmpl
}

# --- Main data refresh ------------------------------------------------------------
function Update-Data {
    try {
        $json = & $exe | Out-String
        $data = $json | ConvertFrom-Json
        $script:lastData = $data

        # Computer card
        if ($script:demo) {
            $txtCompName.Text = 'DESKTOP-VISUAL01'
            $txtCompOs.Text   = 'Microsoft Windows 11 Pro'
            $txtCompUser.Text = 'User: DEMO\DemoUser'
            $txtUptime.Text   = 'Uptime: 1.02:33:11'
        }
        else {
            $txtCompName.Text = $data.computer.name
            $txtCompOs.Text   = $data.computer.os
            $txtCompUser.Text = 'User: ' + $data.computer.user
            $txtUptime.Text   = 'Uptime: ' + $data.computer.uptime
        }

        # CPU card
        $load = [double]$data.cpu.loadPercent
        if ($load -lt 0) {
            $txtCpuPct.Text = 'n/a'
            $barCpu.Value = 0
        } else {
            $txtCpuPct.Text = ('{0:0.#}%' -f $load)
            $barCpu.Value = [Math]::Min(100.0, $load)
            $barCpu.Foreground =
                if ($load -ge 90) { $brushErr }
                elseif ($load -ge 70) { $brushWarnY }
                else { $brushCpuLine }
            Add-HistPoint $script:cpuHist $load
        }
        $txtCpuCores.Text = [string]$data.cpu.cores + ' cores'

        # Memory card
        $memPct = [int]$data.memory.usedPercent
        $barMem.Value = $memPct
        $barMem.Foreground =
            if ($memPct -ge 90) { $brushErr }
            elseif ($memPct -ge 70) { $brushWarnY }
            else { $brushMemLine }
        $txtMemInfo.Text   = 'Used ' + $memPct + '%'
        $txtMemDetail.Text = ('{0} GB total / {1} GB free' -f $data.memory.totalGB, $data.memory.availableGB)
        Add-HistPoint $script:memHist $memPct

        # History charts
        Draw-AllCharts

        # Disks grid (with computed usage percent)
        $gridDisks.ItemsSource = @(
            $data.disks | ForEach-Object {
                [pscustomobject]@{
                    name    = $_.name
                    type    = $_.type
                    totalGB = $_.totalGB
                    freeGB  = $_.freeGB
                    usedPct = if ($_.totalGB -gt 0) { [math]::Round((1 - $_.freeGB / $_.totalGB) * 100) } else { 0 }
                }
            }
        )

        # Network grid (with live throughput from the engine)
        $rateMap = @{}
        foreach ($r in @($data.netRate)) { $rateMap[$r.name] = $r }
        $gridNet.ItemsSource = @(
            $data.network | ForEach-Object {
                $r = $rateMap[$_.name]
                [pscustomobject]@{
                    name      = $_.name
                    type      = $_.type
                    speedMbps = $_.speedMbps
                    recv      = if ($r) { $r.recvMBps } else { 0 }
                    send      = if ($r) { $r.sendMBps } else { 0 }
                    ipv4      = ($_.ipv4 -join ', ')
                }
            }
        )

        # Processes grid (top by CPU, searchable)
        $script:procSource = @($data.processCpu)
        Apply-ProcFilter

        # Overview: top processes card
        $tp = @($data.processCpu | Select-Object -First 6 | ForEach-Object {
            $_.name + '   ' + $_.cpuPercent + '% cpu   ' + $_.memoryMB + ' MB'
        })
        $txtTopProcs.Text = if ($tp.Count -gt 0) { ($tp -join "`n") } else { 'No significant CPU activity.' }

        # Overview: disk mini card
        $dm = @($data.disks | ForEach-Object {
            $used = if ($_.totalGB -gt 0) { [math]::Round((1 - $_.freeGB / $_.totalGB) * 100) } else { 0 }
            $_.name + '  ' + $used + '% used   ' + $_.freeGB + ' GB free'
        })
        $txtDiskMini.Text = if ($dm.Count -gt 0) { ($dm -join "`n") } else { 'No disks detected.' }

        # Status chips
        $cpuState = if ($load -ge 90) { 2 } elseif ($load -ge 70) { 1 } else { 0 }
        $chipCpu.Background = if ($cpuState -eq 2) { $script:brushBannerWarn } else { $script:brushBannerOk }
        $chipCpuText.Text = switch ($cpuState) { 2 { 'High' } 1 { 'Elevated' } default { 'Normal' } }
        $chipCpuText.Foreground = switch ($cpuState) { 2 { $script:brushErr } 1 { $script:brushWarnY } default { $script:brushOk } }
        $memState = if ($memPct -ge 90) { 2 } elseif ($memPct -ge 70) { 1 } else { 0 }
        $chipMem.Background = if ($memState -eq 2) { $script:brushBannerWarn } else { $script:brushBannerOk }
        $chipMemText.Text = switch ($memState) { 2 { 'High' } 1 { 'Elevated' } default { 'Normal' } }
        $chipMemText.Foreground = switch ($memState) { 2 { $script:brushErr } 1 { $script:brushWarnY } default { $script:brushOk } }

        Check-Alerts

        # Disk IO totals (sum over physical disks)
        try {
            $rSum = 0.0; $wSum = 0.0
            foreach ($d in @($data.diskIo)) { $rSum += [double]$d.readMBps; $wSum += [double]$d.writeMBps }
            $txtDiskIo.Text = ('read ' + [math]::Round($rSum, 2) + ' MB/s    write ' + [math]::Round($wSum, 2) + ' MB/s')
        } catch { }

        # GPU card
        if ($null -ne $data.gpu) {
            $gpuLoad = [double]$data.gpu.utilizationPercent
            if ($gpuLoad -lt 0) {
                $txtGpuPct.Text = 'n/a'
                $barGpu.Value = 0
                $chipGpuText.Text = 'n/a'
                $chipGpuText.Foreground = $script:brushInfo
            } else {
                $txtGpuPct.Text = ('{0:0.#}%' -f $gpuLoad)
                $barGpu.Value = [Math]::Min(100.0, $gpuLoad)
                $barGpu.Foreground = if ($gpuLoad -ge 90) { $script:brushErr } elseif ($gpuLoad -ge 70) { $script:brushWarnY } else { $script:brushCpuLine }
                $chipGpuText.Text = switch ($gpuLoad) { { $_ -ge 90 } { 'High' } { $_ -ge 70 } { 'Elevated' } default { 'Normal' } }
                $chipGpuText.Foreground = if ($gpuLoad -ge 90) { $script:brushErr } elseif ($gpuLoad -ge 70) { $script:brushWarnY } else { $script:brushOk }
            }
        }

        # About tab
        $gpu = 'n/a'
        try {
            $g = Get-CimInstance Win32_VideoController -ErrorAction Stop | Select-Object -First 1
            if ($g) { $gpu = $g.Name + ' / driver ' + $g.DriverVersion; $txtGpuModel.Text = $g.Name }
        } catch { }
        $txtAbout.Text = @"
Generated   : $($data.generated)
OS          : $($data.computer.os)
Architecture: $($data.computer.architecture)
Runtime     : $($data.computer.dotnet)
CPU         : $($data.cpu.cores) cores, live load from Win32 sampling
GPU         : $gpu

Data engine : SysReport.exe (.NET 8 console app)
UI          : Windows Presentation Foundation (WPF)
Host        : Windows PowerShell $($PSVersionTable.PSVersion)
"@

        # Hardware health (throttled: at most once every 30 s)
        if (((Get-Date) - $script:lastHealth) -gt [TimeSpan]::FromSeconds(30)) {
            Update-Health
        }

        # Slow sections (throttled: at most once every 60 s)
        if (((Get-Date) - $script:lastSlow) -gt [TimeSpan]::FromSeconds(60)) {
            $script:lastSlow = Get-Date
            Populate-Events
            Populate-Services
            Populate-Startup
        }

        Set-Status ('Updated ' + (Get-Date -Format 'HH:mm:ss')) $brushOk
    }
    catch {
        Set-Status ('Error: ' + $_.Exception.Message) $brushErr
    }
}

# --- Alerts (CPU / memory thresholds, 5 min cooldown per metric) -------------
$script:lastAlert = @{}
$alertHideTimer = New-Object System.Windows.Threading.DispatcherTimer
$alertHideTimer.Interval = [TimeSpan]::FromSeconds(6)
$alertHideTimer.Add_Tick({
    $alertHideTimer.Stop()
    $alertToast.Visibility = [System.Windows.Visibility]::Collapsed
})

function Show-AlertToast([string]$msg) {
    $alertToastText.Text = $msg
    $alertToast.Visibility = [System.Windows.Visibility]::Visible
    $alertHideTimer.Stop()
    $alertHideTimer.Start()
}

function Check-Alerts {
    $now = Get-Date
    $limit = $now.AddMinutes(-5)
    $cpu = [double]($barCpu.Value)
    $mem = [double]($barMem.Value)
    if ($cpu -ge 90) {
        $last = $script:lastAlert['cpu']
        if (-not $last -or $last -lt $limit) {
            $script:lastAlert['cpu'] = $now
            Show-AlertToast ('CPU load is high: ' + [math]::Round($cpu) + '%')
        }
    }
    if ($mem -ge 90) {
        $last = $script:lastAlert['mem']
        if (-not $last -or $last -lt $limit) {
            $script:lastAlert['mem'] = $now
            Show-AlertToast ('Memory usage is high: ' + [math]::Round($mem) + '%')
        }
    }
}

# --- Page navigation (sidebar) ----------------------------------------------
$script:pages = @{
    'Overview'   = 'pageOverview'
    'Disks'      = 'pageDisks'
    'Network'    = 'pageNetwork'
    'Processes'  = 'pageProcesses'
    'Events'     = 'pageEvents'
    'Services'   = 'pageServices'
    'Startup'    = 'pageStartup'
    'Health'     = 'pageHealth'
    'AI Chat'    = 'pageChat'
    'About'      = 'pageAbout'
}
$script:navRadios = @{
    'Overview'   = $rbOverview
    'Disks'      = $rbDisks
    'Network'    = $rbNetwork
    'Processes'  = $rbProcesses
    'Events'     = $rbEvents
    'Services'   = $rbServices
    'Startup'    = $rbStartup
    'Health'     = $rbHealth
    'AI Chat'    = $rbChat
    'About'      = $rbAbout
}

function Show-Page([string]$name) {
    foreach ($k in $script:pages.Keys) {
        $pg = $window.FindName($script:pages[$k])
        $pg.Visibility = if ($k -eq $name) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    }
    $page = $window.FindName($script:pages[$name])
    $fade = New-Object Windows.Media.Animation.DoubleAnimation
    $fade.From = 0
    $fade.To = 1
    $fade.Duration = New-Object Windows.Duration ([TimeSpan]::FromMilliseconds(220))
    $page.BeginAnimation([Windows.UIElement]::OpacityProperty, $fade)
    if ($name -eq 'Overview') { Draw-AllCharts }
    if ($name -eq 'AI Chat') { Refresh-Chat }
}

foreach ($k in $script:navRadios.Keys) {
    $rb = $script:navRadios[$k]
    $pageName = $k
    $rb.Add_Checked({ Show-Page $pageName }.GetNewClosure())
}

# --- Event wiring ------------------------------------------------------------------
$clockTimer = New-Object System.Windows.Threading.DispatcherTimer
$clockTimer.Interval = [TimeSpan]::FromSeconds(1)
$clockTimer.Add_Tick({ $txtClock.Text = Get-Date -Format 'HH:mm:ss' })

$refreshTimer = New-Object System.Windows.Threading.DispatcherTimer
$refreshTimer.Interval = [TimeSpan]::FromSeconds(5)
$refreshTimer.Add_Tick({ if ($chkAuto.IsChecked) { Update-Data } })

$btnRefresh.Add_Click({ Update-Data })

$btnTheme.Add_Click({
    $next = if ($script:theme -eq 'Dark') { 'Light' } else { 'Dark' }
    Set-Theme $next
})

$btnNavToggle.Add_Click({ Toggle-Sidebar })

$cardTopProcs.Add_MouseLeftButtonUp({ Show-Page 'Processes' })
$cardDisks.Add_MouseLeftButtonUp({ Show-Page 'Disks' })
$cardHealth.Add_MouseLeftButtonUp({ Show-Page 'Health' })

$window.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::B -and
        ($e.KeyboardModifiers -band [System.Windows.Input.ModifierKeys]::Control)) {
        $e.Handled = $true
        Toggle-Sidebar
    }
})

$menuKillProc.Add_Click({
    $sel = $gridProc.SelectedItem
    if (-not $sel) { return }
    $pid2 = [int]$sel.pid
    $name = [string]$sel.name
    if ($name -in @('System', 'Idle', 'Wininit', 'Winlogon', 'csrss', 'services', 'lsass', 'smss', 'Memory Compression')) {
        Set-Status ('Refusing to end protected process: ' + $name) $script:brushErr
        return
    }
    $own = Get-Process -Id $pid -ErrorAction SilentlyContinue
    $res = [System.Windows.MessageBox]::Show(
        ("End process `"" + $name + "`" (PID " + $pid2 + ")?"),
        'Confirm', [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Warning)
    if ($res -ne [System.Windows.MessageBoxResult]::Yes) { return }
    try {
        Stop-Process -Id $pid2 -Force -ErrorAction Stop
        Set-Status ('Ended process ' + $name + ' (PID ' + $pid2 + ')') $script:brushOk
        Update-Data
    }
    catch {
        Set-Status ('Failed to end ' + $name + ': ' + $_.Exception.Message) $script:brushErr
    }
})

$btnNewChat.Add_Click({
    if ($script:chatJob) { return }   # don't clear mid-request
    $script:chat.Clear()
    Refresh-Chat
    Add-ChatBubble 'sys' 'Conversation cleared. Ask anything about this machine.'
})

$btnEndpoints.Add_Click({
    # recreate the dialog each time: a closed WPF Window cannot be shown again.
    # Controls are stored in script scope so Wire-EndpointDialog (and its event
    # handlers) can see them.
    $dlg = [Windows.Markup.XamlReader]::Parse($dlgXaml)
    $script:dlg          = $dlg
    $script:dlgExisting  = $dlg.FindName('cboExisting')
    $script:dlgType      = $dlg.FindName('cboType')
    $script:txtDName     = $dlg.FindName('txtDName')
    $script:txtDUrl      = $dlg.FindName('txtDUrl')
    $script:txtDModel    = $dlg.FindName('txtDModel')
    $script:pbKey        = $dlg.FindName('pbKey')
    $script:btnDSave     = $dlg.FindName('btnDSave')
    $script:btnDDelete   = $dlg.FindName('btnDDelete')
    $script:btnDClose    = $dlg.FindName('btnDClose')
    $script:txtDStatus   = $dlg.FindName('txtDStatus')
    $dlgType.ItemsSource = @('ollama', 'openai')
    Wire-EndpointDialog
    Populate-EndpointList
    $null = $dlg.ShowDialog()
})

$btnChatSend.Add_Click({ Send-Chat })

$txtChatInput.Add_KeyDown({
    param($sender, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Enter -and
        ($e.KeyboardModifiers -band [System.Windows.Input.ModifierKeys]::Shift) -eq 0) {
        $e.Handled = $true
        Send-Chat
    }
})

$chatPollTimer = New-Object System.Windows.Threading.DispatcherTimer
$chatPollTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$chatPollTimer.Add_Tick({
    if (-not $script:chatJob) { return }
    if ($script:chatJob.State -eq 'Completed') {
        $res = Receive-Job -Job $script:chatJob
        Remove-Job -Job $script:chatJob -Force
        $script:chatJob = $null
        if ($res -and $res.ok) {
            $script:chat[$script:chatPendingIdx].Text = [string]$res.text
            $script:chat[$script:chatPendingIdx].Role = 'ai'
        } else {
            $msg = if ($res) { $res.text } else { 'unknown error' }
            $script:chat[$script:chatPendingIdx].Text = $msg
            $script:chat[$script:chatPendingIdx].Role = 'error'
        }
        Refresh-Chat
        Set-ChatStatus ''
        $btnChatSend.IsEnabled = $true
        $script:chatPendingIdx = -1
    }
    elseif ($script:chatJob.State -eq 'Failed') {
        Remove-Job -Job $script:chatJob -Force
        $script:chatJob = $null
        $script:chat[$script:chatPendingIdx].Text = 'chat job failed'
        $script:chat[$script:chatPendingIdx].Role = 'error'
        Refresh-Chat
        Set-ChatStatus ''
        $btnChatSend.IsEnabled = $true
        $script:chatPendingIdx = -1
    }
})
$chatPollTimer.Start()

$txtProcSearch.Add_TextChanged({ Apply-ProcFilter })
$chkSvcRunning.Add_Click({ Populate-Services })

$btnExport.Add_Click({
    try {
        & (Join-Path $scriptDir 'Invoke-SysReport.ps1') -Html *> $null
        Set-Status 'HTML report exported' $brushInfo
    }
    catch {
        Set-Status ('Export failed: ' + $_.Exception.Message) $brushErr
    }
})

$window.Add_Loaded({ Draw-AllCharts })

# --- System tray -----------------------------------------------------------------
Add-Type -AssemblyName System.Windows.Forms
$script:tray = New-Object System.Windows.Forms.NotifyIcon
$script:tray.Text = 'SysReport'
$script:tray.Icon = [System.Drawing.SystemIcons]::Information
$script:tray.Visible = $true

$trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
$showItem = $trayMenu.Items.Add('Show SysReport')
$showItem.Add_Click({
    $window.Show()
    $window.WindowState = [System.Windows.WindowState]::Normal
    $window.Activate()
})
$exitItem = $trayMenu.Items.Add('Exit')
$exitItem.Add_Click({
    $script:tray.Visible = $false
    $window.Close()
})
$script:tray.ContextMenuStrip = $trayMenu
$script:tray.Add_DoubleClick({
    $window.Show()
    $window.WindowState = [System.Windows.WindowState]::Normal
    $window.Activate()
})

# minimize to tray instead of taskbar
$window.Add_StateChanged({
    if ($window.WindowState -eq [System.Windows.WindowState]::Minimized) {
        $window.Hide()
    }
})

# update tray tooltip with CPU/mem on each refresh (inside Update-Data the
# values are already set on bars; do it here via a light hook)
$trayUpdateTimer = New-Object System.Windows.Threading.DispatcherTimer
$trayUpdateTimer.Interval = [TimeSpan]::FromSeconds(5)
$trayUpdateTimer.Add_Tick({
    try {
        $script:tray.Text = ('SysReport - CPU ' + [int]$barCpu.Value + '% / Mem ' + [int]$barMem.Value + '%')
    } catch { }
})
$trayUpdateTimer.Start()

# cleanup on close
$window.Add_Closed({
    try { $script:tray.Visible = $false; $script:tray.Dispose() } catch { }
})

# --- Launch -------------------------------------------------------------------------
Set-Theme $script:theme
Set-Sidebar $script:sidebarShown
Populate-Models
Update-Data
if ($script:chat.Count -eq 0) {
    Add-ChatBubble 'sys' 'Ask anything about this machine: CPU, memory, disks, network, hardware health, or recent system events.'
}
$clockTimer.Start()
$refreshTimer.Start()
$null = $window.ShowDialog()
