# Fenetre de parametres du launcher (Windows PowerShell 5.1).
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$path = Join-Path $PSScriptRoot 'update.json'
$cfg = $null
if (Test-Path -LiteralPath $path) { try {$cfg = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json} catch {} }
$form=New-Object Windows.Forms.Form
$form.Text='Leonida Police Duty - Parametres'
$form.ClientSize=New-Object Drawing.Size(580,310)
$form.StartPosition='CenterScreen'
$form.FormBorderStyle='FixedDialog'
$form.MaximizeBox=$false
$form.BackColor=[Drawing.Color]::FromArgb(20,25,38)
$form.ForeColor=[Drawing.Color]::White
$form.Font=New-Object Drawing.Font('Segoe UI',10)
function AddLabel($text,$x,$y,$w,$h) {
    $l=New-Object Windows.Forms.Label
    $l.Text=$text; $l.SetBounds($x,$y,$w,$h); $form.Controls.Add($l)
}
AddLabel 'PARAMETRES DU LAUNCHER' 24 20 530 32
AddLabel 'Depot GitHub public (compte/depot)' 24 64 530 24
$repo=New-Object Windows.Forms.TextBox
$repo.SetBounds(24,92,530,28); $repo.Text=[string]$cfg.depot
$form.Controls.Add($repo)
$auto=New-Object Windows.Forms.CheckBox
$auto.Text='Installer automatiquement les nouvelles versions au demarrage'
$auto.SetBounds(24,132,530,30); $auto.Checked=($cfg.autoUpdate -eq $true)
$form.Controls.Add($auto)
AddLabel 'Les mises a jour du mod sont controlees par SHA-256. Le jeu doit etre ferme.' 24 169 530 50
function Button($text,$x,$w) {
    $b=New-Object Windows.Forms.Button
    $b.Text=$text; $b.SetBounds($x,232,$w,38)
    $b.BackColor=[Drawing.Color]::FromArgb(54,73,102); $b.FlatStyle='Flat'
    $form.Controls.Add($b); return $b
}
function SaveSettings {
    $value=$repo.Text.Trim()
    if ($value -and $value -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') {
        [void][Windows.Forms.MessageBox]::Show('Format attendu : compte/depot'); return $false
    }
    if ($auto.Checked -and -not $value) {
        [void][Windows.Forms.MessageBox]::Show('Indique un depot avant de cocher les mises a jour automatiques.'); return $false
    }
    $tmp="$path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        $settings = @{}
        if ($cfg) { foreach ($prop in $cfg.PSObject.Properties) { $settings[$prop.Name] = $prop.Value } }
        $settings.depot=$value; $settings.autoUpdate=[bool]$auto.Checked
        [IO.File]::WriteAllText($tmp,($settings|ConvertTo-Json -Depth 10),[Text.UTF8Encoding]::new($false))
        if (Test-Path -LiteralPath $path) { [IO.File]::Replace($tmp,$path,("$tmp.bak")) } else {[IO.File]::Move($tmp,$path)}
        return $true
    } catch {[void][Windows.Forms.MessageBox]::Show($_.Exception.Message);return $false}
    finally {Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}
}
$save=Button 'Enregistrer' 24 128
$check=Button 'Verifier maintenant' 166 224
$cancel=Button 'Fermer' 404 150
$save.Add_Click({if(SaveSettings){$form.Close()}})
$check.Add_Click({if(SaveSettings){& (Join-Path $PSScriptRoot 'Update.ps1')}})
$cancel.Add_Click({$form.Close()})
[void]$form.ShowDialog()
$form.Dispose()
