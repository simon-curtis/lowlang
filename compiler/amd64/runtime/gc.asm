	.section .rodata
rt_env_gc:
	.asciz "LOW_GC"
rt_env_gctrace:
	.asciz "LOW_GCTRACE"
rt_trace_head:
	.asciz "gc "
rt_trace_labels:
	.asciz " pause_us="
	.asciz " mark_us="
	.asciz " sweep_us="
	.asciz " live_kb="
	.asciz " heap_kb="
	.asciz " slow_allocs="
	.asciz " refills="
	.asciz " workers="
	.asciz " return_us="

	.bss
	.p2align 3
rt_gc_mode:
	.zero 8
rt_gc_trace:
	.zero 8
rt_gc_sites:
	.zero 4*(1<<SITE_SHIFT)
rt_gc_count:
	.zero 8
rt_gc_ticks:
	.zero 8*8
rt_trace_values:
	.zero 8*9
rt_stat_slow:
	.zero 8
rt_stat_refills:
	.zero 8
	.globl rt_region_start
rt_region_start:
	.zero 8
rt_region_hits:
	.zero 8
rt_region_bump:
	.zero 8
rt_region_list:
	.zero 8
rt_region_count:
	.zero 8
rt_region_list_lock:
	.zero 8
rt_region_links:
	.zero 8
rt_region_owners:
	.zero 8
rt_rq:
	.zero 8
rt_rq_count:
	.zero 8
rt_rp:
	.zero 8
rt_region_pending:
	.zero 8
rt_rp_count:
	.zero 8*21

	.text
rt_gc_env:
	lea rdi, [rip+rt_env_gctrace]
	call rt_env_byte
	test eax, eax
	jz 2f
	cmp eax, 48
	je 2f
	mov byte ptr [rip+rt_gc_trace], 1
2:
	lea rdi, [rip+rt_env_gc]
	call rt_env_byte
	xor ecx, ecx
	cmp eax, 111
	mov edx, GC_OFF
	cmove ecx, edx
	cmp eax, 115
	mov edx, GC_STRESS
	cmove ecx, edx
	cmp eax, 101
	mov edx, GC_EVERY
	cmove ecx, edx
	cmp eax, 118
	mov edx, GC_VERIFY
	cmove ecx, edx
	cmp eax, 112
	mov edx, GC_POLL
	cmove ecx, edx
	mov byte ptr [rip+rt_gc_mode], cl
	ret

rt_gc_set_threshold:
	mov rcx, [rip+rt_gc_survived]
	shr rcx, 3
	add rcx, [rip+rt_gc_survived]
	mov [rip+rt_gc_survived], rax
	cmp rax, rcx
	jbe 4f
	lea rcx, [4*rax]
	cmp rcx, GROWTH_LIMIT
	jbe 5f
	mov ecx, GROWTH_LIMIT
5:
	cmp rax, rcx
	cmovb rax, rcx
4:
	mov ecx, MIN_THRESHOLD
	cmp rax, rcx
	cmovb rax, rcx
	movzx ecx, byte ptr [rip+rt_gc_mode]
	cmp ecx, GC_OFF
	jne 1f
	mov rax, -1
	jmp 2f
1:
	cmp ecx, GC_STRESS
	jne 3f
	mov eax, STRESS_WORDS
	jmp 2f
3:
	cmp ecx, GC_VERIFY
	jne 6f
	mov rax, [rip+rt_live_words]
	shr rax, 2
	add rax, STRESS_WORDS
	jmp 2f
6:
	cmp ecx, GC_EVERY
	jb 2f
	xor eax, eax
2:
	mov [rip+rt_gc_threshold], rax
	jmp rt_set_trigger

rt_gc_stamp:
	cmp byte ptr [rip+rt_gc_trace], 0
	jne 1f
	ret
1:
	push rax
	push rcx
	push rdx
	push rsi
	push rdi
	push r8
	push r9
	push r10
	push r11
	mov edi, CLOCK_MONOTONIC
	call rt_clock_nanos
	mov rdi, [rsp+32]
	lea rcx, [rip+rt_gc_ticks]
	mov [rcx+8*rdi], rax
	pop r11
	pop r10
	pop r9
	pop r8
	pop rdi
	pop rsi
	pop rdx
	pop rcx
	pop rax
	ret

