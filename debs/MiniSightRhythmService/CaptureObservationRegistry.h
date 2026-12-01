// SPDX-License-Identifier: MIT
#ifndef MINISIGHT_CAPTURE_OBSERVATION_REGISTRY_H
#define MINISIGHT_CAPTURE_OBSERVATION_REGISTRY_H
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <type_traits>

namespace MSCaptureObservation {
// Token cancellation is independent of reader counts. Closing an AU never waits
// for a reader or frees its snapshot. A writer reuses only a cancelled slot with
// no local readers; stale readers compare the never-reused token before copying.
// This owns ONLY snapshots, never native AU resources or borrowed PCM buffers.
template<class Description, size_t Capacity> class Registry {
    static_assert(Capacity > 0 && Capacity <= 64, "slot encoding");
    static_assert(std::is_trivially_copyable<Description>::value, "snapshot must be POD");
    static_assert(std::atomic<uint64_t>::is_always_lock_free, "RT atomic required");
    static constexpr uint64_t writer = UINT64_C(1) << 63;
    static constexpr uint64_t maxTicket = (UINT64_C(1) << 40) - 1;
    struct Slot {
        std::atomic<uint64_t> gate{0};
        std::atomic<uint64_t> token{0};
        std::atomic<uintptr_t> unit{0};
        Description description{};
    };
    Slot slots_[Capacity];
    std::atomic<uint64_t> nextTicket_{1};
    std::atomic<bool> exhausted_{false};

    Slot *acquire(uint64_t token) {
        if (!token || (token & 63) >= Capacity) return nullptr;
        Slot &s = slots_[token & 63];
        uint64_t count = s.gate.load(std::memory_order_acquire);
        if ((count & writer) || count == writer - 1 ||
            !s.gate.compare_exchange_strong(count, count + 1,
                std::memory_order_acquire, std::memory_order_relaxed)) return nullptr;
        if (s.token.load(std::memory_order_acquire) == token) return &s;
        s.gate.fetch_sub(1, std::memory_order_release);
        return nullptr;
    }
public:
    // One scan, no allocation, no waiting. Owner must call publish or abandon
    // exactly once. Native reentry may cancel its token but cannot reuse storage.
    uint64_t reserve(uintptr_t unit, const Description &description) {
        if (!unit || exhausted_.load(std::memory_order_acquire)) return 0;
        for (size_t i = 0; i < Capacity; ++i) {
            Slot &s = slots_[i];
            if (s.token.load(std::memory_order_acquire)) continue;
            uint64_t expected = 0;
            if (!s.gate.compare_exchange_strong(expected, writer,
                    std::memory_order_acquire, std::memory_order_relaxed)) continue;
            if (s.token.load(std::memory_order_acquire)) {
                s.gate.store(0, std::memory_order_release); continue;
            }
            const uint64_t ticket = nextTicket_.fetch_add(1, std::memory_order_relaxed);
            if (!ticket || ticket > maxTicket) {
                exhausted_.store(true, std::memory_order_release);
                s.gate.store(0, std::memory_order_release); return 0;
            }
            const uint64_t token = (ticket << 6) | i;
            s.description = description;
            s.unit.store(unit, std::memory_order_release);
            s.token.store(token, std::memory_order_release);
            return token;
        }
        return 0;
    }
    bool reserved(uint64_t token) const {
        if (!token || (token & 63) >= Capacity) return false;
        const Slot &s = slots_[token & 63];
        return s.token.load(std::memory_order_acquire) == token &&
            s.gate.load(std::memory_order_acquire) == writer;
    }
    bool publish(uint64_t token, const Description &description) {
        if (!token || (token & 63) >= Capacity) return false;
        Slot &s = slots_[token & 63];
        // The owner holds writer even if retirement has already set token=0.
        if (reserved(token)) s.description = description;
        const bool valid = s.token.load(std::memory_order_acquire) == token;
        s.gate.store(0, std::memory_order_release);
        return valid;
    }
    void abandon(uint64_t token) {
        if (!token || (token & 63) >= Capacity) return;
        Slot &s = slots_[token & 63];
        uint64_t expected = token;
        s.token.compare_exchange_strong(expected, 0, std::memory_order_acq_rel);
        s.gate.store(0, std::memory_order_release);
    }
    bool read(uint64_t token, Description *description) {
        if (!description) return false;
        Slot *s = acquire(token);
        if (!s) return false;
        *description = s->description;
        const bool valid = s->token.load(std::memory_order_acquire) == token;
        s->gate.fetch_sub(1, std::memory_order_release);
        return valid;
    }
    bool readAt(size_t index, Description *description, uint64_t *token) {
        if (index >= Capacity || !token) return false;
        *token = slots_[index].token.load(std::memory_order_acquire);
        return read(*token, description);
    }
    bool contains(uintptr_t unit) const {
        for (const Slot &s : slots_)
            if (s.token.load(std::memory_order_acquire) &&
                s.unit.load(std::memory_order_acquire) == unit) return true;
        return false;
    }
    bool pending(uintptr_t unit) const {
        for (const Slot &s : slots_)
            if (s.token.load(std::memory_order_acquire) &&
                s.unit.load(std::memory_order_acquire) == unit &&
                s.gate.load(std::memory_order_acquire) == writer) return true;
        return false;
    }
    bool readUnit(uintptr_t unit, Description *description, uint64_t *token) {
        if (!unit || !description || !token) return false;
        for (Slot &slot : slots_) {
            const uint64_t current = slot.token.load(std::memory_order_acquire);
            Slot *s = acquire(current);
            if (!s) continue;
            bool valid = s->unit.load(std::memory_order_acquire) == unit;
            if (valid) *description = s->description;
            valid = valid && s->token.load(std::memory_order_acquire) == current;
            s->gate.fetch_sub(1, std::memory_order_release);
            if (valid) { *token = current; return true; }
        }
        return false;
    }
    bool retire(uintptr_t unit) {
        bool found = false;
        for (Slot &s : slots_) {
            uint64_t expected = s.token.load(std::memory_order_acquire);
            if (!expected || s.unit.load(std::memory_order_acquire) != unit) continue;
            // Independent of the reader count: cannot fail due to a render read
            // and cannot cancel a newly reused slot with a different token.
            found = s.token.compare_exchange_strong(expected, 0, std::memory_order_acq_rel) || found;
        }
        return found;
    }
};

// Fixed render-thread markers, avoiding lazy thread_local allocation on first
// audio use. This guards ONLY optional metadata queries on nested host calls.
// Saturation conservatively disables queries until the untracked render exits.
class RenderThreads {
    static constexpr size_t capacity = 64;
    struct Entry { std::atomic<uintptr_t> owner{0}; std::atomic<uint32_t> depth{0}; };
    Entry entries_[capacity];
    std::atomic<uint32_t> overflow_{0};
public:
    unsigned enter(uintptr_t thread) {
        for (size_t i = 0; i < capacity; ++i) {
            if (entries_[i].owner.load(std::memory_order_acquire) == thread) {
                entries_[i].depth.fetch_add(1, std::memory_order_relaxed);
                return static_cast<unsigned>(i + 1);
            }
        }
        for (size_t i = 0; i < capacity; ++i) {
            uintptr_t expected = 0;
            if (entries_[i].owner.compare_exchange_strong(expected, thread, std::memory_order_acq_rel)) {
                entries_[i].depth.store(1, std::memory_order_relaxed);
                return static_cast<unsigned>(i + 1);
            }
        }
        overflow_.fetch_add(1, std::memory_order_seq_cst); return 0;
    }
    void leave(unsigned ticket) {
        if (!ticket) { overflow_.fetch_sub(1, std::memory_order_seq_cst); return; }
        Entry &entry = entries_[ticket - 1];
        if (entry.depth.fetch_sub(1, std::memory_order_relaxed) == 1)
            entry.owner.store(0, std::memory_order_release);
    }
    bool mayQuery(uintptr_t thread) const {
        if (overflow_.load(std::memory_order_seq_cst)) return false;
        for (const Entry &entry : entries_)
            if (entry.owner.load(std::memory_order_acquire) == thread) return false;
        return true;
    }
};
} // namespace MSCaptureObservation
#endif
