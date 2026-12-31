	.bss
	.p2align 3
	.globl rt_marking
rt_marking:
	.zero 8
rt_cycle_active:
	.zero 8
rt_cycle_id:
	.zero 8
rt_cycle_asked:
	.zero 8
rt_black_words:
	.zero 8
rt_gc_trigger:
	.zero 8
rt_shaded_words:
	.zero 8
rt_reclaim_limit:
	.zero 8
rt_mark_threads:
	.zero 8
rt_sweeping:
	.zero 8
rt_mark_open:
	.zero 8
rt_mark_round:
	.zero 8
rt_mark_nanos:
	.zero 8
rt_verifying:
	.zero 8

	.text
	.globl rt_shade_slot
rt_shade_slot:
	mov rax, [rax]
rt_shade:
	cmp rax, [rip+rt_heap_start]
	jbe 9f
	push rcx
	push rdx
	cmp rax, [rip+rt_heap_bump]
	jb 1f
	mov rcx, rax
	sub rcx, [rip+rt_region_start]
	shr rcx, REGION_BITS
	jnz 8f
	jmp 2f
1:
	lea rcx, [rax-8]
	sub rcx, [rip+rt_heap_start]
	shr rcx, 3
	mov rdx, rcx
	shr rdx, 6
	push rdi
	mov rdi, [rip+rt_mark_bits]
	mov rdx, [rdi+8*rdx]
	pop rdi
	bt rdx, rcx
	jc 8f
2:
	TLS_GET rcx, TLS_M
	mov rdx, [rcx+M_SHADE_COUNT]
	mov [rcx+8*rdx+M_SHADE], rax
	inc rdx
	mov [rcx+M_SHADE_COUNT], rdx
	cmp rdx, SHADE_MAX
	jb 8f
	call rt_shade_flush
8:
	pop rdx
	pop rcx
9:
	ret

rt_shade_flush:
	SAVE_ALL
	TLS_GET rbx, TLS_M
	sub rsp, 64
	mov rbp, rsp
	mov qword ptr [rbp+W_LIVE], 0
	lea r15, [rbx+M_SHADE]
	xor r12d, r12d
	mov r13, [rbx+M_SHADE_COUNT]
1:
	cmp r12, r13
	jae 2f
	mov rdi, [rbx+8*r12+M_SHADE]
	inc r12
	MARK_CANDIDATE 0
	jmp 1b
2:
	mov rax, [rbp+W_LIVE]
	lock add qword ptr [rip+rt_shaded_words], rax
	mov qword ptr [rbx+M_SHADE_COUNT], 0
	lea rsi, [rbx+M_SHADE]
	sub r15, rsi
	jz 5f
3:
	call rt_gcw_lock_acquire
	mov rdx, [rip+rt_gcw_count]
	mov rdi, [rip+rt_gcw_pool]
	lea rdi, [rdi+8*rdx]
	lea rcx, [rdi+r15]
	cmp rcx, [rip+rt_gcw_pool_commit]
	ja 4f
	mov rcx, r15
	rep movsb
	shr r15, 3
	add [rip+rt_gcw_count], r15
	mov qword ptr [rip+rt_gcw_lock], 0
	jmp 5f
4:
	mov qword ptr [rip+rt_gcw_lock], 0
	pause
	jmp 3b
5:
	add rsp, 64
	RESTORE_ALL
	ret

rt_shade_drain:
	push rbx
	push r12
	xor ebx, ebx
1:
	cmp rbx, [rip+rt_nm]
	jae 2f
	lea rax, [rip+rt_allm]
	mov r12, [rax+8*rbx]
	inc rbx
	lea rdi, [r12+M_SHADE]
	mov rsi, [r12+M_SHADE_COUNT]
	lea rsi, [rdi+8*rsi]
	mov qword ptr [r12+M_SHADE_COUNT], 0
	call rt_scan_range
	jmp 1b
2:
	pop r12
	pop rbx
	ret

rt_memmove_marking:
	cmp rdx, 8
	jb rt_memmove_raw
	cmp rdi, [rip+rt_heap_start]
	jbe rt_memmove_raw
	cmp rdi, [rip+rt_heap_bump]
	jae rt_memmove_raw
	push rdi
	push rsi
	push rdx
	call rt_find
	test rax, rax
	jz 2f
	test byte ptr [rax], 4
	jnz 2f
	mov rdx, [rsp]
	mov rdi, [rsp+16]
	lea rsi, [rdi+rdx]
	and rsi, -8
	add rdi, 7
	and rdi, -8
