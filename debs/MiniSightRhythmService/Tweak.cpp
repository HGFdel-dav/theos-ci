#include "ServerInternal.h"
#include "CaptureConfig.h"

#include <stdlib.h>
#include <substrate.h>
#include <unistd.h>
#include <dlfcn.h>
#include <pthread.h>

namespace MSHFServer {

RuntimeState gRuntime{};

// Compile registration AND hook implementations out of the default candidate.
#if MINISIGHT_ENABLE_RHYTHM_CAPTURE
namespace {

void *kControlQueueIdentity = &kControlQueueIdentity;

// Native calls stay on their owning caller, never on the FFT/control queue.
// The documented AudioUnitRender I/O-cycle buffer lifetime is the native memory
// contract. Local gates protect ONLY our snapshots/ring, not host AU storage.
MSCaptureObservation::RenderThreads gRenderThreads{};

bool MayQueryNativeSource() {
    return gRenderThreads.mayQuery(reinterpret_cast<uintptr_t>(pthread_self()));
}

OSStatus (*gOriginalAudioUnitRender)(AudioUnit, AudioUnitRenderActionFlags *,
    const AudioTimeStamp *, UInt32, UInt32, AudioBufferList *);
OSStatus (*gOriginalAudioUnitInitialize)(AudioUnit);
OSStatus (*gOriginalAudioUnitUninitialize)(AudioUnit);
OSStatus (*gOriginalAudioUnitSetProperty)(AudioUnit, AudioUnitPropertyID,
    AudioUnitScope, AudioUnitElement, const void *, UInt32);
OSStatus (*gOriginalAudioComponentInstanceNew)(AudioComponent, AudioComponentInstance *);
OSStatus (*gOriginalAudioComponentInstanceDispose)(AudioComponentInstance);

OSStatus HookedAudioUnitRender(AudioUnit unit, AudioUnitRenderActionFlags *actionFlags,
        const AudioTimeStamp *timestamp, UInt32 bus, UInt32 frames, AudioBufferList *buffers) {
    gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::RenderCallback);
    if (!gOriginalAudioUnitRender) return kAudioUnitErr_Uninitialized;
    SourceDescription before{};
    uint64_t observed = 0, epoch = 0;
    const bool wanted = gCapture.captureEnabled.load(std::memory_order_acquire);
    const bool eligible = wanted && ReadStableFormatEpoch(&epoch) &&
        gObservations.readUnit(reinterpret_cast<uintptr_t>(unit), &before, &observed) && before.valid;
    if (wanted && !eligible && gObservations.contains(reinterpret_cast<uintptr_t>(unit)))
        gCapture.captureFaults.fetch_or(CaptureFaultWriterBusy, std::memory_order_release);
    const unsigned renderTicket = gRenderThreads.enter(reinterpret_cast<uintptr_t>(pthread_self()));
    const OSStatus status = gOriginalAudioUnitRender(unit, actionFlags, timestamp, bus, frames, buffers);
    gRenderThreads.leave(renderTicket);
    if (status != noErr) {
        gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::RenderError);
        if (eligible) gCapture.captureFaults.fetch_or(CaptureFaultInvalidBuffer, std::memory_order_release);
    }
    // No count was held across original Render: native reentry can retire the
    // ticket and original cleanup is never made dependent on our own callback.
    SourceDescription current{};
    if (!eligible || status != noErr || !FormatEpochIsCurrent(epoch) ||
        !gObservations.read(observed, &current) || !current.valid || current.unit != unit) return status;
    const uint64_t token = gCapture.activeSourceToken.load(std::memory_order_acquire);
    uint64_t generation = 0;
    CaptureSource *source = SourceForToken(token, &generation);
    if (!source) return status;
    if (!GateEnter(source)) {
        gCapture.captureFaults.fetch_or(CaptureFaultWriterBusy, std::memory_order_release);
        return status;
    }
    const bool admitted = MSRhythmAdmission::RenderMayCopy(true, status,
        gCapture.captureEnabled.load(std::memory_order_acquire),
        gCapture.activeSourceToken.load(std::memory_order_acquire) == token &&
            source->sourceGeneration.load(std::memory_order_acquire) == generation,
        source->unit == unit && source->bus == bus && source->candidateGeneration == observed &&
            source->formatEpoch == epoch && FormatEpochIsCurrent(epoch));
    if (admitted) {
        if (!gCapture.writerBusy.test_and_set(std::memory_order_acquire)) {
            // Complete synchronous copy in THIS I/O cycle; never enqueue mData.
            CaptureRenderedAudio(source, actionFlags ? *actionFlags : 0, frames, buffers);
            gCapture.writerBusy.clear(std::memory_order_release);
        } else gCapture.captureFaults.fetch_or(CaptureFaultWriterBusy, std::memory_order_release);
    }
    GateExit(source);
    return status;
}

