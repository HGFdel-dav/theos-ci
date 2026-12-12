from pathlib import Path
from urllib.request import urlopen
import json,hashlib
P=Path(__file__).resolve().parent.parent
urls={
 'tokio-tungstenite-v0.24.0-lib.rs':'https://raw.githubusercontent.com/snapview/tokio-tungstenite/v0.24.0/src/lib.rs',
 'tokio-tungstenite-v0.24.0-connect.rs':'https://raw.githubusercontent.com/snapview/tokio-tungstenite/v0.24.0/src/connect.rs',
 'tokio-tungstenite-v0.24.0-Cargo.toml':'https://raw.githubusercontent.com/snapview/tokio-tungstenite/v0.24.0/Cargo.toml',
 'tungstenite-v0.24.0-protocol.rs':'https://raw.githubusercontent.com/snapview/tungstenite-rs/v0.24.0/src/protocol/mod.rs',
 'futures-util-0.3.34-Cargo.toml':'https://raw.githubusercontent.com/rust-lang/futures-rs/0.3.34/futures-util/Cargo.toml',
}
records=[]
for name,url in urls.items():
    try:
        data=urlopen(url,timeout=30).read(1024*1024)
    except Exception as e:
        print(name,type(e).__name__);continue
    dest=P/'vendor/api-reference'/name;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(data)
    records.append({'path':str(dest.relative_to(P)),'url':url,'sha256':hashlib.sha256(data).hexdigest()})
(P/'API-SOURCES.json').write_text(json.dumps(records,indent=2)+'\n')
print('Read-only API reference files',len(records))