1:
	cmp rdi, rsi
	jae 2f
	mov rax, [rdi]
	add rdi, 8
	call rt_shade
	jmp 1b
2:
	pop rdx
	pop rsi
	pop rdi
	jmp rt_memmove_raw

rt_blacken:
	cmp rdi, rsi
	jae 9f
	mov r8, [rip+rt_heap_start]
	sub rdi, r8
	sub rsi, r8
	shr rdi, 3
	shr rsi, 3
	mov rax, rsi
	sub rax, rdi
	add [rip+rt_black_words], rax
	dec rsi
	mov r8, [rip+rt_bitmap]
	mov r9, [rip+rt_mark_bits]
1:
	mov rdx, rdi
	shr rdx, 6
	mov rax, -1
	mov ecx, edi
	shl rax, cl
	mov rcx, rsi
	shr rcx, 6
	cmp rcx, rdx
	jne 2f
	mov ecx, esi
	not ecx
	and ecx, 63
	mov r10, -1
	shr r10, cl
	and rax, r10
2:
	and rax, [r8+8*rdx]
	jz 3f
	lock or [r9+8*rdx], rax
3:
	lea rdi, [rdx+1]
	shl rdi, 6
	cmp rdi, rsi
	jbe 1b
9:
	ret

rt_blacken_buffer:
	cmp dword ptr [rip+rt_marking], 0
	je 1f
	push rdi
	push rsi
	mov rsi, rdi
	mov rdi, [rbx+M_ALLOC_START]
	call rt_blacken
	pop rsi
	pop rdi
1:
	ret

rt_gc_scheduled:
	cmp qword ptr [rip+rt_cycle_active], 0
	jne 1f
	call rt_marks_alongside
	test eax, eax
	jz rt_gc
	call rt_cycle_ask
1:
	mov rax, [rip+rt_gc_threshold]
	TLS_GET rcx, TLS_G
	cmp qword ptr [rcx+G_LOCKEDM], 0
	je 2f
	add rax, rax
2:
	cmp [rip+rt_alloc_since], rax
	jae rt_cycle_wait
	ret

rt_marks_alongside:
	mov eax, 1
	cmp byte ptr [rip+rt_gc_mode], GC_VERIFY
	je 2f
	cmp byte ptr [rip+rt_gc_mode], 0
	jne 1f
	cmp qword ptr [rip+rt_ncpu], 1
	jbe 1f
	cmp qword ptr [rip+rt_live_words], PAR_MIN
	jae 2f
1:
	xor eax, eax
2:
	ret

rt_set_trigger:
	mov rdx, [rip+rt_gc_threshold]
	call rt_marks_alongside
	test eax, eax
	jz 1f
	mov rax, [rip+rt_black_words]
	mov rcx, rax
	shr rcx, 2
	add rax, rcx
	mov rcx, rdx
	shr rcx, 3
	cmp rax, rcx
	cmovb rax, rcx
	mov rcx, rdx
	shr rcx, 1
	cmp rax, rcx
	cmova rax, rcx
	sub rdx, rax
1:
	mov [rip+rt_gc_trigger], rdx
	ret

rt_gc_alone:
	cmp qword ptr [rip+rt_cycle_active], 0
	je rt_gc
	call rt_cycle_wait
	jmp rt_gc_alone

rt_cycle_ask:
	mov qword ptr [rip+rt_cycle_active], 1
	cmp qword ptr [rip+rt_mark_threads], 0
	jne 1f
	call rt_mark_threads_start
1:
	lock inc dword ptr [rip+rt_cycle_asked]
	lea rdi, [rip+rt_cycle_asked]
	mov esi, 1
	jmp rt_futex_wake

rt_mark_threads_start:
	push rbx
	push r12
	push r13
	mov r13, [rip+rt_ncpu]
	shr r13, 2
	mov eax, 1
	cmp r13, rax
	cmovb r13, rax
	mov eax, MARK_THREADS_MAX
	cmp r13, rax
	cmova r13, rax
	mov [rip+rt_mark_threads], r13
1:
	mov esi, M_SIZE
	call rt_mmap_stack
	mov rbx, rax
	mov qword ptr [rbx+M_STATE], IDLE
	mov [rbx+M_ROLE], r13
	OS_M_PREPARE
	call rt_tcb_init
	call rt_os_m_start
	dec r13
	jnz 1b
	pop r13
	pop r12
	pop rbx
	ret

