/**
 * Dugnad support library
 * Copyright (C) 2024 Eric B Munson
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.
 */

#ifndef DUGNAD_H_
#define DUGNAD_H_

#include <stdint.h>
#include <sys/uio.h>

typedef enum {
	DUGNAD_READ,	/* Requesting a read of the fd */
	DUGNAD_WRITE,	/* Requesting a write of the fd */
	DUGNAD_ACCEPT,	/* Requesting an accept4 on the fd (will imply SOCK_NONBLOCK) */
	DUGNAD_VEC,		/* Give the struct iovec array at buf with len items to the kernel */
	DUGNAD_CLOSE,	/* Requesting the close of the fd */
	NR_ACTIONS
} dugnad_action_t;

struct dugnad_event {
	int32_t		fd;
	int32_t		result;
	void		*buf;
	uint64_t	len;
	void		(*work_fn)(struct dugnad_event *arg);
	union {
		dugnad_action_t	type;
		uint64_t	pad;
	};
} __attribute__((packed));

#define DUGNAD_MASK             (O_CLOEXEC)

typedef unsigned __poll_t;

/*
 * Returns the number of online CPUs — equal to the number of worker threads
 * that dugnad_init() will spawn.
 */
int dugnad_nr_workers(void);

/*
 * Spawn one worker thread per online CPU, each pinned to its CPU.
 * Internally calls dugnad_worker_setup(bufs, buf_sz) per worker, then
 * invokes setup_fn (if non-NULL) so each worker can register its initial
 * events (add_accept, add_read, etc.).  Blocks until every worker has
 * completed setup_fn.  Workers then wait for dugnad_workers_go().
 *
 * loop_fn (may be NULL) is called from each worker between event batches.
 *
 * Returns 0 on success, -errno on failure.
 */
int dugnad_init(size_t batch_sz, size_t buf_sz,
		void (*setup_fn)(int worker_id, int nr_workers),
		void (*loop_fn)(void));

/*
 * Release all workers into the event loop.  Must be called after
 * dugnad_init() returns.  The window between dugnad_init() and
 * dugnad_workers_go() is the correct place for the main thread to
 * perform any final setup (e.g. printing a "server ready" message).
 */
void dugnad_workers_go(void);

/*
 * Returns the 0-indexed worker ID of the calling thread.
 * Returns -1 if called from outside a libdugnad worker thread.
 */
int dugnad_worker_id(void);

/*
 * Return a buffer to the per-worker pool so it can be recycled.  Safe to
 * call with a buffer allocated by the caller (e.g. when the pool ran dry
 * and a new buffer was malloc'd to replenish it).
 */
void return_buffer(void *buf, size_t len);

/*
 * Size of each buffer in the per-worker pool (the buf_sz passed to
 * dugnad_init).  Use this when allocating a replacement buffer after
 * receiving -ENOMEM from a read event.
 */
size_t dugnad_buf_sz(void);

/* Safe from setup_fn, loop_fn, and event callbacks: each queues into the
 * calling worker's own batch, submitted on the next event-loop round-trip. */
void add_read(int fd, void (*work_fn)(struct dugnad_event *evt));
void add_accept(int fd, void (*work_fn)(struct dugnad_event *evt));
void add_write(int fd, void *buf, size_t len,
	       void (*work_fn)(struct dugnad_event *evt));
void add_close(int fd);

/*
 * Optional. When set, each worker hands its whole completion batch to
 * batch_fn instead of calling the events' work_fn one by one. The
 * application then owns dispatch: it must call work_fn for every event
 * that has one (a failed DUGNAD_CLOSE comes back with work_fn == NULL) and
 * must do so before returning, since the batch array is reused for the
 * next dugnad_submit. Gives the application one look at the batch before
 * any work starts (e.g. to prefetch across it). Call before dugnad_init.
 */
void dugnad_set_batch_fn(void (*batch_fn)(struct dugnad_event *evts, int n));

#endif