rt_poll_arm:
	TLS_GET rcx, TLS_M
	mov rcx, [rcx+M_FLAG]
	cmp byte ptr [rip+rt_gc_mode], GC_POLL
	sete byte ptr [rcx]
	ret

rt_site_due:
	TLS_GET rax, TLS_G
	mov rdi, [rax+G_PC]
rt_site_due_at:
	imul rdi, rdi, -1640531535
	shl rdi, 32
	shr rdi, 64-SITE_SHIFT
	lea rdx, [rip+rt_gc_sites]
	mov ecx, [rdx+4*rdi]
	inc dword ptr [rdx+4*rdi]
	xor eax, eax
	cmp ecx, SITE_SURE
	jb 1f
	lea edx, [rcx-1]
	test edx, ecx
	jnz 2f
1:
	inc eax
2:
	ret

rt_gc_at_site:
	call rt_site_due_at
	test eax, eax
	jz 1f
	call rt_heap_acquire
	call rt_gc
	mov qword ptr [rip+rt_heap_lock], 0
	mov eax, 1
1:
	ret

rt_gc_for_alloc:
	cmp byte ptr [rip+rt_gc_mode], GC_POLL
	jne rt_gc_scheduled
	cmp qword ptr [rip+rt_alloc_since], MIN_THRESHOLD
	jae rt_gc
	call rt_site_due
	test eax, eax
	jnz rt_gc
	ret

rt_gc_stats_collect:
	xor eax, eax
	xor ecx, ecx
	xor edx, edx
1:
	cmp rcx, [rip+rt_nm]
	jae 2f
	lea rsi, [rip+rt_allm]
	mov rsi, [rsi+8*rcx]
	inc rcx
	add rax, [rsi+M_SLOWS]
	add rdx, [rsi+M_REFILLS]
	mov qword ptr [rsi+M_SLOWS], 0
	mov qword ptr [rsi+M_REFILLS], 0
	jmp 1b
2:
	add rax, [rip+rt_stat_slow]
	add rdx, [rip+rt_stat_refills]
	mov qword ptr [rip+rt_stat_slow], 0
	mov qword ptr [rip+rt_stat_refills], 0
	lea rcx, [rip+rt_trace_values]
	mov [rcx+40], rax
	mov [rcx+48], rdx
	ret

rt_region_init:
	mov rdi, [rip+rt_region_start]
	mov rsi, 68719476736
	call rt_region_decommit
	mov rsi, 8388608
	call rt_mmap_stack
	mov [rip+rt_region_list], rax
	mov rsi, 8388608
	call rt_mmap_stack
	mov [rip+rt_rq], rax
	mov rsi, 16777216
	call rt_mmap_stack
	mov [rip+rt_rp], rax
	mov rsi, 131072
	call rt_mmap_stack
	mov [rip+rt_region_hits], rax
	mov rsi, 16*REGION_UNITS
	call rt_mmap_stack
	mov [rip+rt_region_links], rax
	mov rsi, 8*REGION_UNITS
	call rt_mmap_stack
	mov [rip+rt_region_owners], rax
	ret

rt_region_hits_clear:
	mov rcx, [rip+rt_region_bump]
	test rcx, rcx
	jz 1f
	add rcx, 63
	shr rcx, 6
	mov rdi, [rip+rt_region_hits]
	xor eax, eax
	rep stosq
1:
	ret

rt_region_pool_base:
	mov ecx, 21
	sub ecx, esi
	mov edx, 1
	shl rdx, cl
	mov rax, 2097152
	sub rax, rdx
	mov rdx, [rip+rt_rp]
	lea rdx, [rdx+8*rax]
	ret

rt_region_pool_push:
	call rt_region_pool_base
	lea rcx, [rip+rt_rp_count]
	mov rax, [rcx+8*rsi]
	mov [rdx+8*rax], rdi
	inc rax
	mov [rcx+8*rsi], rax
	ret

rt_region_pool_pop:
	lea rcx, [rip+rt_rp_count]
	cmp qword ptr [rcx+8*rsi], 0
	je 1f
	call rt_region_pool_base
	lea rcx, [rip+rt_rp_count]
	mov rax, [rcx+8*rsi]
	dec rax
	mov [rcx+8*rsi], rax
	mov rax, [rdx+8*rax]
	ret
