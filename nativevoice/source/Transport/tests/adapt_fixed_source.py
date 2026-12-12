from pathlib import Path
P=Path(__file__).resolve().parent.parent
u=(P/'vendor/upstream/wetype.rs').read_text()
header='''// Adapted from J3n5en/voicekey@c906e53d0b32c195f87afbd965313f6d3f3b71cb.
// Apache-2.0; see NOTICE. No filesystem identity, pooling, or audio retry.
use crate::pb::{self, PBuf};
use crate::ws::{self, Ws};
use crate::{curve as secp128r1, snappy};
use aes::cipher::{block_padding::Pkcs7, BlockDecryptMut, BlockEncryptMut, KeyInit};
use anyhow::{anyhow, bail, Result};
use futures_util::SinkExt;
use md5::Md5;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};
use tokio_tungstenite::tungstenite::Message;
const TEXT_LIMIT: usize=16*1024;
fn rand_lower(n: usize) -> String {
    use rand::Rng;
    let mut r=rand::thread_rng();
    (0..n).map(|_|(b'a'+r.gen_range(0..26u8)) as char).collect()
}
fn now_ms() -> u128 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default().as_millis()
}
static IDENTITY: OnceLock<Mutex<Option<Identity>>>=OnceLock::new();
fn identity() -> &'static Mutex<Option<Identity>> { IDENTITY.get_or_init(||Mutex::new(None)) }
'''
constants=u[u.index('const HOST:'):u.index('/// 微信输入法')]
body=u[u.index('struct VoicePacket'):u.index('mod snappy {')]
body=body.replace('#[derive(Serialize, Deserialize)]','#[derive(Clone)]')
body=body.replace('    dead: bool,\n','').replace('ws, dead: false, task:','ws, task:')
body=body.replace('let ws = ws::connect(&format!("wss://{HOST}/"), &[("Sec-WebSocket-Protocol", "wxws_pb")]).await?;', 'let ws = ws::connect().await?;')
a=body.index('        self.roundtrip("/timestamp"'); b=body.index('        let body = aes_enc(self.key()?, &[]);',a)
body=body[:a]+'''        let stamp=self.roundtrip("/timestamp", vec![], 0, "1", "").await?;
        if stamp.status!=200 { bail!("timestamp status"); }
        let saved=identity().lock().unwrap_or_else(|e|e.into_inner()).clone();
        if let Some(s)=saved {
            self.device=s.device;
            self.uin=s.uin;
            // Failure returns to caller; never reconnect or resend audio.
            self.exchange_key(false).await?;
        } else {
            self.register().await?;
            *identity().lock().unwrap_or_else(|e|e.into_inner())=
                Some(Identity{device:self.device.clone(),uin:self.uin.clone()});
        }
''' +body[b:]
body=body.replace('self.roundtrip("/api_v2", body, CMD_NOTIFY, "1", "").await?;', 'let reply=self.roundtrip("/api_v2", body, CMD_NOTIFY, "1", "").await?;\n        if reply.status!=200 { bail!("notify status"); }')
body=body.replace('f.string(2).ok_or_else', 'f.string(2, 66)?.ok_or_else')
body=body.replace('let token = f.string(4);','let token = f.string(4, 4096)?;')
body=body.replace('r.headers.get("Kb-CompressionType").or(r.headers.get("CompressionType"))','r.headers.get("kb-compressiontype").or(r.headers.get("compressiontype"))')
body=body.replace('f.string(4).unwrap_or_default(), f.string(14).unwrap_or_default()', 'f.string(4, TEXT_LIMIT)?.unwrap_or_default(), f.string(14, TEXT_LIMIT)?.unwrap_or_default()')
a=body.index('        let r = self.roundtrip_inner');b=body.index('    /// 一条 WSS',a)
body=body[:a]+'''        tokio::time::timeout(ws::REQUEST_TIMEOUT,
            self.roundtrip_inner(path, body, cmd, compress, token)).await?
    }

'''+body[b:]
body=body.replace('self.task += 1;', 'self.task = self.task.checked_add(1).ok_or_else(||anyhow!("task overflow"))?;')
# New borrowed parser avoids untrusted allocation multiplication and lossy text.
a=body.index('        let raw = ws::recv');b=body.index('\n    }\n}',a)
body=body[:a]+'''        let raw = ws::recv(&mut self.ws).await?;
        let envelope=pb::parse(&raw)?;
        if let Some(id)=envelope.varint(3) {
            if id!=task_id { bail!("reply task mismatch"); }
        }
        let fields=pb::parse(envelope.bytes(4).ok_or_else(||anyhow!("reply envelope"))?)?;
        let mut out=HashMap::new();
        let mut header_count=0usize;
        for (field,value) in &fields.0 {
            if *field==5 { continue; }
            let pb::Val::Bytes(d)=value else { continue };
            let Ok(kv)=pb::parse(d) else { continue };
            if let (Some((_,pb::Val::Bytes(k))),Some((_,pb::Val::Bytes(v))))=
                (kv.0.first(),kv.0.get(1)) {
                header_count+=1;
                if header_count>128 || k.len()>256 || v.len()>4096 || k.contains(&0) || v.contains(&0) {
                    bail!("reply header cap");
                }
                out.insert(std::str::from_utf8(k)?.to_ascii_lowercase(),std::str::from_utf8(v)?.to_owned());
            }
        }
        Ok(Reply{status:fields.varint(2).unwrap_or(0),headers:out,
            body:fields.bytes(5).unwrap_or_default().to_vec()})'''+body[b:]
