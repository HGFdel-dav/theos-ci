#include "ServerInternal.h"


namespace MSHFServer {

CaptureZeroStorage gCaptureZeroStorage{};
CaptureEngineState gCapture{};
ObservationRegistry gObservations{};

bool NativeUnitIsEligible(AudioUnit unit) {
    if (!unit) {
        return false;
    }
    AudioComponent component = AudioComponentInstanceGetComponent(unit);
    AudioComponentDescription description{};
    return component &&
           AudioComponentGetDescription(component, &description) == noErr &&
           MSRhythmAdmission::AppleOutputMixer(description.componentType,
               description.componentSubType, description.componentManufacturer,
               kAudioUnitScope_Output, 0);
}

bool SnapshotNativeSource(AudioUnit unit, SourceDescription *description, uint64_t ticket) {
    if (description) *description = {};
    if (!unit || !description || !gObservations.reserved(ticket)) return false;
    const uint64_t snapshotEpoch = gCapture.formatEpoch.load(std::memory_order_seq_cst);
    description->unit = unit;
    AudioComponent component = AudioComponentInstanceGetComponent(unit);
    AudioComponentDescription componentDescription{};
    if (!component || !gObservations.reserved(ticket) ||
        AudioComponentGetDescription(component, &componentDescription) != noErr ||
        !gObservations.reserved(ticket) ||
        !MSRhythmAdmission::AppleOutputMixer(componentDescription.componentType,
            componentDescription.componentSubType,
            componentDescription.componentManufacturer, kAudioUnitScope_Output, 0)) {
        return false;
    }

    AudioStreamBasicDescription format{};
    UInt32 formatSize = sizeof(format);
    if (AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat,
                             kAudioUnitScope_Output, 0, &format,
                             &formatSize) != noErr ||
        formatSize != sizeof(format)) {
        gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::FormatQueryRejected);
        return false;
    }
    if (!gObservations.reserved(ticket) ||
        gCapture.formatEpoch.load(std::memory_order_seq_cst) != snapshotEpoch) return false;
    const MSRhythmAdmission::Format admitted = {format.mFormatID,
        format.mFormatFlags, format.mBitsPerChannel, format.mChannelsPerFrame,
        format.mBytesPerFrame, format.mBytesPerPacket, format.mFramesPerPacket,
        format.mSampleRate};
    CaptureLayout layout = static_cast<CaptureLayout>(
        MSRhythmAdmission::SelectFormat(admitted, 1));
    static_assert(static_cast<unsigned>(CaptureLayout::NonInterleavedStereoFloat32) ==
        static_cast<unsigned>(MSRhythmAdmission::Layout::NonInterleavedStereoFloat32),
        "Admission and capture layouts must agree");
    if (layout == CaptureLayout::Unsupported) {
        gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::FormatRejected);
        return false;
    }

    UInt32 maximumFrames = 0;
    UInt32 maximumFramesSize = sizeof(maximumFrames);
    if (AudioUnitGetProperty(unit,
                             kAudioUnitProperty_MaximumFramesPerSlice,
                             kAudioUnitScope_Global, 0, &maximumFrames,
                             &maximumFramesSize) != noErr ||
        maximumFramesSize != sizeof(maximumFrames) || maximumFrames == 0) {
        gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::QuantumRejected);
        return false;
    }
    if (maximumFrames > kMaximumQuantum) {
        gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::QuantumRejected);
        return false;
    }

    if (!gObservations.reserved(ticket) ||
        gCapture.formatEpoch.load(std::memory_order_seq_cst) != snapshotEpoch) return false;
    description->unit = unit;
    description->bus = 0;
    description->format = format;
    description->layout = layout;
    description->maximumFrames = maximumFrames;
    description->valid = true;
    gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::SourceAdmitted);
    return true;
}