// A pending reservation represents THIS native operation, including before its
// original returns. A nested Dispose/New/Initialize can invalidate it; a late
// result can neither query the dead unit nor overwrite a replacement snapshot.
uint64_t BeginObservedChange(AudioUnit unit) {
    BeginFormatChange();
    gObservations.retire(reinterpret_cast<uintptr_t>(unit));
    SourceDescription pending{}; pending.unit = unit;
    return gObservations.reserve(reinterpret_cast<uintptr_t>(unit), pending);
}
void FinishObservedChange(AudioUnit unit, uint64_t token, bool initialized) {
    if (token) {
        if (initialized && MayQueryNativeSource() && gObservations.reserved(token)) {
            SourceDescription snapshot{}; snapshot.unit = unit;
            (void)SnapshotNativeSource(unit, &snapshot, token);
            snapshot.candidateGeneration = token;
            snapshot.formatEpoch = gCapture.formatEpoch.load(std::memory_order_seq_cst);
            if (gObservations.publish(token, snapshot) && snapshot.valid)
                gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::CandidateAdmitted);
            else gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::CandidateRejected);
        } else gObservations.abandon(token);
    }
    EndFormatChange();
}

OSStatus HookedAudioComponentInstanceNew(AudioComponent component, AudioComponentInstance *instance) {
    const OSStatus status = gOriginalAudioComponentInstanceNew(component, instance);
    if (status == noErr && instance && *instance &&
        gObservations.contains(reinterpret_cast<uintptr_t>(*instance))) {
        // New is an incarnation boundary; do not invoke APIs on the retired AU.
        BeginFormatChange();
        gObservations.retire(reinterpret_cast<uintptr_t>(*instance));
        EndFormatChange();
    }
    return status;
}
OSStatus HookedAudioUnitInitialize(AudioUnit unit) {
    gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::CandidateSeen);
    // Only caller-side metadata inspection, never from inside a Render callback.
    const bool tracked = unit && (gObservations.contains(reinterpret_cast<uintptr_t>(unit)) ||
        (MayQueryNativeSource() && NativeUnitIsEligible(unit)));
    if (!tracked) gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::CandidateRejected);
    const uint64_t ticket = tracked ? BeginObservedChange(unit) : 0;
    const OSStatus status = gOriginalAudioUnitInitialize(unit);
    if (tracked) FinishObservedChange(unit, ticket, status == noErr);
    return status;
}
OSStatus HookedAudioUnitUninitialize(AudioUnit unit) {
    SourceDescription prior{}; uint64_t previous = 0;
    const bool ready = unit && gObservations.readUnit(reinterpret_cast<uintptr_t>(unit), &prior, &previous);
    const bool tracked = unit && gObservations.contains(reinterpret_cast<uintptr_t>(unit));
    const uint64_t ticket = tracked ? BeginObservedChange(unit) : 0;
    const OSStatus status = gOriginalAudioUnitUninitialize(unit);
    // Original cleanup may reenter Initialize and publish a newer ticket.
    // Successful outer cleanup invalidates that ticket too, without querying
    // native state or waiting. Untracked unrelated units do not touch epochs.
    if (status == noErr && (tracked || gObservations.contains(reinterpret_cast<uintptr_t>(unit)))) {
        if (!tracked) BeginFormatChange();
        gObservations.retire(reinterpret_cast<uintptr_t>(unit));
        if (!tracked) EndFormatChange();
    }
    if (tracked) FinishObservedChange(unit, ticket, status != noErr && ready);
    return status;
}
OSStatus HookedAudioComponentInstanceDispose(AudioComponentInstance instance) {
    AudioUnit unit = (AudioUnit)instance;
    SourceDescription prior{}; uint64_t previous = 0;
    const bool ready = unit && gObservations.readUnit(reinterpret_cast<uintptr_t>(unit), &prior, &previous);
    const bool tracked = unit && gObservations.contains(reinterpret_cast<uintptr_t>(unit));
    const uint64_t ticket = tracked ? BeginObservedChange(unit) : 0;
    const OSStatus status = gOriginalAudioComponentInstanceDispose(instance);
    // The successful native destruction wins over a nested Initialize. Never
    // leave its newly published local snapshot pointing at the disposed unit.
    if (status == noErr && (tracked || gObservations.contains(reinterpret_cast<uintptr_t>(unit)))) {
        if (!tracked) BeginFormatChange();
        gObservations.retire(reinterpret_cast<uintptr_t>(unit));
        if (!tracked) EndFormatChange();
    }
    if (tracked) FinishObservedChange(unit, ticket, status != noErr && ready);
    return status;
}

