from pathlib import Path
import base64, hashlib, json, zipfile, textwrap, re, sys
p=Path(__file__).parent
version=sys.argv[1]
if not re.fullmatch(r'\d+\.\d+\.\d+',version): raise SystemExit('Invalid version')
files=p/'payload'
names=sorted(x.name for x in files.iterdir() if x.is_file() and x.name!='manifest.json')
manifest={'version':version,'files':{n:hashlib.sha256((files/n).read_bytes()).hexdigest().upper() for n in names}}
(files/'manifest.json').write_text(json.dumps(manifest,indent=2))
archive=p/'payload.zip'
with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED) as z:
    for f in sorted(files.iterdir()):
        if f.is_file():
            info=zipfile.ZipInfo(f.name,(2026,1,1,0,0,0))
            info.compress_type=zipfile.ZIP_DEFLATED
            z.writestr(info,f.read_bytes())
with zipfile.ZipFile(archive) as z:
    assert z.testzip() is None
    for name in names:assert hashlib.sha256(z.read(name)).hexdigest().upper()==manifest['files'][name]
raw=archive.read_bytes()
script=(p/'setup_template.ps1').read_text().replace('__VERSION__',version).replace('__PAYLOAD_BASE64__','\n'.join(textwrap.wrap(base64.b64encode(raw).decode(),100))).replace('__PAYLOAD_HASH__',hashlib.sha256(raw).hexdigest().upper())
script=script.encode('utf-8-sig')
(p/'setup.ps1').write_bytes(script)
with (p/'setup_payload.h').open('w') as f:
    f.write('static const unsigned char setup_payload[] = {\n')
    for off in range(0,len(script),24):f.write(','.join(str(n) for n in script[off:off+24])+',\n')
    f.write('};\n')
print('Embedded archive:',len(raw),'script:',len(script))
