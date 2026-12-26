"""Validate the exact release package received from GitHub; assemble public setup."""
import argparse, hashlib, json, re, shutil, sys, zipfile
from pathlib import Path
parser=argparse.ArgumentParser()
parser.add_argument("archive",type=Path)
parser.add_argument("metadata",type=Path)
parser.add_argument("tag")
args=parser.parse_args()
m=re.fullmatch(r"v(\d+\.\d+\.\d+)",args.tag)
if not m: raise SystemExit("Expected vX.Y.Z tag")
version=m.group(1)
root=Path(__file__).resolve().parent
meta=json.loads(args.metadata.read_text(encoding="utf-8-sig"))
assert meta["tag_name"]==args.tag and not meta.get("draft"),"Wrong/draft release"
data=args.archive.read_bytes()
assets=[a for a in meta["assets"] if a["name"]=="LPD-Release.zip"]
assert len(assets)==1,"Missing or duplicate release package"
assert 0<len(data)<=4*1024*1024 and len(data)==assets[0]["size"],"Package size mismatch"
assert assets[0].get("digest","").lower()=="sha256:"+hashlib.sha256(data).hexdigest(),"Package digest mismatch"
names={"Launcher.ps1","Play.ps1","LauncherSettings.ps1","Update.ps1","Update-Release.ps1","LeonidaPoliceDuty.luau"}
payload=root/"payload"
if payload.exists():shutil.rmtree(payload)
payload.mkdir()
with zipfile.ZipFile(args.archive) as z:
    assert len(z.infolist())==len(names)+1 and set(z.namelist())==names|{"manifest.json"},"Unexpected entries"
    manifest=json.loads(z.read("manifest.json").decode("utf-8-sig"))
    assert manifest["version"]==version and set(manifest["files"])==names,"Manifest mismatch"
    for name in sorted(names):
        assert 0<z.getinfo(name).file_size<=2*1024*1024,"Entry size invalid"
        content=z.read(name)
        assert hashlib.sha256(content).hexdigest().lower()==manifest["files"][name].lower(),f"Corrupt entry: {name}"
        (payload/name).write_bytes(content)
mod=(payload/"LeonidaPoliceDuty.luau").read_bytes()
versions=re.findall(rb"Version active : (\d+\.\d+\.\d+)",mod)
assert versions and versions[-1].decode()==version,"Luau version mismatch"
# Public setup 1.4.9 was released with a setup-specific COROQ-path option.
# All later packages must contain this support themselves so automatic updates
# do not revert the selected executable location.
play=payload/"Play.ps1"
s=play.read_text(encoding="utf-8-sig")
if "coroqExe" not in s:
    if version!="1.4.9":raise SystemExit("Play.ps1 must preserve update.json.coroqExe; publish a corrected full release")
    anchor='    $cli = Join-Path $desktop "Coroq-windows-x64\\coroq-cli.exe"'
    if s.count(anchor)!=1:raise SystemExit("Legacy Play.ps1 is incompatible")
    patch="""
    # Public install: respect the COROQ executable selected in setup.
    $localConfig = Join-Path $root 'update.json'
    if (Test-Path -LiteralPath $localConfig) {
        $current = Get-Content -LiteralPath $localConfig -Raw | ConvertFrom-Json
        $coroqPath = [string]$current.coroqExe
        if ($coroqPath) {
            if (!(Test-Path -LiteralPath $coroqPath -PathType Leaf)) { throw "COROQ a ete deplace. Relance le programme d'installation pour selectionner son emplacement." }
            $cli = Join-Path (Split-Path $coroqPath -Parent) 'coroq-cli.exe'
            if (!(Test-Path -LiteralPath $cli -PathType Leaf)) { throw "COROQ CLI introuvable a cote de Coroq.exe." }
        }
    }
"""
    play.write_text(s.replace(anchor,anchor+patch),encoding="utf-8-sig")
for name in ("Background.img","GTA-VI-Logo.png","Creer-Voix.ps1","LICENCE-VISE.txt"):
    shutil.copyfile(root/"assets"/name,payload/name)
print("Verified exact release",args.tag,hashlib.sha256(data).hexdigest())
