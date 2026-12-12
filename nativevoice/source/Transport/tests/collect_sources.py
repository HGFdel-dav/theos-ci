from pathlib import Path
from urllib.request import urlopen
import hashlib, json, tarfile
BASE=Path(__file__).resolve().parent.parent
COMMIT='c906e53d0b32c195f87afbd965313f6d3f3b71cb'
RAW=f'https://raw.githubusercontent.com/J3n5en/voicekey/{COMMIT}/'
FILES={'wetype.rs':'crates/core/src/wetype.rs','pb.rs':'crates/core/src/pb.rs','ws.rs':'crates/core/src/ws.rs','opus.rs':'crates/core/src/opus.rs','util.rs':'crates/core/src/util.rs','Cargo.lock':'Cargo.lock','LICENSE':'LICENSE','core-Cargo.toml':'crates/core/Cargo.toml'}
out=BASE/'vendor/upstream'; out.mkdir(parents=True,exist_ok=True)
records=[]
for name, path in FILES.items():
    data=urlopen(RAW+path,timeout=30).read(4*1024*1024)
    if name=='wetype.rs':
        reference=Path('/var/minis/shared/keyboard-wechat-voice-research-20261212/parent/sources/crates_core_src_wetype.rs').read_bytes()
        assert data==reference,'Pinned upstream wetype differs from supplied source'
    (out/name).write_bytes(data)
    records.append(dict(path=str((out/name).relative_to(BASE)),url=RAW+path,sha256=hashlib.sha256(data).hexdigest()))
crate=BASE/'vendor/audiopus_sys-0.2.2.crate'
# Only extract data files from an existing crate archive, never execute its scripts.
with tarfile.open(crate,'r:gz') as tf:
    for m in tf.getmembers():
        p=Path(m.name)
        assert not p.is_absolute() and '..' not in p.parts
        assert m.isdir() or m.isfile(), 'No links/devices allowed'
        dest=BASE/'vendor'/p
        if m.isdir(): dest.mkdir(parents=True,exist_ok=True)
        else:
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_bytes(tf.extractfile(m).read())
records.append(dict(path=str(crate.relative_to(BASE)),url='https://static.crates.io/crates/audiopus_sys/audiopus_sys-0.2.2.crate',sha256=hashlib.sha256(crate.read_bytes()).hexdigest(),note='Existing archive, extracted as data only; checksum checked against fixed upstream Cargo.lock by offline contract test.'))
(BASE/'SOURCES.json').write_text(json.dumps({'commit':COMMIT,'sources':records},indent=2)+'\n')
print('Pinned source SHA-256 recorded; wetype equals supplied source; crate extracted as inert source data.')
