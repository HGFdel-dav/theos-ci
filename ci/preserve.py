"""Debian 2.0. Preserve all original records except the inner menu, not extracted filesystem ownership.
Only the Ubuntu packaging job receives verified release binaries. No device input.
"""
import io, gzip, hashlib, lzma, tarfile
from pathlib import Path
import author as a

ADDED=(a.L+'.dylib',a.L+'.plist')
NAMES=(b'debian-binary',b'control.tar.gz',b'data.tar.lzma')
OLD=(501,20,'root','wheel')
NEW=(0,0,'root','wheel')

def owner(f): return f.uid,f.gid,f.uname,f.gname

def check(v,why):
    if not v: raise ValueError(why)

def ar_parts(raw):
    check(raw.startswith(b'!<arch>\n'),'ar magic')
    pos=8;parts=[]
    for want in NAMES:
        h=raw[pos:pos+60]; pos+=60
        check(len(h)==60 and h[58:]==b'`\n' and h[:16].rstrip()==want,'ar name/order')
        size=int(h[48:58]);check(0<size<=8000000 and pos+size<=len(raw),'ar bounds')
        parts.append(raw[pos:pos+size]);pos+=size
        if size&1:
            check(raw[pos:pos+1]==b'\n','padding');pos+=1
    check(pos==len(raw) and parts[0]==b'2.0\n','extra ar data or format')
    return parts

def record_bytes(raw,n):
    with tarfile.open(mode='r:',fileobj=io.BytesIO(raw)) as t:
        src=list(t)
        check(len(src)==n and len(raw)-t.offset>=1024 and not any(raw[t.offset:]),'base terminator')
        check(all(owner(i)==OLD and i.type in (tarfile.DIRTYPE,tarfile.REGTYPE) for i in src),'unexpected original')
        return raw[:t.offset]

def original_records(base):
    src=Path(base).read_bytes()
    check(hashlib.sha256(src).hexdigest()==a.BASE,'wrong author file')
    _,ctrl,data=ar_parts(src)
    return record_bytes(gzip.decompress(ctrl),2),record_bytes(lzma.decompress(data,format=lzma.FORMAT_ALONE),27)

def padded(blob): return blob+bytes((-len(blob))%512)

def extra(name,mode,b,stamp):
    t=tarfile.TarInfo(name);t.mtime=stamp;t.mode=mode
    t.uid,t.gid,t.uname,t.gname=NEW
    if b is None: t.type=tarfile.DIRTYPE;b=b''
    t.size=len(b)
    return t.tobuf(format=tarfile.USTAR_FORMAT)+padded(b)

def patched_root(base,original):
    with tarfile.open(mode='r:',fileobj=io.BytesIO(original+bytes(1024))) as t:
        item,=[i for i in t if str(Path(i.name))==a.R]
        h=bytearray(original[item.offset:item.offset_data]);check(len(h)==512,'menu header')
        value=a.plan(base)[a.R][1]
        h[124:136]=b'%011o\0'%len(value);h[148:156]=b' '*8
        h[148:156]=b'%06o\0 '%sum(h)
        end=item.offset_data+((item.size+511)//512)*512
        return original[:item.offset]+bytes(h)+padded(value)+original[end:]

def data_records(base,files,stamp):
    a.verify(files,base)
    _,original=original_records(base)
    prefix=patched_root(base,original)
    added=b''.join(extra(k,*files[k],stamp) for k in ADDED)
    return prefix+added+bytes(1024)

def control_records(base,text):
    original,_=original_records(base)
    # The two legacy headers are preserved except size and checksum of control.
    check(0<len(text)<10000 and text.endswith(b'\n'),'control text')
    h=bytearray(original[512:1024])
    check(h[:100].rstrip(b'\0')==b'control' and h[345:500].rstrip(b'\0')==b'.','control prefix/name')
    h[124:136]=b'%011o\0'%len(text);h[148:156]=b' '*8
    h[148:156]=b'%06o\0 '%sum(h)
    return original[:512]+bytes(h)+padded(text)+bytes(1024)

def verify_records(base,ctrl,payload,metadata):
    _,original=original_records(base);prefix=patched_root(base,original)
    check(ctrl==control_records(base,metadata),'control headers/bytes')
    check(payload.startswith(prefix),'changed original tar records')
    with tarfile.open(mode='r:',fileobj=io.BytesIO(payload)) as t:
        items=list(t)
        added=items[27:]
        check(len(items)==29 and tuple(i.name for i in added)==ADDED,'extra or missing entries')
        check(all(i.type==tarfile.REGTYPE for i in added),'extension types')
        check(all(owner(i)==NEW and i.mode in (0o755,0o644) for i in added),'extension metadata')
        check(payload[t.offset:]==bytes(1024),'trailing data')
    return dict(unchanged_files=17,original_dirs=9,resource_prefix_bytes=len(prefix),
                resource_prefix_sha256=hashlib.sha256(prefix).hexdigest(),additions=list(ADDED))

def build(base,dest,files,metadata,stamp):
    check(0<stamp<2**32,'invalid build date')
    ctrl=control_records(base,metadata);payload=data_records(base,files,stamp)
    verify_records(base,ctrl,payload,metadata)
    parts=[b'2.0\n',gzip.compress(ctrl,mtime=stamp),lzma.compress(payload,format=lzma.FORMAT_ALONE,preset=6)]
    output=bytearray(b'!<arch>\n')
    for name,data in zip(NAMES,parts):
        output+=b'%-16s%-12d%-6d%-6d%-8o%-10d`\n'%(name,stamp,0,0,0o100644,len(data))
        output+=data
        if len(data)&1:output+=b'\n'
    check(ar_parts(bytes(output))==parts,'ar readback')
    with Path(dest).open('xb') as f:f.write(output)
