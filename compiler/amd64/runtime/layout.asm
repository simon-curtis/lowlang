	.set TLS_M, -24
	.set TLS_G, -16
	.set TLS_FLAG, -8

	.set M_STATE, 0
	.set M_CURG, 8
	.set M_G0TOP, 16
	.set M_G0SP, 24
	.set M_LOCKS, 32
	.set M_PARK, 40
	.set M_QLOCK, 48
	.set M_QHEAD, 56
	.set M_QTAIL, 64
	.set M_TICK, 72
	.set M_LASTTICK, 80
	.set M_NEXT, 88
	.set M_FLAG, 96
	.set M_OSBASE, 104
	.set M_OSLIMIT, 112
	.set M_OSDEALLOC, 120
	.set M_RUNNEXT, 128
	.set M_SPINNING, 136
	.set M_ALLOC_CUR, 144
	.set M_ALLOC_END, 152
	.set M_ALLOC_LO, 160
	.set M_ALLOC_HI, 168
	.set M_ALLOC_SUMMARY, 176
	.set M_FAIR, 184
	.set M_RNSEQ, 192
	.set M_LASTWAKE, 200
	.set M_WAKETICK, 208
	.set M_SLOWS, 216
	.set M_REFILLS, 224
	.set M_ALLOC_HELD, 232
	.set M_KEEP_FIRST, 240
	.set M_KEEP_NEXT, 248
	.set M_GCSEQ, 2400
	.set M_RETURNING, 2408
	.set M_IDLESPIN, 2416
	.set M_RACE, 2424
	.set M_MEMO, 2432
	.set UNSTOPPED_BYTES, 262144
	.set TRIM_STEP, 2097152
	.set SWEEP_ALIGN, 32768
	.set FLAG_YIELD, 1
	.set FLAG_STOP, 2
	.set ROUND_MARK, 1
	.set ROUND_SWEEP, 2
	.set M_SHADE_COUNT, 2440
	.set M_ALLOC_START, 2448
	.set M_ROLE, 2456
	.set M_SHADE, 2464
	.set SHADE_MAX, 203
	.set MARK_THREADS_MAX, 4
	.set MEMO_HIT_SHIFT, 20
	.set MEMO_TRIAL, 4096
	.set MEMO_HITS, 1024
	.set MEMO_SETTLED_SHIFT, 40
	.set RACE_SLOTS, 256
	.set RACE_WRITE, 16
	.set RACE_INTERVAL, 20000
	.set RACE_JITTER, 16383
	.set RACE_STALL, 30000
	.set RACE_STALL_COLD, 300000
	.set RACE_COLD_RUNS, 65536

	.macro RACE_UNLESS_ARMED_RETURN
	.byte 0xe3, 0x02, 0xeb, 0x02, 0x59, 0xc3
	.endm

	.macro RACE_SAVE_FLAGS
	.byte 0x9f, 0x0f, 0x90, 0xc0
	.endm

	.macro RACE_RESTORE_FLAGS
	.byte 0x04, 0x7f, 0x9e
	.endm
	.set ALLOC_SMALL, 1023
	.set ALLOC_BUFFER, 16384
	.set REFILL_MIN, 2048
	.set RELEASE_MIN, 16384
	.set BIN_MIN, 64
	.set BIN_RELEASE, 44
	.set BIN_RELEASE_SPARSE, 32
	.set BIN_CLEAN, 128
	.set BIN_SCAN, 8
	.set PAGE_SHIFT, 12
	.set M_QUEUE, 256
	.set M_TLS, 2304
	.set M_TCB, M_TLS+24
	.set M_SIZE, 4096

	.set LOCK_SPIN_ROUNDS, 4
	.set LOCK_SPIN_TICKS, 8000
	.set LOCK_YIELDS, 1
	.set WAKE_INTERVAL, 100000
	.set IDLE_SPIN_PAUSES, 32
	.set FAIR_INTERVAL, 61
	.set STEAL_ROUNDS, 4
	.set STEAL_DELAY, 2000
	.set GQ_BATCH, 128
	.set SPAWN_LOCAL, 16

	.set CLOCK_MONOTONIC, 1
	.set GC_OFF, 1
	.set GC_STRESS, 2
	.set GC_EVERY, 3
	.set GC_POLL, 4
	.set GC_VERIFY, 5
	.set SITE_SHIFT, 16
	.set SITE_SURE, 16
	.set SITE_YIELD, 1023
	.set TICK_ENTER, 0
	.set TICK_STOPPED, 1
	.set TICK_MARKED, 2
	.set TICK_SWEPT, 3
	.set TICK_RESUMED, 4
	.set TICK_RETURNED, 5
	.set TICK_STARTED, 6
	.set TICK_FINISHING, 7
	.set STRESS_WORDS, 8192
	.set GROWTH_LIMIT, 8388608
	.set MIN_THRESHOLD, 524288

	.set GCW_MARK, 1
	.set GCW_SWEEP, 2
	.set MAXW, 16
	.set W_SHIFT, 31
	.set W_STRIDE, 2147483648
	.set W_LO, 0
	.set W_END, 8
	.set W_COMMIT, 16
	.set W_LIVE, 24
	.set W_BASE, 32
	.set W_FLUSHED, 40
	.set W_RING, 64
	.set W_STACK, 4096
	.set W_GROW, 16777216
	.set W_CREEP, 4194304
	.set POOL_BATCH, 16384
	.set POOL_TAKE, 512
	.set HUNGRY_MIN, 16
	.set GCW_SPIN, 4096
	.set PAR_MIN, 262144
	.set ROOT_BATCH, 8
	.set SWEEP_WORDS, 8192
	.set SWEEP_SHIFT, 13
	.set SWEEP_MAX, 4096
	.set BS_BINS, 0
	.set BS_TAILS, 2048
	.set BS_BITS, 4096
	.set BS_SMALL, 4128
	.set BS_SMALL_TAILS, 4640
	.set BS_SIZE, 5152
	.set D_FIRST, 5152
	.set D_MARKED, 5160
	.set D_TRAIL, 5168
	.set D_SIZE, 5176

	.set RUNNING, 1
	.set IDLE, 2
	.set INC, 3
	.set STOPPED, 4
	.set HELD, 8

	.set G_STATUS, 0
	.set G_SP, 8
	.set G_SCANLO, 16
	.set G_USERSP, 24
	.set G_PC, 32
	.set G_FP, 40
	.set G_HI, 48
	.set G_LO, 56
	.set G_LOCK, 64
	.set G_TOKEN, 72
	.set G_NEXT, 80
	.set G_LOCKEDM, 88
	.set G_CTX, 104
	.set G_LIMIT, 96
	.set G_REGION, 112
	.set G_OSERR, 120
	.set G_ALLOC_WATCH, 128
	.set G_ALLOC_HEAP, 136
	.set G_ALLOC_REGION, 152

	.set REGION_SHIFT, 16
	.set REGION_BITS, 36
	.set REGION_UNITS, 1048576
	.set REGION_FIRST, 0
	.set REGION_NEXT, 4
	.set REGION_LARGE, 32768
	.set REGION_KEEP_FIRST, 32
	.set REGION_KEEP_NEXT, 12
	.set REGION_KEEP_IDLE_NS, 5000000
	.set REGION_ZERO_STEP, 16384
	.set CH_NEXT, 0
	.set CH_CLASS, 8
	.set CH_KIND, 9
	.set CH_USED, 16
	.set CH_DIRTY, 24
	.set CH_SIZE, 32
	.set R_PARENT, 0
	.set R_SCAN_CHUNK, 8
	.set R_SCAN_BUMP, 16
	.set R_SCAN_END, 24
	.set R_NOSCAN_CHUNK, 32
	.set R_NOSCAN_BUMP, 40
	.set R_NOSCAN_END, 48
	.set R_INDEX, 56
	.set R_CHUNKS, 64
	.set R_SHARED, 72
	.set R_STACK_LOW, 80
	.set R_STACK_HIGH, 88
	.set R_SIZE, 96

	.set G_FREE, 0
	.set G_RUNNABLE, 1
	.set G_RUNNING, 2
	.set G_WAITING, 3

	.set GUARD, 4096
	.set STACK, 1048576
	.set G_RECORD, GUARD+STACK
	.set G_MAP, G_RECORD+4096
	.set G0_STACK, 8388608
	.set MAXM, 256
	.set MAXG, 1048576
	.set MAXT, 65536
	.set T_WORDS, 5

	.macro SAVE_ALL
	push rax
	push rbx
	push rcx
	push rdx
	push rsi
	push rdi
	push rbp
	push r8
	push r9
	push r10
	push r11
	push r12
	push r13
	push r14
	push r15
	.endm

	.macro RESTORE_ALL
	pop r15
	pop r14
	pop r13
	pop r12
	pop r11
	pop r10
	pop r9
	pop r8
	pop rbp
	pop rdi
	pop rsi
	pop rdx
	pop rcx
	pop rbx
	pop rax
	.endm

	.macro ENTER_RT
	TLS_GET rax, TLS_G
	mov r11, [rsp]
	mov [rax+G_PC], r11
	lea r11, [rsp+8]
	mov [rax+G_USERSP], r11
	mov [rax+G_FP], rbp
	.endm

	.macro PROGRAM_BOOT
	call rt_cpu_init
	HOT_INIT
	call rt_gc_init
	call rt_sched_init
	lea rdi, [rip+rt_program]
	call rt_spawn_main
	TLS_GET rax, TLS_M
	mov rsp, [rax+M_G0TOP]
	jmp rt_schedule
	.endm

	.macro MSG_BEGIN name
\name:
	.quad 2f-1f
1:
	.endm

	.macro MSG_END
2:
	.endm