rt_m_begin:
	cmp qword ptr [rbx+M_ROLE], 0
	je rt_schedule
	xor r12d, r12d
	cmp qword ptr [rbx+M_ROLE], 1
	jne rt_marker

rt_collector:
	lea rdi, [rip+rt_cycle_asked]
	call rt_await_change
	call rt_cycle
	jmp rt_collector

rt_marker:
	lea rdi, [rip+rt_mark_round]
	call rt_await_change
	call rt_round_join
	jmp rt_marker

rt_round_join:
	push r12
	lock inc qword ptr [rip+rt_gcw_active]
	cmp qword ptr [rip+rt_mark_open], ROUND_MARK
	jb 3f
	ja 4f
1:
	mov rax, [rip+rt_gcw_ticket]
	cmp rax, [rip+rt_gcw_limit]
	jae 3f
	lea rcx, [rax+1]
	lock cmpxchg [rip+rt_gcw_ticket], rcx
	jne 1b
	mov rdi, rax
	call rt_gcw_enter
	call rt_gcw_join_busy
	test eax, eax
	jz 3f
	call rt_mark_loop
	jmp 3f
4:
	call rt_sweep_worker
3:
	lock dec qword ptr [rip+rt_gcw_active]
	pop r12
	ret

rt_round_open:
	mov [rip+rt_mark_open], rdi
	lock inc dword ptr [rip+rt_mark_round]
	lea rdi, [rip+rt_mark_round]
	mov esi, 0x7fffffff
	jmp rt_futex_wake

rt_round_close:
	xor eax, eax
	xchg [rip+rt_mark_open], rax
	jmp rt_gcw_finish

rt_sweep_align:
	mov rdi, [rip+rt_heap_bump]
	mov rcx, [rip+rt_heap_start]
	lea rdx, [rdi+SWEEP_ALIGN+15]
	sub rdx, rcx
	and rdx, -SWEEP_ALIGN
	add rdx, rcx
	cmp rdx, [rip+rt_heap_end]
	ja rt_panic_oom
	HEAP_COMMIT rdx
	mov [rip+rt_heap_bump], rdx
	mov rsi, rdx
	sub rsi, rdi
	shr rsi, 3
	jmp rt_free_chunk

rt_await_change:
	push rdi
1:
	mov rdi, [rsp]
	mov eax, [rdi]
	cmp eax, r12d
	jne 2f
	mov esi, r12d
	call rt_futex_wait
	jmp 1b
2:
	mov r12d, eax
	pop rdi
	ret

rt_cycle_wait:
	SAVE_ALL
	mov r12d, [rip+rt_cycle_id]
	TLS_GET rax, TLS_G
	mov [rax+G_SCANLO], rsp
	TLS_GET rbx, TLS_M
	mov qword ptr [rip+rt_heap_lock], 0
	mov eax, INC
	xchg [rbx+M_STATE], rax
	push rbx
	call rt_round_join
	pop rbx
	lea rdi, [rip+rt_cycle_id]
	call rt_await_change
	mov edi, INC
	call rt_m_running
	RESTORE_ALL
	jmp rt_heap_acquire

rt_mark_again:
	xor eax, eax
	mov [rip+rt_gcw_done], rax
	mov [rip+rt_gcw_idle], rax
	mov qword ptr [rip+rt_gcw_busy], 1
	jmp rt_mark_loop

rt_scan_statics:
	lea rdi, [rip+rt_pins]
	mov rsi, [rip+rt_pin_count]
	lea rsi, [rdi+8*rsi]
	call rt_scan_range
	lea rdi, [rip+rt_cells]
	lea rsi, [rip+rt_cells_end]
	jmp rt_scan_range

rt_cycle:
	push rbx
	push r12
	push r13
	push r14
	push r15
	push rbp
	mov rdi, [rip+rt_gcw_pool_commit]
	cmp rdi, [rip+rt_gcw_pool]
	jne 4f
	call rt_gcw_pool_grow
4:
	call rt_heap_acquire
	mov edi, TICK_ENTER
	call rt_gc_stamp
	call rt_world_stop
	mov edi, TICK_STOPPED
	call rt_gc_stamp
	call rt_alloc_retire_all
	call rt_region_hits_clear
	mov rax, [rip+rt_rq_count]
	mov [rip+rt_reclaim_limit], rax
	call rt_gcw_reset
	mov qword ptr [rip+rt_gcw_limit], MAXW
	xor eax, eax
	mov [rip+rt_black_words], rax
	mov [rip+rt_shaded_words], rax
	xor edi, edi
	call rt_gcw_enter
	call rt_scan_statics
	call rt_gcw_roots
	mov dword ptr [rip+rt_marking], 1
	mov qword ptr [rip+rt_heap_lock], 0
	call rt_world_start
	mov edi, TICK_STARTED
	call rt_gc_stamp
	mov edi, ROUND_MARK
	call rt_round_open
	call rt_mark_loop
	call rt_round_close
