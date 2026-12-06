// SPDX-License-Identifier: MIT
// Copyright (c) 2026 OwnGoal Studio

#import "STLocate.h"
#import "STKernel.h"
#import "STProbe.h"
#import "STSwapFiles.h"
#import "STPolicy.h"
#import "STSafetyCore.h"
#import "STSwapIdentityCore.h"

#include <mach-o/loader.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <sys/sysctl.h>

typedef struct {
    char name[17];
    uint64_t start;
    uint64_t size;
} STLocSegment;

static STLocSegment gSegments[40];
static int gSegmentCount;
static uint64_t gKernelBase;
static uint64_t gSlide;
static unsigned long gChunksRead;
static unsigned long gChunksFailed;

// 4 KiB per read: the bulk path was found unstable on this device at larger
// sizes, and a page keeps every read inside one kernel mapping.
static const size_t STLocChunk = 4096;

static BOOL STLocParseSegments(uint64_t kernelBase) {
    struct mach_header_64 header;
    if(!STKernelReadBuffer(kernelBase,&header,sizeof(header))||header.magic!=MH_MAGIC_64||
       header.cputype!=CPU_TYPE_ARM64||header.ncmds==0||header.ncmds>4096||
       header.sizeofcmds<8||header.sizeofcmds>0x1000000||
       kernelBase>UINT64_MAX-sizeof(header)-header.sizeofcmds)return NO;
    uint8_t *commands=malloc(header.sizeofcmds);if(!commands)return NO;
    if(!STKernelReadBuffer(kernelBase+sizeof(header),commands,header.sizeofcmds)){free(commands);return NO;}
    STLocSegment pending[40]={0};int count=0;size_t at=0;BOOL valid=YES;
    for(uint32_t i=0;i<header.ncmds;i++) {
        if(at>header.sizeofcmds||header.sizeofcmds-at<sizeof(struct load_command)){valid=NO;break;}
        struct load_command *lc=(void *)(commands+at);
        if(lc->cmdsize<8||(lc->cmdsize&7)||lc->cmdsize>header.sizeofcmds-at){valid=NO;break;}
        if(lc->cmd==LC_SEGMENT_64) {
            if(lc->cmdsize<sizeof(struct segment_command_64)||count>=40){valid=NO;break;}
            struct segment_command_64 *seg=(void *)lc;
            if(seg->nsects>(lc->cmdsize-sizeof(*seg))/sizeof(struct section_64)||
               seg->vmaddr>UINT64_MAX-seg->vmsize){valid=NO;break;}
            if(seg->vmsize) {
                if(!STCoreKernelAddress(seg->vmaddr)||seg->vmsize>UINT64_C(0x100000000)){valid=NO;break;}
                STLocSegment *next=&pending[count++];memcpy(next->name,seg->segname,16);
                next->start=seg->vmaddr;next->size=seg->vmsize;
            }
        }
        at+=lc->cmdsize;
    }
    valid=valid&&at==header.sizeofcmds&&count>0;
    if(valid){memcpy(gSegments,pending,sizeof(pending));gSegmentCount=count;}
    else gSegmentCount=0;
    free(commands);return valid;
}

// The segment an address falls in, for the report. Never used to widen what
// may be read: STLocAddressAllowed() decides that on its own.
static const char *STLocSegmentNameFor(uint64_t address) {
    for (int index = 0; index < gSegmentCount; index++) {
        const STLocSegment *segment = &gSegments[index];
        if (address >= segment->start && address - segment->start < segment->size) {
            return segment->name;
        }
    }
    return "outside the kernel's segments";
}

static const STLocSegment *STLocSegmentNamed(const char *name) {
    for (int index = 0; index < gSegmentCount; index++) {
        if (strncmp(gSegments[index].name, name, 16) == 0) {
            return &gSegments[index];
        }
    }
    return NULL;
}

// Only the kernel's own segments are ever read. An address outside them — a
// device or DART mapping reached through a wrong pointer, which is what the
// 00:24 panic looked like — is refused here, before any read reaches the
// primitive. The header and load commands are read before the list exists.
static BOOL gWhitelistReady;
static unsigned long gReadsRefused;

static BOOL STLocSegmentMayBeRead(const char *name) {
    return strcmp(name, "__TEXT") == 0 || strcmp(name, "__TEXT_EXEC") == 0 ||
           strcmp(name, "__DATA") == 0 || strcmp(name, "__DATA_CONST") == 0 ||
           strcmp(name, "__PRELINK_TEXT") == 0;
}

static BOOL STLocAddressAllowed(uint64_t address, size_t size) {
    for (int index = 0; index < gSegmentCount; index++) {
        const STLocSegment *segment = &gSegments[index];
        if (!STLocSegmentMayBeRead(segment->name)) {
            continue;
        }
        if (address < segment->start) {
            continue;
        }
        if (size > segment->size || address - segment->start > segment->size - size) {
            continue;
        }
        return YES;
    }
    return NO;
}

static BOOL STLocRead(uint64_t address, void *buffer, size_t size) {
    if (gWhitelistReady && !STLocAddressAllowed(address, size)) {
        gReadsRefused++;
        return NO;
    }
    return STKernelReadBuffer(address, buffer, size);
}

static BOOL STLocRead32(uint64_t address, uint32_t *value) {
    return STLocRead(address, value, sizeof(*value));
}

static BOOL STLocRead64(uint64_t address, uint64_t *value) {
    return STLocRead(address, value, sizeof(*value));
}

static BOOL STLocLooksKernel(uint64_t address) {
    return STKernelAddressLooksKernel(address);
}

// A located address stays valid for as long as this process lives: the kernel
// base and its segment layout change only at boot, and a reboot takes this
// process with it. Finding one knob costs tens of thousands of kernel reads,
// and `apply` runs again every half hour from the daemon, so each leaf is
// located once and afterwards only checked: a cached address is used only when
// a fresh kread32 of it still equals what the sysctl reports, so a stale entry
// costs a second search, never a write to the wrong place.
typedef struct {
    char leaf[48];
    uint64_t address;
} STLocCachedKnob;

static STLocCachedKnob gCachedKnobs[16];
static int gCachedKnobCount;

