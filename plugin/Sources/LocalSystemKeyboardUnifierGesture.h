#ifndef LOCAL_SYSTEMKEYBOARDUNIFIER_GESTURE_H
#define LOCAL_SYSTEMKEYBOARDUNIFIER_GESTURE_H
#include <stdint.h>
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
/* New policy, not a reproduction of the original binary's thresholds. */
enum { LKU_UP=0, LKU_DOWN, LKU_LEFT, LKU_RIGHT, LKU_HOLD, LKU_DIRECTION_COUNT };
typedef enum {
 LKU_NATIVE=0,LKU_SYMBOL,LKU_TEXT,LKU_SELECT_WORD,LKU_SELECT_ALL,LKU_CUT,
 LKU_COPY,LKU_PASTE,LKU_UNDO,LKU_REDO,LKU_DELETE_FORWARD,LKU_DELETE_WORD,
 LKU_DISMISS_AUTOCORRECT,LKU_DISMISS_KEYBOARD,LKU_MENU,LKU_CURSOR_START,
 LKU_CURSOR_END,LKU_DICTATION,LKU_ACTIVATOR,LKU_COPYLOG,LKU_DATE,
 LKU_PREVIOUS_KEYBOARD,LKU_NEXT_KEYBOARD,LKU_NEWLINE,LKU_PREVIOUS_WORD,
 LKU_NEXT_WORD,LKU_CURSOR_LEFT,LKU_CURSOR_RIGHT,LKU_TRANSLATE,LKU_ACTION_COUNT
} LKUAction;
typedef enum { LKU_DOWN_EVENT=0,LKU_MOVE_EVENT,LKU_UP_EVENT,LKU_CANCEL_EVENT } LKUEvent;
typedef enum { LKU_PASS=0,LKU_TRACK,LKU_PREVIEW,LKU_PROPOSE,LKU_ABORT } LKUDecision;
typedef struct {
 uint64_t field,layout,settings_epoch,session_epoch;
 bool system_keyboard,qwerty,secure,focus;
} LKUContext;
typedef struct {
 bool enabled,symbols_enabled,optional_enabled,dismiss_down;
 /* Explicit configured down overrides dismiss; all other unset directions pass to OS. */
 uint8_t actions[26][LKU_DIRECTION_COUNT];
 double threshold,axis_ratio,hold_ms,tap_slop,max_ms;
} LKUSettings;
typedef struct {
 LKUDecision decision; LKUAction action;
 uint64_t gesture_id; int key,direction;
 bool consume_native;
} LKUResult;
typedef struct {
 LKUSettings snapshot; LKUContext context;
 uint64_t gesture_id,last_id;
 double x,y,start_ms,last_ms,max_distance2;
 int key,direction;
 uint8_t phase,owner;
 LKUAction pending;
} LKUTracker;
/* At most eight display frames of tentative movement; old samples are never replayed. */
#define LKU_MOVE_GRACE_MS 120.0
#define LKU_MOVE_GRACE_RADIUS_MULTIPLIER 1.0
/* A quiet move is held briefly, never replayed. Once forwarded, native owns the rest. */
typedef enum { LKU_FORWARD=0, LKU_DEFER, LKU_CONSUME } LKUMoveRoute;
LKUMoveRoute local_systemkeyboardunifier_routeMove(LKUTracker *t,LKUContext now,LKUResult r,double x,double y,double now_ms);
LKUAction local_systemkeyboardunifier_actionForKey(const LKUSettings *s,int key,int direction);
bool local_systemkeyboardunifier_waitForHold(const LKUTracker *,LKUContext,double now_ms);
/* Custom deadline checks may relinquish ownership, never invoke native hold. */
bool local_systemkeyboardunifier_holdFallback(LKUTracker *,bool nativeCallback);
void local_systemkeyboardunifier_defaults(LKUSettings *s);
bool local_systemkeyboardunifier_validateSettings(const LKUSettings *s);
void local_systemkeyboardunifier_initTracker(LKUTracker *t);
LKUResult local_systemkeyboardunifier_step(LKUTracker *t,const LKUSettings *s,
 LKUContext context,LKUEvent event,uint64_t gesture_id,int key,double x,double y,double now_ms);
/* Commit a proposal immediately before action dispatch, revalidating field/layout/settings. */
LKUAction local_systemkeyboardunifier_commit(LKUTracker *t,LKUContext context,uint64_t gesture_id);
const char *local_systemkeyboardunifier_symbol(int key);
bool local_systemkeyboardunifier_builtinAction(LKUAction action);
/* Native ownership cannot later be stolen. Claim only after current action is executable. */
void local_systemkeyboardunifier_giveToNative(LKUTracker *t);
bool local_systemkeyboardunifier_claim(LKUTracker *t,LKUContext context,uint64_t gesture_id);
#ifdef __cplusplus
}
#endif
#endif