namespace {

bool DescriptionsEqual(const SourceDescription &left,
                       const SourceDescription &right) {
    if (left.valid != right.valid) {
        return false;
    }
    if (!left.valid) {
        return true;
    }
    CaptureSource comparable{};
    comparable.unit = left.unit;
    comparable.candidateGeneration = left.candidateGeneration;
    comparable.formatEpoch = left.formatEpoch;
    comparable.bus = left.bus;
    comparable.format = left.format;
    comparable.layout = left.layout;
    comparable.maximumFrames = left.maximumFrames;
    return SourceMatchesDescription(&comparable, right);
}

uint64_t NextSourceGeneration() {
    gCapture.sourceGeneration =
        (gCapture.sourceGeneration + 1) & MSHFActiveSourceToken::kGenerationMask;
    if (gCapture.sourceGeneration == 0) {
        gCapture.sourceGeneration = 1;
    }
    return gCapture.sourceGeneration;
}

SourceDrainHandle CurrentDrainHandle() {
    if (!gCapture.drainingSource) {
        return {};
    }
    return {gCapture.drainingSource, gCapture.drainingSourceGeneration};
}

uint32_t SourceSlotIndex(const CaptureSource *source) {
    return static_cast<uint32_t>(source - gCapture.sourceSlots);
}

void QuarantineSource(SourceDrainHandle handle) {
    if (!handle.source || handle.sourceGeneration == 0 ||
        handle.source < gCapture.sourceSlots ||
        handle.source >= gCapture.sourceSlots + kSourceSlotCount ||
        handle.source->sourceGeneration.load(std::memory_order_acquire) !=
            handle.sourceGeneration) {
        return;
    }
    const uint32_t slot = SourceSlotIndex(handle.source);
    if (!gCapture.sourceQuarantined[slot] ||
        gCapture.quarantinedGeneration[slot] != handle.sourceGeneration) {
        gCapture.sourceQuarantined[slot] = true;
        gCapture.quarantinedGeneration[slot] = handle.sourceGeneration;
        ++gCapture.sourceQuarantineCount;
    }
}

void ReapQuarantine(SourceDrainHandle handle) {
    if (!handle.source || handle.source < gCapture.sourceSlots ||
        handle.source >= gCapture.sourceSlots + kSourceSlotCount) {
        return;
    }
    const uint32_t slot = SourceSlotIndex(handle.source);
    if (gCapture.sourceQuarantined[slot] &&
        gCapture.quarantinedGeneration[slot] == handle.sourceGeneration &&
        (handle.source->gate.load(std::memory_order_acquire) &
         kGateCountMask) == 0) {
        gCapture.sourceQuarantined[slot] = false;
        gCapture.quarantinedGeneration[slot] = 0;
    }
}

CaptureSource *FindReusableSourceSlot(uint32_t *slotIndex) {
    for (uint32_t offset = 0; offset < kSourceSlotCount; ++offset) {
        const uint32_t candidateSlot =
            (gCapture.nextSourceSlot + offset) % kSourceSlotCount;
        CaptureSource *source = &gCapture.sourceSlots[candidateSlot];
        ReapQuarantine({source,
                        source->sourceGeneration.load(std::memory_order_acquire)});
        if (!gCapture.sourceQuarantined[candidateSlot] &&
            (source->gate.load(std::memory_order_acquire) &
             kGateCountMask) == 0) {
            *slotIndex = candidateSlot;
            return source;
        }
    }
    return nullptr;
}

void ResetCaptureState() {
    gCapture.sampleWrite.store(0, std::memory_order_relaxed);
    gCapture.sampleRead.store(0, std::memory_order_relaxed);
    gCapture.descriptorWrite.store(0, std::memory_order_relaxed);
    gCapture.descriptorRead.store(0, std::memory_order_relaxed);
    gCapture.captureFaults.store(0, std::memory_order_relaxed);
    // Source replacement is a PCM discontinuity, but not necessarily a
    // playback stop. Preserve an already-qualified activity latch so a short
    // AudioUnit teardown/recreation does not emit a false Silence frame. The
    // preserved last-audio timestamp still expires through the normal
    // activity gate when no replacement audio arrives.
    ResetDSPState(true);
}

bool PendingSourceStillValid() {
    if (!gCapture.pendingSource.valid || !FormatEpochIsCurrent(gCapture.pendingSource.formatEpoch)) return false;
    SourceDescription observed{};
    return gObservations.read(gCapture.pendingSource.candidateGeneration, &observed) &&
        observed.valid && observed.unit == gCapture.pendingSource.unit;
}

void ContinueTransition();

void ScheduleTransitionPoll(uint64_t delayNs) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 static_cast<int64_t>(delayNs)),
                   gRuntime.controlQueue, ^{
                     ContinueTransition();
                   });
}