1:
	mov rax, -1
	ret

rt_region_reclaim:
	push rbx
	push r12
	push r13
	push r14
	xor ebx, ebx
	xor r12d, r12d
	mov r13, [rip+rt_rq]
	mov r14, [rip+rt_region_hits]
1:
	cmp rbx, [rip+rt_rq_count]
	jae 5f
	mov rax, [r13+8*rbx]
	inc rbx
	cmp rbx, [rip+rt_reclaim_limit]
	ja 3f
	mov edi, eax
	mov rsi, rax
	shr rsi, 32
	mov ecx, esi
	mov r8d, 1
	shl r8, cl
	lea r9, [rdi+r8]
	mov r10, rdi
2:
	cmp r10, r9
	jae 4f
	bt qword ptr [r14], r10
	jc 3f
	inc r10
	jmp 2b
3:
	mov [r13+8*r12], rax
	inc r12
	jmp 1b
4:
	call rt_region_pool_push
	jmp 1b
5:
	mov [rip+rt_rq_count], r12
	pop r14
	pop r13
	pop r12
	pop rbx
	ret

rt_region_fill:
	push rax
1:
	cmp r9, r10
	jae 2f
	mov rdi, r9
	xor esi, esi
	call rt_region_pool_push
	inc r9
	jmp 1b
2:
	pop rax
	ret

rt_region_keep_head:
	TLS_GET rcx, TLS_M
	cmp edi, REGION_FIRST
	jne 1f
	lea rcx, [rcx+M_KEEP_FIRST]
	mov edx, REGION_KEEP_FIRST
	ret
1:
	cmp edi, REGION_NEXT
	jne 2f
	lea rcx, [rcx+M_KEEP_NEXT]
	mov edx, REGION_KEEP_NEXT
	ret
2:
	xor ecx, ecx
	ret

rt_region_link:
	mov rax, rdi
	sub rax, [rip+rt_region_start]
	shr rax, REGION_SHIFT
	shl rax, 4
	add rax, [rip+rt_region_links]
	ret

rt_region_unkeep:
	call rt_region_keep_head
	test rcx, rcx
	jz 1f
	mov rax, [rcx]
	test rax, rax
	jz 2f
	push rax
	mov rdi, rax
	call rt_region_link
	mov rdx, [rax]
	mov [rcx], rdx
	pop rax
	ret
1:
	xor eax, eax
2:
	ret

rt_region_keep_idle:
	push r13
	push r14
	push rbp
	lea r13, [rbx+M_KEEP_FIRST]
	mov r14d, REGION_FIRST
	call rt_region_keep_drop
	lea r13, [rbx+M_KEEP_NEXT]
	mov r14d, REGION_NEXT
	call rt_region_keep_drop
	pop rbp
	pop r14
	pop r13
	ret

rt_region_keep_drop:
	mov rbp, [r13]
	test rbp, rbp
	jz 1f
	mov rdi, rbp
	call rt_region_link
	mov rdx, [rax]
	mov [r13], rdx
	mov rdi, rbp
	mov ecx, r14d
	mov esi, 65536
	shl rsi, cl
	call rt_region_decommit
	mov rdi, rbp
	call rt_region_link
	mov [rax+8], r14
	mov rcx, rax
	mov rax, [rip+rt_region_pending]
2:
	mov [rcx], rax
	lock cmpxchg [rip+rt_region_pending], rbp
	jne 2b
	jmp rt_region_keep_drop
1:
	ret

rt_region_pending_queue:
	xor eax, eax
	xchg [rip+rt_region_pending], rax
1:
	test rax, rax
	jz 2f
	mov r8, rax
	mov rdi, r8
	call rt_region_link
	mov r9, [rax]
	mov rsi, [rax+8]
	mov rdi, r8
	call rt_region_queue
	mov rax, r9
	jmp 1b
2:
	ret

rt_region_queue:
	mov rax, rdi
	sub rax, [rip+rt_region_start]
	shr rax, REGION_SHIFT
	shl rsi, 32
	or rax, rsi
	mov rcx, [rip+rt_rq_count]
	mov rdx, [rip+rt_rq]
	mov [rdx+8*rcx], rax
	inc rcx
	mov [rip+rt_rq_count], rcx
	ret