1:
	cmp qword ptr [rip+rt_gcw_count], 0
	je 2f
	call rt_mark_again
	jmp 1b
2:
	call rt_heap_acquire
	mov edi, TICK_FINISHING
	call rt_gc_stamp
	call rt_world_stop
	call rt_shade_drain
	call rt_mark_again
	call rt_alloc_retire_all
	mov dword ptr [rip+rt_marking], 0
	call rt_mark_returning
	call rt_gcw_end_mark
	mov rax, [rip+rt_shaded_words]
	add [rip+rt_live_words], rax
	cmp byte ptr [rip+rt_gc_mode], GC_VERIFY
	jne 3f
	call rt_verify
3:
	mov edi, TICK_MARKED
	call rt_gc_stamp
	lea rax, [rip+rt_gc_ticks]
	mov rcx, [rax+8*TICK_FINISHING]
	sub rcx, [rax+8*TICK_STARTED]
	mov [rip+rt_mark_nanos], rcx
	call rt_region_reclaim
	call rt_region_pending_queue
	call rt_sweep_align
	call rt_sweep_prepare
	mov qword ptr [rip+rt_sweeping], 1
	mov qword ptr [rip+rt_heap_lock], 0
	call rt_world_start
	mov edi, TICK_RESUMED
	call rt_gc_stamp
	mov edi, ROUND_SWEEP
	call rt_round_open
	call rt_sweep_worker
	call rt_round_close
	call rt_heap_acquire
	call rt_sweep_combine
	mov qword ptr [rip+rt_sweeping], 0
	mov edi, TICK_SWEPT
	call rt_gc_stamp
	call rt_gc_report
	mov qword ptr [rip+rt_mark_nanos], 0
	mov qword ptr [rip+rt_cycle_active], 0
	lock inc dword ptr [rip+rt_cycle_id]
	mov qword ptr [rip+rt_heap_lock], 0
	lea rdi, [rip+rt_cycle_id]
	mov esi, 0x7fffffff
	call rt_futex_wake
	pop rbp
	pop r15
	pop r14
	pop r13
	pop r12
	pop rbx
	ret

rt_verify:
	push rbx
	push r12
	push r13
	push r14
	mov qword ptr [rip+rt_verifying], 1
	mov qword ptr [rip+rt_gcw_gindex], 0
	call rt_gcw_roots
	mov qword ptr [rip+rt_verifying], 0
	xor ebx, ebx
1:
	mov rax, rbx
	shl rax, 9
	add rax, [rip+rt_heap_start]
	cmp rax, [rip+rt_heap_bump]
	jae 5f
	mov rax, [rip+rt_bitmap]
	mov r12, [rax+8*rbx]
	mov rax, [rip+rt_mark_bits]
	and r12, [rax+8*rbx]
2:
	test r12, r12
	jz 4f
	bsf rcx, r12
	btr r12, rcx
	mov rax, rbx
	shl rax, 6
	add rax, rcx
	mov r13, [rip+rt_heap_start]
	lea r13, [r13+8*rax]
	mov r14, [r13]
	test r14, 6
	jnz 2b
	shr r14, 3
	lea r14, [r13+8*r14]
3:
	add r13, 8
	cmp r13, r14
	jae 2b
	mov rdi, [r13]
	call rt_verify_marked
	jmp 3b
4:
	inc rbx
	jmp 1b
5:
	pop r14
	pop r13
	pop r12
	pop rbx
	ret

rt_verify_marked:
	cmp rdi, [rip+rt_heap_bump]
	jae 1f
	call rt_find
	test rax, rax
	jz 1f
	cmp rax, rdi
	je 1f
	test byte ptr [rax], 2
	jnz 1f
	sub rax, [rip+rt_heap_start]
	shr rax, 3
	mov rcx, rax
	shr rcx, 6
	mov rdx, [rip+rt_mark_bits]
	mov rdx, [rdx+8*rcx]
	bt rdx, rax
	jnc 2f
1:
	ret
2:
	lea rdi, [rip+rt_msg_unmarked]
	jmp rt_panic
