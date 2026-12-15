#pragma once
#include <stdbool.h>
#include <stdint.h>

// A finite set of observations, NOT a timer tied to the lifetime of Settings.
// Signals never restart this budget. The newest native edit supersedes old work.
enum { PXPickerLastPass = 5 };
static inline unsigned PXPickerWaitMS(unsigned pass) {
    const unsigned ms[] = {0, 90, 180, 340, 590, 950};
    return pass <= PXPickerLastPass ? ms[pass] : 0;
}

typedef struct {
    bool request;   // Only the runtime may re-evaluate current eligibility.
    bool dock;      // A real native selection change, never a guessed edit.
    bool repaint;   // Read the current model again, never apply a saved selection.
    bool next;
} PXPickerDecision;

static inline PXPickerDecision PXPickerDecide(uint64_t current, uint64_t ticket,
        unsigned pass, bool valid, bool selectionChanged, bool recordsChanged,
        bool missing, bool receipt) {
    PXPickerDecision d = {0};
    if (ticket != current || pass > PXPickerLastPass) return d;
    // An acknowledgment only invalidates the view. Never echo it to the writer.
    if (receipt) { d.repaint = valid; return d; }
    d.next = pass < PXPickerLastPass;
    // Ask on first observation even when the local cache cannot sync. Limit
    // repeat requests to drift, a failed read or an outstanding definition.
    d.request = pass == 0 || (d.next && (pass == 2 || pass == 4) && (!valid || missing)) ||
                (valid && (selectionChanged || (recordsChanged && missing)));
    if (!valid) return d;
    d.dock = selectionChanged;
    d.repaint = selectionChanged || recordsChanged;
    return d;
}
