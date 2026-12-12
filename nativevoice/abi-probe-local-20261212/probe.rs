#![deny(unsafe_op_in_unsafe_fn)]

use core::ffi::c_void;

pub type ProbeCallback = extern "C" fn(u64, *mut c_void) -> u64;
pub type ProbeUnary = extern "C" fn(u64) -> u64;

#[no_mangle]
pub extern "C" fn nvabi_probe_transform(value: u64) -> u64 {
    value.rotate_left(9) ^ 0xA5C3_7E19_D246_8B0F
}

// C passes a function pointer to Rust; Rust calls back into C without boxing,
// trait objects, variadics, or Rust-owned data crossing the boundary.
#[no_mangle]
pub extern "C" fn nvabi_probe_rust_calls_c(
    callback: ProbeCallback,
    value: u64,
    context: *mut c_void,
) -> u64 {
    callback(value, context)
}

// Rust returns an extern-C function pointer for C to invoke. This deliberately
// exercises the reverse function-pointer path relevant to arm64e PAC.
#[no_mangle]
pub extern "C" fn nvabi_probe_return_function() -> ProbeUnary {
    nvabi_probe_transform
}
