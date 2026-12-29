/* memtest: entry from EMILE (as for Linux/m68k): MMU off, interrupts masked, bootinfo after the image */
	.text
	.globl	_start
_start:	move.w	#0x2700, %sr
	lea	_start(%pc), %a0		/* home: image, bootinfo, state, stack */
	lea	%a0@(HOME), %sp
	move.l	%sp, -(%sp)
	move.l	%a0, -(%sp)
	bsr.l	first				/* first(home, home + HOME) */
1:	bra.s	1b

/* move_to(new, old, fn offset): copy the home, go on in the copy with a new stack: fn(new) */
	.globl	move_to
move_to:
	move.l	4(%sp), %a1
	move.l	8(%sp), %a0
	move.l	12(%sp), %d1
	move.l	%a1, %a2
	move.w	#(HOME / 4 - 1), %d0
1:	move.l	(%a0)+, (%a1)+
	dbf	%d0, 1b
	lea	%a2@(HOME), %sp
	move.l	%a2, -(%sp)
	move.l	#0x0808, %d0			/* clear both caches */
	bsr.s	set_cacr_d0
	move.l	#0x0001, %d0			/* instruction cache on, data cache off */
	bsr.s	set_cacr_d0
	jsr	(%a2, %d1.l)
2:	bra.s	2b

	.globl	set_cacr
set_cacr:
	move.l	4(%sp), %d0
set_cacr_d0:
	movec	%d0, %cacr
	rts
	.globl	set_vbr
set_vbr:
	move.l	4(%sp), %d0
	movec	%d0, %vbr
	rts

/* any exception: exception(frame) */
	.globl	trap_entry
trap_entry:
	move.w	#0x2700, %sr
	move.l	%sp, -(%sp)
	bsr.l	exception
3:	bra.s	3b
