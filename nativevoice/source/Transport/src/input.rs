use std::collections::VecDeque;
use tokio::time::Instant;
pub const FRAME_SAMPLES:usize=320;
pub const QUEUE_FRAMES:usize=64;
pub const MAX_PUSH:usize=FRAME_SAMPLES*QUEUE_FRAMES;
pub const MAX_SAMPLES:usize=16000*60;
pub type Frame=[i16;FRAME_SAMPLES];

pub struct Input {
    pub frames:VecDeque<Frame>,
    pub staging:Frame,
    pub used:usize,
    pub accepted:usize,
    pub finish_at:Option<Instant>,
    pub cancelled:bool,
}
impl Input {
    pub fn new() -> Self {
        Self{frames:VecDeque::with_capacity(QUEUE_FRAMES),staging:[0;FRAME_SAMPLES],
            used:0,accepted:0,finish_at:None,cancelled:false}
    }
    // Preflight before touching the foreign PCM; no partial admission on full.
    pub fn preflight(&self,len:usize) -> i32 {
        if self.cancelled || self.finish_at.is_some() { return -3; }
        if len>MAX_PUSH { return -2; }
        if len>MAX_SAMPLES-self.accepted { return -6; }
        let n=self.used+len; // len <= 20480, used <= 319.
        if self.frames.len()+n/FRAME_SAMPLES+usize::from(n%FRAME_SAMPLES!=0)>QUEUE_FRAMES { return -4; }
        0
    }
    pub fn push(&mut self,pcm:&[i16]) -> i32 {
        let code=self.preflight(pcm.len());
        if code!=0 { return code; }
        let mut pos=0;
        while pos<pcm.len() {
            let n=(FRAME_SAMPLES-self.used).min(pcm.len()-pos);
            self.staging[self.used..self.used+n].copy_from_slice(&pcm[pos..pos+n]);
            self.used+=n; pos+=n;
            if self.used==FRAME_SAMPLES {
                self.frames.push_back(std::mem::replace(&mut self.staging,[0;FRAME_SAMPLES]));
                self.used=0;
            }
        }
        self.accepted+=pcm.len();
        0
    }
    pub fn finish(&mut self,now:Instant) -> i32 {
        if self.cancelled { return -3; }
        if self.finish_at.is_some() { return 0; }
        self.finish_at=Some(now+std::time::Duration::from_secs(15));
        if self.used>0 {
            // The partial staging buffer already occupies one of the 64 slots.
            self.frames.push_back(std::mem::replace(&mut self.staging,[0;FRAME_SAMPLES]));
            self.used=0;
        }
        0
    }
    pub fn discard(&mut self) {
        self.cancelled=true;
        self.frames.clear(); self.staging.fill(0); self.used=0;
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn arbitrary_chunks_reassemble_and_pad_once() {
        let mut q=Input::new();
        assert_eq!(q.push(&[11;319]),0);
        assert_eq!(q.push(&[22;2]),0);
        let a=q.frames.pop_front().unwrap();
        assert_eq!(a[318],11);assert_eq!(a[319],22);
        let now=Instant::now();assert_eq!(q.finish(now),0);
        assert_eq!(q.finish(now+std::time::Duration::from_secs(8)),0);
        assert_eq!(q.finish_at,Some(now+std::time::Duration::from_secs(15)));
        let b=q.frames.pop_front().unwrap();assert_eq!(b[0],22);assert_eq!(b[1..],[0;319]);
        assert_eq!(q.push(&[]),-3);
    }
    #[test] fn capacity_counts_partial_and_refuses_atomically() {
        let mut q=Input::new();assert_eq!(q.push(&vec![1;MAX_PUSH-1]),0);
        let accepted=q.accepted;assert_eq!(q.push(&[2;2]),-4);assert_eq!(q.accepted,accepted);
        assert_eq!(q.push(&[3;1]),0);assert_eq!(q.frames.len(),64);
        assert_eq!(q.push(&[0]),-4);q.discard();assert!(q.frames.is_empty());
        assert_eq!(q.used,0);assert_eq!(q.finish(Instant::now()),-3);
    }
    #[test] fn duration_cap_independent_of_queue_drain() {
        let mut q=Input::new();q.accepted=MAX_SAMPLES;
        assert_eq!(q.push(&[0]),-6);assert_eq!(q.push(&[]),0);
        assert_eq!(q.push(&vec![0;MAX_PUSH+1]),-2);
    }
}