/// Completes source publication after the previous gate reaches zero.
///
/// Threading: Serial control queue only.
/// Synchronization: Publishes a fully initialized immutable source slot with
/// one release-store to the active token. The render thread never waits.
void ContinueTransition() {
    if (!gCapture.transitionScheduled) {
        return;
    }
    if (gCapture.drainingSource &&
        (gCapture.drainingSource->gate.load(std::memory_order_acquire) &
         kGateCountMask) != 0) {
        const uint64_t elapsedNs =
            MonotonicNanoseconds() - gCapture.transitionStartNs;
        if (MSHFLifecyclePolicy::ShouldQuarantine(elapsedNs)) {
            QuarantineSource(CurrentDrainHandle());
            ScheduleTransitionPoll(MSHFLifecyclePolicy::kQuarantinePollNs);
        } else {
            ScheduleTransitionPoll(
                MSHFLifecyclePolicy::NextDelay(&gCapture.transitionBackoff));
        }
        return;
    }

    ReapQuarantine(CurrentDrainHandle());

    uint32_t sourceSlot = 0;
    CaptureSource *source = nullptr;
    if (PendingSourceStillValid()) {
        source = FindReusableSourceSlot(&sourceSlot);
        if (!source) {
            ScheduleTransitionPoll(MSHFLifecyclePolicy::kQuarantinePollNs);
            return;
        }
    }

    ++gCapture.streamEpoch;
    ResetCaptureState();

    gCapture.drainingSource = nullptr;
    gCapture.drainingSourceGeneration = 0;
    gCapture.transitionScheduled = false;
    gCapture.transitionStartNs = 0;
    gCapture.transitionBackoff = {};
    if (!source) {
        memset(&gCapture.pendingSource, 0, sizeof(gCapture.pendingSource));
        return;
    }

    gCapture.nextSourceSlot = (sourceSlot + 1) % kSourceSlotCount;
    uint64_t sourceGeneration = NextSourceGeneration();
    source->unit = gCapture.pendingSource.unit;
    source->candidateGeneration = gCapture.pendingSource.candidateGeneration;
    source->formatEpoch = gCapture.pendingSource.formatEpoch;
    source->streamEpoch = gCapture.streamEpoch;
    source->bus = gCapture.pendingSource.bus;
    source->format = gCapture.pendingSource.format;
    source->layout = gCapture.pendingSource.layout;
    source->maximumFrames = gCapture.pendingSource.maximumFrames;
    // Recheck after drain/reset/slot initialization, immediately before publication.
    // This is an admission fence, not a lock against host buffer destruction.
    if (!FormatEpochIsCurrent(source->formatEpoch)) {
        memset(&gCapture.pendingSource, 0, sizeof(gCapture.pendingSource));
        gCapture.refreshRequested.store(true, std::memory_order_release);
        return;
    }
    source->sourceGeneration.store(sourceGeneration,
                                   std::memory_order_release);
    source->gate.store(0, std::memory_order_release);
    gCapture.activeSourceToken.store(
        MSHFActiveSourceToken::Encode(sourceSlot, sourceGeneration),
        std::memory_order_release);
    gCapture.captureEnabled.store(ClientCountOnControlQueue() > 0,
                                  std::memory_order_release);
    memset(&gCapture.pendingSource, 0, sizeof(gCapture.pendingSource));
}


bool ValidateBuffers(const CaptureSource *source, UInt32 frames,
                     const AudioBufferList *buffers) {
    if (!source || !buffers || frames == 0 || frames > kMaximumQuantum ||
        frames > source->maximumFrames) {
        return false;
    }

    switch (source->layout) {
    case CaptureLayout::MonoFloat32:
        return buffers->mNumberBuffers == 1 &&
               buffers->mBuffers[0].mNumberChannels == 1 &&
               buffers->mBuffers[0].mData &&
               buffers->mBuffers[0].mDataByteSize >= frames * sizeof(float);
    case CaptureLayout::InterleavedStereoFloat32:
        return buffers->mNumberBuffers == 1 &&
               buffers->mBuffers[0].mNumberChannels == 2 &&
               buffers->mBuffers[0].mData &&
               buffers->mBuffers[0].mDataByteSize >=
                   frames * sizeof(float) * 2;
    case CaptureLayout::NonInterleavedStereoFloat32:
        return buffers->mNumberBuffers == 2 &&
               buffers->mBuffers[0].mNumberChannels == 1 &&
               buffers->mBuffers[1].mNumberChannels == 1 &&
               buffers->mBuffers[0].mData && buffers->mBuffers[1].mData &&
               buffers->mBuffers[0].mDataByteSize >= frames * sizeof(float) &&
               buffers->mBuffers[1].mDataByteSize >= frames * sizeof(float);
    default:
        return false;
    }
}

