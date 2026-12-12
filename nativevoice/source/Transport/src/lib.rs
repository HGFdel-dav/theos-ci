//! NativeVoice single-session C ABI. No file I/O, capture, UI, retries, or logs.
//! Every owned callback context is released only by CloseGuard's last callback.
mod curve;
mod input;
mod opus;
mod pb;
mod snappy;
mod wetype;
mod ws;

use input::{Frame, Input, MAX_PUSH};
use std::ffi::{c_char,c_int,c_void,CString};
use std::panic::{catch_unwind,AssertUnwindSafe};
use std::sync::{Arc,Mutex,MutexGuard,OnceLock};
use std::sync::atomic::{AtomicBool,Ordering};
use std::time::Duration;
use tokio::runtime::{Builder,Runtime};
use tokio::sync::Notify;
use tokio::task::AbortHandle;
use tokio::time::Instant;

pub type Callback=unsafe extern "C" fn(*mut c_void,c_int,*const c_char);
#[derive(Clone,Copy)]
struct Callbacks { function:Callback, ctx:usize }
impl Callbacks {
    fn invoke(self,kind:c_int,text:&str) {
        // Protocol rejects embedded NUL and caps UTF-8 before this point.
        // Errors are fixed public codes, never formatted network/auth errors.
        let Ok(c)=CString::new(text) else { return };
        unsafe { (self.function)(self.ctx as *mut c_void,kind,c.as_ptr()); }
    }
}
fn lock<T>(m:&Mutex<T>) -> MutexGuard<'_,T> { m.lock().unwrap_or_else(|e|e.into_inner()) }
struct Session {
    token:u64,
    cb:Callbacks,
    owned:AtomicBool,
    closed:AtomicBool,
    cancelled:AtomicBool,
    started:Instant,
    input:Mutex<Input>,
    ready:Notify,
    audio_wake:Notify,
    final_wake:Notify,
    abort:Mutex<Option<AbortHandle>>,
}
impl Session {
    fn new(token:u64,cb:Callbacks) -> Self {
        Self{token,cb,owned:AtomicBool::new(false),closed:AtomicBool::new(false),
            cancelled:AtomicBool::new(false),started:Instant::now(),input:Mutex::new(Input::new()),
            ready:Notify::new(),audio_wake:Notify::new(),final_wake:Notify::new(),abort:Mutex::new(None)}
    }
    fn emit(&self,kind:c_int,text:&str) {
        // No mutex held across callback, including callbacks that reenter FFI.
        if !self.cancelled.load(Ordering::Acquire) && !self.closed.load(Ordering::Acquire) {
            self.cb.invoke(kind,text);
        }
    }
}
struct Registry { next:Option<u64>, active:Option<Arc<Session>> }
static REGISTRY:OnceLock<Mutex<Registry>>=OnceLock::new();
static RUNTIME:OnceLock<Option<Runtime>>=OnceLock::new();
fn registry() -> &'static Mutex<Registry> {
    REGISTRY.get_or_init(||Mutex::new(Registry{next:Some(1),active:None}))
}
fn runtime() -> Option<&'static Runtime> {
    RUNTIME.get_or_init(||Builder::new_multi_thread().worker_threads(1)
        .thread_name("nativevoice-transport").enable_all().build().ok()).as_ref()
}
fn lookup(token:u64) -> Option<Arc<Session>> {
    let r=lock(registry());
    r.active.as_ref().filter(|s|s.token==token && token!=0).cloned()
}
struct CloseGuard { session:Arc<Session> }
impl Drop for CloseGuard {
    fn drop(&mut self) {
        let s=&self.session;
        // A failed/unpublished start has no ownership and therefore NO callback.
        if !s.owned.load(Ordering::Acquire) || s.closed.swap(true,Ordering::AcqRel) { return; }
        { lock(&s.input).discard(); }
        { lock(&s.abort).take(); }
        // Last callback; no locks. Keep registry busy until parent freed ctx.
        s.cb.invoke(3,"");
        let mut r=lock(registry());
        if r.active.as_ref().is_some_and(|a|a.token==s.token) { r.active=None; }
    }
}
fn start_inner(cb:Option<Callback>,ctx:usize) -> u64 {
    let Some(function)=cb else { return 0 };
    let Some(rt)=runtime() else { return 0 };
    let mut r=lock(registry());
    if r.active.is_some() { return 0; }
    let Some(token)=r.next else { return 0 };
    let s=Arc::new(Session::new(token,Callbacks{function,ctx}));
    let guard=CloseGuard{session:s.clone()};
    // Worker cannot pass ready until after registry + abort handle publication.
    // No network and no callbacks are performed on the caller's stack.
    let task=rt.spawn(drive(s.clone(),guard));
    *lock(&s.abort)=Some(task.abort_handle());
    drop(task); // detached; Session retains only a cancellable AbortHandle.
    r.next=token.checked_add(1); // exhaustion fails future starts; never reuse.
    r.active=Some(s.clone());
    s.owned.store(true,Ordering::Release);
    drop(r);
    s.ready.notify_one();
    token
}

