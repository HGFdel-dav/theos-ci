// Adapted from J3n5en/voicekey@c906e53d0b32c195f87afbd965313f6d3f3b71cb.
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
const HOST: &str = "wetype.weixin.qq.com";
const SIGN_KEY: &str = "zN7rB3bL4pO8jW1o";
const BOOT_KEY: &[u8] = b"D4Y5U3Y2M0C0T7N4P1P7O2N6E1I2Y1U6";
const VERSION: &str = "2.2.3(657)";
const OS_TYPE: &str = "5";
const PLATFORM: &str = "2";
const DEVICE_MODEL: &str = "Mac16,12";
const CMD_DH: u64 = 2_147_483_646;
const CMD_UIN: u64 = 0x7FFF_FDFD;
const CMD_NOTIFY: u64 = 8074;
const CMD_VOICE: u64 = 4548;

/// The only upload channel: exactly one request in flight, no reconnect/replay.
pub struct Upload {
    c: Client,
    voice_id: String,
    total: usize,
    seq: u64,
    text: String,
    polished: String,
}
impl Upload {
    pub async fn open() -> Result<Self> {
        Ok(Self{c:Client::open().await?,voice_id:uuid::Uuid::new_v4().simple().to_string(),
            total:0,seq:0,text:String::new(),polished:String::new()})
    }
    async fn send(&mut self, opus: Option<&[u8]>, seq:u64, is_end:bool) -> Result<Option<String>> {
        let packet=VoicePacket{voice_id:&self.voice_id,opus,seq,total:self.total,is_end};
        let (text,polished)=self.c.voice(&packet).await?;
        let update=if !text.is_empty() && text!=self.text { Some(text.clone()) } else { None };
        if !text.is_empty() { self.text=text; }
        if !polished.is_empty() { self.polished=polished; }
        Ok(update)
    }
    pub async fn upload(&mut self, batch:&[Vec<u8>], end:bool) -> Result<Option<String>> {
        if batch.len()>6 { bail!("opus batch cap"); }
        self.seq=self.seq.checked_add(1).ok_or_else(||anyhow!("sequence overflow"))?;
        let framed=frame_packets(batch,self.seq==1)?;
        self.total=self.total.checked_add(framed.len()).ok_or_else(||anyhow!("size overflow"))?;
        self.send(Some(&framed),self.seq,end).await
    }
    pub async fn poll_final(&mut self) -> Result<Option<String>> { self.send(None,0,true).await }
    pub fn has_polished(&self) -> bool { !self.polished.is_empty() }
    pub fn result(self) -> String { if self.polished.is_empty() { self.text } else { self.polished } }
}
fn frame_packets(batch:&[Vec<u8>], first:bool) -> Result<Vec<u8>> {
    let mut framed=Vec::new();
    if first { framed.extend_from_slice(b"#!OPUS_RAW_V1"); framed.extend_from_slice(&[2,1,0]); }
    for packet in batch {
        if packet.is_empty() || packet.len()>4000 { bail!("opus packet cap"); }
        let n=u16::try_from(packet.len())?;
        framed.extend_from_slice(&n.to_le_bytes()); framed.extend_from_slice(packet);
    }
    Ok(framed)
}

struct VoicePacket<'a> {
    voice_id: &'a str,
    opus: Option<&'a [u8]>,
    seq: u64,
    total: usize,
    is_end: bool,
}

#[derive(Clone)]
struct Identity {
    device: String,
    uin: String,
}

struct Reply {
    status: u64,
    headers: HashMap<String, String>,
    body: Vec<u8>,
}

struct Client {
    ws: Ws,
    task: u64,
    uin: String,
    device: String,
    session_key: Option<Vec<u8>>,
    server_public: String,
    uin_token: String,
}

impl Client {
    async fn open() -> Result<Self> {
        let ws = ws::connect().await?;
        let mut c = Client {
            ws, task: 0, uin: "0".into(), device: String::new(),
            session_key: None, server_public: String::new(), uin_token: String::new(),
        };
        c.handshake().await?;
        Ok(c)
    }

    async fn handshake(&mut self) -> Result<()> {
        let stamp=self.roundtrip("/timestamp", vec![], 0, "1", "").await?;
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
        let body = aes_enc(self.key()?, &[])?;
        let reply=self.roundtrip("/api_v2", body, CMD_NOTIFY, "1", "").await?;
        if reply.status!=200 { bail!("notify status"); }
        Ok(())
    }

    fn key(&self) -> Result<&[u8]> {
        self.session_key.as_deref().ok_or_else(|| anyhow!("微信会话密钥缺失"))
    }

