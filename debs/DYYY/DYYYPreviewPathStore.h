#ifndef DYYY_PREVIEW_PATH_STORE_H
#define DYYY_PREVIEW_PATH_STORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define DYYY_PP_TRACE_LINE_MAX 12288
#define DYYY_PP_TRACE_QUEUE_CAPACITY 128
#define DYYY_PP_TRACE_FILE_MAX (2u * 1024u * 1024u)
#define DYYY_PP_TRACE_RETAIN_MAX 4
#define DYYY_PP_TRACE_DIRECTORY_ENTRY_MAX 64

typedef struct {
    uint64_t accepted;
    uint64_t written;
    uint64_t bytes_written; /* 只统计完整行；不承诺断电持久化。 */
    uint64_t dropped;       /* 拒绝的调用 + 已接收但最终未写出的行。 */
    int last_errno;         /* 0 表示暂未报告系统错误；容量满不是系统错误。 */
    bool ready;
    bool accepting;
    bool file_limit_reached;
    bool worker_done;
} DYYYPreviewPathStoreStats;

/* 一次性异步启动，true 只代表线程已启动；实际就绪/失败须读状态。
 * directory：绝对、无符号链接的专用沙盒目录；父目录须已存在。
 * 已有末级目录必须归当前用户且无组/其他权限；仅创建末级目录。
 * process_name 是完整文件名，例如 previewpath-41.1.21-p123-456.jsonl。
 * 名称限 ASCII 字母/数字/点/短横线，精确 previewpath- 前缀和 .jsonl 后缀，
 * 禁止连续点；最多 127 字节。路径最多 1023 字节，不允许 . / .. 分量。
 * 调用方负责确认目录属于真实 App 沙盒；此纯 POSIX 模块不能识别沙盒。
 * Start 与测试 Stop 应由同一控制线程顺序调用，支持多个并发生产者。
 * 不改写 JSON：调用方提供 UTF-8 JSON 及进程/版本/session/sequence 字段。
 */
bool DYYYPreviewPathStoreStart(const char *directory, const char *process_name);

/* 仅限应用传入系统 NSHomeDirectory()，不可用于外部提供的路径。
 * 允许系统解析 home 上游别名；home 本身、Library、固定的
 * DYYYPreviewPathDiagnostics 和文件均不跟链接。只创建末级，复用同一写入器。
 * report 可为 NULL；否则写入线程在锁外报告 ready(0) 和/或首次失败
 * (固定阶段名、非零错误码)，不含路径。同步拒绝或线程创建失败不回调。
 */
typedef void (*DYYYPreviewPathStoreReport)(const char *stage, int error);
bool DYYYPreviewPathStoreStartInHome(const char *home, const char *process_name,
                               DYYYPreviewPathStoreReport report);

/* 无磁盘操作、无分配、无等待/自旋：锁忙或队列满直接返回 false。
 * line 必须可读 length 字节；长度 1..12288，不含 NUL/CR/LF。
 * 核心追加一个 LF；只校验记录边界，不解析 JSON 或校验 UTF-8。
 * true 表示已排队，不等于已落盘；启动期间也允许排队。
 */
bool DYYYPreviewPathStoreEnqueue(const char *line, size_t length);
uint64_t DYYYPreviewPathStoreDropped(void);
bool DYYYPreviewPathStoreReady(void);
int DYYYPreviewPathStoreLastError(void);
uint64_t DYYYPreviewPathStoreWritten(void);
/* 各字段独立原子快照，运行中不承诺字段间瞬时一致。 */
DYYYPreviewPathStoreStats DYYYPreviewPathStoreGetStats(void);

#ifdef DYYY_PP_TRACE_TESTING
/* 仅宿主测试：停止接收、排空/计数、join；不得在生产 UI 路径调用。
 * 普通文件系统的阻塞系统调用不具备可移植的硬实时超时保证。
 */
void DYYYPreviewPathStoreStopForTests(void);
void DYYYPreviewPathStoreTestPauseWriter(bool paused);
uint64_t DYYYPreviewPathStoreTestWaits(void);
/* 测试持有队列锁时 Enqueue 必须立即拒绝。 */
void DYYYPreviewPathStoreTestLockQueue(bool locked);
/* 必须在 Start 前配置；用于执行真实写入路径的短写/EINTR/错误测试。 */
bool DYYYPreviewPathStoreTestConfigureIO(size_t chunk, unsigned interruptions,
                                  int failure_after, bool zero_write);
#endif

#ifdef __cplusplus
}
#endif
#endif
