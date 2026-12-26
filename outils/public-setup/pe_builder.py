# Build PE32+ from fully linked, position-independent freestanding code.
from pathlib import Path
import struct, subprocess, sys
base=0x140000000
wd=Path(__file__).parent
kind=sys.argv[1]
obj=wd/(kind+'.o'); elf=wd/(kind+'.elf')
subprocess.run(['gcc','-c','-mabi=ms','-fshort-wchar','-ffreestanding','-fno-builtin','-fno-stack-protector','-fno-asynchronous-unwind-tables','-fno-unwind-tables','-fpie','-fno-ident','-Os',*(['-DSETUP'] if kind=='setup' else []),str(wd/'bootstrap.c'),'-o',str(obj)],check=True)
script=wd/'layout.ld'
script.write_text('''ENTRY(entry)
SECTIONS {
 . = 0x140001000;
 .text : { *(.text*) }
 . = ALIGN(0x1000);
 .rdata : { *(.rodata*) }
 . = ALIGN(0x1000);
 .data : { *(.data*) *(.got*) }
 . = ALIGN(0x1000);
 .bss : { *(.bss*) *(COMMON) }
 /DISCARD/ : { *(.comment*) *(.note*) *(.eh_frame*) }
}
''')
subprocess.run(['ld','-T',str(script),'-o',str(elf),str(obj)],check=True)
syms={a[2]:int(a[0],16) for line in subprocess.check_output(['nm','-n',str(elf)],text=True).splitlines() if len(a:=line.split())==3}
def align(x,n):return (x+n-1)//n*n
def pack(fmt,*args):return struct.pack('<'+fmt,*args)
sections=[]
for line in subprocess.check_output(['readelf','-SW',str(elf)],text=True).splitlines():
    import re
    m=re.match(r'\s*\[\s*\d+\]\s+(\.text|\.rdata|\.data|\.bss)\s+(\S+)\s+([0-9a-f]+)\s+([0-9a-f]+)\s+([0-9a-f]+)',line)
    if not m:continue
    name,typ,va,off,size=m.groups(); va=int(va,16)-base;off=int(off,16);size=int(size,16)
    data=b'' if typ=='NOBITS' else elf.read_bytes()[off:off+size]
    flags={'.text':0x60000020,'.rdata':0x40000040,'.data':0xc0000040,'.bss':0xc0000080}[name]
    sections.append([name,va,size,bytearray(data),flags])
sections.sort(key=lambda s:s[1])
assert all(s[1]%4096==0 for s in sections) and set(s[0] for s in sections)=={'.text','.rdata','.data','.bss'}
iarva=syms['winapi_iat']-base
dat=next(s for s in sections if s[0]=='.data')
assert dat[1]<=iarva and iarva+17*8<=dat[1]+dat[2]
groups=[('KERNEL32.dll',['GetSystemDirectoryW','GetEnvironmentVariableW','GetFileAttributesW','GetTempPathW','GetTempFileNameW','MoveFileW','CreateFileW','WriteFile','CloseHandle','CreateProcessW','WaitForSingleObject','GetExitCodeProcess','DeleteFileW','ExitProcess']),('USER32.dll',['MessageBoxW'])]
irva=align(max(s[1]+s[2] for s in sections),4096)
idata=bytearray(20*(len(groups)+1))
def add(data,alignment=1):
    while len(idata)%alignment:idata.append(0)
    off=len(idata);idata.extend(data);return irva+off
idx=0
for j,(dll,names) in enumerate(groups):
    nameva=add(dll.encode()+b'\0')
    thunks=[add(b'\0\0'+n.encode()+b'\0',2) for n in names]+[0]
    lookup=add(b''.join(pack('Q',t) for t in thunks),8)
    iat=iarva+idx*8
    for t in thunks:
        struct.pack_into('<Q',dat[3],iarva-dat[1]+idx*8,t);idx+=1
    struct.pack_into('<IIIII',idata,j*20,lookup,0,0,nameva,iat)
assert idx==17
sections.append(['.idata',irva,len(idata),idata,0xc0000040])
# All code is RIP-relative. A valid no-op relocation block permits ASLR.
relva=align(irva+len(idata),4096)
rel=bytearray(pack('IIHH',0x1000,12,0,0))
sections.append(['.reloc',relva,len(rel),rel,0x42000040])
peoff=128
headers=align(peoff+4+20+240+40*len(sections),512)
rptr=headers; raw=[]
for name,va,vs,content,flags in sections:
    rs=align(len(content),512) if content else 0
    raw.append((name,va,vs,content,flags,rs,rptr if rs else 0))
    rptr+=rs
image=align(max(s[1]+s[2] for s in sections),4096)
entry=syms['entry']-base
opt=pack('HBBIIIIIQIIHHHHHHIIIIHHQQQQII',0x20b,1,0,
    sum(s[5] for s in raw if s[4]&0x20),sum(s[5] for s in raw if s[4]&0x40),sum(align(s[2],512) for s in raw if s[4]&0x80),entry,0x1000,base,4096,512,6,0,1,0,6,0,0,image,headers,0,2,0x160,0x100000,0x1000,0x100000,0x1000,0,16)
assert len(opt)==112
dirs=[(0,0)]*16; dirs[1]=(irva,60);dirs[5]=(relva,len(rel));dirs[12]=(iarva,17*8)
opt+=b''.join(pack('II',*d) for d in dirs);assert len(opt)==240
dos=bytearray(peoff);dos[:2]=b'MZ';struct.pack_into('<I',dos,60,peoff)
head=dos+b'PE\0\0'+pack('HHIIIHH',0x8664,len(sections),0,0,0,240,0x22)+opt
for name,va,vs,content,flags,rs,rp in raw:
    head+=pack('8sIIIIIIHHI',name.encode(),vs,va,rs,rp,0,0,0,0,flags)
head+=bytes(headers-len(head))
for name,va,vs,content,flags,rs,rp in raw:
    if rs:head+=content+bytes(rs-len(content))
out=wd/(kind+'.exe');out.write_bytes(head);print(out,len(head))