void WriteCapturedSegment(const CaptureSource *source,
                          const AudioBufferList *buffers,
                          uint32_t sourceOffset, float *destination,
                          uint32_t frameCount, bool silence) {
    if (silence) {
        vDSP_vclr(destination, 1, frameCount);
        return;
    }
    if (source->layout == CaptureLayout::MonoFloat32) {
        const float *mono =
            static_cast<const float *>(buffers->mBuffers[0].mData);
        memcpy(destination, mono + sourceOffset, frameCount * sizeof(float));
        return;
    }

    const float half = 0.5f;
    if (source->layout == CaptureLayout::InterleavedStereoFloat32) {
        const float *stereo =
            static_cast<const float *>(buffers->mBuffers[0].mData) +
            sourceOffset * 2;
        vDSP_vasm(stereo, 2, stereo + 1, 2, &half, destination, 1,
                  frameCount);
        return;
    }

    const float *left =
        static_cast<const float *>(buffers->mBuffers[0].mData) + sourceOffset;
    const float *right =
        static_cast<const float *>(buffers->mBuffers[1].mData) + sourceOffset;
    vDSP_vasm(left, 1, right, 1, &half, destination, 1, frameCount);
}

} // namespace

// Epochs reject old work; they are NOT locks over native AudioUnit memory.
// Native cleanup/reconfiguration cannot wait for our worker or socket syscall.
void BeginFormatChange() {
    gCapture.formatSettersInFlight.fetch_add(1, std::memory_order_seq_cst);
    gCapture.formatEpoch.fetch_add(1, std::memory_order_seq_cst);
    gCapture.refreshRequested.store(true, std::memory_order_release);
}

void EndFormatChange() {
    gCapture.formatEpoch.fetch_add(1, std::memory_order_seq_cst);
    gCapture.formatSettersInFlight.fetch_sub(1, std::memory_order_seq_cst);
    gCapture.refreshRequested.store(true, std::memory_order_release);
}

bool FormatEpochIsCurrent(uint64_t epoch) {
    return gCapture.formatSettersInFlight.load(std::memory_order_seq_cst) == 0 &&
           gCapture.formatEpoch.load(std::memory_order_seq_cst) == epoch &&
           gCapture.formatSettersInFlight.load(std::memory_order_seq_cst) == 0;
}

bool ReadStableFormatEpoch(uint64_t *epoch) {
    const uint64_t snapshot = gCapture.formatEpoch.load(std::memory_order_seq_cst);
    if (!FormatEpochIsCurrent(snapshot)) return false;
    *epoch = snapshot;
    return true;
}

bool TryEnterFormatCommit(uint64_t epoch) {
    if (!epoch || !FormatEpochIsCurrent(epoch)) return false;
    gCapture.formatCommitsInFlight.fetch_add(1, std::memory_order_seq_cst);
    if (FormatEpochIsCurrent(epoch)) return true;
    gCapture.formatCommitsInFlight.fetch_sub(1, std::memory_order_seq_cst);
    return false;
}

void ExitFormatCommit() {
    gCapture.formatCommitsInFlight.fetch_sub(1, std::memory_order_seq_cst);
}

/// Makes one bounded admission attempt; contention drops this observation.
/// Strong CAS avoids spurious failure without retrying on the render thread.
bool GateEnter(CaptureSource *source) {
    uint64_t value = source->gate.load(std::memory_order_acquire);
    if ((value & kGateClosed) != 0 ||
        (value & kGateCountMask) == kGateCountMask) return false;
    return source->gate.compare_exchange_strong(
        value, value + 1, std::memory_order_acquire,
        std::memory_order_relaxed);
}

/// Releases one render callback previously admitted by `GateEnter`.
void GateExit(CaptureSource *source) {
    source->gate.fetch_sub(1, std::memory_order_release);
}

/// Prevents new callbacks from entering while preserving the in-flight count.
void CloseGate(CaptureSource *source) {
    if (source) {
        source->gate.fetch_or(kGateClosed, std::memory_order_acq_rel);
    }
}

