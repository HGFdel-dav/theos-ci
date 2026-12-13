#ifndef LOCAL_SYSTEMKEYBOARDUNIFIER_CLOUD_H
#define LOCAL_SYSTEMKEYBOARDUNIFIER_CLOUD_H
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
/* Pure protocol helpers; no networking and no data persistence. */
size_t local_systemkeyboardunifier_normalizePinyin(const uint16_t *input,size_t units,char *output,size_t capacity);
size_t local_systemkeyboardunifier_sogouRequest(const char *normalized,size_t length,uint8_t *output,size_t capacity);
bool local_systemkeyboardunifier_sogouWord(const uint8_t *data,size_t size,uint16_t *word,size_t capacity,size_t *units);
/* Latest-composition-only token. No text is stored in this gate. */
typedef struct {uint64_t next,pending,field,layout,settings;bool active;} LKUCloudGate;
uint64_t local_systemkeyboardunifier_cloudBegin(LKUCloudGate *g,uint64_t field,uint64_t layout,uint64_t settings,bool secure,bool enabled);
void local_systemkeyboardunifier_cloudCancel(LKUCloudGate *g);
bool local_systemkeyboardunifier_cloudAccept(LKUCloudGate *g,uint64_t token,uint64_t field,uint64_t layout,uint64_t settings,bool secure,bool enabled);
#endif
