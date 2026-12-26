# Installation conservatrice, uniquement sur l'installation LPD existante.
$ErrorActionPreference='Stop'
$root=Join-Path $env:LOCALAPPDATA 'ViceLagon\LeonidaPoliceDuty'
$source=Split-Path $PSScriptRoot -Parent
$mod=Join-Path $root 'Bridge-Test-07\VISE-Runner-Bundle-0.9.0-windows-x64\scripts\LeonidaPoliceDuty.luau'
$launcher=Join-Path $root 'Launcher.ps1'
if (Get-Process -Name 'coroq-engine' -ErrorAction SilentlyContinue) {throw 'Ferme le jeu et le launcher.'}
if (!(Test-Path -LiteralPath $mod) -or !(Test-Path -LiteralPath $launcher)) {throw 'Installation LPD existante introuvable.'}
$oldMod=[IO.File]::ReadAllText($mod)
if ($oldMod -notmatch 'Version active : 1\.4\.[67]') {throw 'Version differente de 1.4.6/1.4.7 : aucun changement.'}
$src=[IO.File]::ReadAllText($launcher)
$tokens=$null; $errors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseInput($src,[ref]$tokens,[ref]$errors)
if ($errors.Count) {throw 'Le launcher existant contient une erreur de syntaxe.'}
if ($src -notmatch '# LPD147-LAUNCHER') {
    $candidates=@($ast.FindAll({param($n)
      $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
      $n.Member.Value -eq 'Add_Click' -and $n.Arguments.Count -eq 1 -and
      $n.Arguments[0] -is [System.Management.Automation.Language.ScriptBlockExpressionAst]
    },$true))
    $gear=@($candidates|Where-Object {$_.Expression.Extent.Text -match '(?i)gear|setting|param|roue|config|reglage|cog'})
    if($gear.Count -ne 1){
        Write-Host 'La roue crantee ne peut pas etre identifiee automatiquement.' -ForegroundColor Yellow
        for($i=0;$i -lt $candidates.Count;$i++){Write-Host "$($i+1). $($candidates[$i].Expression.Extent.Text) : $($candidates[$i].Arguments[0].Extent.Text.Substring(0,[Math]::Min(100,$candidates[$i].Arguments[0].Extent.Text.Length)))"}
        $choice=Read-Host 'Numero de la roue crantee (Entree = garder le launcher sans changer la roue)'
        if($choice -match '^\d+$' -and [int]$choice -ge 1 -and [int]$choice -le $candidates.Count){$gear=@($candidates[[int]$choice-1])}else{$gear=@()}
    }
    if($gear.Count -eq 1){
        $extent=$gear[0].Arguments[0].Extent
        $handler='{ & (Join-Path $env:LOCALAPPDATA "ViceLagon\LeonidaPoliceDuty\LauncherSettings.ps1") }'
        $src=$src.Substring(0,$extent.StartOffset)+$handler+$src.Substring($extent.EndOffset)
    } else {Write-Host 'Roue crantee non modifiee. Parametres disponibles par LauncherSettings.ps1.' -ForegroundColor Yellow}
    $ast=[System.Management.Automation.Language.Parser]::ParseInput($src,[ref]$tokens,[ref]$errors)
    if($errors.Count -or !$ast.EndBlock -or !$ast.EndBlock.Statements.Count){throw 'Impossible de modifier le demarrage de ce launcher.'}
    $offset=$ast.EndBlock.Statements[0].Extent.StartOffset
    $boot='# LPD147-LAUNCHER' + "`r`n" + 'try { & (Join-Path $env:LOCALAPPDATA "ViceLagon\LeonidaPoliceDuty\Update.ps1") -Auto } catch { Write-Warning $_.Exception.Message }' + "`r`n"
    $src=$src.Insert($offset,$boot)
    $null=[System.Management.Automation.Language.Parser]::ParseInput($src,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Modification du launcher invalide. Aucun fichier modifie.'}
}
$backup=Join-Path $root ('Backups\Version-1.4.7-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
$null=New-Item -ItemType Directory -Path $backup
$files=@(
    @{path=$mod;from=(Join-Path $source 'mod\LeonidaPoliceDuty.luau');name='LeonidaPoliceDuty.luau'},
    @{path=(Join-Path $root 'Update.ps1');from=(Join-Path $source 'launcher\Update.ps1');name='Update.ps1'},
    @{path=(Join-Path $root 'LauncherSettings.ps1');from=(Join-Path $source 'launcher\LauncherSettings.ps1');name='LauncherSettings.ps1'},
    @{path=$launcher;from=$null;name='Launcher.ps1'}
)
foreach($entry in $files){if(Test-Path -LiteralPath $entry.path){Copy-Item -LiteralPath $entry.path -Destination (Join-Path $backup $entry.name)}}
$done=@()
try{
    foreach($entry in $files){
        $temp="$($entry.path).$([guid]::NewGuid().ToString('N')).tmp"
        try{
            if($entry.from){Copy-Item -LiteralPath $entry.from -Destination $temp}
            else{[IO.File]::WriteAllText($temp,$src,[Text.UTF8Encoding]::new($true))}
            if(Test-Path -LiteralPath $entry.path){[IO.File]::Replace($temp,$entry.path,(Join-Path $backup ($entry.name + ".atomic.bak")))}
            else{[IO.File]::Move($temp,$entry.path)}
            $done+=,$entry
        }finally{Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}
    }
}catch{
    foreach($entry in $done){
        $saved=Join-Path $backup $entry.name
        if(Test-Path -LiteralPath $saved){Copy-Item -LiteralPath $saved -Destination $entry.path -Force}
        else{Remove-Item -LiteralPath $entry.path -Force -ErrorAction SilentlyContinue}
    }
    throw
}
Write-Host "LPD 1.4.7 installe. Sauvegarde : $backup" -ForegroundColor Green
Write-Host 'Aucun fichier de progression, de voix ou de configuration du jeu modifie.'
