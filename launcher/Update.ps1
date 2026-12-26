param([switch]$Auto)
# LEONIDA POLICE DUTY - Mise a jour du mod. BY VICELAGON
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName PresentationFramework, System.Windows.Forms, System.IO.Compression.FileSystem
$racine = $PSScriptRoot
$mod = Join-Path $racine "Bridge-Test-07\VISE-Runner-Bundle-0.9.0-windows-x64\scripts\LeonidaPoliceDuty.luau"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$titre = "Leonida Police Duty - Mise " + [char]0xE0 + " jour"
function Dire([string]$texte) {
    if ($Auto) {
        Add-Content -LiteralPath (Join-Path $racine 'Update.log') -Value ("{0:u} {1}" -f (Get-Date),$texte)
    } else { [void][System.Windows.MessageBox]::Show($texte,$titre) }
}
function Demander([string]$texte) { [System.Windows.MessageBox]::Show($texte, $titre, "YesNo") -eq "Yes" }
function Choisir {
    $f = New-Object System.Windows.Forms.OpenFileDialog
    $f.Title = "Choisir la mise a jour du mod"
    $f.Filter = "Mise a jour LPD (*.luau;*.zip)|*.luau;*.zip"
    if ($f.ShowDialog() -eq "OK") { $f.FileName }
}
function VersionDe([string]$texte) {
    $v = @([regex]::Matches($texte, "(?:BETA|Version active :) (\d+\.\d+(?:\.\d+)?)") | ForEach-Object { [version]$_.Groups[1].Value } | Sort-Object -Descending)
    if ($v.Count) { $v[0] } else { [version]"0.0" }
}
function Empreinte([byte[]]$octets) { [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($octets)).Replace("-", "") }
function DepuisFichier([string]$chemin) {
    if ([IO.Path]::GetExtension($chemin) -ne ".zip") { return ,[IO.File]::ReadAllBytes($chemin) }
    $zip = [IO.Compression.ZipFile]::OpenRead($chemin)
    try {
        $e = @($zip.Entries | Where-Object { $_.Name -eq "LeonidaPoliceDuty.luau" })
        if ($e.Count -ne 1) { throw "Ce zip ne contient pas un fichier LeonidaPoliceDuty.luau unique." }
        $s = $e[0].Open(); $o = New-Object IO.MemoryStream
        try { $s.CopyTo($o) } finally { $s.Dispose() }
        return ,$o.ToArray()
    } finally { $zip.Dispose() }
}
function Installer([byte[]]$octets) {
    $texte = $utf8.GetString($octets)
    if ($octets.Length -lt 100000 -or $octets.Length -gt 1048576 -or -not $texte.Contains("LPD_frame") -or -not $texte.Contains("LPD_register_tick")) {
        throw "Ce fichier n'est pas une version complete du mod. Rien n'a ete modifie."
    }
    $neuve = VersionDe $texte
    $actuelle = [version]"0.0"
    if (Test-Path -LiteralPath $mod) {
        $avant = [IO.File]::ReadAllBytes($mod)
        $actuelle = VersionDe ($utf8.GetString($avant))
        if ((Empreinte $avant) -eq (Empreinte $octets)) { Dire "Cette version ($actuelle) est deja installee."; return }
    }
    $question = if ($neuve -lt $actuelle) { "Attention : la version $neuve est plus ancienne que la tienne ($actuelle). L'installer quand meme ?" }
        else { "Installer la version $neuve ? Version actuelle : $actuelle." }
    if ($Auto) { if ($neuve -le $actuelle) { return } }
    elseif (-not (Demander $question)) { return }
    if (Get-Process -Name "coroq-engine" -ErrorAction SilentlyContinue) { Dire "Ferme d'abord le jeu, puis recommence."; return }
    $dossier = Join-Path $racine ("Backups\MiseAJour-" + (Get-Date -Format "yyyyMMdd-HHmmss-fff"))
    $copie = Join-Path $dossier "LeonidaPoliceDuty.luau"
    if (Test-Path -LiteralPath $mod) {
        $null = New-Item -ItemType Directory -Path $dossier -Force
        Copy-Item -LiteralPath $mod -Destination $copie
    }
    $staged = "$mod.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllBytes($staged, $octets)
        if ((Empreinte ([IO.File]::ReadAllBytes($staged))) -ne (Empreinte $octets)) { throw "Ecriture incomplete." }
        if (Get-Process -Name "coroq-engine" -ErrorAction SilentlyContinue) { throw "Ferme le jeu avant installation." }
        if (Test-Path -LiteralPath $mod) { [IO.File]::Replace($staged,$mod,(Join-Path $dossier "LeonidaPoliceDuty.atomic.bak")) } else { [IO.File]::Move($staged,$mod) }
    } catch {
        if (Test-Path -LiteralPath $copie) { Copy-Item -LiteralPath $copie -Destination $mod -Force }
        throw "Installation impossible. $($_.Exception.Message)"
    } finally { Remove-Item -LiteralPath $staged -Force -ErrorAction SilentlyContinue }
    Dire "Version $neuve installee. L'ancienne est gardee dans le dossier Backups."
}
try {
    $depot = ""
    $reglage = Join-Path $racine "update.json"
    if (Test-Path -LiteralPath $reglage) {
        $config = [IO.File]::ReadAllText($reglage) | ConvertFrom-Json
        $depot = [string]$config.depot
    }
    if ($Auto -and ($null -eq $config -or $config.autoUpdate -ne $true)) { return }
    if ($Auto -and (Get-Process -Name "coroq-engine" -ErrorAction SilentlyContinue)) { return }
    if ($depot -notmatch "^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$") {
        if ($Auto) { return }
        $chemin = Choisir
        if ($chemin) { Installer (DepuisFichier $chemin) }
        return
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $entete = @{ "User-Agent" = "LeonidaPoliceDuty" }
    try { $sortie = Invoke-RestMethod -Uri "https://api.github.com/repos/$depot/releases/latest" -Headers $entete -TimeoutSec 15 -UseBasicParsing }
    catch { throw "Impossible de lire les mises a jour de $depot. Verifie ta connexion et qu'une version y est publiee." }
    $actuelle = if (Test-Path -LiteralPath $mod) { VersionDe ([IO.File]::ReadAllText($mod, $utf8)) } else { [version]"0.0" }
    if ([string]$sortie.tag_name -notmatch "^v?(\d+\.\d+\.\d+)$") { throw "Tag de version invalide." }
    $versionDistante = [version]$Matches[1]
    if ($versionDistante -le $actuelle) { if (-not $Auto) { Dire "Ton mod est a jour (version $actuelle)." }; return }
    $piece = @($sortie.assets | Where-Object { $_.name -eq "LeonidaPoliceDuty.luau" })
    if ($piece.Count -ne 1) { throw "La derniere version publiee ne contient pas LeonidaPoliceDuty.luau." }
    if ([string]$piece[0].digest -notmatch "^sha256:([0-9a-fA-F]{64})$") { throw "Empreinte du fichier absente : telechargement annule." }
    $attendue = $Matches[1]
    if ($piece[0].size -gt 1048576 -or $piece[0].size -lt 100000) { throw "Taille de la mise a jour invalide." }
    $url = [uri]$piece[0].browser_download_url
    if ($url.Scheme -ne 'https' -or $url.Host -ne 'github.com' -or -not $url.AbsolutePath.StartsWith("/$depot/releases/download/",[StringComparison]::OrdinalIgnoreCase)) { throw "URL de mise a jour non autorisee." }
    $temp = [IO.Path]::GetTempFileName()
    try {
        Invoke-WebRequest -Uri $piece[0].browser_download_url -Headers $entete -OutFile $temp -TimeoutSec 60 -UseBasicParsing
        $octets = [IO.File]::ReadAllBytes($temp)
    } finally { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
    if ((Empreinte $octets) -ne $attendue) { throw "Telechargement incomplet ou modifie : rien n'a ete installe." }
    if ((VersionDe ($utf8.GetString($octets))) -ne $versionDistante) { throw "Version du fichier differente du tag de publication." }
    Installer $octets
} catch { Dire $_.Exception.Message }