fn ffi_i32(f:impl FnOnce()->i32) -> i32 { catch_unwind(AssertUnwindSafe(f)).unwrap_or(-5) }
#[no_mangle]
pub extern "C" fn nv_transport_start(cb:Option<Callback>,ctx:*mut c_void) -> u64 {
    catch_unwind(AssertUnwindSafe(||start_inner(cb,ctx as usize))).unwrap_or(0)
}
/// # Safety
/// Nonempty PCM must be an aligned, readable allocation for len i16s for the call.
/// Unmapped/dangling nonnull pointers remain caller UB; see NVTransport.h.
#[no_mangle]
pub unsafe extern "C" fn nv_transport_push(token:u64,pcm:*const i16,len:usize) -> c_int {
    ffi_i32(|| {
        if len>MAX_PUSH { return -2; }
        if len>0 && (pcm.is_null() || (pcm as usize)%std::mem::align_of::<i16>()!=0
            || (pcm as usize).checked_add(len*std::mem::size_of::<i16>()).is_none()) { return -2; }
        let Some(s)=lookup(token) else { return -1 };
        if s.closed.load(Ordering::Acquire) || s.cancelled.load(Ordering::Acquire) { return -3; }
        let result={
            let mut q=lock(&s.input);
            let status=q.preflight(len);
            if status!=0 { return status; }
            let samples=if len==0 { &[] } else { unsafe { std::slice::from_raw_parts(pcm,len) } };
            q.push(samples)
        };
        if result==0 { s.audio_wake.notify_one(); }
        result
    })
}
#[no_mangle]
pub extern "C" fn nv_transport_finish(token:u64) -> c_int {
    ffi_i32(|| {
        let Some(s)=lookup(token) else { return -1 };
        if s.closed.load(Ordering::Acquire) || s.cancelled.load(Ordering::Acquire) { return -3; }
        let status={ lock(&s.input).finish(Instant::now()) };
        if status==0 { s.audio_wake.notify_one();s.final_wake.notify_one(); }
        status
    })
}
#[no_mangle]
pub extern "C" fn nv_transport_cancel(token:u64) {
    let _=catch_unwind(AssertUnwindSafe(|| {
        let Some(s)=lookup(token) else { return };
        s.cancelled.store(true,Ordering::Release);
        { lock(&s.input).discard(); }
        let abort={ lock(&s.abort).clone() };
        // Abort, not graceful finish/Close: drops pending network futures/socket.
        if let Some(a)=abort { a.abort(); }
        s.audio_wake.notify_one();s.final_wake.notify_one();
    }));
}