CaptureSource *SourceForToken(uint64_t token, uint64_t *generation) {
    uint32_t slotIndex = 0;
    uint64_t decodedGeneration = 0;
    if (!MSHFActiveSourceToken::Decode(token, kSourceSlotCount, &slotIndex,
                                       &decodedGeneration)) {
        return nullptr;
    }
    if (generation) {
        *generation = decodedGeneration;
    }
    return &gCapture.sourceSlots[slotIndex];
}

CaptureSource *ActiveSourceOnControlQueue() {
    uint64_t generation = 0;
    CaptureSource *source = SourceForToken(
        gCapture.activeSourceToken.load(std::memory_order_acquire), &generation);
    return source && source->sourceGeneration.load(std::memory_order_acquire) ==
                         generation
               ? source
               : nullptr;
}

bool DescribeBestSource(uint64_t preferred, SourceDescription *description) {
    if (!description) return false;
    *description = {};
    uint64_t epoch = 0;
    if (!ReadStableFormatEpoch(&epoch)) return false;
    SourceDescription value{};
    if (preferred && gObservations.read(preferred, &value) && value.valid) {
        *description = value; description->candidateGeneration = preferred;
    } else {
        for (size_t index = 0; index < kCandidateCapacity; ++index) {
            uint64_t token = 0;
            if (gObservations.readAt(index, &value, &token) && value.valid &&
                (!description->valid || token > description->candidateGeneration)) {
                *description = value; description->candidateGeneration = token;
            }
        }
    }
    if (!description->valid || !FormatEpochIsCurrent(epoch)) return false;
    description->formatEpoch = epoch;
    return true;
}

bool SourceMatchesDescription(const CaptureSource *source,
                              const SourceDescription &description) {
    if (!source || !description.valid ||
        source->formatEpoch != description.formatEpoch ||
        !FormatEpochIsCurrent(description.formatEpoch) ||
        source->unit != description.unit ||
        source->candidateGeneration != description.candidateGeneration ||
        source->bus != description.bus || source->layout != description.layout ||
        source->maximumFrames != description.maximumFrames) {
        return false;
    }
    const AudioStreamBasicDescription &left = source->format;
    const AudioStreamBasicDescription &right = description.format;
    return left.mSampleRate == right.mSampleRate &&
           left.mFormatID == right.mFormatID &&
           left.mFormatFlags == right.mFormatFlags &&
           left.mBytesPerPacket == right.mBytesPerPacket &&
           left.mFramesPerPacket == right.mFramesPerPacket &&
           left.mBytesPerFrame == right.mBytesPerFrame &&
           left.mChannelsPerFrame == right.mChannelsPerFrame &&
           left.mBitsPerChannel == right.mBitsPerChannel;
}

/// Begins or retargets a source transition on the serial control queue.
/// The render thread is disabled before publication is cleared; quiescence is
/// observed asynchronously and never by waiting on the render thread.
SourceDrainHandle BeginTransition(const SourceDescription *description) {
    CaptureSource *active = ActiveSourceOnControlQueue();
    if (description) {
        if (!gCapture.transitionScheduled &&
            SourceMatchesDescription(active, *description)) {
            gCapture.captureEnabled.store(ClientCountOnControlQueue() > 0,
                                  std::memory_order_release);
            return CurrentDrainHandle();
        }
        if (gCapture.transitionScheduled &&
            DescriptionsEqual(gCapture.pendingSource, *description)) {
            return CurrentDrainHandle();
        }
    } else if ((!gCapture.transitionScheduled && !active) ||
               (gCapture.transitionScheduled && !gCapture.pendingSource.valid)) {
        gCapture.captureEnabled.store(false, std::memory_order_release);
        return CurrentDrainHandle();
    }

    if (description) {
        gCapture.pendingSource = *description;
    } else {
        memset(&gCapture.pendingSource, 0, sizeof(gCapture.pendingSource));
    }
    gCapture.captureEnabled.store(false, std::memory_order_release);
    uint64_t activeToken =
        gCapture.activeSourceToken.exchange(0, std::memory_order_acq_rel);
    uint64_t activeGeneration = 0;
    CaptureSource *publishedSource =
        SourceForToken(activeToken, &activeGeneration);
    SourceDrainHandle drainHandle{publishedSource, activeGeneration};
    if (publishedSource) {
        CloseGate(publishedSource);
        gCapture.drainingSource = publishedSource;
        gCapture.drainingSourceGeneration = activeGeneration;
    } else if (gCapture.transitionScheduled) {
        drainHandle = CurrentDrainHandle();
    }

    if (!gCapture.transitionScheduled) {
        gCapture.transitionScheduled = true;
        gCapture.transitionStartNs = MonotonicNanoseconds();
        gCapture.transitionBackoff = {};
        ContinueTransition();
    }
    return drainHandle;
}

