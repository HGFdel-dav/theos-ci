#pragma once
#import <Foundation/Foundation.h>
#import "PXWindowDiagnosticPolicy.h"

static inline BOOL PXWMDiagnosticFiniteNumber(id value) {
    return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]);
}
static inline BOOL PXWMDiagnosticClassName(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>128) return NO;
    if ([value isEqual:@"(nil)"] || [value isEqual:@"(unknown)"] || [value isEqual:@"(truncated)"]) return YES;
    NSCharacterSet *allowed=[NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.$"];
    return [value rangeOfCharacterFromSet:allowed.invertedSet].location==NSNotFound;
}
static inline BOOL PXWMDiagnosticCoordinateArray(id value, NSUInteger count) {
    if (![value isKindOfClass:NSArray.class] || [value count]!=count) return NO;
    for (id number in value) if (!PXWMDiagnosticFiniteNumber(number)) return NO;
    return YES;
}
static inline BOOL PXWMDiagnosticGeometryRect(id value, NSUInteger coordinateCount) {
    if (![value isKindOfClass:NSDictionary.class] || ![value[@"valid"] isKindOfClass:NSNumber.class]) return NO;
    BOOL valid=[value[@"valid"] boolValue];
    if (!valid) return [value count]==1;
    return [value count]==2 && PXWMDiagnosticCoordinateArray(value[coordinateCount==2 ? @"xy" : @"xywh"],coordinateCount);
}
static inline BOOL PXWMDiagnosticInputTouch(id value) {
    if (![value isKindOfClass:NSDictionary.class] || [value count]!=10) return NO;
    for (NSString *key in @[@"viewInHost",@"viewInCanvas",@"pointInCard",@"pointInCanvas",@"pointInHost"])
        if (!PXWMDiagnosticFiniteNumber(value[key]) || ([value[key] doubleValue]!=0 && [value[key] doubleValue]!=1)) return NO;
    if (!PXWMDiagnosticFiniteNumber(value[@"phase"]) || [value[@"phase"] integerValue]<0 || [value[@"phase"] integerValue]>4 ||
        !PXWMDiagnosticFiniteNumber(value[@"viewCategory"]) || [value[@"viewCategory"] integerValue]<0 || [value[@"viewCategory"] integerValue]>4 ||
        !PXWMDiagnosticGeometryRect(value[@"pointWindow"],2) || !PXWMDiagnosticClassName(value[@"viewClass"])) return NO;
    id chain=value[@"viewChain"];
    if (![chain isKindOfClass:NSArray.class] || [chain count]>13) return NO;
    for (id name in chain) if (!PXWMDiagnosticClassName(name)) return NO;
    return YES;
}
static inline BOOL PXWMDiagnosticInputGeometry(id value) {
    if (![value isKindOfClass:NSDictionary.class] || ![value[@"touchGeometrySchema"] isEqual:@1] ||
        !PXWMDiagnosticFiniteNumber(value[@"touchGeometryAfter"]) ||
        ([value[@"touchGeometryAfter"] doubleValue]!=0 && [value[@"touchGeometryAfter"] doubleValue]!=1) ||
        !PXWMDiagnosticClassName(value[@"windowClass"]) ||
        !PXWMDiagnosticGeometryRect(value[@"windowBounds"],4) ||
        !PXWMDiagnosticGeometryRect(value[@"cardRectInWindow"],4) ||
        !PXWMDiagnosticGeometryRect(value[@"canvasRectInWindow"],4) ||
        !PXWMDiagnosticGeometryRect(value[@"hostRectInWindow"],4)) return NO;
    id touches=value[@"touches"];
    if (![touches isKindOfClass:NSArray.class] || [touches count]>8) return NO;
    for (id touch in touches) if (!PXWMDiagnosticInputTouch(touch)) return NO;
    return [value count]==8;
}
static inline BOOL PXWMDiagnosticInputStateValue(NSString *key,id value,BOOL schema3) {
    if (PXWMDiagnosticFiniteNumber(value)) return YES;
    if (!schema3) return NO;
    if ([key isEqual:@"windowClass"]) return PXWMDiagnosticClassName(value);
    if ([key isEqual:@"touchGeometryAfter"]) return PXWMDiagnosticInputGeometry(value);
    if ([key isEqual:@"touches"]) {
        if (![value isKindOfClass:NSArray.class] || [value count]>8) return NO;
        for (id touch in value) if (!PXWMDiagnosticInputTouch(touch)) return NO;
        return YES;
    }
    if ([@[@"windowBounds",@"cardRectInWindow",@"canvasRectInWindow",@"hostRectInWindow"] containsObject:key])
        return PXWMDiagnosticGeometryRect(value,4);
    return NO;
}
static inline id PXWMDiagnosticSanitizeInputValue(NSString *key,id value,BOOL schema3) {
    return PXWMDiagnosticInputStateValue(key,value,schema3) ? value : nil;
}