fn check_running(s:&Session) -> anyhow::Result<()> {
    if s.cancelled.load(Ordering::Acquire) { anyhow::bail!("cancelled"); }
    Ok(())
}
async fn next_frame(s:&Session) -> anyhow::Result<Option<Frame>> {
    loop {
        // notify_one preserves a permit if a producer races inspection/await.
        let wake=s.audio_wake.notified();
        {
            let mut q=lock(&s.input);
            if q.cancelled || s.cancelled.load(Ordering::Acquire) { anyhow::bail!("cancelled"); }
            if let Some(frame)=q.frames.pop_front() { return Ok(Some(frame)); }
            if q.finish_at.is_some() { return Ok(None); }
        }
        wake.await;
    }
}
async fn final_deadline(s:&Session) {
    loop {
        let wake=s.final_wake.notified();
        let deadline={ lock(&s.input).finish_at };
        if let Some(at)=deadline { tokio::time::sleep_until(at).await;return; }
        wake.await;
    }
}
async fn recognize(s:&Session) -> anyhow::Result<String> {
    check_running(s)?;
    let mut encoder=opus::Opus::new()?;
    let mut upload=wetype::Upload::open().await?;
    let mut batch=Vec::with_capacity(6);
    while let Some(frame)=next_frame(s).await? {
        check_running(s)?;
        batch.push(encoder.encode(&frame)?);
        if batch.len()==6 {
            check_running(s)?;
            if let Some(text)=upload.upload(&batch,false).await? { s.emit(0,&text); }
            batch.clear();
        }
    }
    // ONLY normal finish reaches this point. Cancellation never drains/pads/sends.
    check_running(s)?;
    if let Some(text)=upload.upload(&batch,true).await? { s.emit(0,&text); }
    for _ in 0..8 {
        if upload.has_polished() { break; }
        tokio::time::sleep(Duration::from_millis(250)).await;
        check_running(s)?;
        if let Some(text)=upload.poll_final().await? { s.emit(0,&text); }
    }
    Ok(upload.result())
}
async fn drive(s:Arc<Session>,guard:CloseGuard) {
    // Guard is constructed BEFORE spawn: abort before the first poll still closes.
    let _guard=guard;
    while !s.owned.load(Ordering::Acquire) { s.ready.notified().await; }
    if s.cancelled.load(Ordering::Acquire) { return; }
    let outcome:Result<String,&'static str>=tokio::select! {
        biased;
        _=tokio::time::sleep_until(s.started+Duration::from_secs(60)) => Err("NV_E_TOTAL_TIMEOUT"),
        _=final_deadline(&s) => Err("NV_E_FINAL_TIMEOUT"),
        result=recognize(&s) => result.map_err(|_|"NV_E_PROTOCOL_OR_NETWORK"),
    };
    match outcome {
        Ok(text)=>s.emit(1,&text),
        Err(code)=>s.emit(2,code),
    }
    // _guard drops AFTER futures (including network/queue waits) have ended.
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::AtomicUsize;
    static CLOSED:AtomicUsize=AtomicUsize::new(0);
    static NON_CLOSED:AtomicUsize=AtomicUsize::new(0);
    unsafe extern "C" fn cb(_ctx:*mut c_void,kind:c_int,_text:*const c_char) {
        if kind==3 { CLOSED.fetch_add(1,Ordering::SeqCst); }
        else { NON_CLOSED.fetch_add(1,Ordering::SeqCst); }
    }
    // None of these tests call start with a valid callback or any real endpoint.
    #[test] fn null_callback_never_takes_ctx() {
        assert_eq!(nv_transport_start(None,std::ptr::null_mut()),0);
        assert_eq!(nv_transport_finish(0),-1);
        nv_transport_cancel(0);
        unsafe {
            assert_eq!(nv_transport_push(0,std::ptr::null(),0),-1);
            assert_eq!(nv_transport_push(0,std::ptr::null(),1),-2);
            assert_eq!(nv_transport_push(0,std::ptr::null(),MAX_PUSH+1),-2);
        }
    }
    #[test] fn abort_unpolled_or_waiting_worker_closes_once_without_network() {
        CLOSED.store(0,Ordering::SeqCst);NON_CLOSED.store(0,Ordering::SeqCst);
        let rt=Builder::new_current_thread().enable_all().build().unwrap();
        // Private test sessions never enter the global registry or call recognize.
        for wait_first in [false,true] {
            let s=Arc::new(Session::new(u64::MAX,Callbacks{function:cb,ctx:0}));
            s.owned.store(true,Ordering::Release);
            let g=CloseGuard{session:s.clone()};
            let task=rt.spawn(async move { let _guard=g;std::future::pending::<()>().await; });
            if wait_first { rt.block_on(async { tokio::task::yield_now().await; }); }
            task.abort();
            rt.block_on(async { let _=task.await; });
            assert!(s.closed.load(Ordering::Acquire));
            s.emit(0,"must not escape");
        }
        assert_eq!(CLOSED.load(Ordering::SeqCst),2);
        assert_eq!(NON_CLOSED.load(Ordering::SeqCst),0);
        let s=Arc::new(Session::new(u64::MAX,Callbacks{function:cb,ctx:0}));
        drop(CloseGuard{session:s}); // rejected start, no ownership.
        assert_eq!(CLOSED.load(Ordering::SeqCst),2);
    }
}
