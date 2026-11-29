#ifndef MSHF_CAPTURE_DIAGNOSTICS_H
#define MSHF_CAPTURE_DIAGNOSTICS_H
#include <atomic>
#include <cstdint>
#include <limits>
namespace MSHFCaptureDiagnostics {
// Append-only wire IDs. Counts are process-lifetime, saturating, best effort:
// one CAS attempt (no retry/spin), so simultaneous hits may be coalesced.
enum class Event : uint8_t {
    Loaded = 0, HookAttempt = 1, HookTrampolinesReady = 2,
    CandidateSeen = 3, CandidateRejected = 4, CandidateAdmitted = 5,
    FormatQueryRejected = 6, FormatRejected = 7, QuantumRejected = 8,
    SourceAdmitted = 9, RenderCallback = 10, RenderError = 11,
    CopyAccepted = 12, InvalidBuffer = 13, RingFull = 14,
    Subscribed = 15, NonzeroPCM = 16, PublishOK = 17,
    PublishFailed = 18, Idle = 19, Count = 20
};
constexpr uint32_t kVersion = 1;
constexpr unsigned kCount = static_cast<unsigned>(Event::Count);
struct Counters {
    std::atomic<uint32_t> values[kCount]{};
    void Hit(Event event) noexcept {
        auto &counter = values[static_cast<unsigned>(event)];
        uint32_t value = counter.load(std::memory_order_relaxed);
        if (value != std::numeric_limits<uint32_t>::max())
            counter.compare_exchange_strong(value, value + 1,
                std::memory_order_relaxed, std::memory_order_relaxed);
    }
};
static_assert(std::atomic<uint32_t>::is_always_lock_free,
              "Diagnostics must never lock on render threads");
} // namespace MSHFCaptureDiagnostics
#endif
