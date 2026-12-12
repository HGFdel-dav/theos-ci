// Adapted from voicekey pb.rs at c906e53d0b32c195f87afbd965313f6d3f3b71cb.
// Apache-2.0. Changed: borrowed fields, strict varints, checked lengths, field cap.
use anyhow::{bail, Result};

pub const MAX_BYTES: usize = 1024 * 1024;
const MAX_FIELDS: usize = 4096;
pub fn uvarint(out: &mut Vec<u8>, mut n: u64) {
    while n >= 0x80 { out.push((n as u8 & 0x7f) | 0x80); n >>= 7; }
    out.push(n as u8);
}
#[derive(Default)]
pub struct PBuf(pub Vec<u8>);
impl PBuf {
    pub fn new() -> Self { Self::default() }
    pub fn v(mut self, f: u64, n: u64) -> Self {
        uvarint(&mut self.0, f << 3); uvarint(&mut self.0, n); self
    }
    pub fn b(mut self, f: u64, b: &[u8]) -> Self {
        uvarint(&mut self.0, f << 3 | 2); uvarint(&mut self.0, b.len() as u64);
        self.0.extend_from_slice(b); self
    }
    pub fn s(self, f: u64, s: &str) -> Self { self.b(f, s.as_bytes()) }
    pub fn m(self, f: u64, sub: PBuf) -> Self { self.b(f, &sub.0) }
    pub fn kv(self, f: u64, k: &str, v: &str) -> Self {
        self.m(f, Self::new().s(1, k).s(2, v))
    }
}
#[derive(Debug)]
pub enum Val<'a> { Varint(u64), Bytes(&'a [u8]), Fixed }
#[derive(Debug)]
pub struct Fields<'a>(pub Vec<(u64, Val<'a>)>);

pub fn read_varint(buf: &[u8], i: &mut usize) -> Result<u64> {
    let mut v = 0u64;
    for n in 0..10 {
        let b = *buf.get(*i).ok_or_else(|| anyhow::anyhow!("protobuf truncated"))?;
        *i += 1;
        if n == 9 && b > 1 { bail!("protobuf varint overflow"); }
        v |= u64::from(b & 0x7f) << (7 * n);
        if b < 0x80 { return Ok(v); }
    }
    bail!("protobuf varint overflow")
}
pub fn parse(buf: &[u8]) -> Result<Fields<'_>> {
    if buf.len() > MAX_BYTES { bail!("protobuf size cap"); }
    let mut out = Vec::new();
    let mut i = 0usize;
    while i < buf.len() {
        if out.len() >= MAX_FIELDS { bail!("protobuf field cap"); }
        let tag = read_varint(buf, &mut i)?;
        let field = tag >> 3;
        if field == 0 || field > 0x1fff_ffff { bail!("protobuf field number"); }
        let v = match tag & 7 {
            0 => Val::Varint(read_varint(buf, &mut i)?),
            1 | 5 => {
                i = i.checked_add(if tag & 7 == 1 { 8 } else { 4 })
                    .filter(|end| *end <= buf.len())
                    .ok_or_else(|| anyhow::anyhow!("protobuf truncated"))?;
                Val::Fixed
            }
            2 => {
                let n = usize::try_from(read_varint(buf, &mut i)?)?;
                let end = i.checked_add(n).filter(|end| *end <= buf.len())
                    .ok_or_else(|| anyhow::anyhow!("protobuf truncated"))?;
                let b = &buf[i..end]; i = end; Val::Bytes(b)
            }
            _ => bail!("unsupported protobuf wire"),
        };
        out.push((field, v));
    }
    Ok(Fields(out))
}
impl<'a> Fields<'a> {
    pub fn bytes(&self, f: u64) -> Option<&'a [u8]> {
        self.0.iter().find_map(|(k,v)| match v { Val::Bytes(b) if *k==f => Some(*b), _=>None })
    }
    pub fn varint(&self, f: u64) -> Option<u64> {
        self.0.iter().find_map(|(k,v)| match v { Val::Varint(n) if *k==f => Some(*n), _=>None })
    }
    pub fn string(&self, f: u64, limit: usize) -> Result<Option<String>> {
        self.bytes(f).map(|b| {
            if b.len() > limit || b.contains(&0) { bail!("string cap or NUL"); }
            Ok(std::str::from_utf8(b)?.to_owned())
        }).transpose()
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn fixed_wire_and_borrowed_roundtrip() {
        let b = PBuf::new().v(1, 300).s(2, "ok").0;
        assert_eq!(b, [8,172,2,18,2,111,107]);
        let f=parse(&b).unwrap(); assert_eq!(f.varint(1),Some(300));
        assert_eq!(f.string(2,2).unwrap().as_deref(),Some("ok"));
    }
    #[test] fn malformed_is_bounded() {
        assert!(parse(&[0]).is_err());
        assert!(parse(&[10,255,255,255,255,255,255,255,255,255,2]).is_err());
        assert!(parse(&[10,10,0]).is_err());
        assert!(parse(&[9,1]).is_err());
        assert!(parse(&vec![0;MAX_BYTES+1]).is_err());
        assert!(parse(&[8,0].repeat(MAX_FIELDS+1)).is_err());
        assert!(parse(&[18,1,0]).unwrap().string(2,16).is_err());
    }
}
