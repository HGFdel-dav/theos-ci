#ifndef MSHF_SERVER_INTERNAL_H
#define MSHF_SERVER_INTERNAL_H

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>

#include <Accelerate/Accelerate.h>
#include <AudioToolbox/AudioToolbox.h>
#include <dispatch/dispatch.h>
#include <mach/mach_time.h>
#include <netinet/in.h>

#include "ActiveSourceToken.h"
#include "AudioActivityGate.h"
#include "FeatureDSP.h"
#include "FeaturePacing.h"
#include "LifecyclePolicy.h"
#include "MSHFProtocol.h"
#include "RequestPolicy.h"
#include "RhythmInput.h"
#include "MiniSightRhythmWire.h"
#include "MiniSightRhythmAnalyzer.h"
#include "CaptureAdmission.h"
#include "CaptureDiagnostics.h"
#include "CaptureObservationRegistry.h"

namespace MSHFServer {

constexpr uint32_t kCandidateCapacity = 16;
constexpr uint32_t kSourceSlotCount = 2;
constexpr uint32_t kRingCapacity = 16384;
constexpr uint32_t kDescriptorCapacity = 256;
constexpr uint32_t kMaximumQuantum = 4096;
constexpr uint32_t kAnalysisFrames = 2048;
constexpr uint32_t kFFTLog2 = 11;
constexpr uint32_t kFeatureCount = MSHF_PROTOCOL_MAX_FEATURE_VALUES;
constexpr uint32_t kFFTComplexCount = kAnalysisFrames / 2;
constexpr uint32_t kFFTBinCount = (kAnalysisFrames / 2) + 1;
// The wrapper requires an exact multiple of128 bins. Drop only Nyquist;
// these1024 genuine bins are untouched by visualizer band reduction.
constexpr uint32_t kRhythmBinCount = kFFTComplexCount;
// Intersections between two ordered interval partitions are bounded by the
// combined partition sizes. One spare entry keeps the proof conservative at
// shared floating-point boundaries.
constexpr uint32_t kMaximumBandWeights = kFFTBinCount + kFeatureCount + 1;
constexpr uint32_t kClientCapacity = 32;
constexpr uint32_t kMaximumDatagramsPerRead = 64;
constexpr uint16_t kMinimumAnalysisRate = 24;
constexpr uint64_t kGateClosed = UINT64_C(1) << 63;
constexpr uint64_t kGateCountMask = ~kGateClosed;
constexpr uint64_t kClientTimeoutNs = UINT64_C(15) * NSEC_PER_SEC;
constexpr uint64_t kSilenceHeartbeatNs = UINT64_C(2) * NSEC_PER_SEC;

static_assert(std::atomic<bool>::is_always_lock_free);
static_assert(std::atomic<uint32_t>::is_always_lock_free);
static_assert(std::atomic<uint64_t>::is_always_lock_free);
static_assert(kSourceSlotCount <= MSHFActiveSourceToken::kSlotMask + 1,
              "Source slot count exceeds active-token encoding");
static_assert((UINT32_C(1) << kFFTLog2) == kAnalysisFrames,
              "FFT order must match the analysis frame count");

enum class CaptureLayout : uint8_t {
    Unsupported = 0,
    MonoFloat32,
    InterleavedStereoFloat32,
    NonInterleavedStereoFloat32,
};

struct SourceDescription {
    AudioUnit unit;
    uint64_t candidateGeneration;
    uint64_t formatEpoch;
    uint32_t bus;
    AudioStreamBasicDescription format;
    CaptureLayout layout;
    uint32_t maximumFrames;
    bool valid;
};

struct CaptureSource {
    std::atomic<uint64_t> sourceGeneration;
    AudioUnit unit;
    uint64_t candidateGeneration;
    uint64_t formatEpoch;
    uint64_t streamEpoch;
    uint32_t bus;
    AudioStreamBasicDescription format;
    CaptureLayout layout;
    uint32_t maximumFrames;
    std::atomic<uint64_t> gate;
};

struct SourceDrainHandle {
    CaptureSource *source;
    uint64_t sourceGeneration;
};

struct QuantumDescriptor {
    uint64_t formatEpoch;
    uint64_t streamEpoch;
    uint64_t sampleStart;
    uint32_t frameCount;
    uint32_t flags;
};

enum QuantumFlags : uint32_t {
    QuantumFlagSilence = 1u << 0,
};

enum CaptureFault : uint32_t {
    CaptureFaultRingOverrun = 1u << 0,
    CaptureFaultWriterBusy = 1u << 1,
    CaptureFaultInvalidBuffer = 1u << 2,
    CaptureFaultWarmResume = 1u << 3,
};

struct Client {
    bool used;
    sockaddr_in address;
    uint64_t sessionID;
    uint64_t lastSeenNs;
    MSHFFeaturePacer featurePacer;
    uint64_t lastRequestSequence;
    uint32_t featureMask;
    uint16_t featureRate;
    uint16_t graceSeconds;
};

struct FeatureFrame {
    // Internal provenance only; deliberately not part of the wire ABI.
    uint64_t formatEpoch;
    uint64_t streamEpoch;
    uint32_t status;
    float sampleRate;
    float rms;
    float peak;
    float waveform[kFeatureCount];
    float spectrum[kFeatureCount];
    MSRhythmFrame rhythm{};
};

struct BandWeight {
    uint16_t bin;
    float weight;
};

struct RuntimeState {
    MSHFCaptureDiagnostics::Counters diagnostics{};
    dispatch_queue_t controlQueue = nullptr;
    void *controlQueueKey = nullptr;
    uint64_t serverInstanceID = 0;
    mach_timebase_info_data_t timebase{};
};

// Zero-only storage stays loader-zero-filled, not repeated in on-disk __data.
// Array references retain sizeof/iteration semantics; capacities/alignment stay exact.
struct CaptureZeroStorage {
    alignas(64) float sampleRing[kRingCapacity]{};
    QuantumDescriptor descriptorRing[kDescriptorCapacity]{};
};
extern CaptureZeroStorage gCaptureZeroStorage;

struct AnalyzerZeroStorage {
    float rhythmMagnitude[kFFTBinCount]{};
    float rollingSamples[kAnalysisFrames]{};
    float rawWindow[kAnalysisFrames]{};
    float fftInput[kAnalysisFrames]{};
    float fftSplitReal[kFFTComplexCount]{};
    float fftSplitImag[kFFTComplexCount]{};
    float fftPower[kFFTBinCount]{};
    float hannWindow[kAnalysisFrames]{};
    BandWeight bandWeights[kMaximumBandWeights]{};
    uint16_t bandWeightOffsets[kFeatureCount + 1]{};
    float bandWeightSums[kFeatureCount]{};
    float bandDecibels[kFeatureCount]{};
    float spectrumTargets[kFeatureCount]{};
    float smoothedSpectrum[kFeatureCount]{};
};
extern AnalyzerZeroStorage gAnalyzerZeroStorage;

struct CaptureEngineState {
    CaptureSource sourceSlots[kSourceSlotCount]{};
    uint32_t nextSourceSlot = 0;
    uint64_t sourceGeneration = 0;
    // A global epoch invalidates all PCM and analysis provenance.
    // Real-time readers use atomics only; copy and send may overlap. Setters
    // close admission immediately; never wait for readers or network sends.
    // Already admitted I/O is not cancellable; native buffer lifetime is owned by AU.
    std::atomic<uint64_t> formatCommitsInFlight{0};
    std::atomic<uint64_t> formatEpoch{1};
    std::atomic<uint64_t> formatSettersInFlight{0};
    std::atomic<uint64_t> activeSourceToken{0};
    std::atomic<bool> captureEnabled{false};
    std::atomic_flag writerBusy = ATOMIC_FLAG_INIT;
    std::atomic<bool> refreshRequested{false};
    CaptureSource *drainingSource = nullptr;
    uint64_t drainingSourceGeneration = 0;
    SourceDescription pendingSource{};
    bool transitionScheduled = false;
    uint64_t transitionStartNs = 0;
    MSHFLifecyclePolicy::Backoff transitionBackoff{};
    bool sourceQuarantined[kSourceSlotCount]{};
    uint64_t quarantinedGeneration[kSourceSlotCount]{};
    uint64_t candidateSaturationCount = 0;
    std::atomic<uint64_t> sourceDrainTimeoutCount{0};
    uint64_t sourceQuarantineCount = 0;
    uint64_t streamEpoch = 0;
    float (&sampleRing)[kRingCapacity] = gCaptureZeroStorage.sampleRing;
    QuantumDescriptor (&descriptorRing)[kDescriptorCapacity] = gCaptureZeroStorage.descriptorRing;
    std::atomic<uint64_t> sampleWrite{0};
    std::atomic<uint64_t> sampleRead{0};
    std::atomic<uint64_t> descriptorWrite{0};
    std::atomic<uint64_t> descriptorRead{0};
    std::atomic<uint32_t> captureFaults{0};
};

struct FeatureAnalyzerState {
    // Control-queue owned. Zero means all cached DSP provenance is invalid.
    uint64_t formatEpoch = 0;
    MiniSightRhythmCapture::SampleClock rhythmClock{};
    MSRhythmAnalyzer *rhythmAnalyzer = nullptr;
    float (&rhythmMagnitude)[kFFTBinCount] = gAnalyzerZeroStorage.rhythmMagnitude;
    float (&rollingSamples)[kAnalysisFrames] = gAnalyzerZeroStorage.rollingSamples;
    uint32_t rollingWrite = 0;
    uint32_t rollingCount = 0;
    uint64_t lastAudioNs = 0;
    MSHFAudioActivity::EnergyAccumulator activityAccumulator{};
    MSHFAudioActivity::Gate activityGate{};
    bool dspDiscontinuity = false;
    bool nonFiniteInputPending = false;
    float (&rawWindow)[kAnalysisFrames] = gAnalyzerZeroStorage.rawWindow;
    float (&fftInput)[kAnalysisFrames] = gAnalyzerZeroStorage.fftInput;
    float (&fftSplitReal)[kFFTComplexCount] = gAnalyzerZeroStorage.fftSplitReal;
    float (&fftSplitImag)[kFFTComplexCount] = gAnalyzerZeroStorage.fftSplitImag;
    float (&fftPower)[kFFTBinCount] = gAnalyzerZeroStorage.fftPower;
    float (&hannWindow)[kAnalysisFrames] = gAnalyzerZeroStorage.hannWindow;
    BandWeight (&bandWeights)[kMaximumBandWeights] = gAnalyzerZeroStorage.bandWeights;
    uint16_t (&bandWeightOffsets)[kFeatureCount + 1] = gAnalyzerZeroStorage.bandWeightOffsets;
    float (&bandWeightSums)[kFeatureCount] = gAnalyzerZeroStorage.bandWeightSums;
    float (&bandDecibels)[kFeatureCount] = gAnalyzerZeroStorage.bandDecibels;
    float (&spectrumTargets)[kFeatureCount] = gAnalyzerZeroStorage.spectrumTargets;
    float (&smoothedSpectrum)[kFeatureCount] = gAnalyzerZeroStorage.smoothedSpectrum;
    float smoothedRMS = 0;
    float smoothedPeak = 0;
    float bandSampleRate = 0;
    float windowPowerGain = 1;
    uint64_t lastAnalysisNs = 0;
    FFTSetup fftSetup = nullptr;
};

struct FeatureServerState {
    dispatch_source_t socketSource = nullptr;
    dispatch_source_t analysisTimer = nullptr;
    int socketDescriptor = -1;
    uint64_t datagramSequence = 0;
    Client clients[kClientCapacity]{};
    uint32_t requestedFeatureMask = 0;
    uint16_t drainRate = kMinimumAnalysisRate;
    uint16_t productionRate = 5;
    MSHFFeaturePacer productionPacer{};
    MSHFSilencePacer silencePacer{};
    uint64_t idleGeneration = 0;
    uint64_t clientSaturationCount = 0;
    uint64_t socketReadErrorCount = 0;
    int lastSocketError = 0;
};

extern RuntimeState gRuntime;
extern CaptureEngineState gCapture;
extern FeatureAnalyzerState gAnalyzer;
extern FeatureServerState gServer;

uint64_t MonotonicNanoseconds();
bool IsControlQueue();
void RunControlSync(dispatch_block_t block);

CaptureSource *ActiveSourceOnControlQueue();
CaptureSource *SourceForToken(uint64_t token,
                              uint64_t *generation = nullptr);
void BeginFormatChange();
void EndFormatChange();
bool FormatEpochIsCurrent(uint64_t epoch);
bool ReadStableFormatEpoch(uint64_t *epoch);
bool TryEnterFormatCommit(uint64_t epoch);
void ExitFormatCommit();
class FormatCommitScope {
public:
    explicit FormatCommitScope(uint64_t epoch) : entered_(TryEnterFormatCommit(epoch)) {}
    ~FormatCommitScope() { if (entered_) ExitFormatCommit(); }
    bool entered() const { return entered_; }
    FormatCommitScope(const FormatCommitScope &) = delete;
    FormatCommitScope &operator=(const FormatCommitScope &) = delete;
private:
    bool entered_;
};
bool SynchronizeAnalyzerFormat(uint64_t epoch);
bool GateEnter(CaptureSource *source);
void GateExit(CaptureSource *source);
void CloseGate(CaptureSource *source);
using ObservationRegistry = MSCaptureObservation::Registry<SourceDescription, kCandidateCapacity>;
extern ObservationRegistry gObservations;
bool NativeUnitIsEligible(AudioUnit unit);
bool SnapshotNativeSource(AudioUnit unit, SourceDescription *description, uint64_t ticket);
void CaptureRenderedAudio(CaptureSource *source,
                          AudioUnitRenderActionFlags actionFlags,
                          UInt32 frames, const AudioBufferList *buffers);
bool DescribeBestSource(uint64_t preferred, SourceDescription *description);
bool SourceMatchesDescription(const CaptureSource *source,
                              const SourceDescription &description);
SourceDrainHandle BeginTransition(const SourceDescription *description);
void RefreshActiveSource();
void DrainAudioRing(uint64_t now);
void ResetDSPState(bool preserveQualifiedActivity);
void ResetSpectrumSmoothing();
void ResetRhythmState();
void DestroyRhythmState();
float AppendRollingSample(float sample);
bool ProduceFeatureFrame(uint64_t now, FeatureFrame *frame);
bool ConfigureDSP();
bool ConfigureInfrastructure();
uint32_t ClientCountOnControlQueue();
// Called only by the serial control diagnostic handler. Fixed, anonymous data.
constexpr uint16_t kCaptureHealthSize = 12 + 4 * MSHFCaptureDiagnostics::kCount;
void EncodeCaptureHealthOnControlQueue(uint8_t *payload);

} // namespace MSHFServer

#endif