    async fn exchange_key(&mut self, need_uin: bool) -> Result<()> {
        let (k, pub_hex) = secp128r1::keypair();
        let mut req = PBuf::new().s(1, &pub_hex).s(2, &pub_hex);
        if need_uin {
            req = req.v(3, 1);
        }
        req = req.s(4, &self.device);
        if !need_uin {
            req = req.v(5, self.uin.parse().unwrap_or(0));
        }
        req = req.s(7, "").s(8, DEVICE_MODEL).s(9, "");
        let body = self.request("/oauth_pubkey_v2", aes_enc(BOOT_KEY, &req.0)?, CMD_DH, "").await?;
        let decrypted = aes_dec(BOOT_KEY, &body)?;
        let f = pb::parse(&decrypted)?;
        let server = f.string(2, 66)?.ok_or_else(|| anyhow!("微信密钥交换不完整"))?;
        let token = f.string(4, 4096)?;
        if need_uin && token.is_none() {
            bail!("微信密钥交换不完整");
        }
        self.session_key = Some(secp128r1::shared_x(k, &server)?.into_bytes());
        self.server_public = server;
        self.uin_token = token.unwrap_or_default();
        Ok(())
    }

    async fn register(&mut self) -> Result<()> {
        self.uin = "0".into();
        let body = format!("MAC{}{}{}", "0".repeat(17 - DEVICE_MODEL.len()), DEVICE_MODEL, rand_lower(12));
        self.device = format!("{body}{}", md5_upper(format!("{body}{SIGN_KEY}").as_bytes()));
        self.exchange_key(true).await?;
        let req = PBuf::new().s(1, &self.device).s(2, &self.server_public).s(4, &self.uin_token);
        let token = self.uin_token.clone();
        let r = self.request("/gen_uin_v2", aes_enc(self.key()?, &req.0)?, CMD_UIN, &token).await?;
        let issued = pb::parse(&aes_dec(self.key()?, &r)?)?.varint(2).filter(|&n| n != 0);
        self.uin = issued.ok_or_else(|| anyhow!("微信未签发 UIN"))?.to_string();
        Ok(())
    }

    async fn voice(&mut self, p: &VoicePacket<'_>) -> Result<(String, String)> {
        let mut inner = PBuf::new().s(2, p.voice_id);
        if let Some(o) = p.opus.filter(|o| !o.is_empty()) {
            inner = inner.b(4, o);
        }
        inner = inner.v(5, 5);
        if p.is_end {
            inner = inner.v(6, 1);
        }
        inner = inner.v(7, p.seq);
        if p.total > 0 {
            inner = inner.v(11, p.total as u64);
        }
        inner = inner.v(22, 1).v(23, 1).v(24, 1);
        let outer = PBuf::new().m(1, inner);
        let body = aes_enc(self.key()?, &snappy::compress(&outer.0))?;
        let r = self.roundtrip("/api_v2", body, CMD_VOICE, "2", "").await?;
        if r.status != 200 || r.body.is_empty() {
            bail!("微信语音请求失败 {}", r.status);
        }
        let mut plain = aes_dec(self.key()?, &r.body)?;
        if r.headers.get("kb-compressiontype").or(r.headers.get("compressiontype")).map(String::as_str) == Some("2") {
            plain = snappy::decompress(&plain)?;
        }
        let top = pb::parse(&plain)?;
        let f = pb::parse(top.bytes(1).unwrap_or(&plain))?;
        Ok((f.string(4, TEXT_LIMIT)?.unwrap_or_default(), f.string(14, TEXT_LIMIT)?.unwrap_or_default()))
    }

    async fn request(&mut self, path: &str, body: Vec<u8>, cmd: u64, token: &str) -> Result<Vec<u8>> {
        let r = self.roundtrip(path, body, cmd, "1", token).await?;
        if r.status != 200 || r.body.is_empty() {
            bail!("微信 {path} 状态 {}", r.status);
        }
        Ok(r.body)
    }

    async fn roundtrip(&mut self, path: &str, body: Vec<u8>, cmd: u64, compress: &str, token: &str) -> Result<Reply> {
        tokio::time::timeout(ws::REQUEST_TIMEOUT,
            self.roundtrip_inner(path, body, cmd, compress, token)).await?
    }