static STLocCachedKnob *STLocCachedKnobFor(const char *leaf) {
    for (int index = 0; index < gCachedKnobCount; index++) {
        if (strcmp(gCachedKnobs[index].leaf, leaf) == 0) {
            return &gCachedKnobs[index];
        }
    }
    return NULL;
}

static void STLocCacheKnob(const char *leaf, uint64_t address) {
    size_t length = strlen(leaf);
    if (length == 0 || length >= sizeof(gCachedKnobs[0].leaf)) {
        return;
    }
    STLocCachedKnob *entry = STLocCachedKnobFor(leaf);
    if (!entry) {
        if (gCachedKnobCount >= (int)(sizeof(gCachedKnobs) / sizeof(gCachedKnobs[0]))) {
            return;
        }
        entry = &gCachedKnobs[gCachedKnobCount++];
        memcpy(entry->leaf, leaf, length + 1);
    }
    entry->address = address;
}

static void STLocForgetKnob(const char *leaf) {
    STLocCachedKnob *entry = STLocCachedKnobFor(leaf);
    if (!entry) {
        return;
    }
    // Move the last entry into the hole, so the list stays packed.
    *entry = gCachedKnobs[--gCachedKnobCount];
}

// Finds the needle's bytes inside one segment, in page-sized reads.
static int STLocFindBytes(const STLocSegment *segment, const char *needle,
                          uint64_t *out, int maximum) {
    size_t length = strlen(needle);
    if (!segment || length < 8) {
        return 0;
    }
    uint8_t *buffer = malloc(STLocChunk + length);
    if (!buffer) {
        return 0;
    }
    int found = 0;
    for (uint64_t address = segment->start;
         address < segment->start + segment->size && found < maximum;
         address += STLocChunk) {
        size_t wanted = (size_t)MIN((uint64_t)(STLocChunk + length - 1),
                                    segment->start + segment->size - address);
        if (wanted < length) {
            break;
        }
        if (!STLocRead(address, buffer, wanted)) {
            gChunksFailed++;
            continue;
        }
        gChunksRead++;
        for (size_t offset = 0; offset + length <= wanted; offset++) {
            if (memcmp(buffer + offset, needle, length) == 0) {
                out[found++] = address + offset;
                if (found >= maximum) {
                    break;
                }
            }
        }
    }
    free(buffer);
    return found;
}

// Finds every 8-byte aligned qword that points at target inside one segment.
// arm64e stores the name pointer with a PAC in its top bits, so only the low
// 48 bits are compared.
static int STLocFindPointer(const STLocSegment *segment, uint64_t target,
                            uint64_t *out, int maximum) {
    if (!segment) {
        return 0;
    }
    size_t chunk = STLocChunk;
    uint64_t *buffer = malloc(chunk);
    if (!buffer) {
        return 0;
    }
    const uint64_t mask = 0x0000FFFFFFFFFFFFULL;
    uint64_t wanted = target & mask;
    int found = 0;
    for (uint64_t address = segment->start & ~7ULL;
         address < segment->start + segment->size && found < maximum;
         address += chunk) {
        size_t wantedBytes = (size_t)MIN((uint64_t)chunk,
                                         segment->start + segment->size - address);
        if (wantedBytes < 8) {
            break;
        }
        if (!STLocRead(address, buffer, wantedBytes)) {
            gChunksFailed++;
            continue;
        }
        gChunksRead++;
        for (size_t offset = 0; offset + 8 <= wantedBytes; offset += 8) {
            if ((buffer[offset / 8] & mask) == wanted) {
                out[found++] = address + offset;
                if (found >= maximum) {
                    break;
                }
            }
        }
    }
    free(buffer);
    return found;
}

typedef struct {
    uint64_t variable;
    uint64_t nameField;
    uint64_t arg1;
    uint32_t kind;
    uint32_t oidNumber;
    int arg1Delta;
    BOOL verified;
} STLocResult;

// Reads the window around a sysctl_oid's name field and accepts a candidate
// variable only when kread32() of it matches the value the sysctl reports. The
// oid layout differs between XNU versions, so arg1 is tried at four distances
// from the name field instead of one hard-coded offset.
//
// The oid must also describe an integer node: kind sits four bytes before arg1
// and holds CTLTYPE_INT in its low nibble on this XNU. Without that check a name
// string that is not an oid at all can "verify" any qword that happens to read
// the expected 32 bits — klocate showed exactly that for the idle-delay entries,
// which are not oids and were reported as verified variables holding 0.
static STLocResult STLocAnalyseOid(uint64_t nameField, uint32_t expected) {
    STLocResult result;
    memset(&result, 0, sizeof(result));
    result.nameField = nameField;

    static const int deltas[] = { 0x10, 0x08, 0x18, 0x20 };
    for (int slot = 0; slot < 4 && !result.verified; slot++) {
        int delta = deltas[slot];
        uint64_t arg1 = 0;
        if (!STLocRead64(nameField - (uint64_t)delta, &arg1) || !STLocLooksKernel(arg1)) {
            continue;
        }
        uint32_t kind = 0;
        uint32_t oidNumber = 0;
        if (!STLocRead32(nameField - (uint64_t)delta - 4, &kind) ||
            !STLocRead32(nameField - (uint64_t)delta - 8, &oidNumber)) {
            continue;
        }
        if ((kind & CTLTYPE) != CTLTYPE_INT) {
            continue;
        }
        uint64_t first = 0;
        STLocRead64(arg1, &first);

        uint64_t candidates[4];
        candidates[0] = arg1;
        candidates[1] = first;
        candidates[2] = arg1 + 0x18;
        candidates[3] = first ? first + 0x18 : 0;
        for (int index = 0; index < 4; index++) {
            uint64_t candidate = candidates[index];
            if (!STLocLooksKernel(candidate) || (candidate & 3) != 0) {
                continue;
            }
            uint32_t value = 0;
            if (!STLocRead32(candidate, &value) || value != expected) {
                continue;
            }
            result.variable = candidate;
            result.arg1 = arg1;
            result.arg1Delta = delta;
            result.oidNumber = oidNumber;
            result.kind = kind;
            result.verified = YES;
            break;
        }
    }
    return result;
}

static uint32_t STLocSysctlValue(NSString *key, BOOL *present) {
    STItem *item = STProbeNamed(key);
    *present = item.present && item.kind == STKindInt;
    return *present ? (uint32_t)(int)item.signedValue : 0;
}