rt_region_chunk:
	push rbx
	push r12
	push r13
	mov ebx, edi
	mov r12d, esi
	call rt_region_unkeep
	test rax, rax
	jnz 5f
	call rt_heap_acquire
	xor r13d, r13d
1:
	mov esi, ebx
	call rt_region_pool_pop
	cmp rax, -1
	jne 3f
	mov r9, [rip+rt_region_bump]
	mov ecx, ebx
	mov edx, 1
	shl rdx, cl
	lea rax, [r9+rdx-1]
	mov r8, rdx
	neg r8
	and rax, r8
	add rdx, rax
	cmp rdx, REGION_UNITS
	ja 2f
	mov [rip+rt_region_bump], rdx
	mov r10, rax
	call rt_region_fill
	jmp 3f
2:
	test r13d, r13d
	jnz 9f
	inc r13d
	call rt_gc_alone
	jmp 1b
9:
	lea rdi, [rip+rt_msg_region_full]
	jmp rt_panic
3:
	mov qword ptr [rip+rt_heap_lock], 0
	shl rax, REGION_SHIFT
	add rax, [rip+rt_region_start]
4:
	mov rdi, rax
	mov ecx, ebx
	mov esi, 65536
	shl rsi, cl
	push rdi
	call rt_region_commit
	pop rax
	mov [rax+CH_DIRTY], rax
5:
	mov byte ptr [rax+CH_CLASS], bl
	mov byte ptr [rax+CH_KIND], r12b
	pop r13
	pop r12
	pop rbx
	ret

rt_region_own:
	movzx ecx, byte ptr [rax+CH_CLASS]
	mov r8d, 1
	shl r8, cl
	mov r9, rax
	sub r9, [rip+rt_region_start]
	shr r9, REGION_SHIFT
	shl r9, 3
	add r9, [rip+rt_region_owners]
1:
	mov [r9], rdx
	add r9, 8
	dec r8
	jnz 1b
	ret

	.macro REGION_OWNER reg, address, outside
	mov \reg, \address
	sub \reg, [rip+rt_region_start]
	mov rax, \reg
	shr rax, REGION_BITS
	jnz \outside
	shr \reg, REGION_SHIFT
	shl \reg, 3
	add \reg, [rip+rt_region_owners]
	mov \reg, [\reg]
	.endm

rt_region_share:
	mov qword ptr [rcx+R_SHARED], 1
	mov rcx, [rcx+R_PARENT]
	test rcx, rcx
	jnz rt_region_share
	ret

rt_region_check:
	REGION_OWNER rcx, rdx, 9f
	test rcx, rcx
	jz 9f
	cmp qword ptr [rcx+R_SHARED], 0
	jne 9f
	REGION_OWNER rsi, rdi, 3f
2:
	cmp rsi, rcx
	je 9f
	test rsi, rsi
	jz rt_region_share
	mov rsi, [rsi+R_PARENT]
	jmp 2b
3:
	cmp rdi, [rcx+R_STACK_LOW]
	jb rt_region_share
	cmp rdi, [rcx+R_STACK_HIGH]
	jae rt_region_share
9:
	ret

rt_region_expose:
	push rdi
	mov rdx, rdi
	xor edi, edi
	call rt_region_check
	pop rdi
	ret

	.globl rt_region_store
rt_region_store:
	xor rcx, rax
	cmp rcx, 1<<REGION_SHIFT
	jae 2f
	ret
2:
	xor rcx, rax
	push rdx
	push rax
	push rcx
	mov rdx, [rip+rt_region_start]
	sub rax, rdx
	sub rcx, rdx
	shr rax, REGION_SHIFT
	shr rcx, REGION_SHIFT
	mov rdx, [rip+rt_region_owners]
	cmp rax, REGION_UNITS
	jae 1f
	mov rcx, [rdx+8*rcx]
	cmp rcx, [rdx+8*rax]
	jne 1f
	add rsp, 16
	pop rdx
	ret
1:
	pop rdx
	pop rax
	push rsi
	push rdi
	mov rdi, rax
	call rt_region_check
	pop rdi
	pop rsi
	pop rdx
	ret

	.globl rt_region_keep
