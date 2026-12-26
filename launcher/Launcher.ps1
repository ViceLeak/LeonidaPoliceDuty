

# LPD AUTO CLOSE WATCHER

# LPD147-LAUNCHER
# LPD1411 - Silent Windows PowerShell child processes (no console allocation).
function Start-LPDSilentPowerShell([string]$scriptPath,[string]$extra='') {
    $psi=New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $psi.Arguments='-NoProfile -STA -ExecutionPolicy RemoteSigned -File "'+$scriptPath+'"'
    if($extra){$psi.Arguments+=' '+$extra}
    $psi.WorkingDirectory=$PSScriptRoot
    $psi.UseShellExecute=$false
    $psi.CreateNoWindow=$true
    $p=[System.Diagnostics.Process]::Start($psi)
    if($null -eq $p){throw 'Impossible de demarrer le processus LPD.'}
    $p.Dispose()
}
# LPD148 - Complete release updater. Restart before creating the watcher/UI.
try {
    $lpdChanged = & (Join-Path $PSScriptRoot 'Update-Release.ps1') -Auto
    if ($lpdChanged -eq $true) {
        Start-LPDSilentPowerShell -scriptPath $PSCommandPath
        return
    }
} catch { Write-Warning $_.Exception.Message }
$LPDWatcherPath = Join-Path $PSScriptRoot "Launcher-Watcher.ps1"

if (Test-Path $LPDWatcherPath) {
    Start-LPDSilentPowerShell -scriptPath $LPDWatcherPath -extra ("-LauncherPID "+$PID)
}

# END LPD AUTO CLOSE WATCHER

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

$ErrorActionPreference = "Stop"

$wallpaper = Join-Path $PSScriptRoot "Background.img"

