# Leonida Police Duty __VERSION__ public installer. By ViceLagon / ViceLeak.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
function Msg([string]$text,[string]$icon='Information') {
    [void][Windows.Forms.MessageBox]::Show($text,'Leonida Police Duty __VERSION__','OK',$icon)
}
function Ask([string]$text) {
    [Windows.Forms.MessageBox]::Show($text,'Leonida Police Duty __VERSION__','OKCancel','Information') -eq 'OK'
}
function PickExe([string]$title,[string]$filter) {
    $dialog=New-Object Windows.Forms.OpenFileDialog
    try {
        $dialog.Title=$title;$dialog.Filter=$filter;$dialog.CheckFileExists=$true
        if($dialog.ShowDialog() -eq 'OK'){return $dialog.FileName}
    } finally {$dialog.Dispose()}
}
function VersionOf([string]$path) {
    if(!(Test-Path -LiteralPath $path -PathType Leaf)){return [version]'0.0.0'}
    $m=[regex]::Matches([IO.File]::ReadAllText($path),'Version active : (\d+\.\d+\.\d+)')
    if(!$m.Count){throw 'Un mod LPD existant de version inconnue a ete detecte.'}
    return [version]$m[$m.Count-1].Groups[1].Value
}
$root=Join-Path $env:LOCALAPPDATA 'ViceLagon\LeonidaPoliceDuty'
$canonical=Join-Path $root 'Bridge-Test-07\VISE-Runner-Bundle-0.9.0-windows-x64'
$cfgPath=Join-Path $root 'update.json'
$statePath=Join-Path $root 'release.json'
$work=$null
$lock=$null
try {
    if(!(Ask "Installation de Leonida Police Duty __VERSION__ - By ViceLagon / ViceLeak.`n`nPrerequis : COROQ 1.5.1, VISE 0.9.0 configure comme Script hook, et votre propre installation du jeu.`n`nFermez GTA VI, COROQ et Leonida Police Duty. Le programme conserve toutes les sauvegardes et cree une copie des fichiers remplaces.")){exit 0}
    if(Get-Process -Name 'coroq-engine','coroq-desktop' -ErrorAction SilentlyContinue){throw 'Fermez le jeu et COROQ avant de continuer.'}
    $settings=@{}
    if(Test-Path -LiteralPath $cfgPath){
        $old=Get-Content -LiteralPath $cfgPath -Raw|ConvertFrom-Json
        if($old -isnot [PSCustomObject]){throw 'Fichier de parametres LPD invalide. Rien ne sera remplace.'}
        foreach($p in $old.PSObject.Properties){$settings[$p.Name]=$p.Value}
    }
    if(Test-Path -LiteralPath $statePath){
        $state=Get-Content -LiteralPath $statePath -Raw|ConvertFrom-Json
        if([string]$state.version -notmatch '^\d+\.\d+\.\d+$' -or [version]$state.version -gt [version]'__VERSION__'){throw 'Version deja plus recente ou inconnue. Aucune retrogradation.'}
    }
    $coroq=[string]$settings.coroqExe
    if(!$coroq -or !(Test-Path -LiteralPath $coroq -PathType Leaf)){
        $default=Join-Path ([Environment]::GetFolderPath('Desktop')) 'Coroq-windows-x64\Coroq.exe'
        if(Test-Path -LiteralPath $default -PathType Leaf){$coroq=$default}
        else{$coroq=PickExe 'Choisissez Coroq.exe (launcher COROQ)' 'Coroq.exe|Coroq.exe'}
    }
    if(!$coroq){exit 0}
    if([IO.Path]::GetFileName($coroq) -ne 'Coroq.exe' -or !(Test-Path -LiteralPath (Join-Path (Split-Path $coroq -Parent) 'coroq-cli.exe') -PathType Leaf)){throw 'Choisissez le Coroq.exe du dossier COROQ complet.'}
    $coroq=(Get-Item -LiteralPath $coroq).FullName
    $vise=$canonical
    if(!(Test-Path -LiteralPath $canonical -PathType Container)){
        $d=New-Object Windows.Forms.FolderBrowserDialog
        try{
            $d.Description='Choisissez le dossier VISE 0.9.0 deja configure pour COROQ (vise.ini et scripts).'
            $d.ShowNewFolderButton=$false
            if($d.ShowDialog() -ne 'OK'){exit 0}
            $vise=$d.SelectedPath
        }finally{$d.Dispose()}
    }
    $vise=(Get-Item -LiteralPath $vise -ErrorAction Stop).FullName
    $ini=Join-Path $vise 'vise.ini'
    $scripts=Join-Path $vise 'scripts'
    if(!(Test-Path -LiteralPath $ini -PathType Leaf) -or !(Test-Path -LiteralPath $scripts -PathType Container)){throw 'Dossier VISE incorrect : vise.ini ou scripts manquant.'}
    foreach($lib in @('game_ui.luau','npc_director.luau')){
        if(!(Get-ChildItem -LiteralPath $scripts -Recurse -File -Filter $lib -ErrorAction Stop | Select-Object -First 1)){throw "Dependance VISE absente : $lib"}
    }
    if([IO.Path]::GetPathRoot($vise) -ne [IO.Path]::GetPathRoot($root)){throw 'VISE doit etre sur le meme volume que LocalAppData pour permettre les sauvegardes atomiques des mises a jour. Utilisez un dossier VISE dedie sur ce volume.'}
    if($vise -ne $canonical -and ($canonical.StartsWith($vise.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase) -or $vise.StartsWith($canonical.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase))){throw 'Le dossier VISE selectionne ne doit pas contenir le dossier LPD, ni etre imbrique dedans.'}
    $mod=Join-Path $scripts 'LeonidaPoliceDuty.luau'
    if((VersionOf $mod) -gt [version]'__VERSION__'){throw 'Une version plus recente du mod est deja installee.'}
    $hook=Get-ChildItem -LiteralPath $vise -File -Filter 'vise_kelvaroq_hook.dll' -ErrorAction SilentlyContinue | Select-Object -First 1
    if(!$hook -and !(Ask "Le hook vise_kelvaroq_hook.dll n'est pas present directement dans le dossier VISE choisi. Continuez seulement si ce dossier est deja utilise par le hook COROQ actif.")){exit 0}
    if(![string]$settings.gameFile){
        if([Windows.Forms.MessageBox]::Show('Choisir maintenant le fichier executable du jeu ? Vous pouvez aussi le choisir plus tard dans les parametres.','Leonida Police Duty','YesNo','Question') -eq 'Yes'){
            $game=PickExe 'Choisissez le fichier executable de votre jeu' 'Executables (*.exe)|*.exe'
            if($game){$settings.gameFile=(Get-Item -LiteralPath $game).FullName}
        }
    }
    $settings.coroqExe=$coroq
    if(![string]$settings.depot){$settings.depot='ViceLeak/LeonidaPoliceDuty'}
    if(!$settings.ContainsKey('autoUpdate')){$settings.autoUpdate=$true}
    $summary="COROQ : $coroq`nVISE : $vise`n`nLes scripts LPD seront installes ou remplaces dans le dossier selectionne. Les autres mods et les sauvegardes ne sont pas modifies."
    if(!(Ask $summary)){exit 0}
    New-Item -ItemType Directory -Path $root -Force|Out-Null
    $lock=[IO.File]::Open((Join-Path $root 'update.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    $work=Join-Path ([IO.Path]::GetTempPath()) ('LPD-Setup-'+[guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work|Out-Null
    $archive=Join-Path $work 'payload.zip'
    $encoded=@'
__PAYLOAD_BASE64__
'@
    [IO.File]::WriteAllBytes($archive,[Convert]::FromBase64String($encoded))
    if((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne '__PAYLOAD_HASH__'){throw 'Le contenu de l installateur est endommage.'}
    $payload=Join-Path $work 'files'
    Expand-Archive -LiteralPath $archive -DestinationPath $payload
    $manifest=Get-Content -LiteralPath (Join-Path $payload 'manifest.json') -Raw|ConvertFrom-Json
    $names=@('Launcher.ps1','Play.ps1','LauncherSettings.ps1','Update.ps1','Update-Release.ps1','LeonidaPoliceDuty.luau','LeonidaPoliceDuty.exe','Background.img','GTA-VI-Logo.png','Creer-Voix.ps1','LICENCE-VISE.txt')
    foreach($name in $names){
        $source=Join-Path $payload $name
        if((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne [string]$manifest.files.PSObject.Properties[$name].Value){throw "Fichier endommage : $name"}
        if($name.EndsWith('.ps1')){
            $tokens=$null;$errors=$null
            [void][System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
            if($errors.Count){throw "Syntaxe PowerShell incorrecte : $name"}
        }
    }
    if(!(Test-Path -LiteralPath $canonical -PathType Container)){
        New-Item -ItemType Directory -Path (Split-Path $canonical -Parent) -Force|Out-Null
        New-Item -ItemType Junction -Path $canonical -Target $vise -ErrorAction Stop|Out-Null
    }
    $backup=Join-Path $root ('Backups\Public-Setup-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    New-Item -ItemType Directory -Path $backup -Force|Out-Null
    $iniText=[IO.File]::ReadAllText($ini)
    $newIni=$iniText
    foreach($pair in @(@('max_source_bytes',1048576),@('max_memory_bytes',33554432))){
        $pattern='(?m)^([ \t]*'+$pair[0]+'[ \t]*=[ \t]*)(\d+)'
        if($newIni -match $pattern){if([long]$Matches[2] -lt $pair[1]){$newIni=[regex]::Replace($newIni,$pattern,('${1}'+$pair[1]))}}
        elseif($newIni -match '(?m)^\[vise\][ \t]*\r?$'){$newIni=[regex]::Replace($newIni,'(?m)^\[vise\][ \t]*\r?$',("[vise]`r`n"+$pair[0]+' = '+$pair[1]))}
        else{$newIni=$newIni.TrimEnd()+"`r`n[vise]`r`n"+$pair[0]+' = '+$pair[1]+"`r`n"}
    }
    $utf8=[Text.UTF8Encoding]::new($false)
    $data=@{}
    $destinations=@{}
    foreach($name in $names){
        $target=if($name -eq 'LeonidaPoliceDuty.luau'){$mod}else{Join-Path $root $name}
        # Preserve user-customized artwork and installed wrapper.
        if($name -in @('Background.img','GTA-VI-Logo.png','LeonidaPoliceDuty.exe') -and (Test-Path -LiteralPath $target -PathType Leaf)){continue}
        $destinations[$name]=$target
        $data[$name]=[IO.File]::ReadAllBytes((Join-Path $payload $name))
    }
    $destinations['update.json']=$cfgPath
    $data['update.json']=$utf8.GetBytes(($settings|ConvertTo-Json -Depth 20))
    $destinations['release.json']=$statePath
    $data['release.json']=$utf8.GetBytes('{"version":"__VERSION__"}')
    if($newIni -ne $iniText){$destinations['vise.ini']=$ini;$data['vise.ini']=$utf8.GetBytes($newIni)}
    $items=@();$done=@()
    try{
        foreach($name in $destinations.Keys){
            $target=$destinations[$name]
            $temp="$target.$([guid]::NewGuid().ToString('N')).tmp"
            $item=@{target=$target;temp=$temp;backup=(Join-Path $backup $name);existed=(Test-Path -LiteralPath $target -PathType Leaf)}
            $items+=,$item
            [IO.File]::WriteAllBytes($temp,[byte[]]$data[$name])
        }
        foreach($item in $items){
            if(Get-Process -Name 'coroq-engine','coroq-desktop' -ErrorAction SilentlyContinue){throw 'COROQ a ete ouvert pendant l installation.'}
            if($item.existed){[IO.File]::Replace($item.temp,$item.target,$item.backup)}else{[IO.File]::Move($item.temp,$item.target)}
            $done+=,$item
        }
    }catch{
        $failure=$_
        $rollback=@()
        for($i=$done.Count-1;$i -ge 0;$i--){
            $item=$done[$i]
            try{if($item.existed){[IO.File]::Copy($item.backup,$item.target,$true)}else{Remove-Item -LiteralPath $item.target -Force -ErrorAction Stop}}
            catch{$rollback+=$_.Exception.Message}
        }
        if($rollback.Count){throw "Restauration incomplete. Sauvegardes : $backup"}
        throw "Installation annulee et fichiers restaures : $($failure.Exception.Message)"
    }finally{foreach($item in $items){Remove-Item -LiteralPath $item.temp -Force -ErrorAction SilentlyContinue}}
    $exe=Join-Path $root 'LeonidaPoliceDuty.exe'
    try {
        $shell=New-Object -ComObject WScript.Shell
        $shortcut=$shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Leonida Police Duty.lnk'))
        $shortcut.TargetPath=$exe;$shortcut.WorkingDirectory=$root;$shortcut.Description='Leonida Police Duty - ViceLagon';$shortcut.Save()
    }catch{Msg "Installation reussie, mais le raccourci n'a pas pu etre cree. Launcher : $exe" 'Warning'}
    if(!(Test-Path -LiteralPath (Join-Path $scripts 'lpd_voix') -PathType Container)){
        if([Windows.Forms.MessageBox]::Show('Generer les voix radio francaises avec les voix Windows disponibles ? Cela peut prendre deux minutes.','Leonida Police Duty','YesNo','Question') -eq 'Yes'){
            try{& (Join-Path $root 'Creer-Voix.ps1') -Vise $vise}catch{}
        }
    }
    $hookNote=if($hook){"Dans COROQ, activez le Script hook VISE si necessaire :`n$($hook.FullName)"}else{'Verifiez que votre hook VISE existant utilise le dossier selectionne.'}
    Msg "Installation terminee. Le raccourci Leonida Police Duty est disponible sur le Bureau.`n`n$hookNote`n`nDepot de mises a jour : $($settings.depot)`nSauvegardes des fichiers remplaces : $backup"
    exit 0
}catch{Msg $_.Exception.Message 'Error';exit 1}
finally{if($lock){$lock.Dispose()};if($work){Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue}}