# Replace AES constructors with checked key-length constructors.
body=body.replace('fn aes_enc(key: &[u8], data: &[u8]) -> Vec<u8> {\n    ecb::Encryptor::<aes::Aes256>::new(key.into()).encrypt_padded_vec_mut::<Pkcs7>(data)\n}', '''fn aes_enc(key: &[u8], data: &[u8]) -> Result<Vec<u8>> {
    let c=ecb::Encryptor::<aes::Aes256>::new_from_slice(key).map_err(|_|anyhow!("AES key"))?;
    Ok(c.encrypt_padded_vec_mut::<Pkcs7>(data))
}''')
body=body.replace('ecb::Decryptor::<aes::Aes256>::new(key.into())', 'ecb::Decryptor::<aes::Aes256>::new_from_slice(key).map_err(|_|anyhow!("AES key"))?')
for old,new in [
 ('aes_enc(self.key()?, &[]);','aes_enc(self.key()?, &[])?;'),
 ('aes_enc(BOOT_KEY, &req.0),','aes_enc(BOOT_KEY, &req.0)?,'),
 ('aes_enc(self.key()?, &req.0),','aes_enc(self.key()?, &req.0)?,'),
 ('aes_enc(self.key()?, &snappy::compress(&outer.0));','aes_enc(self.key()?, &snappy::compress(&outer.0))?;')]:
    assert old in body,old
    body=body.replace(old,new)
(P/'src/wetype.rs').write_text(header+constants+body)
# Separate the original small Snappy codec and add allocation cap before allocate.
s=u[u.index('mod snappy {')+len('mod snappy {'):u.index('/// secp128r1')]
s=s[:s.rfind('}')]
s='\n'.join(l[4:] if l.startswith('    ') else l for l in s.splitlines())+'\n'
s=s.replace('let length = read_varint(buf, &mut i)? as usize;', '''if buf.len()>crate::pb::MAX_BYTES { bail!("snappy input cap"); }
    let length=usize::try_from(read_varint(buf,&mut i)?)?;
    if length>crate::pb::MAX_BYTES { bail!("snappy output cap"); }''')
s=s.replace('i + n > buf.len() || out.len() + n > length', 'n>buf.len().saturating_sub(i) || n>length.saturating_sub(out.len())')
s=s.replace('out.len() + n > length','n>length.saturating_sub(out.len())')
(P/'src/snappy.rs').write_text('// Adapted fixed voicekey wetype.rs Snappy codec; Apache-2.0. Added 1MiB caps.\n'+s)
# Reuse upstream ECDH arithmetic, not a new protocol; validate the untrusted point.
c=u[u.index('mod secp128r1 {')+len('mod secp128r1 {'):]; c=c[:c.rfind('}')]
c='\n'.join(l[4:] if l.startswith('    ') else l for l in c.splitlines())+'\n'
c=c.replace('if public.len() != 66 || !public.starts_with("04") {','if public.len() != 66 || !public.starts_with("04") || !public.bytes().all(|b|b.is_ascii_hexdigit()) {')
old='    let (sx, _) = multiply(k, Some((x, y))).ok_or_else(bad)?;'
new='''    const B:u128=0xE87579C11079F43DD824993C2CEE5ED3;
    if k==0 || k>=N || x>=P || y>=P || mul(y,y)!=add(add(mul(mul(x,x),x),mul(A,x)),B) {
        return Err(bad());
    }
    let (sx, _) = multiply(k, Some((x, y))).ok_or_else(bad)?;'''
assert old in c;c=c.replace(old,new)
(P/'src/curve.rs').write_text('// Adapted fixed voicekey wetype.rs secp128r1; Apache-2.0. Added ASCII/on-curve validation.\n// Upstream variable-time arithmetic retained; not a constant-time cryptographic implementation.\n'+c)
print('Wrote fixed-source adaptations: wetype, snappy, curve (no upstream scripts executed).')
