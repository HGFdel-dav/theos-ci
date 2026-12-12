// Adapted fixed voicekey wetype.rs secp128r1; Apache-2.0. Added ASCII/on-curve validation.
// Upstream variable-time arithmetic retained; not a constant-time cryptographic implementation.

use anyhow::{anyhow, Result};
use rand::Rng;

type Point = Option<(u128, u128)>;

const P: u128 = 0xFFFF_FFFD_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF;
const A: u128 = 0xFFFF_FFFD_FFFF_FFFF_FFFF_FFFF_FFFF_FFFC;
const N: u128 = 0xFFFF_FFFE_0000_0000_75A3_0D1B_9038_A115;
const G: Point = Some((0x161F_F752_8B89_9B2D_0C28_607C_A52C_5B86, 0xCF5A_C839_5BAF_EB13_C02D_A292_DDED_7A83));

fn mul_wide(a: u128, b: u128) -> (u128, u128) {
    let m = u64::MAX as u128;
    let (a1, a0, b1, b0) = (a >> 64, a & m, b >> 64, b & m);
    let (p00, p01, p10, p11) = (a0 * b0, a0 * b1, a1 * b0, a1 * b1);
    let mid = (p00 >> 64) + (p01 & m) + (p10 & m);
    let lo = (p00 & m) | (mid << 64);
    let hi = p11 + (p01 >> 64) + (p10 >> 64) + (mid >> 64);
    (hi, lo)
}

/// p = 2^128 - 2^97 - 1，故 2^128 ≡ 2^97 + 1
fn mul(x: u128, y: u128) -> u128 {
    let (mut hi, mut lo) = mul_wide(x, y);
    let fold: u128 = (1 << 97) + 1;
    while hi != 0 {
        let (h2, l2) = mul_wide(hi, fold);
        let (s, carry) = lo.overflowing_add(l2);
        lo = s;
        hi = h2 + carry as u128;
    }
    while lo >= P {
        lo -= P;
    }
    lo
}

fn add(x: u128, y: u128) -> u128 {
    let (s, o) = x.overflowing_add(y);
    if o || s >= P { s.wrapping_sub(P) } else { s }
}

fn sub(x: u128, y: u128) -> u128 {
    if x >= y { x - y } else { x.wrapping_add(P.wrapping_sub(y)) }
}

fn inverse(x: u128) -> u128 {
    let (mut r, mut b, mut e) = (1u128, x % P, P - 2);
    while e > 0 {
        if e & 1 == 1 {
            r = mul(r, b);
        }
        b = mul(b, b);
        e >>= 1;
    }
    r
}

fn add_points(p1: Point, p2: Point) -> Point {
    let Some((x1, y1)) = p1 else { return p2 };
    let Some((x2, y2)) = p2 else { return p1 };
    if x1 == x2 && add(y1, y2) == 0 {
        return None;
    }
    let slope = if x1 == x2 && y1 == y2 {
        mul(add(mul(3, mul(x1, x1)), A), inverse(mul(2, y1)))
    } else {
        mul(sub(y2, y1), inverse(sub(x2, x1)))
    };
    let x3 = sub(sub(mul(slope, slope), x1), x2);
    Some((x3, sub(mul(slope, sub(x1, x3)), y1)))
}

fn multiply(mut k: u128, point: Point) -> Point {
    let (mut r, mut addend) = (None, point);
    while k > 0 {
        if k & 1 == 1 {
            r = add_points(r, addend);
        }
        addend = add_points(addend, addend);
        k >>= 1;
    }
    r
}

fn hex(v: u128) -> String {
    format!("{v:032X}")
}

pub fn keypair() -> (u128, String) {
    loop {
        let k = rand::thread_rng().gen_range(1..N);
        if let Some((x, y)) = multiply(k, G) {
            return (k, format!("04{}{}", hex(x), hex(y)));
        }
    }
}

/// 共享点 x 坐标的大写 hex（32 字符，直接作 AES-256 密钥）
pub fn shared_x(k: u128, public: &str) -> Result<String> {
    let bad = || anyhow!("微信服务端公钥无效");
    if public.len() != 66 || !public.starts_with("04") || !public.bytes().all(|b|b.is_ascii_hexdigit()) {
        return Err(bad());
    }
    let x = u128::from_str_radix(&public[2..34], 16).map_err(|_| bad())?;
    let y = u128::from_str_radix(&public[34..], 16).map_err(|_| bad())?;
    const B:u128=0xE87579C11079F43DD824993C2CEE5ED3;
    if k==0 || k>=N || x>=P || y>=P || mul(y,y)!=add(add(mul(mul(x,x),x),mul(A,x)),B) {
        return Err(bad());
    }
    let (sx, _) = multiply(k, Some((x, y))).ok_or_else(bad)?;
    Ok(hex(sx))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn generator_and_shared_secret_symmetry() {
        let (x,y)=G.unwrap();let g=format!("04{}{}",hex(x),hex(y));
        assert_eq!(shared_x(1,&g).unwrap(),hex(x));
        assert!(multiply(N,G).is_none());
        let (ax,ay)=multiply(2,G).unwrap();let (bx,by)=multiply(3,G).unwrap();
        assert_eq!(shared_x(2,&format!("04{}{}",hex(bx),hex(by))).unwrap(),
            shared_x(3,&format!("04{}{}",hex(ax),hex(ay))).unwrap());
    }
    #[test] fn invalid_curve_and_utf8_never_slice_panic() {
        assert!(shared_x(1,&format!("04{}","0".repeat(64))).is_err());
        assert!(shared_x(1,&format!("04{}","é".repeat(32))).is_err());
        assert!(shared_x(0,"04").is_err());
    }
}