// Reads the same window twice through each primitive and prints both, so a
// primitive that returns other bytes on the second read is visible at once.
static void STLocSelfTest(uint64_t address) {
    uint64_t first[8];
    uint64_t second[8];
    uint64_t words[8];
    memset(first, 0, sizeof(first));
    memset(second, 0, sizeof(second));
    memset(words, 0, sizeof(words));
    BOOL bulk1 = STLocRead(address, first, sizeof(first));
    BOOL bulk2 = STLocRead(address, second, sizeof(second));
    for (int index = 0; index < 8; index++) {
        STLocRead64(address + (uint64_t)index * 8, &words[index]);
    }
    printf("self-test at 0x%016llx\n", address);
    printf("  bulk %s :", bulk1 ? "ok  " : "fail");
    for (int index = 0; index < 8; index++) {
        printf(" %016llx", first[index]);
    }
    printf("\n  bulk again:");
    for (int index = 0; index < 8; index++) {
        printf(" %016llx", second[index]);
    }
    printf("\n  8-byte    :");
    for (int index = 0; index < 8; index++) {
        printf(" %016llx", words[index]);
    }
    printf("\n  bulk %s, 8-byte %s\n\n",
           (bulk1 && bulk2 && memcmp(first, second, sizeof(first)) == 0)
               ? "stable" : "UNSTABLE",
           memcmp(first, words, sizeof(first)) == 0 ? "agrees" : "DISAGREES");
}

// Loads libjailbreak, reads the kernel base and parses the segments once. Every
// later read and write goes through the whitelist this sets up.
static BOOL STLocPrepare(void) {
    if (gSegmentCount > 0) {
        return YES;
    }
    NSString *error = nil;
    if (!STKernelLoad(&error)) {
        printf("libjailbreak: %s\n", error.UTF8String);
        return NO;
    }
    STKernelConstants constants;
    if (!STKernelConstantsRead(&constants, &error)) {
        printf("constants: %s\n", error.UTF8String);
        return NO;
    }
    gKernelBase = constants.kernelBase;
    gSlide = constants.kernelBase - constants.staticBase;
    if (!STLocParseSegments(gKernelBase)) {
        return NO;
    }
    gWhitelistReady = YES;
    return YES;
}

// The search itself: name string, the qword pointing at it, the oid's arg1, and
// a candidate variable that kread32() agrees with the sysctl value on.
static BOOL STLocFindKnob(const char *leaf, uint32_t want, STLocResult *out,
                          int *copiesSeen, int *pointersSeen) {
    const STLocSegment *data = STLocSegmentNamed("__DATA");
    const STLocSegment *dataConst = STLocSegmentNamed("__DATA_CONST");
    const STLocSegment *text = STLocSegmentNamed("__TEXT");
    const STLocSegment *textExec = STLocSegmentNamed("__TEXT_EXEC");
    const STLocSegment *prelink = STLocSegmentNamed("__PRELINK_TEXT");
    const STLocSegment *search[5] = { prelink, textExec, text, dataConst, data };
    const STLocSegment *pointers[3] = { dataConst, data, prelink };

    uint64_t copies[8];
    int copyCount = 0;
    for (int slot = 0; slot < 5 && copyCount < 8; slot++) {
        copyCount += STLocFindBytes(search[slot], leaf, copies + copyCount, 8 - copyCount);
    }
    if (copiesSeen) {
        *copiesSeen = copyCount;
    }
    if (copyCount == 0) {
        return NO;
    }

    int pointerHits = 0;
    for (int copy = 0; copy < copyCount; copy++) {
        for (int slot = 0; slot < 3; slot++) {
            uint64_t fields[8];
            int fieldCount = STLocFindPointer(pointers[slot], copies[copy], fields, 8);
            pointerHits += fieldCount;
            for (int field = 0; field < fieldCount; field++) {
                STLocResult result = STLocAnalyseOid(fields[field], want);
                if (!result.verified) {
                    continue;
                }
                if (out) {
                    *out = result;
                }
                if (pointersSeen) {
                    *pointersSeen = pointerHits;
                }
                return YES;
            }
        }
    }
    if (pointersSeen) {
        *pointersSeen = pointerHits;
    }
    return NO;
}

int STLocateFindVariable(const char *leaf, uint64_t *address, uint32_t *value) {
    if (!STLocPrepare()) {
        return 1;
    }
    NSString *key = [@"kern." stringByAppendingString:@(leaf)];
    BOOL present = NO;
    uint32_t want = STLocSysctlValue(key, &present);
    if (!present) {
        printf("%s: the sysctl cannot be read, so nothing can be verified\n", leaf);
        return 2;
    }

    STLocCachedKnob *cached = STLocCachedKnobFor(leaf);
    if (cached) {
        uint32_t current = 0;
        if (STLocRead32(cached->address, &current) && current == want) {
            if (address) {
                *address = cached->address;
            }
            if (value) {
                *value = want;
            }
            return 0;
        }
        // Another process wrote the knob, or the address no longer reads: look
        // again rather than writing on the strength of the old one.
        STLocForgetKnob(leaf);
    }

    STLocResult result;
    memset(&result, 0, sizeof(result));
    if (!STLocFindKnob(leaf, want, &result, NULL, NULL)) {
        printf("%s: not located (no verified variable)\n", leaf);
        return 3;
    }
    STLocCacheKnob(leaf, result.variable);
    if (address) {
        *address = result.variable;
    }
    if (value) {
        *value = want;
    }
    return 0;
}

BOOL STLocateRead32(uint64_t address, uint32_t *value) {
    if (!STLocPrepare()) {
        return NO;
    }
    return STLocRead32(address, value);
}

// Writes go only into the kernel's data segments: a code page or an address
// outside the kernel is refused before the primitive is reached.
BOOL STLocateWrite32(uint64_t address,uint32_t value) {
    (void)address;(void)value;
    // Matching one integer value is not a unique variable identity. No raw
    // kwrite/kset escape hatch before OID parent/handler identity is verified.
    return NO;
}

