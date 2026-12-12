// Adapted fixed voicekey wetype.rs Snappy codec; Apache-2.0. Added 1MiB caps.

use crate::pb::{read_varint, uvarint};
use anyhow::{bail, Result};

/// 上行只发字面量块
pub fn compress(data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    uvarint(&mut out, data.len() as u64);
    for chunk in data.chunks(60) {
        out.push(((chunk.len() - 1) << 2) as u8);
        out.extend_from_slice(chunk);
    }
    out
}

pub fn decompress(buf: &[u8]) -> Result<Vec<u8>> {
    let mut i = 0;
    if buf.len()>crate::pb::MAX_BYTES { bail!("snappy input cap"); }
    let length=usize::try_from(read_varint(buf,&mut i)?)?;
    if length>crate::pb::MAX_BYTES { bail!("snappy output cap"); }
    let mut out: Vec<u8> = Vec::with_capacity(length);
    let byte = |i: &mut usize| -> Result<usize> {
        if *i >= buf.len() {
            bail!("snappy 截断");
        }
        *i += 1;
        Ok(buf[*i - 1] as usize)
    };
    let copy = |out: &mut Vec<u8>, off: usize, n: usize| -> Result<()> {
        if off == 0 || off > out.len() || n>length.saturating_sub(out.len()) {
            bail!("snappy 复制越界");
        }
        for _ in 0..n {
            out.push(out[out.len() - off]);
        }
        Ok(())
    };
    while i < buf.len() {
        let tag = byte(&mut i)?;
        match tag & 3 {
            0 => {
                let mut n = tag >> 2;
                if n >= 60 {
                    let width = n - 59;
                    n = 0;
                    for k in 0..width {
                        n |= byte(&mut i)? << (8 * k);
                    }
                }
                n += 1;
                if n>buf.len().saturating_sub(i) || n>length.saturating_sub(out.len()) {
                    bail!("snappy 字面量越界");
                }
                out.extend_from_slice(&buf[i..i + n]);
                i += n;
            }
            1 => {
                let lo = byte(&mut i)?;
                copy(&mut out, ((tag >> 5) << 8) | lo, ((tag >> 2) & 7) + 4)?;
            }
            2 => {
                let off = byte(&mut i)? | (byte(&mut i)? << 8);
                copy(&mut out, off, (tag >> 2) + 1)?;
            }
            _ => {
                let mut off = 0;
                for k in 0..4 {
                    off |= byte(&mut i)? << (8 * k);
                }
                copy(&mut out, off, (tag >> 2) + 1)?;
            }
        }
    }
    if out.len() != length {
        bail!("snappy 长度不符");
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn literal_roundtrip_and_overlap_copy() {
        for n in [0,1,59,60,61,4096] {
            let b=vec![23;n];assert_eq!(decompress(&compress(&b)).unwrap(),b);
        }
        // Uncompressed size 5; literal 'a'; COPY_2 offset 1, length 4.
        assert_eq!(decompress(&[5,0,b'a',14,1,0]).unwrap(),b"aaaaa");
    }
    #[test] fn malformed_and_bomb_rejected_before_allocation() {
        let mut bomb=Vec::new();uvarint(&mut bomb,(crate::pb::MAX_BYTES+1) as u64);
        assert!(decompress(&bomb).is_err());
        assert!(decompress(&[1,14,0,0]).is_err());
        assert!(decompress(&[2,0,b'a']).is_err());
        assert!(decompress(&[1,4,b'a',b'b']).is_err());
        assert!(decompress(&[1,240]).is_err());
    }
}
