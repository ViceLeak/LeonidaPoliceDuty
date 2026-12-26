# Build, publish and install a complete LPD release; no game or configuration files are published.
param([string]$Version='1.4.8',[switch]$InstallOnly)
$ErrorActionPreference='Stop'
if($Version -notmatch '^\d+\.\d+\.\d+$'){throw 'Numero de version invalide.'}
$tag="v$Version"
$root=Join-Path $env:LOCALAPPDATA 'ViceLagon\LeonidaPoliceDuty'
$config=Join-Path $root 'update.json'
$activeMod=Join-Path $root 'Bridge-Test-07\VISE-Runner-Bundle-0.9.0-windows-x64\scripts\LeonidaPoliceDuty.luau'
if(!(Test-Path -LiteralPath $activeMod -PathType Leaf) -or !(Test-Path -LiteralPath (Join-Path $root 'Launcher.ps1') -PathType Leaf)){throw 'Installation LPD introuvable.'}
if(Get-Process -Name 'coroq-engine' -ErrorAction SilentlyContinue){throw 'Ferme le jeu et les launchers avant de continuer.'}
if(!(Test-Path -LiteralPath $config -PathType Leaf)){throw 'Configuration GitHub introuvable. Configure le depot dans les parametres.'}
$cfg=Get-Content -LiteralPath $config -Raw|ConvertFrom-Json
$repo=[string]$cfg.depot
if($repo -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$'){throw 'Depot public GitHub invalide.'}
$v=[regex]::Matches([IO.File]::ReadAllText($activeMod),'Version active : (\d+\.\d+\.\d+)')
if(!$v.Count -or [version]$v[$v.Count-1].Groups[1].Value -gt [version]$Version){throw 'Version locale incompatible ou plus recente.'}
$names=@('Launcher.ps1','Play.ps1','LauncherSettings.ps1','Update.ps1','Update-Release.ps1','LeonidaPoliceDuty.luau')
$source=Join-Path $PSScriptRoot 'release-files'
$repoSource=Split-Path $PSScriptRoot -Parent
$work=Join-Path $env:LOCALAPPDATA ('ViceLagon\LPD-Projects\Publish-'+$tag+'-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
$stage=Join-Path $work 'package'
New-Item -ItemType Directory -Path $stage -Force|Out-Null
$manifest=[ordered]@{version=$Version;files=[ordered]@{}}
foreach($name in $names){
    if(Test-Path -LiteralPath $source -PathType Container){$from=Join-Path $source $name}
    elseif($name -eq 'LeonidaPoliceDuty.luau'){$from=Join-Path $repoSource ('mod\'+$name)}
    else{$from=Join-Path $repoSource ('launcher\'+$name)}
    if(!(Test-Path -LiteralPath $from -PathType Leaf)){throw "Source manquante : $name"}
    $to=Join-Path $stage $name
    Copy-Item -LiteralPath $from -Destination $to
    $manifest.files[$name]=(Get-FileHash -LiteralPath $to -Algorithm SHA256).Hash
    if($name.EndsWith('.ps1')){
        $tokens=$null;$errors=$null
        [void][System.Management.Automation.Language.Parser]::ParseFile($to,[ref]$tokens,[ref]$errors)
        if($errors.Count){throw "Syntaxe invalide ($name) : $($errors|Out-String)"}
    }
}
$modText=[IO.File]::ReadAllText((Join-Path $stage 'LeonidaPoliceDuty.luau'))
$versions=[regex]::Matches($modText,'Version active : (\d+\.\d+\.\d+)')
if(!$versions.Count -or $versions[$versions.Count-1].Groups[1].Value -ne $Version){throw 'Le numero de version dans le Luau doit correspondre au tag.'}
[IO.File]::WriteAllText((Join-Path $stage 'manifest.json'),($manifest|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
Add-Type -AssemblyName System.IO.Compression.FileSystem
$package=Join-Path $work 'LPD-Release.zip'
[IO.Compression.ZipFile]::CreateFromDirectory($stage,$package)
function Check([string]$label){if($LASTEXITCODE -ne 0){throw "Echec : $label (code $LASTEXITCODE)"}}
if(!$InstallOnly){
    if(!(Get-Command gh -ErrorAction SilentlyContinue) -or !(Get-Command git -ErrorAction SilentlyContinue)){throw 'GitHub CLI ou Git introuvable.'}
    $owner=& gh api user --jq '.login';Check 'compte GitHub'
    $id=& gh api user --jq '.id';Check 'identifiant GitHub'
    if($owner -notmatch '^[A-Za-z0-9-]+$' -or $id -notmatch '^\d+$' -or ($repo.Split('/')[0] -ne $owner)){throw 'Le depot configure doit appartenir au compte GitHub connecte.'}
    $infoJson=& gh repo view $repo --json nameWithOwner,visibility,defaultBranchRef;Check 'verification du depot'
    $info=($infoJson -join "`n")|ConvertFrom-Json
    if($info.nameWithOwner -ne $repo -or $info.visibility -ne 'PUBLIC'){throw 'Le depot doit etre public et correspondre a la configuration.'}
    $branch=[string]$info.defaultBranchRef.name
    if($branch -notmatch '^[A-Za-z0-9_.-]+$'){throw 'Branche principale inattendue.'}
    $tags=@(& gh api "repos/$repo/releases" --paginate --jq '.[].tag_name');Check 'lecture des releases'
    if($tags -contains $tag){throw "La release $tag existe deja. Pour reinstaller uniquement le paquet local : -InstallOnly. Aucun tag distant ne sera remplace."}
    foreach($t in $tags){if($t -match '^v(\d+\.\d+\.\d+)$' -and [version]$Matches[1] -gt [version]$Version){throw 'Une version plus recente est deja publiee.'}}
    $checkout=Join-Path $work 'publication'
    Write-Host "Publication publique vers https://github.com/$repo ($tag). Seuls les fichiers sources du paquet seront envoyes." -ForegroundColor Cyan
    gh auth setup-git;Check 'authentification Git'
    git clone --single-branch --branch $branch "https://github.com/$repo.git" $checkout;Check 'clone du depot'
    Push-Location $checkout
    try{
        git config user.name $owner;Check 'identite Git'
        git config user.email "${id}+${owner}@users.noreply.github.com";Check 'adresse Git'
        git config core.autocrlf false;Check 'configuration Git'
        $remoteTag=@(& git ls-remote --tags origin "refs/tags/$tag");Check 'verification du tag'
        if($remoteTag.Count){throw "Le tag $tag existe deja."}
        $allow=@()
        foreach($name in $names){
            $rel=if($name -eq 'LeonidaPoliceDuty.luau'){'mod/'+$name}else{'launcher/'+$name}
            $dest=Join-Path $checkout $rel
            New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force|Out-Null
            Copy-Item -LiteralPath (Join-Path $stage $name) -Destination $dest -Force
            $allow+=$rel
        }
        New-Item -ItemType Directory -Path (Join-Path $checkout 'outils') -Force|Out-Null
        Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $checkout 'outils\Publier-Release.ps1') -Force
        $allow+='outils/Publier-Release.ps1'
        $readme=@"
# Leonida Police Duty $Version - Complete updates

The full release contains the launcher scripts and the Luau mod. The existing EXE wrapper, background, watcher and VISE installation remain in place. Local update.json, saved game paths, logs, saves, profiles and game files are never included.

At startup the launcher verifies the GitHub asset SHA-256, version, manifest and script syntax, backs up changed files, then installs the full package. The launcher restarts if needed. No automatic downgrade.

For later releases, edit the intended sources in launcher/ and mod/, update the Luau version marker, then run outils/Publier-Release.ps1 -Version X.Y.Z from the maintainer's authenticated Windows PC. Do not edit or republish existing release tags.

COROQ 1.5.1: passing a selected executable to Coroq.exe uses its native library import and launch path. Existing installations are reused by COROQ; a new game installation may need its own preparation or hook settings.
"@
        [IO.File]::WriteAllText((Join-Path $checkout 'README-Updates.md'),$readme,[Text.UTF8Encoding]::new($false))
        $allow+='README-Updates.md'
        git add -- @allow;Check 'git add'
        git diff --cached --quiet
        if($LASTEXITCODE -eq 1){git commit -m "Leonida Police Duty $Version - Complete updates";Check 'git commit'}
        elseif($LASTEXITCODE -ne 0){throw 'Verification Git impossible.'}
        git push origin $branch;Check 'git push'
        $commit=& git rev-parse HEAD;Check 'revision Git'
        gh release create $tag $package (Join-Path $stage 'LeonidaPoliceDuty.luau') --repo $repo --target $commit --title "Leonida Police Duty $Version" --notes "Full launcher and mod update. Native COROQ game import, saved game path, SHA-256 checks and automatic backups." --latest
        Check 'publication de la release'
    }finally{Pop-Location}
    Write-Host "Release publiee : https://github.com/$repo/releases/tag/$tag" -ForegroundColor Green
}
# The updater accepts the trusted local build only for the maintainer's bootstrap.
$installed=& (Join-Path $stage 'Update-Release.ps1') -Package $package -InstallRoot $root
if($installed -ne $true){throw "Installation locale interrompue. Paquet conserve : $package"}
# Preserve every existing local key, including gameFile.
$latest=Get-Content -LiteralPath $config -Raw|ConvertFrom-Json
$settings=@{}
foreach($prop in $latest.PSObject.Properties){$settings[$prop.Name]=$prop.Value}
if($settings.depot -ne $repo){throw 'Le depot local a change pendant la publication. Reglages non modifies.'}
if($settings.autoUpdate -ne $true){
    $settings.autoUpdate=$true
    $temp="$config.$([guid]::NewGuid().ToString('N')).tmp"
    try{
        [IO.File]::WriteAllText($temp,($settings|ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false))
        [IO.File]::Replace($temp,$config,("$temp.bak"))
    }finally{Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}
}
Write-Host "Leonida Police Duty $Version installee. Mises a jour completes activees." -ForegroundColor Green
Write-Host "Fichiers de travail : $work"