// Candidate discovery reuses the original triple and nearby int-pair shapes.
// A unique shape is NOT a verified variable identity or permission to write.
// Scan every declared data segment, reject incomplete reads/ambiguity, and
// re-read the winning values. No first-hit or cross-call cache shortcut.
typedef enum {
    STLocSwapOK, STLocSwapNotFound, STLocSwapAmbiguous, STLocSwapReadFailed,
    STLocSwapCanceled, STLocSwapChanged, STLocSwapBadSegments
} STLocSwapIssue;
static STLocSwapIssue gSwapIssue;
static const char *STLocSwapIssueText(void) {
    switch(gSwapIssue) {
        case STLocSwapOK:return "unique shape only; variable identity unverified";
        case STLocSwapNotFound:return "no matching candidate";
        case STLocSwapAmbiguous:return "multiple candidates; no unique result";
        case STLocSwapReadFailed:return "incomplete data read; uniqueness unknown";
        case STLocSwapCanceled:return "canceled; no result";
        case STLocSwapChanged:return "candidate changed during observation";
        case STLocSwapBadSegments:return "invalid/overlapping data segments";
    }
    return "unknown scan state";
}
static BOOL STLocSwapDataSegment(const STLocSegment *segment) {
    return !strcmp(segment->name,"__DATA")||!strcmp(segment->name,"__DATA_CONST");
}
static BOOL STLocSwapDataRange(uint64_t address,size_t size) {
    if(!size||address>UINT64_MAX-size)return NO;
    for(int i=0;i<gSegmentCount;i++) {
        const STLocSegment *s=&gSegments[i];
        if(STLocSwapDataSegment(s)&&size<=s->size&&address>=s->start&&
           address-s->start<=s->size-size)return YES;
    }
    return NO;
}
static BOOL STLocSwapTripleLooksReal(uint64_t first,uint64_t second,uint64_t third) {
    if(first<16||first>65536||(first&(first-1))!=0)return NO;
    return (second==first*34/10&&third==first*26/10)||
           (second==UINT64_MAX&&third==UINT64_MAX);
}
// No fixed -0x90 preference. This is a candidate model from the original
// implementation, not proof that 19F77 lays out these two variables together.
static BOOL STLocFindSwapConfig(uint64_t triple,unsigned expectedFiles,
                                uint64_t *address,uint32_t *config,uint32_t *files) {
    uint64_t only=0;uint32_t saved[2]={0,0};unsigned matches=0;
    for(int64_t delta=-0x2000;delta<=0x2000;delta+=4) {
        if(STPolicyCanceled()){gSwapIssue=STLocSwapCanceled;return NO;}
        if((delta<0&&triple<(uint64_t)-delta)||(delta>0&&triple>UINT64_MAX-(uint64_t)delta))continue;
        uint64_t candidate=delta<0?triple-(uint64_t)-delta:triple+(uint64_t)delta;
        if(!STLocSwapDataRange(candidate,8))continue;
        // The known uint64 triple cannot itself be the two independent ints.
        if(candidate<triple+24&&candidate+8>triple)continue;
        uint32_t pair[2]={0,0};
        if(!STLocRead(candidate,pair,sizeof(pair))) {gChunksFailed++;gSwapIssue=STLocSwapReadFailed;return NO;}
        gChunksRead++;
        if(pair[0]<1||pair[0]>64||pair[1]>pair[0]||pair[1]!=expectedFiles)continue;
        matches++;only=candidate;saved[0]=pair[0];saved[1]=pair[1];
    }
    if(matches>1){gSwapIssue=STLocSwapAmbiguous;return NO;}
    if(matches!=1)return NO;
    if(address)*address=only;
    if(config)*config=saved[0];
    if(files)*files=saved[1];
    return YES;
}
static BOOL STLocFindSwapTriple(uint64_t *address,uint64_t *a,uint64_t *b,uint64_t *c,
                                unsigned expectedFiles) {
    gSwapIssue=STLocSwapOK;
    if(expectedFiles>64||gSegmentCount<=0||gSegmentCount>40){gSwapIssue=STLocSwapBadSegments;return NO;}
    unsigned dataCount=0;
    for(int i=0;i<gSegmentCount;i++) {
        const STLocSegment *s=&gSegments[i];if(!STLocSwapDataSegment(s))continue;
        if(!s->size||s->size>UINT64_C(0x100000000)||s->start>UINT64_MAX-s->size||s->start>UINT64_MAX-7){gSwapIssue=STLocSwapBadSegments;return NO;}
        dataCount++;
        for(int j=0;j<i;j++) {
            const STLocSegment *t=&gSegments[j];
            if(STLocSwapDataSegment(t)&&s->start<t->start+t->size&&t->start<s->start+s->size){gSwapIssue=STLocSwapBadSegments;return NO;}
        }
    }
    if(!dataCount){gSwapIssue=STLocSwapBadSegments;return NO;}
    const size_t chunk=64*1024;uint64_t *buffer=malloc(chunk+16);
    if(!buffer){gSwapIssue=STLocSwapReadFailed;return NO;}
    uint64_t only=0,pairAddress=0,words[3]={0,0,0};uint32_t pair[2]={0,0};unsigned matches=0;
    for(int slot=0;slot<gSegmentCount;slot++) {
        const STLocSegment *s=&gSegments[slot];if(!STLocSwapDataSegment(s))continue;
        uint64_t end=s->start+s->size;
        for(uint64_t base=(s->start+7)&~UINT64_C(7);base<end;) {
            if(STPolicyCanceled()){gSwapIssue=STLocSwapCanceled;goto fail;}
            size_t wanted=(size_t)MIN((uint64_t)(chunk+16),end-base);
            if(wanted<24)break;
            if(!STLocRead(base,buffer,wanted)){gChunksFailed++;gSwapIssue=STLocSwapReadFailed;goto fail;}
            gChunksRead++;
            for(size_t index=0;index+2<wanted/8;index++) {
                if(!STLocSwapTripleLooksReal(buffer[index],buffer[index+1],buffer[index+2]))continue;
                uint64_t candidate=base+index*8,nearby=0;uint32_t config=0,files=0;
                BOOL found=STLocFindSwapConfig(candidate,expectedFiles,&nearby,&config,&files);
                if(gSwapIssue!=STLocSwapOK)goto fail;
                if(!found)continue;
                matches++;
                if(matches>1){gSwapIssue=STLocSwapAmbiguous;goto fail;}
                only=candidate;pairAddress=nearby;pair[0]=config;pair[1]=files;
                words[0]=buffer[index];words[1]=buffer[index+1];words[2]=buffer[index+2];
            }
            if(end-base<=chunk)break;
            base+=chunk;
        }
    }
    if(matches!=1){gSwapIssue=STLocSwapNotFound;goto fail;}
    if(STPolicyCanceled()){gSwapIssue=STLocSwapCanceled;goto fail;}
    uint64_t verify[3]={0,0,0};uint32_t current[2]={0,0};
    if(!STLocRead(only,verify,sizeof(verify))||!STLocRead(pairAddress,current,sizeof(current))){gSwapIssue=STLocSwapReadFailed;goto fail;}
    if(memcmp(verify,words,sizeof(words))||memcmp(current,pair,sizeof(pair))){gSwapIssue=STLocSwapChanged;goto fail;}
    free(buffer);
    if(address)*address=only;
    if(a)*a=words[0];
    if(b)*b=words[1];
    if(c)*c=words[2];
    return YES;
fail:
    free(buffer);return NO;
}

