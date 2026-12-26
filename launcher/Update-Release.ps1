# Leonida Police Duty - full release updater (Windows PowerShell 5.1).
param([switch]$Auto,[string]$Package,[string]$InstallRoot=$PSScriptRoot)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath($InstallRoot)
$state=Join-Path $root 'release.json'
$mod=Join-Path $root 'Bridge-Test-07\VISE-Runner-Bundle-0.9.0-windows-x64\scripts\LeonidaPoliceDuty.luau'
$targets=[ordered]@{
    'Launcher.ps1' = (Join-Path $root 'Launcher.ps1')
    'Play.ps1' = (Join-Path $root 'Play.ps1')
    'LauncherSettings.ps1' = (Join-Path $root 'LauncherSettings.ps1')
    'Update.ps1' = (Join-Path $root 'Update.ps1')
    'Update-Release.ps1' = (Join-Path $root 'Update-Release.ps1')
    'LeonidaPoliceDuty.luau' = $mod
}
function Say([string]$message) {
    if($Auto -or $Package) {
        try { Add-Content -LiteralPath (Join-Path $root 'Update.log') -Value ("{0:u} {1}" -f (Get-Date),$message) } catch {}
        if($Package){Write-Host $message}
    } else {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($message,'Leonida Police Duty - Mise a jour')
    }
}
function HashBytes([byte[]]$bytes) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') } finally { $sha.Dispose() }
}
function CurrentVersion {
    $versions=@([version]'0.0.0')
    if(Test-Path -LiteralPath $state) {
        $s=Get-Content -LiteralPath $state -Raw|ConvertFrom-Json
        if([string]$s.version -notmatch '^\d+\.\d+\.\d+$'){throw 'Etat de mise a jour invalide.'}
        $versions += [version]$s.version
    }
    if(Test-Path -LiteralPath $mod) {
        $t=[IO.File]::ReadAllText($mod)
        $v=[regex]::Matches($t,'Version active : (\d+\.\d+\.\d+)')
        if($v.Count){$versions += [version]$v[$v.Count-1].Groups[1].Value}
    }
    ($versions|Sort-Object -Descending|Select-Object -First 1)
}
function ReadEntry($entry,[long]$max) {
    if($entry.Length -le 0 -or $entry.Length -gt $max){throw "Taille invalide : $($entry.FullName)"}
    $s=$entry.Open()
    $m=New-Object IO.MemoryStream
    try { $s.CopyTo($m); if($m.Length -ne $entry.Length){throw 'Archive incomplete.'}; return ,$m.ToArray() }
    finally {$s.Dispose();$m.Dispose()}
}
function InstallPackage([string]$zipPath,[string]$expectedVersion) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $bytes=@{}
    $zip=[IO.Compression.ZipFile]::OpenRead($zipPath)
    try{
        $names=@($targets.Keys)+@('manifest.json')
        if($zip.Entries.Count -ne $names.Count){throw 'Contenu inattendu du paquet.'}
        foreach($name in $names){
            $entries=@($zip.Entries|Where-Object{$_.FullName -ceq $name})
            if($entries.Count -ne 1){throw "Fichier absent ou duplique : $name"}
            $bytes[$name]=ReadEntry $entries[0] 2097152
        }
    }finally{$zip.Dispose()}
    $utf8=New-Object Text.UTF8Encoding($false)
    $manifest=$utf8.GetString($bytes['manifest.json']).TrimStart([char]0xFEFF)|ConvertFrom-Json
    if([string]$manifest.version -notmatch '^\d+\.\d+\.\d+$'){throw 'Version de paquet invalide.'}
    if($expectedVersion -and $manifest.version -ne $expectedVersion){throw 'Version differente du tag GitHub.'}
    $version=[version]$manifest.version
    $current=CurrentVersion
    if($version -lt $current){throw 'Retrogradation refusee.'}
    if(!$Package -and $version -le $current){return $false}
    if($null -eq $manifest.files -or @($manifest.files.PSObject.Properties).Count -ne $targets.Count){throw 'Manifeste incomplet.'}
    foreach($name in $targets.Keys){
        $prop=$manifest.files.PSObject.Properties[$name]
        if(!$prop -or [string]$prop.Value -notmatch '^[0-9a-fA-F]{64}$' -or (HashBytes $bytes[$name]) -ne [string]$prop.Value){throw "SHA-256 invalide : $name"}
        if($name.EndsWith('.ps1')){
            $tokens=$null;$errors=$null
            [void][System.Management.Automation.Language.Parser]::ParseInput($utf8.GetString($bytes[$name]).TrimStart([char]0xFEFF),[ref]$tokens,[ref]$errors)
            if($errors.Count){throw "Syntaxe PowerShell invalide : $name"}
        }
    }
    $luau=$utf8.GetString($bytes['LeonidaPoliceDuty.luau'])
    $v=[regex]::Matches($luau,'Version active : (\d+\.\d+\.\d+)')
    if($bytes['LeonidaPoliceDuty.luau'].Length -lt 100000 -or !$v.Count -or $v[$v.Count-1].Groups[1].Value -ne [string]$manifest.version -or !$luau.Contains('LPD_register_tick')){throw 'Fichier Luau invalide.'}
    if(!(Test-Path -LiteralPath $mod -PathType Leaf) -or !(Test-Path -LiteralPath $targets['Launcher.ps1'] -PathType Leaf)){throw 'Installation existante introuvable.'}
    if(Get-Process -Name 'coroq-engine' -ErrorAction SilentlyContinue){throw 'Ferme le jeu avant la mise a jour.'}
    $backup=Join-Path $root ('Backups\Release-'+$manifest.version+'-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
    New-Item -ItemType Directory -Path $backup|Out-Null
    $items=@()
    $done=@()
    try {
        foreach($name in @($targets.Keys)+@('release.json')){
            $target=if($name -eq 'release.json'){$state}else{$targets[$name]}
            $payload=if($name -eq 'release.json'){,$utf8.GetBytes((@{version=$manifest.version}|ConvertTo-Json -Compress))}else{,$bytes[$name]}
            $tmp="$target.$([guid]::NewGuid().ToString('N')).tmp"
            $item=@{target=$target;temp=$tmp;backup=(Join-Path $backup $name);existed=(Test-Path -LiteralPath $target -PathType Leaf)}
            $items+=,$item
            [IO.File]::WriteAllBytes($tmp,[byte[]]$payload)
            if((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne (HashBytes $payload)){throw "Ecriture incomplete : $name"}
        }
        foreach($item in $items){
            if(Get-Process -Name 'coroq-engine' -ErrorAction SilentlyContinue){throw 'Jeu lance pendant la mise a jour.'}
            if($item.existed){[IO.File]::Replace($item.temp,$item.target,$item.backup)}
            else{[IO.File]::Move($item.temp,$item.target)}
            $done+=,$item
        }
    }catch{
        $original=$_
        $rollbackErrors=@()
        for($i=$done.Count-1;$i -ge 0;$i--){
            $item=$done[$i]
            try{
                if($item.existed){
                    $restore="$($item.target).$([guid]::NewGuid().ToString('N')).restore"
                    try{[IO.File]::Copy($item.backup,$restore);[IO.File]::Replace($restore,$item.target,("$restore.bak"))}
                    finally{Remove-Item -LiteralPath $restore -Force -ErrorAction SilentlyContinue}
                }else{Remove-Item -LiteralPath $item.target -Force -ErrorAction Stop}
            }catch{$rollbackErrors+= $_.Exception.Message}
        }
        if($rollbackErrors.Count){throw "Installation interrompue ; restauration incomplete. Sauvegardes : $backup. $($rollbackErrors -join '; ')"}
        throw "Installation annulee et fichiers restaures : $($original.Exception.Message)"
    }finally{foreach($item in $items){Remove-Item -LiteralPath $item.temp -Force -ErrorAction SilentlyContinue}}
    Say "Version $($manifest.version) installee. Sauvegarde : $backup. Les reglages et la progression n'ont pas ete modifies. Relance le launcher."
    return $true
}
$lock=$null
$download=$null
try{
    if(!(Test-Path -LiteralPath $root -PathType Container)){throw 'Installation introuvable.'}
    if(Get-Process -Name 'coroq-engine' -ErrorAction SilentlyContinue){if(!$Auto){Say 'Ferme le jeu avant la mise a jour.'};return $false}
    if(!$Package){
        $cfgPath=Join-Path $root 'update.json'
        $cfg=if(Test-Path -LiteralPath $cfgPath){Get-Content -LiteralPath $cfgPath -Raw|ConvertFrom-Json}else{$null}
        if($Auto -and ($null -eq $cfg -or $cfg.autoUpdate -ne $true)){return $false}
        $repo=[string]$cfg.depot
        if(!$repo){if(!$Auto){& (Join-Path $root 'Update.ps1')|Out-Null};return $false}
        if($repo -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'){throw 'Depot GitHub invalide.'}
    }
    $lock=[IO.File]::Open((Join-Path $root 'update.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    if($Package){return (InstallPackage $Package '')}
    [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $header=@{'User-Agent'='LeonidaPoliceDuty'}
    $release=Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -Headers $header -TimeoutSec 15 -UseBasicParsing
    if([string]$release.tag_name -notmatch '^v(\d+\.\d+\.\d+)$'){throw 'Tag de version invalide.'}
    $version=$Matches[1]
    if([version]$version -le (CurrentVersion)){if(!$Auto){Say "Leonida Police Duty est a jour ($version)."};return $false}
    $assets=@($release.assets|Where-Object{$_.name -ceq 'LPD-Release.zip'})
    if($assets.Count -ne 1){throw 'Cette release ne contient pas le paquet complet LPD-Release.zip.'}
    $asset=$assets[0]
    if([string]$asset.digest -notmatch '^sha256:([a-fA-F0-9]{64})$'){throw 'Digest SHA-256 GitHub absent.'}
    $expected=$Matches[1]
    if($asset.size -le 0 -or $asset.size -gt 4194304){throw 'Taille de paquet invalide.'}
    $url=[uri]$asset.browser_download_url
    if($url.Scheme -ne 'https' -or $url.Host -ne 'github.com' -or !$url.AbsolutePath.StartsWith("/$repo/releases/download/",[StringComparison]::OrdinalIgnoreCase)){throw 'URL de paquet invalide.'}
    $download=[IO.Path]::GetTempFileName()
    Invoke-WebRequest -Uri $url.AbsoluteUri -Headers $header -OutFile $download -TimeoutSec 60 -UseBasicParsing
    if((Get-Item -LiteralPath $download).Length -ne $asset.size -or (Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne $expected){throw 'Telechargement incomplet ou modifie.'}
    return (InstallPackage $download $version)
}catch{
    Say $_.Exception.Message
    if($Package){throw}
    return $false
}finally{
    if($lock){$lock.Dispose()}
    if($download){Remove-Item -LiteralPath $download -Force -ErrorAction SilentlyContinue}
}