if (-not (Test-Path $wallpaper)) {
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = "Selectionner votre image GTA VI"
    $dialog.Filter = "Images|*.jpg;*.jpeg;*.png;*.bmp"

    if ($dialog.ShowDialog() -ne "OK") {
        return
    }

    Copy-Item $dialog.FileName $wallpaper -Force
}

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        xmlns:shell="clr-namespace:System.Windows.Shell;assembly=PresentationFramework"
        Title="Leonida Police Duty"
        Width="1280"
        Height="760"
        MinWidth="960"
        MinHeight="600"
        WindowStartupLocation="CenterScreen"
        WindowStyle="None"
        ResizeMode="CanResize"
        Background="#101015"
        Foreground="White"
        FontFamily="Segoe UI">

    <shell:WindowChrome.WindowChrome>
        <shell:WindowChrome CaptionHeight="0"
                            ResizeBorderThickness="6"
                            GlassFrameThickness="0"
                            CornerRadius="0"/>
    </shell:WindowChrome.WindowChrome>

    <Window.Resources>

        <Style x:Key="IconButton" TargetType="Button">
            <Setter Property="Width" Value="44"/>
            <Setter Property="Height" Value="44"/>
            <Setter Property="Foreground" Value="White"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Surface"
                                Background="{TemplateBinding Background}"
                                CornerRadius="7">
                            <ContentPresenter
                                HorizontalAlignment="Center"
                                VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Surface"
                                        Property="Background"
                                        Value="#40FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Surface"
                                        Property="Background"
                                        Value="#65FFFFFF"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PlayButton" TargetType="Button">
            <Setter Property="Background" Value="White"/>
            <Setter Property="Foreground" Value="#11131A"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Surface"
                                Background="{TemplateBinding Background}"
                                CornerRadius="8">
                            <ContentPresenter
                                HorizontalAlignment="Center"
                                VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Surface"
                                        Property="Background"
                                        Value="#D8C6A4"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Surface"
                                        Property="Opacity"
                                        Value="0.75"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

    </Window.Resources>

    <Grid ClipToBounds="True">

        <!-- IMAGE GTA VI PLEIN ECRAN -->

        <Image x:Name="Wallpaper"
               Stretch="UniformToFill"
               RenderOptions.BitmapScalingMode="HighQuality"/>

        <!-- DEGRADE CINEMATIQUE -->

        <Rectangle IsHitTestVisible="False">
            <Rectangle.Fill>
                <LinearGradientBrush StartPoint="0,0"
                                     EndPoint="0,1">
                    <GradientStop Color="#B5000000" Offset="0"/>
                    <GradientStop Color="#08000000" Offset="0.25"/>
                    <GradientStop Color="#00000000" Offset="0.48"/>
                    <GradientStop Color="#80000000" Offset="0.75"/>
                    <GradientStop Color="#F5101015" Offset="1"/>
                </LinearGradientBrush>
            </Rectangle.Fill>
        </Rectangle>

        <!-- HEADER FLOTTANT -->

        <Grid x:Name="Header"
              Height="90"
              VerticalAlignment="Top"
              Background="Transparent"
              Margin="28,12,28,0">

            <!-- IDENTITE VICELAGON -->

            <StackPanel Orientation="Horizontal"
                        HorizontalAlignment="Left"
                        VerticalAlignment="Center">

                <Image x:Name="OfficialLogo" Width="65" Height="65" Stretch="Uniform"/>

                <StackPanel Margin="12,0,0,0"
                            VerticalAlignment="Center">
                    <TextBlock Text="VICELAGON"
                               FontSize="20"
                               FontWeight="Bold"/>
                    <TextBlock Text="GAMING COMMUNITY"
                               FontSize="9"
                               Foreground="#E2CBA2"/>
                </StackPanel>

            </StackPanel>

            <!-- CONTROLES WINDOWS VECTORIELS -->

            <Border HorizontalAlignment="Right"
                    VerticalAlignment="Center"
                    Background="#A51B1D25"
                    CornerRadius="9"
                    Padding="4">

                <StackPanel Orientation="Horizontal">

                    <Button x:Name="Minimize"
                            Style="{StaticResource IconButton}"
                            ToolTip="Reduire">
                        <Path Data="M2,8 L16,8"
                              Stroke="White"
                              StrokeThickness="1.7"
                              Width="18" Height="18"
                              Stretch="None"/>
                    </Button>

                    <Button x:Name="Maximize"
                            Style="{StaticResource IconButton}"
                            ToolTip="Agrandir / Restaurer">
                        <Path Data="M3,3 L15,3 L15,15 L3,15 Z"
                              Stroke="White"
                              StrokeThickness="1.7"
                              Width="18" Height="18"
                              Stretch="None"/>
                    </Button>

                    <Button x:Name="Close"
                            Style="{StaticResource IconButton}"
                            ToolTip="Fermer">
                        <Path Data="M3,3 L15,15 M15,3 L3,15"
                              Stroke="White"
                              StrokeThickness="1.7"
                              Width="18" Height="18"
                              Stretch="None"/>
                    </Button>

                </StackPanel>
            </Border>
        </Grid>

        <!-- IDENTITE PRINCIPALE -->

        <Viewbox VerticalAlignment="Bottom"
                 HorizontalAlignment="Center"
                 MaxWidth="900"
                 MaxHeight="270"
                 Margin="30,0,30,105"
                 Stretch="Uniform"
                 StretchDirection="DownOnly">

            <StackPanel Width="850">

                <TextBlock Text="S T A T E   O F   L E O N I D A"
                           FontSize="15"
                           FontWeight="SemiBold"
                           Foreground="#E2CBA2"
                           HorizontalAlignment="Center"/>

                <TextBlock Text="LEONIDA POLICE DUTY"
                           FontSize="62"
                           FontWeight="ExtraBold"
                           HorizontalAlignment="Center"
                           Margin="0,8,0,0">
                    <TextBlock.Effect>
                        <DropShadowEffect BlurRadius="22"
                                          ShadowDepth="2"
                                          Opacity="0.65"/>
                    </TextBlock.Effect>
                </TextBlock>

                <TextBlock Text="Votre histoire. Votre uniforme. Votre ville."
                           FontSize="18"
                           Foreground="#D9D9E0"
                           HorizontalAlignment="Center"
                           Margin="0,0,0,25"/>

                <Button x:Name="Play"
                        Style="{StaticResource PlayButton}"
                        Width="280"
                        Height="65"
                        HorizontalAlignment="Center">

                    <StackPanel Orientation="Horizontal">
                        <Path Data="M0,0 L14,9 L0,18 Z"
                              Fill="#11131A"
                              Width="15"
                              Height="18"
                              VerticalAlignment="Center"/>
                        <TextBlock Text="JOUER"
                                   FontSize="20"
                                   FontWeight="Bold"
                                   Margin="15,0,0,0"/>
                    </StackPanel>

                </Button>

                <TextBlock x:Name="ReleaseVersion" Text="COROQ EDITION  /  V1.4.11"
                           FontSize="11"
                           Foreground="#A7A9B3"
                           HorizontalAlignment="Center"
                           Margin="0,16,0,0"/>

            </StackPanel>
        </Viewbox>

        <!-- FOOTER MINIMALISTE -->

        <Grid Height="70"
              VerticalAlignment="Bottom"
              Margin="30,0,30,12">

            <StackPanel VerticalAlignment="Center"
                        HorizontalAlignment="Left">

                <TextBlock Text="BY VICELAGON"
                           FontSize="12"
                           FontWeight="SemiBold"
                           Foreground="#E2CBA2"/>

                <TextBlock Text="PROJET COMMUNAUTAIRE NON OFFICIEL"
                           FontSize="9"
                           Foreground="#81838E"
                           Margin="0,5,0,0"/>
            </StackPanel>

            <StackPanel Orientation="Horizontal"
                        HorizontalAlignment="Right"
                        VerticalAlignment="Center">

                <Button x:Name="Update"
                        Style="{StaticResource IconButton}"
                        Width="150"
                        Margin="0,0,8,0"
                        Background="#A51B1D25"
                        ToolTip="Mettre le mod a jour">
                    <TextBlock Text="MISE &#xC0; JOUR"
                               FontSize="13"
                               FontWeight="SemiBold"/>
                </Button>

                <Button x:Name="Settings"
                        Style="{StaticResource IconButton}"
                        ToolTip="Parametres">
                    <TextBlock Text="&#xE713;"
                               FontFamily="Segoe MDL2 Assets"
                               FontSize="20"/>
                </Button>

                <Button x:Name="Community"
                        Style="{StaticResource IconButton}"
                        ToolTip="Communaute ViceLagon">
                    <TextBlock Text="&#xE716;"
                               FontFamily="Segoe MDL2 Assets"
                               FontSize="20"/>
                </Button>

                <Button x:Name="ChangeWallpaper"
                        Style="{StaticResource IconButton}"
                        ToolTip="Changer le fond GTA VI">
                    <TextBlock Text="&#xEB9F;"
                               FontFamily="Segoe MDL2 Assets"
                               FontSize="20"/>
                </Button>

                <Button x:Name="Exit"
                        Style="{StaticResource IconButton}"
                        ToolTip="Quitter">
                    <TextBlock Text="&#xE7E8;"
                               FontFamily="Segoe MDL2 Assets"
                               FontSize="20"/>
                </Button>

            </StackPanel>
        </Grid>

    </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)
