# Leonida Police Duty - Parametres du launcher.
# Windows PowerShell 5.1; le chemin du jeu est conserve localement.
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$path = Join-Path $PSScriptRoot 'update.json'
$cfg = $null
if (Test-Path -LiteralPath $path) {
    try { $cfg = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop }
    catch {
        [void][Windows.Forms.MessageBox]::Show("Reglages illisibles. Aucun fichier ne sera modifie. " + $_.Exception.Message)
        return
    }
    if ($cfg -isnot [PSCustomObject]) {
        [void][Windows.Forms.MessageBox]::Show('Format des reglages invalide. Aucun fichier ne sera modifie.')
        return
    }
}
$form = New-Object Windows.Forms.Form
$form.Text = 'Leonida Police Duty - Parametres'
$form.ClientSize = New-Object Drawing.Size(580,400)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.BackColor = [Drawing.Color]::FromArgb(20,25,38)
$form.ForeColor = [Drawing.Color]::White
$form.Font = New-Object Drawing.Font('Segoe UI',10)
function AddLabel($text,$x,$y,$w,$h) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text; $l.SetBounds($x,$y,$w,$h); $form.Controls.Add($l)
}
function Button($text,$x,$y,$w) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.SetBounds($x,$y,$w,38)
    $b.BackColor = [Drawing.Color]::FromArgb(54,73,102); $b.FlatStyle = 'Flat'
    $form.Controls.Add($b); return $b
}
AddLabel 'PARAMETRES DU LAUNCHER' 24 20 530 32
AddLabel 'Fichier du jeu GTA VI' 24 63 530 24
$game = New-Object Windows.Forms.TextBox
$game.SetBounds(24,92,400,28)
$game.Text = [string]$cfg.gameFile
$form.Controls.Add($game)
$browse = Button 'Parcourir...' 434 86 120
$browse.Add_Click({
    $dialog = New-Object Windows.Forms.OpenFileDialog
    try {
        $dialog.Title = 'Selectionner le fichier du jeu GTA VI'
        $dialog.Filter = 'Tous les fichiers (*.*)|*.*'
        $dialog.CheckFileExists = $true
        $dialog.Multiselect = $false
        if ($game.Text -and (Test-Path -LiteralPath $game.Text -PathType Leaf)) {
            $dialog.InitialDirectory = [IO.Path]::GetDirectoryName($game.Text)
            $dialog.FileName = [IO.Path]::GetFileName($game.Text)
        }
        if ($dialog.ShowDialog($form) -eq 'OK') { $game.Text = $dialog.FileName }
    } finally { $dialog.Dispose() }
})
AddLabel 'Le chemin est memorise sur ce PC apres enregistrement.' 24 130 530 28
AddLabel 'Depot GitHub public (compte/depot)' 24 166 530 24
$repo = New-Object Windows.Forms.TextBox
$repo.SetBounds(24,194,530,28); $repo.Text = [string]$cfg.depot
$form.Controls.Add($repo)
$auto = New-Object Windows.Forms.CheckBox
$auto.Text = 'Installer automatiquement les nouvelles versions au demarrage'
$auto.SetBounds(24,234,530,30); $auto.Checked = ($cfg.autoUpdate -eq $true)
$form.Controls.Add($auto)
AddLabel 'Les mises a jour du mod sont controlees par SHA-256. Le jeu doit etre ferme.' 24 275 530 45
function SaveSettings {
    $value = $repo.Text.Trim()
    if ($value -and $value -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') {
        [void][Windows.Forms.MessageBox]::Show('Format attendu : compte/depot'); return $false
    }
    if ($auto.Checked -and -not $value) {
        [void][Windows.Forms.MessageBox]::Show('Indique un depot avant de cocher les mises a jour automatiques.'); return $false
    }
    $selected = $game.Text.Trim().Trim('"')
    if ($selected) {
        if (![IO.Path]::IsPathRooted($selected) -or !(Test-Path -LiteralPath $selected -PathType Leaf)) {
            [void][Windows.Forms.MessageBox]::Show('Choisis un fichier du jeu existant avec Parcourir.'); return $false
        }
        $selected = (Get-Item -LiteralPath $selected -ErrorAction Stop).FullName
    }
    $tmp = "$path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        # Relire les donnees au moment de la sauvegarde pour conserver les autres cles.
        $settings = @{}
        if (Test-Path -LiteralPath $path) {
            $latest = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -ErrorAction Stop
            if ($latest -isnot [PSCustomObject]) { throw 'Format des reglages invalide.' }
            foreach ($prop in $latest.PSObject.Properties) { $settings[$prop.Name] = $prop.Value }
        }
        $settings.depot = $value
        $settings.autoUpdate = [bool]$auto.Checked
        $settings.gameFile = $selected
        [IO.File]::WriteAllText($tmp,($settings|ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
        if (Test-Path -LiteralPath $path) {
            $bak = "$path.bak"
            [IO.File]::Replace($tmp,$path,$bak)
        } else { [IO.File]::Move($tmp,$path) }
        return $true
    } catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message); return $false }
    finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}
$save = Button 'Enregistrer' 24 338 128
$check = Button 'Verifier maintenant' 166 338 224
$cancel = Button 'Fermer' 404 338 150
$save.Add_Click({if(SaveSettings){$form.Close()}})
$check.Add_Click({if(SaveSettings){& (Join-Path $PSScriptRoot 'Update-Release.ps1') | Out-Null}})
$cancel.Add_Click({$form.Close()})
try { [void]$form.ShowDialog() } finally { $form.Dispose() }