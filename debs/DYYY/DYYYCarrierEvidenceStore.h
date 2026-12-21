#ifndef DYYY_CARRIER_EVIDENCE_STORE_H
#define DYYY_CARRIER_EVIDENCE_STORE_H
#include <stddef.h>
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Synchronous: call ONLY on the caller's worker queue, never the UI thread.
 * home must originate only from NSHomeDirectory(), not settings/user input.
 * The OS resolves upstream aliases of this trusted home path. home itself,
 * Library and the fixed leaf are opened without following symbolic links;
 * no root/sandbox-external ancestor directory is opened. Matches the existing
 * PreviewPathStoreStartInHome sandbox entry, not a general user-path API.
 * Library must already exist. home/Library/DYYYCarrierEvidence is private 0700;
 * immutable records are 0600, 1..65536 bytes, named carrier-evidence-*.json
 * (ASCII alnum, '-', '_', '.' stem; no '..'; final name <=110 bytes).
 * No replacement/append: an existing final or final+'.part' is preserved.
 * Nonblocking advisory directory lock serializes cooperating writers. Existing
 * .part files refuse the call, even after restart; no automatic orphan deletion.
 * At most 64 non-dot entries are inspected; 63+ existing entries refuse so that
 * a successful save has room for both temporary and publication directory links.
 * All entries are checked before pruning; unrelated safe regular files survive.
 * Successful save retains the new record and the newest 31 previous records.
 * At most 128 write attempts, including short writes/EINTR; other calls do not
 * retry. Bounded syscall counts do NOT impose a wall-clock I/O deadline.
 * stage and error_number must both be nonnull. Available outputs are set even
 * on invalid arguments. true => "complete",0, file and directory fsync passed.
 * false => fixed literal stage, nonzero errno (policy: EINVAL/EPERM/E2BIG/
 * EBUSY/EAGAIN). A post-publication failure may leave a COMPLETE final and/or a
 * .part link, or partially completed retention. No failed call promises rollback
 * or success durability. Cleanup never knowingly unlinks a different inode.
 * Directory locking protects cooperating users of this API, not hostile same-UID
 * processes ignoring the lock. The store does not parse/validate JSON content.
 */
bool DYYYCarrierEvidenceStoreSave(const char *home, const char *name,
                                  const char *bytes, size_t length,
                                  const char **stage, int *error_number);
#ifdef DYYY_CE_STORE_TESTING
/* Returning errno injects a failure; zero uses the REAL syscall. A write hook
 * may reduce *length (including to zero). Test-only, single-threaded control. */
typedef int (*DYYYCarrierEvidenceStoreTestHook)(const char *operation, int fd,
                                               const char *name, size_t *length);
void DYYYCarrierEvidenceStoreSetTestHook(DYYYCarrierEvidenceStoreTestHook hook);
#endif
#ifdef __cplusplus
}
#endif
#endif