static inline BOOL PXWMDiagnosticValidEvent(id item) {
    if (![item isKindOfClass:NSDictionary.class]) return NO;
    NSString *event=item[@"event"], *build=item[@"build"], *session=item[@"session"];
    NSDictionary *state=item[@"state"];
    if (![event isKindOfClass:NSString.class] || !event.length || event.length>96 ||
        ![build isKindOfClass:NSString.class] || build.length>64 ||
        (session && (![session isKindOfClass:NSString.class] || session.length!=36)) ||
        ![item[@"time"] isKindOfClass:NSNumber.class] || !isfinite([item[@"time"] doubleValue]) ||
        ![item[@"pid"] isKindOfClass:NSNumber.class] ||
        (session && ![item[@"sequence"] isKindOfClass:NSNumber.class]) ||
        ![state isKindOfClass:NSDictionary.class] || state.count>128) return NO;
    id inputSchema=state[@"inputSchema"];
    if (inputSchema && (![inputSchema isKindOfClass:NSNumber.class] ||
        (! [inputSchema isEqual:@2] && ![inputSchema isEqual:@3]))) return NO;
    BOOL schema3=[inputSchema isEqual:@3];
    for (id key in state)
        if (![key isKindOfClass:NSString.class] || [key length]>64 ||
            !PXWMDiagnosticInputStateValue(key,state[key],schema3)) return NO;
    return YES;
}
static inline BOOL PXWMDiagnosticValidRecent(id value) {
    if (![value isKindOfClass:NSArray.class] || [value count]>PXWMDiagnosticRecentLimit) return NO;
    for (id event in value) if (!PXWMDiagnosticValidEvent(event)) return NO;
    return YES;
}
static inline BOOL PXWMDiagnosticSameWindow(NSDictionary *a,NSDictionary *b) {
    NSDictionary *x=a[@"state"], *y=b[@"state"];
    return a[@"session"] && [a[@"session"] isEqual:b[@"session"]] &&
        [a[@"pid"] isEqual:b[@"pid"]] && x[@"appHash"] && x[@"openSerial"] &&
        [x[@"appHash"] isEqual:y[@"appHash"]] && [x[@"openSerial"] isEqual:y[@"openSerial"]];
}
static inline BOOL PXWMDiagnosticQuitName(id name) {
    return [name isKindOfClass:NSString.class] && ([name hasPrefix:@"switcher_"] ||
        [name hasPrefix:@"exit_"] || [name isEqual:@"host_process_exit"]);
}
static inline BOOL PXWMDiagnosticValidQuitEvent(id item) {
    if (!PXWMDiagnosticValidEvent(item) || !PXWMDiagnosticQuitName(item[@"event"])) return NO;
    for (id key in item)
        if (![@[@"event",@"build",@"session",@"sequence",@"time",@"pid",@"state"] containsObject:key]) return NO;
    for (NSString *key in @[@"pid",@"sequence"])
        if (item[key] && (![item[key] isKindOfClass:NSNumber.class] || !isfinite([item[key] doubleValue]))) return NO;
    if ([item[@"event"] isEqual:@"switcher_hook_status"]) {
        NSDictionary *state=item[@"state"]; double status=[state[@"status"] doubleValue];
        return ([state[@"hookID"] isEqual:@1] || [state[@"hookID"] isEqual:@2]) && state[@"status"] &&
            status>=0 && status<=5 && floor(status)==status;
    }
    return YES;
}
static inline BOOL PXWMDiagnosticValidArchive(id archive) {
    if (![archive isKindOfClass:NSDictionary.class] || ![archive[@"schema"] isEqual:@1] ||
        ![archive[@"incidents"] isKindOfClass:NSArray.class] ||
        [archive[@"incidents"] count]>PXWMDiagnosticIncidentLimit) return NO;
    id quits=archive[@"quitEvents"], hooks=archive[@"quitHooks"];
    if (quits && (![quits isKindOfClass:NSArray.class] || [quits count]>32)) return NO;
    for (id item in quits)
        if (!PXWMDiagnosticValidQuitEvent(item) || [item[@"event"] isEqual:@"switcher_hook_status"]) return NO;
    if (hooks && (![hooks isKindOfClass:NSDictionary.class] || [hooks count]>2)) return NO;
    for (id key in hooks) {
        id item=hooks[key];
        if (!([key isEqual:@"1"] || [key isEqual:@"2"]) || !PXWMDiagnosticValidQuitEvent(item) ||
            ![item[@"event"] isEqual:@"switcher_hook_status"] ||
            ![item[@"state"][@"hookID"] isEqual:([key isEqual:@"1"] ? @1 : @2)]) return NO;
    }
    for (id item in archive[@"incidents"]) {
        if (![item isKindOfClass:NSDictionary.class] || !PXWMDiagnosticValidEvent(item[@"trigger"]) ||
            ![item[@"before"] isKindOfClass:NSArray.class] || [item[@"before"] count]>PXWMDiagnosticBeforeLimit ||
            ![item[@"after"] isKindOfClass:NSArray.class] || [item[@"after"] count]>PXWMDiagnosticAfterLimit) return NO;
        for (NSString *group in @[@"before",@"after"])
            for (id e in item[group])
                if (!PXWMDiagnosticValidEvent(e) || !PXWMDiagnosticSameWindow(e,item[@"trigger"])) return NO;
        id last=item[@"lastOutcome"];
        if (last && (!PXWMDiagnosticValidEvent(last) || !PXWMDiagnosticSameWindow(last,item[@"trigger"]))) return NO;
        for (NSString *flag in @[@"recovered",@"closed"]) {
            id value=item[flag];
            if (value && (![value isKindOfClass:NSNumber.class] ||
                ([value doubleValue]!=0 && [value doubleValue]!=1))) return NO;
        }
    }
    return YES;
}
/* Persistent independent incidents: ordinary events update only the twelve
 * post-fault slots for their exact session/window. They never evict an incident.
 * A new faulty opening may evict the oldest of four, explicitly bounded. */