rt_region_keep:
	REGION_OWNER rcx, rsi, 1f
	cmp rcx, rdi
	je rt_region_share
1:
	ret

	.globl rt_region_memmove
rt_region_memmove:
	TLS_GET r9, TLS_G
	test r9, r9
	jz rt_memmove
	cmp qword ptr [rip+rt_region_count], 0
	je rt_memmove
	mov rax, rdi
	or rax, rsi
	or rax, rdx
	test al, 7
	jnz rt_memmove
	mov r9, [r9+G_REGION]
	test r9, r9
	jz 2f
	cmp qword ptr [r9+R_SHARED], 0
	jne rt_memmove
	cmp rdi, [r9+R_STACK_LOW]
	jb 1f
	cmp rdi, [r9+R_STACK_HIGH]
	jb rt_memmove
1:
	REGION_OWNER rcx, rdi, 2f
	cmp rcx, r9
	je rt_memmove
2:
	push rdi
	push rsi
	push rdx
	mov r8, rsi
	lea r9, [rsi+rdx]
3:
	cmp r8, r9
	jae 4f
	mov rdx, [r8]
	call rt_region_check
	add r8, 8
	jmp 3b
4:
	pop rdx
	pop rsi
	pop rdi
	jmp rt_memmove

	.macro REGION_REFILL chunk, bump, limit, kind
	mov rax, [rbx+\chunk]
	test rax, rax
	jz 1f
	mov rcx, [rbx+\bump]
	mov [rax+CH_USED], rcx
	mov edi, REGION_NEXT
	jmp 2f
1:
	mov edi, REGION_FIRST
2:
	mov esi, \kind
	call rt_region_chunk
	mov rdx, rbx
	call rt_region_own
	mov rcx, [rbx+R_CHUNKS]
	mov [rax+CH_NEXT], rcx
	mov [rbx+R_CHUNKS], rax
	mov [rbx+\chunk], rax
	lea rcx, [rax+CH_SIZE]
	mov [rbx+\bump], rcx
	mov [rbx+\limit], rcx
	.endm

rt_region_advance:
	mov r8, [rdi]
	test r8, r8
	jz 9f
	movzx ecx, byte ptr [r8+CH_CLASS]
	mov r9d, 65536
	shl r9, cl
	add r9, r8
	mov rax, [rdi+8]
	add rax, r12
	cmp rax, r9
	ja 9f
	mov rdx, [rdi+16]
	lea rsi, [rdx+REGION_ZERO_STEP]
	cmp rsi, rax
	cmovb rsi, rax
	cmp rsi, r9
	cmova rsi, r9
	mov r10, [r8+CH_DIRTY]
	mov rcx, r10
	cmp rcx, rsi
	cmova rcx, rsi
	sub rcx, rdx
	jbe 1f
	mov r11, rdi
	mov rdi, rdx
	shr rcx, 3
	xor eax, eax
	rep stosq
	mov rdi, r11
1:
	cmp rsi, r10
	cmovae rsi, r9
	mov [rdi+16], rsi
	mov eax, 1
	ret
9:
	xor eax, eax
	ret

rt_region_alloc:
	cmp qword ptr [rax+G_ALLOC_WATCH], 0
	je rt_region_alloc_uncounted
	inc qword ptr [rax+G_ALLOC_REGION]
	add [rax+G_ALLOC_REGION+8], rdi
rt_region_alloc_uncounted:
	mov rcx, [rax+G_REGION]
	lea rdx, [rdi+1]
	shl rdx, 3
rt_region_take:
	test rsi, rsi
	jz 2f
	mov rax, [rcx+R_SCAN_BUMP]
	lea r8, [rax+rdx]
	cmp r8, [rcx+R_SCAN_END]
	ja 3f
	mov [rcx+R_SCAN_BUMP], r8
	mov [rax], rdx
	add rax, 8
	ret
2:
	mov rax, [rcx+R_NOSCAN_BUMP]
	lea r8, [rax+rdx]
	cmp r8, [rcx+R_NOSCAN_END]
	ja 3f
	mov [rcx+R_NOSCAN_BUMP], r8
	or rdx, 4
	mov [rax], rdx
	add rax, 8
	ret
