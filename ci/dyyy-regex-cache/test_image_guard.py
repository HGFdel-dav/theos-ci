#!/usr/bin/env python3
"""Real candidate image bad byte copies must be rejected; no signing/installation."""
import argparse, hashlib, json, pathlib, struct, subprocess, sys, tempfile
HERE=pathlib.Path(__file__).resolve().parent
p=argparse.ArgumentParser(); p.add_argument('--image',required=True); p.add_argument('--output',required=True); args=p.parse_args()
data=pathlib.Path(args.image).read_bytes(); OUT=pathlib.Path(args.output); OUT.mkdir(parents=True,exist_ok=True)
wide=data[:4]==b'\xca\xfe\xba\xbf'; step=32 if wide else 20
entry=8+step; fields=struct.unpack_from('>IIQQII' if wide else '>5I',data,entry); offset=fields[2]
cmds=struct.unpack_from('<I',data,offset+16)[0]; at=offset+32; signature=None
for _ in range(cmds):
    command,n=struct.unpack_from('<2I',data,at)
    if command==0x1d: signature=offset+struct.unpack_from('<I',data,at+8)[0]
    at+=n
assert signature is not None
count=struct.unpack_from('>I',data,signature+8)[0]; cd=None
for i in range(count):
    slot,start=struct.unpack_from('>2I',data,signature+12+8*i)
    if struct.unpack_from('>I',data,signature+start)[0]==0xfade0c02: cd=signature+start; break
assert cd is not None
variants=[]
bad=bytearray(data); bad[offset+8192+23]^=1; variants.append(('code_page_corrupt',bad,'code-page hash mismatch'))
bad=bytearray(data); bad[cd+36]=0; variants.append(('hash_size_zero',bad,'unsupported signature hash'))
bad=bytearray(data); slots=struct.unpack_from('>I',bad,cd+28)[0]; struct.pack_into('>I',bad,cd+28,slots+1); variants.append(('wrong_code_slots',bad,'CodeDirectory slot count'))
bad=bytearray(data); first=struct.unpack_from('>Q' if wide else '>I',data,8+8)[0]; struct.pack_into('>Q' if wide else '>I',bad,entry+8,first); variants.append(('overlapping_fat_slices',bad,'overlapping fat slices'))
bad=bytearray(data); struct.pack_into('>I',bad,entry+4,0); variants.append(('fat_architecture_lie',bad,'fat/thin architecture disagreement'))
bad=bytearray(data); struct.pack_into('>I',bad,cd+32,1); variants.append(('incomplete_code_limit',bad,'complete pre-signature region'))
results=[]
for name,bad,expected in variants:
    good=subprocess.run([sys.executable,'-S',str(HERE/'macho_verify.py'),args.image],stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=30)
    assert good.returncode==0,name+' good rejected'
    with tempfile.TemporaryDirectory(prefix='dyyy-real-image-bad-') as temp:
        source=pathlib.Path(temp)/'bad.dylib'; source.write_bytes(bad)
        result=subprocess.run([sys.executable,'-S',str(HERE/'macho_verify.py'),str(source)],stdout=subprocess.PIPE,stderr=subprocess.PIPE,timeout=30)
        error=result.stderr.decode(errors='replace')
        (OUT/(name+'-bad.log')).write_text(error)
        assert result.returncode==1 and 'IMAGE_VERIFY_FAIL:' in error and expected in error and 'Traceback' not in error,(name,result.returncode,error)
        results.append({'name':name,'good_exit':0,'bad_exit':1,'expected_refusal':expected,'mutant_sha256':hashlib.sha256(bad).hexdigest()})
    print('PASS_IMAGE_BAD_COPY',name,'good0 bad1',flush=True)
assert pathlib.Path(args.image).read_bytes()==data,'real image changed'
(OUT/'IMAGE-NEGATIVE-RESULT.json').write_text(json.dumps({'real_image_sha256':hashlib.sha256(data).hexdigest(),'cases':results,'image_unchanged':True},indent=2)+'\n')