static BOOL STLocWrite64Inside(uint64_t address, uint64_t value) {
    for (int index = 0; index < gSegmentCount; index++) {
        const STLocSegment *segment = &gSegments[index];
        if (strcmp(segment->name, "__DATA") != 0 &&
            strcmp(segment->name, "__DATA_CONST") != 0) {
            continue;
        }
        if (segment->size < sizeof(value)) {
            continue;
        }
        if (address >= segment->start &&
            address - segment->start <= segment->size - sizeof(value)) {
            return STKernelWrite64(address, value);
        }
    }
    return NO;
}

// Estimate only: files can have mixed 64/128 MiB sizes and filenames do not
// prove vnode ownership. Never turn unreadable swapusage into a zero count.
static BOOL STLocSwapCountFromBytes(BOOL present,uint64_t total,uint64_t perFile,unsigned *files) {
    if(!present||!files)return NO;
    if(total==0){*files=0;return YES;}
    if((perFile!=(64ull<<20)&&perFile!=(128ull<<20))||total%perFile||total/perFile>64)return NO;
    *files=(unsigned)(total/perFile);return YES;
}
static BOOL STLocSwapDerivedFiles(unsigned *files) {
    STItem *usage=STProbeNamed(@"vm.swapusage");
    return STLocSwapCountFromBytes(usage.present&&usage.kind==STKindSwapUsage,
        usage.swapTotalBytes,STSwapFileSizeBytes(),files);
}

// Exact-19F77 read-only path, independent of the heuristic scanner's layout
// cache. The raw reads remain bounded by the pinned header/code/data manifest.
static bool STLocIdentityRead(void *context,uint64_t a,void *p,size_t n) {
    STLocalCapIssue *issue=(STLocalCapIssue *)context;int primitiveResult=0;
    BOOL ok=STKernelReadBufferDetailed(a,p,n,&primitiveResult);
    if(!ok&&issue)*issue=(STLocalCapIssue){STLocalCapStageKernelRead,STLocalCapKindPrimitiveReadResult,primitiveResult};
    return ok;
}
static bool STLocIdentityCanceled(void *context) {
    (void)context;return STPolicyCanceled();
}
static STSIState STLocObserveIdentity(STSIObservation *observation,STLocalCapIssue *issue) {
    memset(observation,0,sizeof(*observation));
    if(issue)*issue=(STLocalCapIssue){STLocalCapStageNone,STLocalCapKindNone,0};
    if(STPolicyCanceled()){if(issue)*issue=(STLocalCapIssue){STLocalCapStageCancellation,STLocalCapKindCanceled,ECANCELED};return STSICanceled;}
    if(!STPolicyTargetSupported(NULL)){if(issue)*issue=(STLocalCapIssue){STLocalCapStageTarget,STLocalCapKindTargetGate,0};return STSITarget;}
    NSString *error=nil;STLocalCapIssue loadIssue={0};STKernelConstants constants;
    if(!STKernelLoadDetailed(&error,&loadIssue)){if(issue)*issue=loadIssue;return STSIReadFailed;}
    STLocalCapIssue constantsIssue={0};
    if(!STKernelConstantsReadDetailed(&constants,&error,&constantsIssue)){if(issue)*issue=constantsIssue;return STSIReadFailed;}
    STSIOps ops={STLocIdentityRead,STLocIdentityCanceled,issue};
    STSIState state=STSIObserve(true,constants.staticBase,constants.kernelBase,constants.slide,&ops,observation);
    if(issue&&state!=STSIOK) {
        if(state==STSICanceled)*issue=(STLocalCapIssue){STLocalCapStageCancellation,STLocalCapKindCanceled,ECANCELED};
        else if(state==STSIReadFailed&&issue->stage==STLocalCapStageNone)
            *issue=(STLocalCapIssue){STLocalCapStageKernelRead,STLocalCapKindPrimitiveReadResult,EIO};
        else if(state!=STSIReadFailed)*issue=(STLocalCapIssue){STLocalCapStageValidation,STLocalCapKindIdentityRejected,(int)state};
    }
    return state;
}
STSIState STLocateSwapObserveDetailed(STSIObservation *observation,STLocalCapIssue *issue) {
    if(issue)*issue=(STLocalCapIssue){STLocalCapStageNone,STLocalCapKindNone,0};
    if(!observation){if(issue)*issue=(STLocalCapIssue){STLocalCapStageValidation,STLocalCapKindInvalidInput,EINVAL};return STSIValues;}
    return STLocObserveIdentity(observation,issue);
}
STSIState STLocateSwapObserve(STSIObservation *observation) { return STLocateSwapObserveDetailed(observation,NULL); }
static const char *STLocIdentityIssue(STSIState state) {
    switch(state) {
        case STSIOK:return "exact production image matched; sampled values only";
        case STSITarget:return "target mismatch";
        case STSIBase:return "kernel base/slide mismatch";
        case STSIHeader:return "kernel header mismatch";
        case STSIUUID:return "kernel UUID mismatch";
        case STSILayout:return "segment layout mismatch";
        case STSICodeMismatch:return "reference code mismatch or runtime patch";
        case STSIReadFailed:return "kernel read unavailable or incomplete";
        case STSICanceled:return "canceled";
        case STSIChanged:return "values changed between observations";
        case STSIValues:return "invalid signed count or segment size";
    }
    return "unknown identity state";
}
static void STLocPrintIdentity(const STSIObservation *v) {
    printf("19F77 exact-image readback: UUID/layout/code matched; no write authorization\n");
    printf("config @0x%016llx: raw %u, max-space effective %u; active @0x%016llx: %u%s\n",
        (unsigned long long)v->configAddress,v->configRaw,v->configEffective,
        (unsigned long long)v->activeAddress,v->active,v->overConfigured?" (above effective config)":"");
    printf("thresholds @0x%016llx: %llu / %llu / %llu; segment bytes %llu\n",
        (unsigned long long)v->hiwaterAddress,(unsigned long long)v->hiwater,
        (unsigned long long)v->reclaim,(unsigned long long)v->minimum,(unsigned long long)v->segmentBytes);
    printf("19F77 init formulas for observed segment size: %llu / %llu / %llu; not saved originals\n",
        (unsigned long long)v->initialHiwater,(unsigned long long)v->initialReclaim,(unsigned long long)v->initialMinimum);
    puts("Two equal observations are not an atomic snapshot. Active count is not pathname/vnode ownership; no deletion or restoration permission.");
    if(!v->configRaw)puts("raw config zero: only the max-space getter substitutes 5; not evidence every kernel path does so.");
}

