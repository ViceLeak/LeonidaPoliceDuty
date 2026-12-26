# Creer le depot et publier une version du mod sous le compte GitHub du joueur.
param([string]$Nom='LeonidaPoliceDuty')
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$mod=Join-Path $root 'mod\LeonidaPoliceDuty.luau'
if (!(Get-Command gh -ErrorAction SilentlyContinue) -or !(Get-Command git -ErrorAction SilentlyContinue)) {throw 'Installe GitHub CLI (winget install GitHub.cli) et Git (winget install Git.Git), puis relance PowerShell.'}
gh auth status --hostname github.com
if ($LASTEXITCODE -ne 0) {throw 'Connecte-toi avec : gh auth login --hostname github.com --web'}
$owner=(& gh api user --jq '.login')
if ($LASTEXITCODE -ne 0 -or $owner -notmatch '^[A-Za-z0-9-]+$') {throw 'Compte GitHub non identifie.'}
if ($Nom -notmatch '^[A-Za-z0-9_.-]+$') {throw 'Nom de depot invalide.'}
$repo="$owner/$Nom"
$code=[IO.File]::ReadAllText($mod)
if ($code -notmatch 'Version active : (\d+\.\d+\.\d+)') {throw 'Version introuvable.'}
# La derniere ligne de version est la version actuelle.
$version=([regex]::Matches($code,'Version active : (\d+\.\d+\.\d+)')|Select-Object -Last 1).Groups[1].Value
$tag="v$version"
Write-Host "Publication PUBLIQUE : https://github.com/$repo ($tag). Seuls les fichiers explicitement listes seront publies."
Write-Host 'Aucun fichier du jeu, jeton, log, voix generee ou profil ne sera publie.'
if ((Read-Host 'Tape PUBLIER pour autoriser la publication de TON code') -cne 'PUBLIER'){return}
$stage=Join-Path $root 'publication'
$null=New-Item -ItemType Directory -Path $stage -Force
$allow=@('mod\LeonidaPoliceDuty.luau','launcher\Update.ps1','launcher\LauncherSettings.ps1','launcher\Launcher.cs','outils\Installer-1.4.7.ps1','outils\Installer.ps1','outils\Creer-Voix.ps1','outils\Publier-GitHub.ps1','LICENCE-VISE.txt','REPRISE.md','README-1.4.7.md')
foreach($rel in $allow){
    $dest=Join-Path $stage $rel
    $null=New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force
    Copy-Item -LiteralPath (Join-Path $root $rel) -Destination $dest -Force
}
# Le dossier publication est dedie. Ne jamais utiliser git add .
function Check([string]$action){if($LASTEXITCODE -ne 0){throw "Echec : $action"}}
Push-Location $stage
try{
    if(!(Test-Path '.git')){git init -b main;Check 'git init'}
    git add -- @allow;Check 'git add'
    git diff --cached --quiet
    if($LASTEXITCODE -eq 1){git commit -m "Leonida Police Duty $version";Check 'git commit'}
    elseif($LASTEXITCODE -ne 0){throw 'Impossible de verifier les changements Git.'}
    $remote=$null; $remotes=@(& git remote); Check "git remote"; if($remotes -contains "origin"){$remote=& git remote get-url origin; Check "git remote get-url"}
    if($remote){
        if($remote -notin @("https://github.com/$repo.git","https://github.com/$repo","git@github.com:$repo.git")){throw 'Le depot distant existant ne correspond pas au compte choisi.'}
        git push -u origin main;Check 'git push'
    }else{
        gh repo create $repo --public --source=. --remote=origin --push --description 'Leonida Police Duty - ViceLagon';Check 'creation du depot'
    }
    $tags=@(& gh api "repos/$repo/releases" --paginate --jq ".[].tag_name"); Check "verification des releases"
    if($tags -contains $tag){throw "La release $tag existe deja. Augmente la version avant de publier."}
    gh release create $tag 'mod/LeonidaPoliceDuty.luau' --repo $repo --title "Leonida Police Duty $version" --notes "Version $version - voir README-1.4.7.md." --latest
    Check 'publication de la release'
}finally{Pop-Location}
$local=Join-Path $env:LOCALAPPDATA 'ViceLagon\LeonidaPoliceDuty'
if(Test-Path -LiteralPath $local){
    $config=Join-Path $local 'update.json'
    $obj=@{}
    if(Test-Path -LiteralPath $config){$old=Get-Content -LiteralPath $config -Raw|ConvertFrom-Json;foreach($p in $old.PSObject.Properties){$obj[$p.Name]=$p.Value}}
    $obj.depot=$repo;$obj.autoUpdate=$true
    $temp="$config.$([guid]::NewGuid().ToString('N')).tmp"
    try{[IO.File]::WriteAllText($temp,($obj|ConvertTo-Json -Depth 10),[Text.UTF8Encoding]::new($false));if(Test-Path -LiteralPath $config){[IO.File]::Replace($temp,$config,("$temp.bak"))}else{[IO.File]::Move($temp,$config)}}finally{Remove-Item $temp -Force -ErrorAction SilentlyContinue}
}
Write-Host "Depot publie : https://github.com/$repo/releases" -ForegroundColor Green