static inline NSDictionary *PXWMDiagnosticMerge(NSDictionary *previous,NSArray *recent,
                                               NSDictionary *event) {
    if (PXWMDiagnosticQuitName(event[@"event"])) {
        if (!PXWMDiagnosticValidQuitEvent(event)) return previous;
        NSMutableDictionary *next=[previous mutableCopy];
        if ([event[@"event"] isEqual:@"switcher_hook_status"]) {
            NSMutableDictionary *hooks=[previous[@"quitHooks"] mutableCopy] ?: [NSMutableDictionary dictionary];
            hooks[[event[@"state"][@"hookID"] isEqual:@1] ? @"1" : @"2"]=event;
            next[@"quitHooks"]=hooks;
        } else {
            NSMutableArray *quits=[previous[@"quitEvents"] mutableCopy] ?: [NSMutableArray array];
            if ([quits containsObject:event]) return previous;
            [quits addObject:event];
            while (quits.count>32) [quits removeObjectAtIndex:0];
            next[@"quitEvents"]=quits;
        }
        return next;
    }
    NSMutableArray *incidents=[previous[@"incidents"] mutableCopy] ?: [NSMutableArray array];
    BOOL edgeTraceSummary=[event[@"event"] isEqual:@"edge_window_trace_summary"] &&
        [event[@"state"][@"traceCapture"] boolValue] &&
        [event[@"state"][@"phase"] unsignedIntegerValue]>=2;
    BOOL hostCheckpoint=[event[@"event"] isEqual:@"window_host_checkpoint"];
    BOOL found=NO;
    for (NSUInteger cursor=incidents.count;cursor>0;cursor--) {
        NSUInteger i=cursor-1;
        NSDictionary *old=incidents[i], *trigger=old[@"trigger"];
        if (!PXWMDiagnosticSameWindow(trigger,event)) continue;
        // A good geometry sample must never close a host path incident. A host
        // loss must not hide behind a full geometry incident's twelve slots.
        BOOL hostTrigger=[trigger[@"event"] isEqual:@"window_host_checkpoint"];
        if (hostCheckpoint!=hostTrigger) continue;
        if (hostCheckpoint && ![trigger[@"state"][@"hostEpoch"] isEqual:event[@"state"][@"hostEpoch"]]) continue;
        if (([trigger[@"state"][@"inputSchema"] unsignedIntegerValue]>0) !=
            ([event[@"state"][@"inputSchema"] unsignedIntegerValue]>0)) continue;
        BOOL newFault=edgeTraceSummary || ([event[@"state"][@"diagIncident"] boolValue] &&
            ![trigger[@"sequence"] isEqual:event[@"sequence"]] &&
            ([old[@"recovered"] boolValue] || [old[@"closed"] boolValue] ||
             [event[@"time"] doubleValue]-[trigger[@"time"] doubleValue]>120));
        if (newFault) break;
        found=YES;
        NSMutableArray *after=[old[@"after"] mutableCopy];
        BOOL duplicate=[trigger[@"sequence"] isEqual:event[@"sequence"]];
        for (NSDictionary *entry in after) if ([entry[@"sequence"] isEqual:event[@"sequence"]]) duplicate=YES;
        if (!duplicate && PXWMDiagnosticMayAppendAfter((unsigned)after.count,
                [trigger[@"time"] doubleValue],[event[@"time"] doubleValue])) {
            [after addObject:event]; NSMutableDictionary *next=[old mutableCopy];
            next[@"after"]=after; incidents[i]=next;
        }
        NSString *name=event[@"event"];
        BOOL inputIncident=[trigger[@"state"][@"inputSchema"] unsignedIntegerValue]>0;
        BOOL contentRecovered=!inputIncident && [name isEqual:@"content_geometry_probe"] &&
            [event[@"state"][@"measured"] boolValue] && ![event[@"state"][@"diagIncident"] boolValue] &&
            [event[@"state"][@"bundleMatch"] boolValue] && [event[@"state"][@"canvasMatch"] boolValue] &&
            [event[@"state"][@"cardMatch"] boolValue];
        BOOL closed=(hostTrigger && [event[@"state"][@"hostReason"] unsignedIntegerValue]==PXWHClose) ||
            [name isEqual:@"native_close_no_transient_save"] ||
            (inputIncident && ([name isEqual:@"input_closed"] || [name isEqual:@"input_superseded"]));
        BOOL outcome=closed || (inputIncident ? [name hasPrefix:@"input_"] :
            ([name isEqual:@"restore_postlayout_geometry_verified"] || contentRecovered));
        double age=[event[@"time"] doubleValue]-[trigger[@"time"] doubleValue];
        if (outcome && age>=0 && age<=120) {
            NSMutableDictionary *next=[incidents[i] mutableCopy];
            next[@"lastOutcome"]=event;
            if (contentRecovered) next[@"recovered"]=@YES;
            if (closed) next[@"closed"]=@YES;
            incidents[i]=next;
        }
        break;
    }
    if (!found && ([event[@"state"][@"diagIncident"] boolValue] || edgeTraceSummary) &&
        event[@"state"][@"appHash"] && event[@"state"][@"openSerial"] && event[@"session"]) {
        NSMutableArray *before=[NSMutableArray array];
        for (NSDictionary *entry in recent) {
            if (hostCheckpoint && [entry[@"event"] isEqual:@"window_host_checkpoint"] &&
                ![entry[@"state"][@"hostEpoch"] isEqual:event[@"state"][@"hostEpoch"]]) continue;
            if (!PXWMDiagnosticQuitName(entry[@"event"]) && PXWMDiagnosticSameWindow(entry,event) &&
                ![entry[@"sequence"] isEqual:event[@"sequence"]]) [before addObject:entry];
        }
        if (before.count>PXWMDiagnosticBeforeLimit)
            [before removeObjectsInRange:NSMakeRange(0,before.count-PXWMDiagnosticBeforeLimit)];
        [incidents addObject:@{@"trigger":event,@"before":before,@"after":@[]}];
        while (incidents.count>PXWMDiagnosticIncidentLimit) [incidents removeObjectAtIndex:0];
    }
    NSMutableDictionary *next=[previous mutableCopy];
    next[@"incidents"]=incidents; return next;
}