bool PropertyAffectsCapturedFormat(AudioUnitPropertyID property, AudioUnitScope scope, AudioUnitElement element) {
    (void)scope; (void)element;
    return property == kAudioUnitProperty_StreamFormat || property == kAudioUnitProperty_SampleRate ||
        property == kAudioUnitProperty_MaximumFramesPerSlice;
}
OSStatus HookedAudioUnitSetProperty(AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope,
        AudioUnitElement element, const void *data, UInt32 dataSize) {
    const uintptr_t identity = reinterpret_cast<uintptr_t>(unit);
    // Initialized-but-unsupported formats stay tracked so a later supported
    // format can recover. An original Initialize's own nested setters are
    // included in its pending snapshot, not a competing publication.
    const bool tracked = unit && PropertyAffectsCapturedFormat(property, scope, element) &&
        gObservations.contains(identity);
    const bool nested = tracked && gObservations.pending(identity);
    if (nested) BeginFormatChange();
    const uint64_t ticket = tracked && !nested ? BeginObservedChange(unit) : 0;
    const OSStatus status = gOriginalAudioUnitSetProperty(unit, property, scope, element, data, dataSize);
    if (nested) EndFormatChange();
    else if (tracked) FinishObservedChange(unit, ticket, true); // failed setter conservatively re-reads
    return status;
}

void InstallHooks() {
    gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::HookAttempt);
    MSHookFunction((void *)AudioUnitRender, (void *)&HookedAudioUnitRender,
                   (void **)&gOriginalAudioUnitRender);
    MSHookFunction((void *)AudioUnitInitialize,
                   (void *)&HookedAudioUnitInitialize,
                   (void **)&gOriginalAudioUnitInitialize);
    MSHookFunction((void *)AudioUnitUninitialize,
                   (void *)&HookedAudioUnitUninitialize,
                   (void **)&gOriginalAudioUnitUninitialize);
    MSHookFunction((void *)AudioUnitSetProperty,
                   (void *)&HookedAudioUnitSetProperty,
                   (void **)&gOriginalAudioUnitSetProperty);
    MSHookFunction((void *)AudioComponentInstanceNew,
                   (void *)&HookedAudioComponentInstanceNew,
                   (void **)&gOriginalAudioComponentInstanceNew);
    MSHookFunction((void *)AudioComponentInstanceDispose,
                   (void *)&HookedAudioComponentInstanceDispose,
                   (void **)&gOriginalAudioComponentInstanceDispose);
    // Trampoline presence is not proof of actual callback coverage.
    if (gOriginalAudioUnitRender && gOriginalAudioUnitInitialize &&
        gOriginalAudioUnitUninitialize && gOriginalAudioUnitSetProperty &&
        gOriginalAudioComponentInstanceNew && gOriginalAudioComponentInstanceDispose)
        gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::HookTrampolinesReady);
}

} // namespace
#endif // MINISIGHT_ENABLE_RHYTHM_CAPTURE

