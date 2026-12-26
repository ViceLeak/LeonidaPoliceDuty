"""Static check: PE32+ header, exact script/payload hashes, version and repo."""
from pathlib import Path
import base64,hashlib,json,re,struct,sys,zipfile
root=Path(__file__).resolve().parent
version=sys.argv[1]
exe=(root/"setup.exe").read_bytes()
assert exe[:2]==b"MZ"
offset=struct.unpack_from("<I",exe,60)[0]
assert exe[offset:offset+4]==b"PE\0\0" and struct.unpack_from("<H",exe,offset+4)[0]==0x8664
assert struct.unpack_from("<H",exe,offset+24)[0]==0x20b
script=(root/"setup.ps1").read_bytes()
assert exe.count(script)==1,"Embedded script mismatch"
text=script.decode("utf-8-sig")
assert "__VERSION__" not in text and "ViceLeak/LeonidaPoliceDuty" in text
assert '"version":"'+version+'"' in text
raw=base64.b64decode(text.split("$encoded=@'\n",1)[1].split("\n'@",1)[0])
assert raw==(root/"payload.zip").read_bytes()
assert hashlib.sha256(raw).hexdigest().upper() in text
with zipfile.ZipFile(root/"payload.zip") as z:
    assert z.testzip() is None
    manifest=json.loads(z.read("manifest.json"))
    assert manifest["version"]==version
    assert len(manifest["files"])==11 and len(z.namelist())==12
    for name,expected in manifest["files"].items():assert hashlib.sha256(z.read(name)).hexdigest().upper()==expected
    versions=re.findall(rb"Version active : (\d+\.\d+\.\d+)",z.read("LeonidaPoliceDuty.luau"))
    assert versions[-1].decode()==version
    assert z.read("LeonidaPoliceDuty.exe")[:2]==b"MZ"
print("PE32+ and payload verified",version,hashlib.sha256(exe).hexdigest())
