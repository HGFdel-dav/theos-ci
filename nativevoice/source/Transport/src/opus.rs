// Adapted from voicekey opus.rs, fixed commit in SOURCES.json; Apache-2.0.
// Only the WeType 16kHz mono 20ms AUDIO/64k/complexity9 path is retained.
use anyhow::{bail, Result};
use audiopus_sys as ffi;

pub struct Opus { enc: *mut ffi::OpusEncoder, buf: [u8;4000] }
// One worker exclusively owns this encoder; it is never concurrently accessed.
unsafe impl Send for Opus {}
impl Opus {
    pub fn new() -> Result<Self> {
        let mut err=0;
        let enc=unsafe { ffi::opus_encoder_create(16000,1,2049,&mut err) };
        if enc.is_null() { bail!("opus create"); }
        let out=Self{enc,buf:[0;4000]};
        if err!=0 { bail!("opus create"); }
        let a=unsafe { ffi::opus_encoder_ctl(out.enc,ffi::OPUS_SET_BITRATE_REQUEST,64000i32) };
        let b=unsafe { ffi::opus_encoder_ctl(out.enc,ffi::OPUS_SET_COMPLEXITY_REQUEST,9i32) };
        if a!=0 || b!=0 { bail!("opus ctl"); }
        Ok(out)
    }
    pub fn encode(&mut self, frame: &[i16;320]) -> Result<Vec<u8>> {
        let n=unsafe { ffi::opus_encode(self.enc,frame.as_ptr(),320,self.buf.as_mut_ptr(),4000) };
        if n<=0 || n as usize>self.buf.len() { bail!("opus encode"); }
        Ok(self.buf[..n as usize].to_vec())
    }
}
impl Drop for Opus { fn drop(&mut self) { unsafe { ffi::opus_encoder_destroy(self.enc); } } }

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn real_opus_silence() {
        let mut enc=Opus::new().unwrap();
        let b=enc.encode(&[0;320]).unwrap();
        assert!(!b.is_empty() && b.len()<=4000);
    }
}