3:
	push rbx
	push r12
	push r13
	mov rbx, rcx
	mov r12, rdx
	mov r13, rsi
	cmp r12, REGION_LARGE
	ja 5f
	test r13, r13
	jz 4f
	lea rdi, [rbx+R_SCAN_CHUNK]
	call rt_region_advance
	test eax, eax
	jnz 8f
	REGION_REFILL R_SCAN_CHUNK, R_SCAN_BUMP, R_SCAN_END, 1
	jmp 8f
4:
	lea rdi, [rbx+R_NOSCAN_CHUNK]
	call rt_region_advance
	test eax, eax
	jnz 8f
	REGION_REFILL R_NOSCAN_CHUNK, R_NOSCAN_BUMP, R_NOSCAN_END, 0
8:
	mov rcx, rbx
	mov rdx, r12
	mov rsi, r13
	pop r13
	pop r12
	pop rbx
	jmp rt_region_take
5:
	xor edi, edi
	lea rax, [r12+CH_SIZE+65535]
	shr rax, REGION_SHIFT
	dec rax
	jz 6f
	bsr rdi, rax
	inc edi
6:
	xor esi, esi
	test r13, r13
	jz 7f
	mov esi, 1
7:
	call rt_region_chunk
	mov rdx, rbx
	call rt_region_own
	mov rcx, [rbx+R_CHUNKS]
	mov [rax+CH_NEXT], rcx
	mov [rbx+R_CHUNKS], rax
	lea rdx, [rax+CH_SIZE]
	lea rcx, [rdx+r12]
	mov [rax+CH_USED], rcx
	mov r8, [rax+CH_DIRTY]
	cmp r8, rcx
	cmova r8, rcx
	sub r8, rdx
	jbe 4f
	mov rdi, rdx
	mov rcx, r8
	shr rcx, 3
	xor eax, eax
	rep stosq
4:
	mov rcx, r12
	test r13, r13
	jnz 9f
	or rcx, 4
9:
	mov [rdx], rcx
	lea rax, [rdx+8]
	pop r13
	pop r12
	pop rbx
	ret

	.globl rt_region_enter
rt_region_enter:
	ENTER_RT
	push rbx
	mov edi, REGION_FIRST
	xor esi, esi
	call rt_region_chunk
	lea rbx, [rax+CH_SIZE]
	mov rdx, rbx
	call rt_region_own
	mov [rbx+R_CHUNKS], rax
	mov [rbx+R_NOSCAN_CHUNK], rax
	lea rcx, [rbx+R_SIZE]
	mov [rbx+R_NOSCAN_BUMP], rcx
	mov [rbx+R_NOSCAN_END], rcx
	xor ecx, ecx
	mov [rax+CH_NEXT], rcx
	mov [rbx+R_SCAN_CHUNK], rcx
	mov [rbx+R_SCAN_BUMP], rcx
	mov [rbx+R_SCAN_END], rcx
	mov [rbx+R_SHARED], rcx
	TLS_GET rax, TLS_G
	mov rcx, [rax+G_LO]
	mov [rbx+R_STACK_LOW], rcx
	mov rcx, [rax+G_FP]
	mov [rbx+R_STACK_HIGH], rcx
	call rt_region_list_acquire
	mov rcx, [rip+rt_region_count]
	mov rdx, [rip+rt_region_list]
	mov [rdx+8*rcx], rbx
	mov [rbx+R_INDEX], rcx
	inc rcx
	mov [rip+rt_region_count], rcx
	mov qword ptr [rip+rt_region_list_lock], 0
	TLS_GET rax, TLS_G
	mov rcx, [rax+G_REGION]
	mov [rbx+R_PARENT], rcx
	mov [rax+G_REGION], rbx
	call rt_alloc_hold
	mov rax, rbx
	pop rbx
	ret

rt_region_list_acquire:
	mov eax, 1
	xchg [rip+rt_region_list_lock], rax
	test rax, rax
	jz 3f
2:
	cmp dword ptr [rip+rt_stop], 0
	je 4f
	call rt_stop_here
4:
	pause
	cmp qword ptr [rip+rt_region_list_lock], 0
	jne 2b
	jmp rt_region_list_acquire
3:
	ret

	.globl rt_region_leave