// Original no-reclaim policy preview: two thresholds to UINT64_MAX. This is
// separate from file-count capacity and is NOT a guarantee of never reclaiming.
// The legacy write body below remains unreachable behind the explicit refusal.
int STLocateSwapNoReclaim(BOOL dryRun) {
    if(!dryRun) {
        fprintf(stderr,"swap mutation unavailable: candidate identity and live-file ownership unverified on 19F77; no write\n");
        return 2;
    }
    STSIObservation observation;STSIState identity=STLocObserveIdentity(&observation,NULL);
    if(identity!=STSIOK){printf("exact-image preview unavailable: %s; no write\n",STLocIdentityIssue(identity));return 2;}
    STLocPrintIdentity(&observation);
    puts("original no-reclaim preview: two thresholds would be UINT64_MAX; this is not a guarantee against reclamation; no write");
    return 0;
    // Legacy body retained, unreachable; no blind rollback is enabled.
    if (!STLocPrepare()) {
        return 1;
    }
    uint64_t triple = 0;
    uint64_t first = 0;
    uint64_t second = 0;
    uint64_t third = 0;
    unsigned derived=0;
    if(!STLocSwapDerivedFiles(&derived)){printf("swap count unavailable or inconsistent; nothing written\n");return 2;}
    if (!STLocFindSwapTriple(&triple, &first, &second, &third, derived)) {
        printf("swap scan refused: %s; nothing written\n",STLocSwapIssueText());
        return 2;
    }
    printf("triple at 0x%016llx: hiwater %llu, reclaim %llu, minimum %llu\n",
           triple, (unsigned long long)first, (unsigned long long)second,
           (unsigned long long)third);
    if (second == UINT64_MAX && third == UINT64_MAX) {
        printf("both thresholds are already UINT64_MAX\n");
        return 0;
    }
    if (dryRun) {
        printf("dry run: would write UINT64_MAX over %llu at 0x%016llx and over %llu at "
               "0x%016llx\n",
               (unsigned long long)second, triple + 8,
               (unsigned long long)third, triple + 16);
        return 0;
    }

    uint64_t targets[2] = { triple + 8, triple + 16 };
    uint64_t originals[2] = { second, third };
    for (int index = 0; index < 2; index++) {
        if (!STLocWrite64Inside(targets[index], UINT64_MAX)) {
            printf("write at 0x%016llx refused\n", targets[index]);
            return 1;
        }
        uint64_t after = 0;
        if (!STLocRead64(targets[index], &after) || after != UINT64_MAX) {
            printf("write at 0x%016llx did not stick (%llu); restoring\n",
                   targets[index], (unsigned long long)after);
            STLocWrite64Inside(targets[index], originals[index]);
            return 1;
        }
        printf("0x%016llx: %llu -> UINT64_MAX (verified)\n", targets[index],
               (unsigned long long)originals[index]);
    }
    return 0;
}

// Previews the original ratio policy, NOT restoration of observed old values.
// The legacy write body remains unreachable; two fields are not an atomic undo.
int STLocateSwapRestoreReclaim(BOOL dryRun) {
    if(!dryRun) {
        fprintf(stderr,"swap mutation unavailable: candidate identity and live-file ownership unverified on 19F77; no write\n");
        return 2;
    }
    STSIObservation observation;STSIState identity=STLocObserveIdentity(&observation,NULL);
    if(identity!=STSIOK){printf("exact-image preview unavailable: %s; no write\n",STLocIdentityIssue(identity));return 2;}
    STLocPrintIdentity(&observation);
    if(observation.hiwater>UINT64_MAX/34){puts("original ratio would overflow; no preview or write");return 2;}
    printf("original ratio preview from current hiwater: %llu / %llu; equals target init only under its division/value conditions, NOT restoration of saved values; no write\n",
        (unsigned long long)(observation.hiwater*34/10),(unsigned long long)(observation.hiwater*26/10));
    return 0;
    // Legacy body retained, unreachable; two fields are not an atomic undo.
    if (!STLocPrepare()) {
        return 1;
    }
    uint64_t triple = 0;
    uint64_t first = 0;
    uint64_t second = 0;
    uint64_t third = 0;
    unsigned derived=0;
    if(!STLocSwapDerivedFiles(&derived)){printf("swap count unavailable or inconsistent; nothing written\n");return 2;}
    if (!STLocFindSwapTriple(&triple, &first, &second, &third, derived)) {
        printf("swap scan refused: %s; nothing written\n",STLocSwapIssueText());
        return 2;
    }
    uint64_t wantSecond = first * 34 / 10;
    uint64_t wantThird = first * 26 / 10;
    printf("triple at 0x%016llx: hiwater %llu, reclaim %llu, minimum %llu\n",
           triple, (unsigned long long)first, (unsigned long long)second,
           (unsigned long long)third);
    if (second == wantSecond && third == wantThird) {
        printf("thresholds are already the factory ratio (%llu / %llu)\n",
               (unsigned long long)wantSecond, (unsigned long long)wantThird);
        return 0;
    }
    if (dryRun) {
        printf("dry run: would write %llu over %llu and %llu over %llu\n",
               (unsigned long long)wantSecond, (unsigned long long)second,
               (unsigned long long)wantThird, (unsigned long long)third);
        return 0;
    }
    uint64_t targets[2] = { triple + 8, triple + 16 };
    uint64_t wanted[2] = { wantSecond, wantThird };
    uint64_t originals[2] = { second, third };
    for (int index = 0; index < 2; index++) {
        if (!STLocWrite64Inside(targets[index], wanted[index])) {
            printf("write at 0x%016llx refused\n", targets[index]);
            return 1;
        }
        uint64_t after = 0;
        if (!STLocRead64(targets[index], &after) || after != wanted[index]) {
            printf("write at 0x%016llx did not stick (%llu); restoring\n",
                   targets[index], (unsigned long long)after);
            STLocWrite64Inside(targets[index], originals[index]);
            return 1;
        }
        printf("0x%016llx: %llu -> %llu (verified)\n", targets[index],
               (unsigned long long)originals[index], (unsigned long long)after);
    }
    return 0;
}