    /// 一条 WSS 上严格一问一答
    async fn roundtrip_inner(&mut self, path: &str, body: Vec<u8>, cmd: u64, compress: &str, token: &str) -> Result<Reply> {
        let (dh, gen_uin) = (cmd == CMD_DH, cmd == CMD_UIN);
        if !(dh || gen_uin) {
            self.task = self.task.checked_add(1).ok_or_else(||anyhow!("task overflow"))?;
        }
        let task_id = if dh || gen_uin { cmd } else { self.task };
        let trace = rand_lower(16);
        let md5 = md5_upper(&body);
        let ts = now_ms().to_string();
        let signed: Vec<String> = if dh {
            vec![OS_TYPE.into(), VERSION.into(), PLATFORM.into(), ts.clone(), md5.clone(), trace.clone(), cmd.to_string()]
        } else if gen_uin {
            vec![OS_TYPE.into(), VERSION.into(), PLATFORM.into(), ts.clone(), md5.clone(), token.into(), trace.clone(), cmd.to_string()]
        } else {
            vec![OS_TYPE.into(), VERSION.into(), PLATFORM.into(), cmd.to_string(), "0".into(), ts.clone(), md5.clone(),
                 self.uin.clone(), trace.clone(), task_id.to_string()]
        };
        let sign = hex::encode_upper(Sha256::digest(format!("{}{SIGN_KEY}", signed.concat())));

        let mut headers: Vec<(String, String)> = Vec::new();
        if !token.is_empty() {
            headers.push(("Kb-GenUinToken".into(), token.into()));
        }
        headers.push(("Kb-Uin".into(), self.uin.clone()));
        if dh || gen_uin {
            headers.push(("Kb-DeviceCodeRestrictionV2".into(), "1".into()));
        }
        if !dh {
            if let Some(k) = &self.session_key {
                headers.push(("Kb-SharedKeySuffix".into(), String::from_utf8_lossy(&k[k.len() - 4..]).into()));
            }
            headers.push(("Kb-CmdId".into(), cmd.to_string()));
            headers.push(("Kb-SubCmdId".into(), "0".into()));
        }
        for (k, v) in [
            ("Kb-OsType", OS_TYPE), ("Kb-Version", VERSION), ("Kb-SystemVersion", "27.0.0"),
            ("Kb-PackageType", "3"), ("Use_DebugNet", "0"), ("Kb-TimeStamp", &ts), ("Kb-BodyMd5", &md5),
            ("Kb-TraceId", &trace), ("Kb-TaskId", &task_id.to_string()), ("Kb-Scene", "2"),
            ("Kb-Sign", &sign), ("Content-Length", &body.len().to_string()),
            ("Kb-CompressionType", compress), ("Content-Type", "application/octet-stream"), ("HOST", HOST),
        ] {
            headers.push((k.into(), v.into()));
        }
        let mut http = PBuf::new().s(1, "POST").s(3, path).s(4, "");
        for (k, v) in &headers {
            http = http.kv(5, k, v);
        }
        http = http.b(6, &body);
        let frame = PBuf::new().v(1, 0).v(2, 0).v(3, task_id).m(5, http);
        self.ws.send(Message::Binary(frame.0.into())).await?;

        let raw = ws::recv(&mut self.ws).await?;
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
            body:fields.bytes(5).unwrap_or_default().to_vec()})
    }
}

fn md5_upper(d: &[u8]) -> String {
    hex::encode_upper(Md5::digest(d))
}

fn aes_enc(key: &[u8], data: &[u8]) -> Result<Vec<u8>> {
    let c=ecb::Encryptor::<aes::Aes256>::new_from_slice(key).map_err(|_|anyhow!("AES key"))?;
    Ok(c.encrypt_padded_vec_mut::<Pkcs7>(data))
}

fn aes_dec(key: &[u8], data: &[u8]) -> Result<Vec<u8>> {
    ecb::Decryptor::<aes::Aes256>::new_from_slice(key).map_err(|_|anyhow!("AES key"))?
        .decrypt_padded_vec_mut::<Pkcs7>(data)
        .map_err(|_| anyhow!("AES 解密失败"))
}


#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn opus_first_header_and_little_endian_packet_sizes() {
        let b=frame_packets(&[vec![1,2],vec![3]],true).unwrap();
        let mut expected=b"#!OPUS_RAW_V1".to_vec();expected.extend_from_slice(&[2,1,0,2,0,1,2,1,0,3]);
        assert_eq!(b,expected);
        assert_eq!(frame_packets(&[vec![9]],false).unwrap(),[1,0,9]);
        assert!(frame_packets(&[vec![0;4001]],true).is_err());
        assert!(frame_packets(&[Vec::new()],false).is_err());
    }
    #[test] fn aes_checked_key_and_padding_roundtrip() {
        let encrypted=aes_enc(BOOT_KEY,b"fixture").unwrap();
        assert_eq!(aes_dec(BOOT_KEY,&encrypted).unwrap(),b"fixture");
        assert!(aes_enc(&[0;31],b"").is_err());
        assert!(aes_dec(BOOT_KEY,&[0;15]).is_err());
    }
}