rt_region_leave:
	TLS_GET rax, TLS_G
	mov rcx, [rdi+R_PARENT]
	mov [rax+G_REGION], rcx
	test rcx, rcx
	jnz 1f
	cmp qword ptr [rax+G_ALLOC_WATCH], 0
	je rt_alloc_unhold
1:
	ret

	.globl rt_region_suspend
rt_region_suspend:
	TLS_GET rcx, TLS_G
	mov rax, [rcx+G_REGION]
	test rax, rax
	jz 1f
	mov qword ptr [rcx+G_REGION], 0
	cmp qword ptr [rcx+G_ALLOC_WATCH], 0
	jne 1f
	push rax
	call rt_alloc_unhold
	pop rax
1:
	ret

	.globl rt_region_resume
rt_region_resume:
	test rdi, rdi
	jz 1f
	TLS_GET rax, TLS_G
	mov [rax+G_REGION], rdi
	jmp rt_alloc_hold
1:
	ret

rt_alloc_hold:
	TLS_GET rcx, TLS_M
	mov rax, [rcx+M_ALLOC_END]
	test rax, rax
	jz 1f
	mov [rcx+M_ALLOC_HELD], rax
	mov qword ptr [rcx+M_ALLOC_END], 0
1:
	ret

rt_alloc_unhold:
	TLS_GET rcx, TLS_M
	mov rax, [rcx+M_ALLOC_HELD]
	test rax, rax
	jz 1f
	mov [rcx+M_ALLOC_END], rax
	mov qword ptr [rcx+M_ALLOC_HELD], 0
1:
	ret

	.globl rt_region_free
rt_region_free:
	ENTER_RT
	push rbx
	push r12
	push r13
	push r14
	mov rbx, rdi
	mov r14, [rbx+R_SHARED]
	call rt_region_list_acquire
	mov rax, [rbx+R_INDEX]
	mov rcx, [rip+rt_region_count]
	dec rcx
	mov [rip+rt_region_count], rcx
	mov rdx, [rip+rt_region_list]
	mov rsi, [rdx+8*rcx]
	mov [rdx+8*rax], rsi
	mov [rsi+R_INDEX], rax
	mov qword ptr [rip+rt_region_list_lock], 0
	mov rax, [rbx+R_SCAN_CHUNK]
	test rax, rax
	jz 1f
	mov rcx, [rbx+R_SCAN_BUMP]
	mov [rax+CH_USED], rcx
1:
	mov rax, [rbx+R_NOSCAN_CHUNK]
	mov rcx, [rbx+R_NOSCAN_BUMP]
	mov [rax+CH_USED], rcx
	mov r12, [rbx+R_CHUNKS]
2:
	test r12, r12
	jz 3f
	mov r13, [r12+CH_NEXT]
	mov rdi, r12
	call rt_region_release
	mov r12, r13
	jmp 2b
3:
	pop r14
	pop r13
	pop r12
	pop rbx
	ret

rt_region_release:
	push rbx
	push r12
	push r13
	mov rbx, rdi
	mov rax, [rbx+CH_USED]
	cmp rax, [rbx+CH_DIRTY]
	jbe 6f
	mov [rbx+CH_DIRTY], rax
6:
	mov rax, rbx
	xor edx, edx
	call rt_region_own
	movzx r12d, byte ptr [rbx+CH_CLASS]
	test r14, r14
	jnz 2f
	mov edi, r12d
	call rt_region_keep_head
	test rcx, rcx
	jz 2f
	mov r13, rcx
	mov r8, [rcx]
	xor r9d, r9d
	test r8, r8
	jz 1f
	mov rdi, r8
	call rt_region_link
	mov r9, [rax+8]
	cmp r9, rdx
	jae 2f
1:
	mov rdi, rbx
	call rt_region_link
	mov [rax], r8
	inc r9
	mov [rax+8], r9
	mov [r13], rbx
	jmp 3f
2:
	mov rdi, rbx
	mov ecx, r12d
	mov esi, 65536
	shl rsi, cl
	call rt_region_decommit
	call rt_heap_acquire
	mov rdi, rbx
	mov esi, r12d
	call rt_region_queue
	mov qword ptr [rip+rt_heap_lock], 0
