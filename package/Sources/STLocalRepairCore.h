// SPDX-License-Identifier: MIT
// 0.6.19 local repair policy helpers. No I/O or privileged operation.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

typedef enum {
    STLocalCapStageNone=0, STLocalCapStageTarget, STLocalCapStageLibraryLoad,
    STLocalCapStageConstants, STLocalCapStageKernelRead, STLocalCapStageValidation,
    STLocalCapStageCancellation, STLocalCapStageAllowed, STLocalCapStageIntentPersist,
    STLocalCapStagePreDispatchObserve, STLocalCapStageDispatch, STLocalCapStageAfterObserve,
    STLocalCapStageReceiptPersist
} STLocalCapStage;
typedef enum {
    STLocalCapKindNone=0, STLocalCapKindTargetGate, STLocalCapKindLibraryUnavailable,
    STLocalCapKindDependencyLoad, STLocalCapKindRequiredSymbol, STLocalCapKindInitializationResult,
    STLocalCapKindConstantsUnavailable, STLocalCapKindPrimitiveReadResult,
    STLocalCapKindIdentityRejected, STLocalCapKindCanceled, STLocalCapKindPolicyDenied,
    STLocalCapKindPersistFailed, STLocalCapKindDispatchRefused, STLocalCapKindPrimitiveWriteResult, STLocalCapKindInvalidInput
} STLocalCapKind;
typedef struct { STLocalCapStage stage; STLocalCapKind kind; int code; } STLocalCapIssue;
static inline const char *STLocalCapKindName(STLocalCapKind k) {
    static const char *const n[]={"none","target-gate","library-unavailable","dependency-load-failed","required-symbol-missing","initialization-rejected","constants-unavailable","primitive-read-failed","identity-rejected","canceled","policy-denied","intent-persist-failed","dispatch-refused","primitive-write-result","invalid-input"};
    return (unsigned)k<sizeof(n)/sizeof(*n)?n[k]:"invalid";
}
static inline const char *STLocalCapStageLabel(STLocalCapStage s) {
    static const char *const n[]={"未执行","目标检查","越狱读取库加载","内核常量解析","内核身份读取","身份校验","取消检查","权限检查","写前意图保存","提交前复查","提交","提交后读回","结果保存"};
    return (unsigned)s<sizeof(n)/sizeof(*n)?n[s]:"未知阶段";
}
static inline const char *STLocalCapKindLabel(STLocalCapKind k) {
    static const char *const n[]={"无","目标/权限门拒绝","读取库不可用","库或依赖加载失败","必需符号缺失","原语初始化返回失败","常量不可读或布局不识别","底层读取原语失败","内核身份检查未通过","已取消","设置/权限条件不满足","意图记录保存失败","提交条件不满足","容量写入原语返回失败","输入无效"};
    return (unsigned)k<sizeof(n)/sizeof(*n)?n[k]:"未知原因";
}
static inline const char *STLocalCapStageName(STLocalCapStage s) {
    static const char *const n[]={"none","target","library-load","constants","kernel-read","validation","cancellation","allowed","intent-persist","pre-dispatch-observe","dispatch","after-observe","receipt-persist"};
    return (unsigned)s<sizeof(n)/sizeof(*n)?n[s]:"invalid";
}
static inline bool STLocalCapIssueValid(STLocalCapIssue e) {
    return (unsigned)e.stage<STLocalCapStageReceiptPersist+1&&(unsigned)e.kind<STLocalCapKindInvalidInput+1;
}
static inline void STLocalLoadIssue(STLocalCapIssue *issue,STLocalCapKind kind,int code) {
    // Candidate aliases can fail at different depths. A later missing path
    // must not erase an earlier initializer's actual failure code.
    if(issue&&(issue->kind==STLocalCapKindNone||kind>issue->kind))
        *issue=(STLocalCapIssue){STLocalCapStageLibraryLoad,kind,code};
}
static inline bool STLocalCoreDefaultSelected(const char *key,bool explicitSelection) {
    return explicitSelection&&key&&strcmp(key,"kern.memorystatus_freeze_max_candidate_band")!=0;
}
static inline bool STLocalCapChoiceEnabled(bool configured,bool explicitlySelected) { return configured&&explicitlySelected; }
static inline const char *STLocalAppSkipReason(bool pathOK,bool mainBundlePath,bool plistReadable,bool identifierValid,bool selected,bool isMainApp,bool excludedExtension) {
    if(!pathOK)return "path-unavailable";
    if(excludedExtension)return "extension-not-main-app";
    if(!mainBundlePath)return "not-application-main-path";
    if(!plistReadable)return "info-unreadable";
    if(!identifierValid)return "bundle-id-missing-or-invalid";
    if(!selected)return "not-selected";
    if(!isMainApp)return "main-executable-metadata-mismatch";
    return "candidate";
}
