$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms

try {
    $desktop = [Environment]::GetFolderPath("Desktop")
    $root = "$env:LOCALAPPDATA\ViceLagon\LeonidaPoliceDuty"
    $cli = Join-Path $desktop "Coroq-windows-x64\coroq-cli.exe"
    # Public install: respect the COROQ executable selected in setup.
    $localConfig = Join-Path $root 'update.json'
    if (Test-Path -LiteralPath $localConfig) {
        $current = Get-Content -LiteralPath $localConfig -Raw | ConvertFrom-Json
        $coroqPath = [string]$current.coroqExe
        if ($coroqPath) {
            if (!(Test-Path -LiteralPath $coroqPath -PathType Leaf)) {
                throw "COROQ a ete deplace. Relance le programme d'installation pour selectionner son emplacement."
            }
            $cli = Join-Path (Split-Path $coroqPath -Parent) 'coroq-cli.exe'
            if (!(Test-Path -LiteralPath $cli -PathType Leaf)) { throw "COROQ CLI introuvable a cote de Coroq.exe." }
        }
    }


    if (!(Test-Path $cli)) {
        $cli = (
            Get-ChildItem `
                $desktop,"$env:USERPROFILE\Downloads" `
                -Filter "coroq-cli.exe" `
                -Recurse -File `
                -ErrorAction SilentlyContinue |
                Select-Object -First 1
        ).FullName
    }

    if (!$cli -or !(Test-Path $cli)) {
        throw "COROQ CLI introuvable."
    }

    # LPD-AUTO-IMPORT-V3
    $launchExe = $cli
    $launchArgs = 'launch "Grand Theft Auto VI"'
    $launchWindow = 'Hidden'
    $configPath = Join-Path $root "update.json"
    if (Test-Path -LiteralPath $configPath) {
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        $gameFile = [string]$config.gameFile
        if ($gameFile) {
            if (!(Test-Path -LiteralPath $gameFile -PathType Leaf)) { throw "Fichier du jeu introuvable. Verifie les parametres." }
            $gameFile = (Get-Item -LiteralPath $gameFile).FullName
            if ([IO.Path]::GetExtension($gameFile) -ne '.exe') { throw "Selectionne l'executable du jeu." }
            $coroq = Join-Path (Split-Path $cli) "Coroq.exe"
            if (!(Test-Path -LiteralPath $coroq -PathType Leaf)) { throw "Coroq.exe introuvable." }
            if ($env:COROQ_LAUNCHER_V2 -eq '0') { throw "Le launcher moderne COROQ doit etre active." }
            $launchExe = $coroq
            $launchArgs = '"' + $gameFile + '"'
            $launchWindow = 'Normal'
        }
    }
    # END LPD-AUTO-IMPORT-V3

    if (Get-Process coroq-engine -ErrorAction SilentlyContinue) {
        throw "GTA VI est deja en cours."
    }

    Get-Process coroq-desktop -ErrorAction SilentlyContinue |
        ForEach-Object {
            [void]$_.CloseMainWindow()
        }

    $limit = (Get-Date).AddSeconds(15)

    while (Get-Process coroq-desktop -ErrorAction SilentlyContinue) {
        if ((Get-Date) -gt $limit) {
            throw "Ferme COROQ manuellement avant de jouer."
        }

        Start-Sleep -Milliseconds 500
    }

    $logs = "$root\Logs"
    New-Item $logs -ItemType Directory -Force | Out-Null

    $stamp = Get-Date -Format yyyyMMdd-HHmmss

    Start-Process `
        -FilePath $launchExe `
        -ArgumentList $launchArgs `
        -WorkingDirectory (Split-Path $cli) `
        -WindowStyle $launchWindow `
        -RedirectStandardOutput "$logs\Launch-$stamp.log" `
        -RedirectStandardError "$logs\Launch-$stamp-error.log"

} catch {
    [System.Windows.Forms.MessageBox]::Show(
        $_.Exception.Message,
        "Leonida Police Duty"
    ) | Out-Null
}