void RefreshActiveSource() {
    CaptureSource *active = ActiveSourceOnControlQueue();
    const uint64_t preferred = active ? active->candidateGeneration : 0;
    SourceDescription description{};
    if (DescribeBestSource(preferred, &description)) {
        if (SourceMatchesDescription(active, description) ||
            (gCapture.transitionScheduled &&
             DescriptionsEqual(gCapture.pendingSource, description))) {
            return;
        }
        BeginTransition(&description);
    } else if (active || gCapture.transitionScheduled || gCapture.pendingSource.valid) {
        BeginTransition(nullptr);
    }
}

/// Copies one completed render quantum into the capture rings.
///
/// Threading: Called from an arbitrary AudioUnit real-time render thread.
/// Real-time constraints: Must not allocate, block, dispatch, log, query the
/// AudioUnit, touch Objective-C objects, or perform socket/FFT work.
/// Synchronization: The descriptor release-store publishes all sample writes.
/// Failure behavior: Drops the complete quantum and marks a discontinuity;
/// partial quanta are never published.
void CaptureRenderedAudio(CaptureSource *source,
                          AudioUnitRenderActionFlags actionFlags,
                          UInt32 frames, const AudioBufferList *buffers) {
    // Atomic-only admission; no waiting, allocation, dispatch or mutex on RT.
    FormatCommitScope commit(source ? source->formatEpoch : 0);
    if (!commit.entered()) {
        gCapture.captureFaults.fetch_or(CaptureFaultWriterBusy,
                                       std::memory_order_release);
        return;
    }
    if (!ValidateBuffers(source, frames, buffers)) {
        gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::InvalidBuffer);
        gCapture.captureFaults.fetch_or(CaptureFaultInvalidBuffer,
                                std::memory_order_release);
        gCapture.refreshRequested.store(true, std::memory_order_release);
        return;
    }

    uint64_t descriptorWrite =
        gCapture.descriptorWrite.load(std::memory_order_relaxed);
    uint64_t descriptorRead =
        gCapture.descriptorRead.load(std::memory_order_acquire);
    uint64_t sampleWrite = gCapture.sampleWrite.load(std::memory_order_relaxed);
    uint64_t sampleRead = gCapture.sampleRead.load(std::memory_order_acquire);
    if (descriptorWrite - descriptorRead >= kDescriptorCapacity ||
        sampleWrite - sampleRead + frames > kRingCapacity) {
        gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::RingFull);
        gCapture.captureFaults.fetch_or(CaptureFaultRingOverrun,
                                std::memory_order_release);
        return;
    }

    bool silence =
        (actionFlags & kAudioUnitRenderAction_OutputIsSilence) != 0;
    uint32_t ringOffset = (uint32_t)(sampleWrite % kRingCapacity);
    uint32_t firstCount = std::min(frames, kRingCapacity - ringOffset);
    WriteCapturedSegment(source, buffers, 0, gCapture.sampleRing + ringOffset,
                         firstCount, silence);
    if (firstCount < frames) {
        WriteCapturedSegment(source, buffers, firstCount, gCapture.sampleRing,
                             frames - firstCount, silence);
    }

    // A native change may have invalidated this copy; it never waited for us.
    // Do not publish partially obsolete work; uncommitted ring bytes are free.
    if (!FormatEpochIsCurrent(source->formatEpoch)) return;
    QuantumDescriptor &descriptor =
        gCapture.descriptorRing[descriptorWrite % kDescriptorCapacity];
    descriptor.formatEpoch = source->formatEpoch;
    descriptor.streamEpoch = source->streamEpoch;
    descriptor.sampleStart = sampleWrite;
    descriptor.frameCount = frames;
    descriptor.flags = silence ? QuantumFlagSilence : 0;
    gCapture.sampleWrite.store(sampleWrite + frames, std::memory_order_relaxed);
    gCapture.descriptorWrite.store(descriptorWrite + 1, std::memory_order_release);
    gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::CopyAccepted);
}