3:
	pop r13
	pop r12
	pop rbx
	ret

rt_spawn_region:
	test rsi, rsi
	jz rt_spawn_start
	mov rax, rsi
	sub rax, [rip+rt_region_start]
	shr rax, REGION_BITS
	jnz rt_spawn_start
	ENTER_RT
	push rdi
	push rsi
	mov rdi, [rsi-8]
	shr rdi, 3
	dec rdi
	push rdi
	TLS_GET rax, TLS_G
	mov rcx, [rax+G_REGION]
	push rcx
	mov qword ptr [rax+G_REGION], 0
	mov esi, 1
	call rt_alloc_large
	pop r9
	pop rcx
	pop rsi
	pop rdx
	TLS_GET r8, TLS_G
	mov [r8+G_REGION], r9
	mov rdi, rax
	push rdx
	push rax
	lea rdx, [8*rcx]
	call rt_region_memmove
	pop rsi
	pop rdi
	jmp rt_spawn_start

rt_gc_trace_print:
	push rbx
	push r12
	sub rsp, 384
	lea rcx, [rip+rt_gc_ticks]
	lea rdx, [rip+rt_trace_values]
	mov rax, [rcx+8*TICK_RESUMED]
	sub rax, [rcx+8*TICK_ENTER]
	sub rax, [rip+rt_mark_nanos]
	mov [rdx], rax
	mov rax, [rcx+8*TICK_MARKED]
	sub rax, [rcx+8*TICK_STOPPED]
	mov [rdx+8], rax
	mov rax, [rcx+8*TICK_SWEPT]
	sub rax, [rcx+8*TICK_MARKED]
	mov [rdx+16], rax
	mov rax, [rcx+8*TICK_RESUMED]
	mov r8, [rcx+8*TICK_SWEPT]
	cmp rax, r8
	cmovb rax, r8
	mov r8, [rcx+8*TICK_RETURNED]
	sub r8, rax
	mov rax, r8
	mov [rdx+64], rax
	mov ecx, 1000
	xor r8d, r8d
1:
	mov rax, [rdx+8*r8]
	push rdx
	xor edx, edx
	div rcx
	pop rdx
	mov [rdx+8*r8], rax
	inc r8d
	cmp r8d, 3
	jb 1b
	mov rax, [rdx+64]
	push rdx
	xor edx, edx
	div rcx
	pop rdx
	mov [rdx+64], rax
	mov rax, [rip+rt_live_words]
	shl rax, 3
	shr rax, 10
	mov [rdx+24], rax
	mov rax, [rip+rt_heap_bump]
	sub rax, [rip+rt_heap_start]
	shr rax, 10
	mov [rdx+32], rax
	mov rax, [rip+rt_gcw_joined]
	mov [rdx+56], rax
	mov rdi, rsp
	lea rsi, [rip+rt_trace_head]
	call rt_append_str
	mov rsi, [rip+rt_gc_count]
	call rt_append_u64
	lea rbx, [rip+rt_trace_labels]
	lea r12, [rip+rt_trace_values]
	xor ecx, ecx
2:
	push rcx
	mov rsi, rbx
	call rt_append_str
	mov rbx, rsi
	mov rsi, [r12]
	add r12, 8
	call rt_append_u64
	pop rcx
	inc ecx
	cmp ecx, 9
	jb 2b
	mov byte ptr [rdi], 10
	inc rdi
	mov rdx, rdi
	mov rsi, rsp
	sub rdx, rsi
	mov edi, 2
	call rt_write
	add rsp, 384
	pop r12
	pop rbx
	ret

rt_append_str:
1:
	mov al, [rsi]
	inc rsi
	test al, al
	jz 2f
	mov [rdi], al
	inc rdi
	jmp 1b
2:
	ret

rt_append_u64:
	sub rsp, 24
	lea r8, [rsp+24]
	mov rax, rsi
	mov ecx, 10
1:
	xor edx, edx
	div rcx
	add dl, 48
	dec r8
	mov [r8], dl
	test rax, rax
	jnz 1b
2:
	lea rax, [rsp+24]
	cmp r8, rax
	jae 3f
	mov dl, [r8]
	mov [rdi], dl
	inc rdi
	inc r8
	jmp 2b
3:
	add rsp, 24
	ret
