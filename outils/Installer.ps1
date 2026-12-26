param([string]$Vise)
$ErrorActionPreference = "Stop"
$utf8 = New-Object System.Text.UTF8Encoding($false)
if (-not $Vise) { $Vise = Read-Host "Chemin du dossier VISE (celui qui contient vise.ini)" }
$Vise = $Vise.Trim().Trim([char]34)
$ini = Join-Path $Vise "vise.ini"
$scripts = Join-Path $Vise "scripts"
if (-not (Test-Path -LiteralPath $ini) -or -not (Test-Path -LiteralPath $scripts)) { Write-Host "vise.ini ou le dossier scripts est introuvable ici : rien n'a ete modifie." -ForegroundColor Yellow; return }
foreach ($lib in "npc_director.luau", "game_ui.luau") {
    if (-not (Get-ChildItem -LiteralPath $scripts -Filter $lib -File -Recurse)) { Write-Host "Il manque $lib dans VISE : rien n'a ete modifie." -ForegroundColor Yellow; return }
}
$t = [IO.File]::ReadAllText($ini, $utf8)
$n = $t
foreach ($r in @(@("max_source_bytes", 1048576), @("max_memory_bytes", 33554432))) {
    $motif = "(?m)^([ \t]*" + $r[0] + "[ \t]*=[ \t]*)(\d+)"
    if ($n -match $motif) { if ([long]$Matches[2] -lt $r[1]) { $n = [regex]::Replace($n, $motif, ('${1}' + $r[1])) } }
    elseif ($n -match "(?m)^\[vise\][ \t]*\r?$") { $n = [regex]::Replace($n, "(?m)^\[vise\][ \t]*\r?$", ("[vise]`r`n" + $r[0] + " = " + $r[1])) }
    else { $n = $n.TrimEnd() + "`r`n[vise]`r`n" + $r[0] + " = " + $r[1] + "`r`n" }
}
if ($n -ne $t) {
    if (-not (Test-Path -LiteralPath "$ini.avant-lpd")) { Copy-Item -LiteralPath $ini -Destination "$ini.avant-lpd" }
    [IO.File]::WriteAllText($ini, $n, $utf8)
}
$cible = Join-Path $scripts "LeonidaPoliceDuty.luau"
if (Test-Path -LiteralPath $cible) { Copy-Item -LiteralPath $cible -Destination "$cible.avant-1.4.7" -Force }
Copy-Item -LiteralPath (Join-Path $PSScriptRoot "..\mod\LeonidaPoliceDuty.luau") -Destination $cible -Force
Write-Host "Leonida Police Duty 1.4.7 est installe. Lance maintenant Creer-Voix.ps1 pour la voix du central." -ForegroundColor Green