/// Drains complete descriptors on the serial control queue and feeds the
/// rolling analyzer/activity gate. Faults flush pending PCM while preserving
/// the gate's latched state and breaking incomplete qualification evidence.
void DrainAudioRing(uint64_t now) {
    uint64_t formatEpoch = 0;
    const bool stableFormat = ReadStableFormatEpoch(&formatEpoch);
    if (!stableFormat) {
        ResetDSPState(false);
    } else {
        SynchronizeAnalyzerFormat(formatEpoch);
    }
    uint32_t captureFaults =
        gCapture.captureFaults.exchange(0, std::memory_order_acq_rel);
    if (captureFaults != 0) {
        ResetRhythmState();
        uint64_t descriptorEnd =
            gCapture.descriptorWrite.load(std::memory_order_acquire);
        uint64_t sampleEnd = gCapture.sampleRead.load(std::memory_order_relaxed);
        if (descriptorEnd > 0) {
            const QuantumDescriptor &last =
                gCapture.descriptorRing[(descriptorEnd - 1) % kDescriptorCapacity];
            sampleEnd = last.sampleStart + last.frameCount;
        }
        gCapture.descriptorRead.store(descriptorEnd, std::memory_order_release);
        gCapture.sampleRead.store(sampleEnd, std::memory_order_release);
        gAnalyzer.rollingCount = 0;
        gAnalyzer.rollingWrite = 0;
        gAnalyzer.activityAccumulator.Reset();
        gAnalyzer.activityGate.BreakContinuity();
        gAnalyzer.lastAnalysisNs = 0;
        gAnalyzer.dspDiscontinuity = true;
        if (gAnalyzer.lastAudioNs) {
            gAnalyzer.activityGate.ObserveCaptureAge(now - gAnalyzer.lastAudioNs);
        }
        return;
    }

    CaptureSource *source = ActiveSourceOnControlQueue();
    double sampleRate = source ? source->format.mSampleRate : 0;
    uint64_t read = gCapture.descriptorRead.load(std::memory_order_relaxed);
    uint64_t write = gCapture.descriptorWrite.load(std::memory_order_acquire);
    bool received = false;
    while (read < write) {
        const QuantumDescriptor &descriptor =
            gCapture.descriptorRing[read % kDescriptorCapacity];
        if (!stableFormat || !source ||
            descriptor.formatEpoch != formatEpoch ||
            source->formatEpoch != formatEpoch ||
            !FormatEpochIsCurrent(formatEpoch) ||
            descriptor.streamEpoch != gCapture.streamEpoch ||
            descriptor.frameCount > kMaximumQuantum) {
            ResetDSPState(false);
            received = false;
        } else {
            SynchronizeAnalyzerFormat(formatEpoch);
            // Descriptor/ring offsets are not timestamps. Count only fresh,
            // complete drained quanta; dropped intervals invalidate continuity.
            if (gServer.requestedFeatureMask & MSHFFeatureMaskRhythm) {
                if (!gAnalyzer.rhythmClock.Observe(descriptor.streamEpoch,
                        descriptor.sampleStart, descriptor.frameCount, sampleRate))
                    ResetRhythmState();
            }
            bool silence = (descriptor.flags & QuantumFlagSilence) != 0;
            bool nonzero = false;
            for (uint32_t index = 0; index < descriptor.frameCount; ++index) {
                float sample = AppendRollingSample(
                    silence ? 0.0f
                            : gCapture.sampleRing[(descriptor.sampleStart + index) %
                                          kRingCapacity]);
                nonzero = nonzero || (std::isfinite(sample) && sample != 0.0f);
                MSHFAudioActivity::Observation observation;
                if (gAnalyzer.activityAccumulator.Append(sample, sampleRate,
                                                &observation)) {
                    gAnalyzer.activityGate.Observe(observation);
                }
            }
            if (nonzero) gRuntime.diagnostics.Hit(MSHFCaptureDiagnostics::Event::NonzeroPCM);
            received = true;
        }
        gCapture.sampleRead.store(descriptor.sampleStart + descriptor.frameCount,
                          std::memory_order_release);
        ++read;
    }
    gCapture.descriptorRead.store(read, std::memory_order_release);
    if (!stableFormat || !FormatEpochIsCurrent(formatEpoch)) {
        ResetDSPState(false);
        return;
    }
    if (received) {
        gAnalyzer.lastAudioNs = now;
    } else if (gAnalyzer.lastAudioNs) {
        gAnalyzer.activityGate.ObserveCaptureAge(now - gAnalyzer.lastAudioNs);
    }
}

} // namespace MSHFServer