// Candidate file-count configuration, not immediate allocation or c_segments
// expansion. Original 1..32 request range retained. The same-size estimate is
// not identity proof; every non-dry invocation is still refused before scanning.
int STLocateSwapSetConfig(uint32_t files, BOOL dryRun) {
    if(!dryRun) {
        fprintf(stderr,"swap mutation unavailable: candidate identity and live-file ownership unverified on 19F77; no write\n");
        return 2;
    }

    // 32 files is 4 GiB, the bound the original tool uses.
    if (files < 1 || files > 32) {
        printf("a config of %u files is outside 1...32\n", files);
        return 2;
    }
    STSIObservation observation;STSIState identity=STLocObserveIdentity(&observation,NULL);
    if(identity==STSIOK) {
        STLocPrintIdentity(&observation);
        printf("dry run request %u files: configuration ceiling only, not immediate allocation\n",files);
        if(files<observation.configRaw||files<observation.active) {
            puts("decrease/restore not established: an in-flight creation can commit after this sample; no write");
            return STLocateSwapSkipped;
        }
        puts(files==observation.configRaw?"observed config already equals request; no write":
            "increase preview only; backend atomicity and synchronization remain unverified; no write");
        return 0;
    }
    printf("exact-image preview unavailable: %s; no write\n",STLocIdentityIssue(identity));
    return 2;
    // Original heuristic and write body retained below, never reachable from
    // the exact-image preview or the non-dry refusal above.
    if (!STLocPrepare()) {
        return 1;
    }
    unsigned derived=0;
    if(!STLocSwapDerivedFiles(&derived)){printf("swap count unavailable or inconsistent; nothing written\n");return 2;}

    uint64_t triple = 0;
    if (!STLocFindSwapTriple(&triple, NULL, NULL, NULL, derived)) {
        printf("swap scan refused: %s; nothing written\n",STLocSwapIssueText());
        return 2;
    }
    uint64_t pairAddress = 0;
    uint32_t config = 0;
    uint32_t current = 0;
    if (!STLocFindSwapConfig(triple, derived, &pairAddress, &config, &current)) {
        printf("no (config, files) pair matching %u file(s); nothing written\n", derived);
        return 2;
    }
    printf("config pair at 0x%016llx: config %u, files %u (capacity says %u)\n",
           pairAddress, config, current, derived);
    if (files < current) {
        printf("the %u file(s) already in use cannot be given back; apply %u files "
               "after the next reboot\n", current, files);
        return STLocateSwapSkipped;
    }
    if (config == files) {
        printf("already %u\n", files);
        return 0;
    }
    if (dryRun) {
        printf("dry run: would write %u over %u at 0x%016llx\n", files, config, pairAddress);
        return 0;
    }
    if (!STLocateWrite32(pairAddress, files)) {
        printf("write refused\n");
        return 1;
    }
    uint32_t after[2] = { 0, 0 };
    if (!STLocRead(pairAddress, after, sizeof(after)) || after[0] != files) {
        printf("write did not stick (config %u); restoring %u\n", after[0], config);
        STLocateWrite32(pairAddress, config);
        return 1;
    }
    printf("0x%016llx: config %u -> %u, files %u (verified)\n", pairAddress, config,
           after[0], after[1]);
    return 0;
}

// Prints every (config, files) candidate near the triple, so an ambiguous match
// is visible instead of silently taking the first one.
static int STLocSwapCandidates(uint64_t triple, unsigned expectedFiles) {
    int found = 0;
    for (int64_t delta = -0x2000; delta <= 0x2000; delta += 4) {
        if(STPolicyCanceled())return -1;
        if((delta<0&&triple<(uint64_t)-delta)||(delta>0&&triple>UINT64_MAX-(uint64_t)delta))continue;
        uint64_t probe=delta<0?triple-(uint64_t)-delta:triple+(uint64_t)delta;
        if(!STLocSwapDataRange(probe,8)||(probe<triple+24&&probe+8>triple))continue;
        uint32_t pair[2] = { 0, 0 };
        if (!STLocRead(probe, pair, sizeof(pair))) {
            printf("candidate listing incomplete; read failed\n");return -1;
        }
        if (pair[0] < 1 || pair[0] > 64 || pair[1] > pair[0]) {
            continue;
        }
        printf("  candidate at triple%+lld: config %u, files %u%s\n",
               (long long)delta, pair[0], pair[1],
               (pair[1] == expectedFiles) ? "  (matches estimate, not ownership)" : "");
        found++;
    }
    return found;
}