uint64_t MonotonicNanoseconds() {
    uint64_t ticks = mach_continuous_time();
    __uint128_t scaled = (__uint128_t)ticks * gRuntime.timebase.numer;
    return (uint64_t)(scaled / gRuntime.timebase.denom);
}

bool IsControlQueue() {
    return dispatch_get_specific(gRuntime.controlQueueKey) == gRuntime.controlQueueKey;
}

void RunControlSync(dispatch_block_t block) {
    if (IsControlQueue()) {
        block();
    } else {
        dispatch_sync(gRuntime.controlQueue, block);
    }
}

#if MINISIGHT_ENABLE_RHYTHM_CAPTURE
__attribute__((constructor)) static void MiniSightRhythmServiceInitialize() {
    // Substrate hook targets must remain resident. Refuse before creating any
    // timer/socket if residency cannot be obtained; no half-started service.
    Dl_info image{};
    static void *resident = nullptr;
    if (!dladdr((const void *)&InstallHooks, &image) || !image.dli_fname ||
        !(resident = dlopen(image.dli_fname, RTLD_NOW | RTLD_NOLOAD | RTLD_NODELETE))) return;
    (void)resident;
    gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::Loaded);
    if (mach_timebase_info(&gRuntime.timebase) != KERN_SUCCESS ||
        gRuntime.timebase.denom == 0) {
        return;
    }
    arc4random_buf(&gRuntime.serverInstanceID, sizeof(gRuntime.serverInstanceID));
    if (gRuntime.serverInstanceID == 0) {
        gRuntime.serverInstanceID = 1;
    }

    gRuntime.controlQueue = dispatch_queue_create(
        "com.minisight.rhythmservice.control", DISPATCH_QUEUE_SERIAL);
    if (!gRuntime.controlQueue) {
        return;
    }
    gRuntime.controlQueueKey = kControlQueueIdentity;
    dispatch_queue_set_specific(gRuntime.controlQueue, gRuntime.controlQueueKey,
                                gRuntime.controlQueueKey, nullptr);
    if (!ConfigureInfrastructure()) {
#if !OS_OBJECT_USE_OBJC
        dispatch_release(gRuntime.controlQueue);
#endif
        gRuntime.controlQueue = nullptr;
        gRuntime.controlQueueKey = nullptr;
        return;
    }

    InstallHooks();
}

__attribute__((destructor)) static void MiniSightRhythmServiceDeinitialize() {
    gCapture.captureEnabled.store(false, std::memory_order_release);
    uint64_t activeToken =
        gCapture.activeSourceToken.exchange(0, std::memory_order_acq_rel);
    CaptureSource *source = SourceForToken(activeToken);
    CloseGate(source);
    if (gServer.analysisTimer) {
        dispatch_source_cancel(gServer.analysisTimer);
    } else if (gAnalyzer.fftSetup) {
        // A configured timer owns normal FFT teardown through its cancel
        // handler. This fallback is only for partial startup.
        vDSP_destroy_fftsetup(gAnalyzer.fftSetup);
        gAnalyzer.fftSetup = nullptr;
    }
    if (gServer.socketSource) {
        dispatch_source_cancel(gServer.socketSource);
    } else if (gServer.socketDescriptor >= 0) {
        close(gServer.socketDescriptor);
        gServer.socketDescriptor = -1;
    }
}

#endif // MINISIGHT_ENABLE_RHYTHM_CAPTURE

} // namespace MSHFServer
