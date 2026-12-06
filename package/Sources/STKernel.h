// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio
//
// Read primitives and a separately gated exact-config increase. Raw
// STKernelWrite32/64 remain unavailable. The narrow increase is one 4-byte
// request, not a CAS, kernel-lock transaction or proof of backend atomicity.

#import <Foundation/Foundation.h>
#include "STCapacityCore.h"
#include "STLocalRepairCore.h"

/// One exact config increase only; result.submitted means the primitive was
/// invoked even when it reports an error. Never retry or infer rollback.
STCapDispatch STKernelIncreaseSwapConfig(const STSIObservation *expected,uint32_t files);

/// The kernel constants libjailbreak keeps in its gSystemInfo, as it fills
/// them from the jailbreak server's kernelConstant.* values.
typedef struct {
    uint64_t slide;
    uint64_t staticBase;   // kernel text base before the slide
    uint64_t kernelBase;   // kernel text base with the slide applied
    uint64_t virtualBase;  // start of the kernel's virtual mapping
    uint64_t virtualSize;  // size of that mapping
    uint64_t physBase;
    uint64_t physSize;
    uint64_t staticSptmBase;
    uint64_t staticTxmBase;
    uint64_t sptmBase;
    uint64_t sptmSlide;
    /// YES when the library reported no kernel base and it was derived as
    /// staticBase + slide.
    BOOL kernelBaseDerived;
} STKernelConstants;

/// Loads the bootstrap's libjailbreak, calls jbclient_initialize_primitives()
/// and resolves the read functions. NO and *error when no candidate answered;
/// no second technique is tried.
BOOL STKernelLoad(NSString **error);
BOOL STKernelLoadDetailed(NSString **error,STLocalCapIssue *issue);
BOOL STKernelConstantsReadDetailed(STKernelConstants *constants,NSString **error,STLocalCapIssue *issue);
BOOL STKernelReadBufferDetailed(uint64_t address,void *buffer,size_t size,int *primitiveResult);

/// The path the library was loaded from, once STKernelLoad() succeeded.
NSString *STKernelLibraryPath(void);

/// Reads the kernel constants from gSystemInfo, after checking that slide,
/// staticBase and kernelBase agree with each other.
BOOL STKernelConstantsRead(STKernelConstants *constants, NSString **error);

/// One read through libjailbreak's kreadbuf. NO when the primitive refuses.
BOOL STKernelReadBuffer(uint64_t address, void *buffer, size_t size);
BOOL STKernelRead32(uint64_t address, uint32_t *value);
BOOL STKernelRead64(uint64_t address, uint64_t *value);

/// Raw kernel mutation is unavailable in this candidate; both always return NO.
BOOL STKernelWrite32(uint64_t address, uint32_t value);
BOOL STKernelWrite64(uint64_t address, uint64_t value);

/// YES for an address in the kernel's own virtual range (top 32 bits
/// 0xfffffff0...0xfffffffe), which is the shape of every address this tool
/// prints. A hint for the report, never a substitute for a read.
BOOL STKernelAddressLooksKernel(uint64_t address);
