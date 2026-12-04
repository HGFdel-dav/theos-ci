/*
 * Copyright (c) 2005-2021 Apple Inc. All rights reserved.
 *
 * @APPLE_OSREFERENCE_LICENSE_HEADER_START@
 *
 * This file contains Original Code and/or Modifications of Original Code
 * as defined in and that are subject to the Apple Public Source License
 * Version 2.0 (the 'License'). You may not use this file except in
 * compliance with the License. The rights granted to you under the License
 * may not be used to create, or enable the creation or redistribution of,
 * unlawful or unlicensed copies of an Apple operating system, or to
 * circumvent, violate, or enable the circumvention or violation of, any
 * terms of an Apple operating system software license agreement.
 *
 * Please obtain a copy of the License at
 * http://www.opensource.apple.com/apsl/ and read it before using this file.
 *
 * The Original Code and all software distributed under the License are
 * distributed on an 'AS IS' basis, WITHOUT WARRANTY OF ANY KIND, EITHER
 * EXPRESS OR IMPLIED, AND APPLE HEREBY DISCLAIMS ALL SUCH WARRANTIES,
 * INCLUDING WITHOUT LIMITATION, ANY WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE, QUIET ENJOYMENT OR NON-INFRINGEMENT.
 * Please see the License for the specific language governing rights and
 * limitations under the License.
 *
 * @APPLE_OSREFERENCE_LICENSE_HEADER_END@
 */

// Project-local subset/adaptation of pinned Darwin21 proc_info.h declarations.
// Only read-only ABI; native SDK comparison assertions are mandatory in tests.
#pragma once
#include <stdint.h>
#include <stddef.h>
typedef struct {
    uint32_t flags,status,xstatus,pid,ppid,uid,gid,ruid,rgid,svuid,svgid,reserved;
    char comm[16],name[32];
    uint32_t nfiles,pgid,pjobc,tdev,tpgid;int32_t nice;
    uint64_t startSeconds,startMicros;
} STMProcBSDInfo;
typedef struct {int32_t descriptor;uint32_t type;} STMProcFDInfo;
typedef struct {uint32_t flags,status;int64_t offset;int32_t type;uint32_t guard;} STMProcFileInfo;
typedef struct {
    uint32_t device;uint16_t mode,links;uint64_t inode;uint32_t uid,gid;
    int64_t atime,atimeNanos,mtime,mtimeNanos,ctime,ctimeNanos,birth,birthNanos;
    int64_t size,blocks;int32_t blockSize;uint32_t flags,generation,rdev;int64_t spare[2];
} STMProcVnodeStat;
typedef struct {STMProcVnodeStat stat;int32_t type,pad;int32_t fsid[2];} STMProcVnode;
typedef struct {STMProcFileInfo file;STMProcVnode vnode;char path[1024];} STMProcVnodeFD;
_Static_assert(sizeof(STMProcBSDInfo)==136,"Darwin21 proc_bsdinfo size");
_Static_assert(offsetof(STMProcBSDInfo,startSeconds)==120,"Darwin21 start identity offset");
_Static_assert(sizeof(STMProcFDInfo)==8,"Darwin21 proc_fdinfo size");
_Static_assert(sizeof(STMProcVnodeFD)==1200,"Darwin21 vnode_fdinfowithpath size");
enum {STM_PID_LIST_FDS=1,STM_PID_BSD_INFO=3,STM_FD_VNODE_PATH=2,STM_FD_TYPE_VNODE=1,STM_MAX_PID_PATH=4096};
#if defined(__APPLE__) && __has_include(<libproc.h>) && __has_include(<sys/proc_info.h>)
#include <libproc.h>
#include <sys/proc_info.h>
_Static_assert(sizeof(STMProcBSDInfo)==sizeof(struct proc_bsdinfo),"SDK process layout mismatch");
_Static_assert(offsetof(STMProcBSDInfo,startSeconds)==offsetof(struct proc_bsdinfo,pbi_start_tvsec),"SDK start identity mismatch");
_Static_assert(sizeof(STMProcFDInfo)==sizeof(struct proc_fdinfo),"SDK fd layout mismatch");
_Static_assert(sizeof(STMProcVnodeFD)==sizeof(struct vnode_fdinfowithpath),"SDK vnode layout mismatch");
_Static_assert(offsetof(STMProcVnodeFD,vnode.stat.device)==offsetof(struct vnode_fdinfowithpath,pvip.vip_vi.vi_stat.vst_dev),"SDK device offset mismatch");
_Static_assert(offsetof(STMProcVnodeFD,vnode.stat.inode)==offsetof(struct vnode_fdinfowithpath,pvip.vip_vi.vi_stat.vst_ino),"SDK inode offset mismatch");
_Static_assert(STM_PID_LIST_FDS==PROC_PIDLISTFDS&&STM_PID_BSD_INFO==PROC_PIDTBSDINFO&&STM_FD_VNODE_PATH==PROC_PIDFDVNODEPATHINFO,"SDK flavor mismatch");
#define ST_PROC_SDK_LAYOUT_VERIFIED 1
#else
#define ST_PROC_SDK_LAYOUT_VERIFIED 0
#endif