int STLocateSwapRun(void) {
    STSIObservation observation;STSIState identity=STLocObserveIdentity(&observation,NULL);
    if(identity==STSIOK) {
        STLocPrintIdentity(&observation);
        STItem *sample=STProbeNamed(@"vm.swapusage");
        if(sample.present&&sample.kind==STKindSwapUsage)
            printf("separate vm.swapusage observation: allocated %llu, used %llu bytes; not used to derive active count\n",
                sample.swapTotalBytes,sample.swapUsedBytes);
        else puts("vm.swapusage unavailable; exact active count above was read independently (not zero).");
        return 0;
    }
    printf("exact-image readback unavailable: %s\n",STLocIdentityIssue(identity));
    if(identity==STSICanceled||identity==STSIReadFailed||identity==STSIChanged||identity==STSIValues||identity==STSITarget||identity==STSIBase)return 2;
    puts("Legacy diagnostic fallback only: image mismatch remains unverified; no write permission.");
    if (!STLocPrepare()) {
        return 1;
    }
    printf("kernel base 0x%016llx\n", gKernelBase);

    STItem *usage = STProbeNamed(@"vm.swapusage");
    if(!usage.present||usage.kind!=STKindSwapUsage){printf("vm.swapusage unavailable; not zero\n");return 2;}
    uint64_t totalBytes = usage.swapTotalBytes;
    uint64_t pageSize = usage.swapPageSize;
    printf("vm.swapusage: total %llu bytes, page %llu\n",
           (unsigned long long)totalBytes, (unsigned long long)pageSize);

    uint64_t triple = 0;
    uint64_t first = 0;
    uint64_t second = 0;
    uint64_t third = 0;
    unsigned derived=0;
    if(!STLocSwapDerivedFiles(&derived)){printf("swap count unavailable or inconsistent; no candidate scan\n");return 2;}
    if (!STLocFindSwapTriple(&triple, &first, &second, &third, derived)) {
        printf("swap scan refused: %s\n",STLocSwapIssueText());
        return 2;
    }
    printf("triple at 0x%016llx (offset +0x%llx): %llu / %llu / %llu\n",
           triple, triple - gKernelBase,
           (unsigned long long)first, (unsigned long long)second,
           (unsigned long long)third);

    // Same-size estimate only; mixed file sizes / stale directory entries
    // are not resolved by this scanner. No claim of live ownership or writes.
    uint64_t perFile = STSwapFileSizeBytes();
    printf("estimated %u file(s), sampled file size %llu MiB; not live-file identity proof\n",
           derived, (unsigned long long)(perFile >> 20));

    uint64_t pairAddress = 0;
    uint32_t config = 0;
    uint32_t files = 0;
    if (STLocFindSwapConfig(triple, derived, &pairAddress, &config, &files)) {
        printf("config pair at 0x%016llx (offset +0x%llx, triple %+lld): "
               "config %u, files %u\n",
               pairAddress, pairAddress - gKernelBase,
               (long long)((int64_t)pairAddress - (int64_t)triple), config, files);
    } else {
        printf("no (config, files) pair near the triple matching estimate == %u\n", derived);
        return 2;
    }
    printf("candidate only, identity/write synchronization not verified; no writes\nall candidates:\n");
    if(STLocSwapCandidates(triple, derived)<0)return 2;

    printf("\nread: %lu ok, %lu failed, %lu refused\n",
           gChunksRead, gChunksFailed, gReadsRefused);
    return 0;
}

int STLocateRun(void) {
    if (!STLocPrepare()) {
        return 1;
    }
    printf("kernel base 0x%016llx   slide 0x%llx\n", gKernelBase, gSlide);
    for (int index = 0; index < gSegmentCount; index++) {
        uint8_t probe[16];
        BOOL ok = STLocRead(gSegments[index].start, probe, sizeof(probe));
        printf("  %-16s 0x%016llx  0x%llx  read %s\n", gSegments[index].name,
               gSegments[index].start, gSegments[index].size, ok ? "ok" : "FAILED");
    }
    printf("\n");

    static const char *leaves[] = {
        "memorystatus_apps_idle_delay_time",
        "memorystatus_sysprocs_idle_delay_time",
        "memorystatus_swap_all_apps",
        "memorystatus_freeze_private_shared_pages_ratio",
        "memorystatus_freeze_pages_max",
        "memorystatus_freeze_pages_min",
        "memorystatus_freeze_processes_max",
        "memorystatus_max_freeze_demotions_daily",
        "memorystatus_freeze_max_candidate_band",
        "memorystatus_freeze_min_processes",
    };
    const int leafCount = (int)(sizeof(leaves) / sizeof(leaves[0]));

    const STLocSegment *dataConst = STLocSegmentNamed("__DATA_CONST");
    const STLocSegment *textExec = STLocSegmentNamed("__TEXT_EXEC");
    if (dataConst) {
        STLocSelfTest(dataConst->start + 0x4000);
    }
    if (textExec) {
        STLocSelfTest(textExec->start + 0x4000);
    }

    int verified = 0;
    for (int index = 0; index < leafCount; index++) {
        NSString *key = [@"kern." stringByAppendingString:@(leaves[index])];
        BOOL present = NO;
        uint32_t want = STLocSysctlValue(key, &present);
        printf("%s = %u%s\n", leaves[index], want, present ? "" : "  (sysctl unreadable)");
        if (!present) {
            printf("  skipped: no sysctl value to verify against\n\n");
            continue;
        }

        STLocResult result;
        memset(&result, 0, sizeof(result));
        int copyCount = 0;
        int pointerHits = 0;
        if (!STLocFindKnob(leaves[index], want, &result, &copyCount, &pointerHits)) {
            printf("  %d name copy/copies, %d pointer(s), no int oid led to a variable "
                   "holding %u\n\n", copyCount, pointerHits, want);
            continue;
        }
        printf("  name field 0x%016llx  number %u  kind 0x%03x  "
               "arg1 0x%016llx (name-0x%x)\n",
               result.nameField, result.oidNumber, result.kind,
               result.arg1, result.arg1Delta);
        printf("  variable 0x%016llx in %s  offset +0x%llx  "
               "(kread32 == %u, verified)\n",
               result.variable, STLocSegmentNameFor(result.variable),
               result.variable - gKernelBase, want);
        printf("  name copies %d, pointer hits %d\n\n", copyCount, pointerHits);
        verified++;
    }

    printf("%d of %d located and verified\n", verified, leafCount);
    printf("chunk reads: %lu ok, %lu failed, %lu refused outside the whitelist\n",
           gChunksRead, gChunksFailed, gReadsRefused);
    return verified > 0 ? 0 : 1;
}