# Display the installed full-package version below JOUER.
$displayVersion = '1.4.11'
try {
    $releasePath = Join-Path $PSScriptRoot 'release.json'
    if (Test-Path -LiteralPath $releasePath) {
        $releaseState = Get-Content -LiteralPath $releasePath -Raw | ConvertFrom-Json
        if ([string]$releaseState.version -match '^\d+\.\d+\.\d+$') {
            $displayVersion = [string]$releaseState.version
        }
    }
} catch {}
$window.FindName('ReleaseVersion').Text = "COROQ EDITION  /  V$displayVersion"


function Set-Wallpaper {
    $bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
    $bitmap.BeginInit()
    $bitmap.CacheOption = "OnLoad"
    $bitmap.CreateOptions = "IgnoreImageCache"
    $bitmap.UriSource = [Uri]::new($wallpaper)
    $bitmap.EndInit()
    $bitmap.Freeze()
    $window.FindName("Wallpaper").Source = $bitmap
}

Set-Wallpaper

$window.FindName("Header").Add_MouseLeftButtonDown({
    param($sender, $eventArgs)

    $element = $eventArgs.OriginalSource

    while ($null -ne $element) {
        if ($element -is [System.Windows.Controls.Button]) {
            return
        }

        if ($element -is [System.Windows.Media.Visual]) {
            $element = [System.Windows.Media.VisualTreeHelper]::GetParent($element)
        } else {
            break
        }
    }

    if ($eventArgs.ClickCount -eq 2) {
        if ($window.WindowState -eq "Maximized") {
            $window.WindowState = "Normal"
        } else {
            $window.WindowState = "Maximized"
        }
    } elseif ($window.WindowState -eq "Normal") {
        try { $window.DragMove() } catch {}
    }
})

$window.FindName("Minimize").Add_Click({
    $window.WindowState = "Minimized"
})

$window.FindName("Maximize").Add_Click({
    if ($window.WindowState -eq "Maximized") {
        $window.WindowState = "Normal"
    } else {
        $window.WindowState = "Maximized"
    }
})

$window.FindName("Close").Add_Click({
    $window.Close()
})

$window.FindName("Exit").Add_Click({
    $window.Close()
})

$window.FindName("Community").Add_Click({
    Start-Process "https://fluxer.gg/7Wbbi12Z"
})

$window.FindName("ChangeWallpaper").Add_Click({
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = "Choisir un nouveau fond GTA VI"
    $dialog.Filter = "Images|*.jpg;*.jpeg;*.png;*.bmp"

    if ($dialog.ShowDialog() -eq "OK") {
        try {
            Copy-Item $dialog.FileName $wallpaper -Force
            Set-Wallpaper
        } catch {
            [System.Windows.MessageBox]::Show(
                $_.Exception.Message,
                "Erreur image"
            ) | Out-Null
        }
    }
})

$window.FindName("Update").Add_Click({
    & (Join-Path $PSScriptRoot "Update-Release.ps1") | Out-Null
})

$window.FindName("Settings").Add_Click({ & (Join-Path $env:LOCALAPPDATA "ViceLagon\LeonidaPoliceDuty\LauncherSettings.ps1") })

$window.FindName("Play").Add_Click({ & (Join-Path $PSScriptRoot "Play.ps1") })

$window.FindName("OfficialLogo").Source = [System.Windows.Media.Imaging.BitmapImage]::new([Uri]::new((Join-Path $PSScriptRoot "GTA-VI-Logo.png")))
$window.ShowDialog() | Out-Null





