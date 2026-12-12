#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
#error "The ABI probe must be compiled as C, not C++"
#endif

typedef uint64_t (*nvabi_probe_unary)(uint64_t);
typedef uint64_t (*nvabi_probe_callback)(uint64_t, void *);

extern uint64_t nvabi_probe_transform(uint64_t value);
extern uint64_t nvabi_probe_rust_calls_c(nvabi_probe_callback callback,
                                         uint64_t value,
                                         void *context);
extern nvabi_probe_unary nvabi_probe_return_function(void);

static const uint64_t kContext = UINT64_C(0x13579BDF2468ACE0);

static uint64_t nvabi_probe_c_callback(uint64_t value, void *context) {
    if (context != (void *)&kContext) return 0;
    // Re-enter Rust from the C callback; return to Rust, then back to C.
    return nvabi_probe_transform(value) ^ *(const uint64_t *)context;
}

int main(void) {
    const uint64_t input = UINT64_C(0x0123456789ABCDEF);
    const uint64_t direct = nvabi_probe_transform(input);
    const uint64_t through_c = nvabi_probe_rust_calls_c(
        nvabi_probe_c_callback, input, (void *)&kContext);
    nvabi_probe_unary returned = nvabi_probe_return_function();
    if (returned == NULL) return 10;
    const uint64_t through_returned_pointer = returned(input);

    if (through_c != (direct ^ kContext)) return 11;
    if (through_returned_pointer != direct) return 12;
    if (direct == input) return 13;
    return 0;
}
