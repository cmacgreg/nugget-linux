// SPDX-License-Identifier: GPL-2.0
/*
 * Mac Plus floppy loader, stage 2.
 *
 * Loaded by the boot blocks to STAGE2_ADDR. Reads the compressed image with
 * the ROM's .Sony driver (drawing a progress bar): the first part from the
 * boot disk and, if it didn't fit, the rest from a disk 2 (found in another
 * drive, or asked for after ejecting disk 1). Then it takes over the
 * machine: interrupts off, own stack, decompress to KERNEL_ADDR with the
 * kernel's own zlib, jump.
 *
 * The image is two gzip streams, the kernel then its ROMfs, followed by
 * their total size (4 bytes, big endian). A two-disk set has one disk 1
 * (stage 2 and the start of the kernel) and any of several disk 2s, each
 * with the rest of the kernel and a ROMfs of its own (networking, desktop):
 * which disk 2 you insert picks the system. Disk 2's header gives its length.
 *
 * MAC68030 (built with -DMAC68030): a 68030 with Mac OS's MMU on and the mainline
 * CONFIG_MAC kernel. The image is the kernel (from 0x1000 to the end of its
 * last section, the BSS in it as zeros: on m68k init comes after the BSS)
 * and a cpio of the root, each a gzip stream, then three numbers (build.sh).
 * We unpack the kernel; the root is its initrd as it is. Before taking over,
 * stage 2 asks Mac OS what the machine is (Gestalt, the main screen's
 * GDevice, low memory) for the bootinfo the kernel reads at _end; then it
 * turns the MMU and the data cache off and runs on physical addresses,
 * which Mac OS's 24-bit tables map one to one below 16 MB.
 */
#include "layout.h"

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;

/* ---- what lib/decompress_inflate.c needs in pre-boot mode ---- */
#define STATIC static
#define PREBOOT
#define INIT
#include <linux/types.h>
#include <linux/stddef.h>
static unsigned long free_mem_ptr = HEAP_ADDR;
static unsigned long free_mem_end_ptr = HEAP_END;
#include "../src/linux/lib/decompress_inflate.c"

void *memcpy(void *d, const void *s, unsigned long n)
{
	u8 *dp = d;
	const u8 *sp = s;

	/* 68000: longs only need even addresses; 4x faster for big copies */
	if (!(((unsigned long)dp | (unsigned long)sp) & 1)) {
		u32 *dl = (u32 *)dp;
		const u32 *sl = (const u32 *)sp;

		for (; n >= 16; n -= 16) {
			*dl++ = *sl++; *dl++ = *sl++;
			*dl++ = *sl++; *dl++ = *sl++;
		}
		dp = (u8 *)dl;
		sp = (const u8 *)sl;
	}
	while (n--)
		*dp++ = *sp++;
	return d;
}

void *memset(void *d, int c, unsigned long n)
{
	u8 *dp = d;

	while (n--)
		*dp++ = c;
	return d;
}

/* ---- header: magic + info filled in by boot.S, then the entry point ---- */
struct s2_header {
	char magic[16];
	u32 payload_off;	/* boot.S */
	u32 payload_len;	/* boot.S: stage 2 + part 1 */
	u16 drive;		/* boot.S */
	u16 pad;
	u32 part2_off;		/* mkfloppy.py: disk 2 header offset */
	u32 part2_len;		/* mkfloppy.py: the longest disk 2 part, 0 for one disk */
	u32 build_id;		/* mkfloppy.py */
	u32 pad2[2];
};

struct d2_header {
	char magic[16];
	u32 build_id;
	u32 len;		/* compressed bytes on this disk 2 */
	char kind[16];		/* "NETWORKING", "DESKTOP": for messages */
};

_Static_assert(__builtin_offsetof(struct s2_header, part2_off) == S2_PART2_OFF, "layout");
_Static_assert(__builtin_offsetof(struct s2_header, build_id) == S2_BUILD_ID, "layout");
_Static_assert(sizeof(struct s2_header) == S2_ENTRY, "layout");

__attribute__((section(".header"), used))
struct s2_header s2_header = { .magic = "MacPlusLinuxBoot" };

void stage2_main(void);

#define S2_STR_(x)	#x
#define S2_STR(x)	S2_STR_(x)

/*
 * MAC68030: the PowerBook 170's ROM boots with the stack at half of RAM (A7 about 0x200700,
 * 0x300700, 0x400700 at 4, 6 and 8 MB, read in MAME), which at 6 MB (or
 * with a big enough image at 4 MB) is where the compressed data goes:
 * the first read over it crashes Mac OS. So run on our own stack from
 * the start (stage 2 never returns to the boot blocks); Mac OS's
 * interrupts use it too until take_over.
 */
__asm__(".section .entry,\"ax\"\n"
	".globl s2_entry\n"
	"s2_entry:\n"
#ifdef MAC68030
	"	move.l	#" S2_STR(STACK_TOP) ",%sp\n"
#endif
	"	jmp	stage2_main\n"
	".text\n");

/* ---- Mac OS ROM services (only before we take over) ---- */
struct ioparam {
	u32 qLink;
	u16 qType;
	u16 ioTrap;
	u32 ioCmdAddr;
	u32 ioCompletion;
	short ioResult;
	u32 ioNamePtr;
	short ioVRefNum;
	short ioRefNum;
	u8 ioVersNum;
	u8 ioPermssn;
	u32 ioMisc;
	u32 ioBuffer;
	u32 ioReqCount;
	u32 ioActCount;
	u16 ioPosMode;
	u32 ioPosOffset;
} __attribute__((packed, aligned(2)));

static short mac_read(struct ioparam *pb)
{
	register struct ioparam *a0 __asm__("a0") = pb;
	register short d0 __asm__("d0");

	__asm__ __volatile__(".short 0xA002"
			     : "=r"(d0), "+r"(a0)
			     :
			     : "d1", "d2", "a1", "memory", "cc");
	return d0;
}

/* Control call: same block as _Read up to ioRefNum, then csCode. */
struct cntrlparam {
	u8 head[24];		/* qLink .. ioVRefNum, as in struct ioparam */
	short ioCRefNum;
	short csCode;
	short csParam[11];
} __attribute__((packed, aligned(2)));

static short mac_control(struct cntrlparam *pb)
{
	register struct cntrlparam *a0 __asm__("a0") = pb;
	register short d0 __asm__("d0");

	__asm__ __volatile__(".short 0xA004"
			     : "=r"(d0), "+r"(a0)
			     :
			     : "d1", "d2", "a1", "memory", "cc");
	return d0;
}

static void eject(short drive)
{
	struct cntrlparam pb;
	u8 *p;

	for (p = (u8 *)&pb; p < (u8 *)(&pb + 1); p++)
		*p = 0;
	*(short *)&pb.head[22] = drive;	/* ioVRefNum */
	pb.ioCRefNum = -5;		/* .Sony */
	pb.csCode = 7;			/* eject */
	mac_control(&pb);
}

#define TICKS	(*(volatile u32 *)0x16A)	/* 60 Hz, from the VBL interrupt */

/* ---- screen (SCREEN_W, SCREEN_H and ROWBYTES are in layout.h) ---- */
#ifdef MAC68030
/* The other 68030 Macs have other screens: screen_info() asks for the size */
static int screen_w = SCREEN_W, screen_h = SCREEN_H, rowbytes = ROWBYTES;
#undef SCREEN_W
#undef SCREEN_H
#undef ROWBYTES
#define SCREEN_W	screen_w
#define SCREEN_H	screen_h
#define ROWBYTES	rowbytes

/* The main screen's PixMap: GDevice.gdPMap (offset 22), a handle */
static u8 *main_pixmap(void)
{
	u8 **main_dev = *(u8 ***)0x8A4;		/* MainDevice: GDHandle */

	return main_dev && *main_dev ? **(u8 ***)(*main_dev + 22) : NULL;
}

/*
 * Where a logical address is with the MMU off, by Mac OS's tables: RAM is
 * mapped one to one, but in 24-bit mode a NuBus card's screen isn't.
 */
static u32 physical(u32 addr)
{
	u32 tc, crp[2], table, hi, lo, dt;
	int shift, bits, i;

	__asm__ __volatile__("pmove	%%tc,%0\n\t"
			     "pmove	%%crp,%1" : "=m"(tc), "=m"(crp));
	dt = crp[0] & 3;
	if (!(tc >> 31) || dt < 2)
		return addr;
	table = crp[1] & ~15UL;
	shift = 32 - (tc >> 16 & 15);		/* the top bits it ignores */
	for (i = 12; i >= 0; i -= 4) {
		bits = tc >> i & 15;
		if (!bits)
			break;
		shift -= bits;
		hi = addr >> shift & ((1UL << bits) - 1);
		if (dt == 3) {			/* 8-byte descriptors */
			lo = ((u32 *)table)[2 * hi + 1];
			hi = ((u32 *)table)[2 * hi];
		} else {
			hi = lo = ((u32 *)table)[hi];
		}
		dt = hi & 3;
		if (dt == 1)			/* a page, maybe a big one */
			return (lo & ~255UL) + (addr & ((1UL << shift) - 1));
		if (dt == 0)
			break;
		table = lo & ~15UL;
	}
	return addr;
}

static void screen_info(void)
{
	u8 *pm = main_pixmap();

	if (!pm)
		return;
	rowbytes = *(u16 *)(pm + 4) & 0x3FFF;
	screen_h = *(s16 *)(pm + 10) - *(s16 *)(pm + 6);
	screen_w = *(s16 *)(pm + 12) - *(s16 *)(pm + 8);
}
#endif
#ifdef MAC68030
static u32 screen_phys;		/* set once Mac OS's MMU is off */
#define SCREEN		((volatile u8 *)(screen_phys ? screen_phys : *(volatile u32 *)0x824))
#else
#define SCREEN		((volatile u8 *)*(volatile u32 *)0x824)	/* ScrnBase */
#endif
#define ICON_X		((SCREEN_W / 2 - 16) / 8)	/* in bytes; Plus: pixel 240 */
#define ICON_Y		(SCREEN_H / 2 - 26)		/* Plus: 145 */
#define BAR_Y		(ICON_Y + 55)
#define BAR_H		12
#define BAR_X0		(ROWBYTES / 8)		/* in bytes; Plus: pixels 64..447 */
#define BAR_X1		(ROWBYTES - BAR_X0)

static void hline_bytes(int y, int x0, int x1, u8 v)
{
	volatile u8 *p = SCREEN + y * ROWBYTES;
	int x;

	for (x = x0; x < x1; x++)
		p[x] = v;
}

static void bar_frame(void)
{
	int y;

	hline_bytes(BAR_Y - 2, BAR_X0 - 1, BAR_X1 + 1, 0xff);
	hline_bytes(BAR_Y + BAR_H + 1, BAR_X0 - 1, BAR_X1 + 1, 0xff);
	for (y = BAR_Y - 1; y <= BAR_Y + BAR_H; y++) {
		hline_bytes(y, BAR_X0 - 1, BAR_X1 + 1, 0x00);
		SCREEN[y * ROWBYTES + BAR_X0 - 1] = 0x01;
		SCREEN[y * ROWBYTES + BAR_X1] = 0x80;
	}
}

/*
 * Our icon over the ROM's Happy Mac, which sits in the 32x32 box at
 * (ICON_X, ICON_Y). The desktop pattern repeats every 2 rows, so the rows
 * 32 above supply the background around the icon's outline.
 */
#include "icon.h"

static void draw_icon(void)
{
	int y, i;

	for (y = 0; y < 32; y++) {
		volatile u8 *dst = SCREEN + (ICON_Y + y) * ROWBYTES + ICON_X;
		volatile u8 *bg = dst - 32 * ROWBYTES;

		for (i = 0; i < 4; i++) {
			u8 d = icon_data[y] >> (24 - 8 * i);
			u8 m = icon_mask[y] >> (24 - 8 * i);

			dst[i] = (bg[i] & ~m) | (d & m);
		}
	}
}

/* Fill the bar to num/den; pattern lets read and decompress look different. */
static void bar_fill(u32 num, u32 den, u8 pattern)
{
	int width = BAR_X1 - BAR_X0;
	int n = den ? (int)((num / 16) * width / (den / 16 ? den / 16 : 1)) : width;
	int y;

	if (n > width)
		n = width;
	for (y = BAR_Y; y < BAR_Y + BAR_H; y++)
		hline_bytes(y, BAR_X0, BAR_X0 + n, (y & 1) ? pattern : 0xff);
}

/* Messages in the kernel's 8x8 font, doubled to 16x16, in a white box. */
#include "../src/linux/lib/fonts/font_8x8.c"

#define MSG_Y	(ICON_Y + 83)

static u16 doubled(u8 b)
{
	u16 r = 0;
	int i;

	for (i = 0; i < 8; i++)
		if (b & (0x80 >> i))
			r |= 0xC000 >> (2 * i);
	return r;
}

static void message(const char *s)
{
	int len = 0, x, y, i;

	while (s[len])
		len++;
	for (y = MSG_Y - 6; y < MSG_Y + 22; y++)
		hline_bytes(y, 2, ROWBYTES - 2, 0x00);
	hline_bytes(MSG_Y - 7, 2, ROWBYTES - 2, 0xff);
	hline_bytes(MSG_Y + 22, 2, ROWBYTES - 2, 0xff);
	x = (ROWBYTES - 2 * len) / 2;
	for (i = 0; i < len; i++, x += 2) {
		const u8 *g = fontdata_8x8.data + 8 * (u8)s[i];

		for (y = 0; y < 8; y++) {
			u16 w = doubled(g[y]);
			volatile u8 *p = SCREEN + (MSG_Y + 2 * y) * ROWBYTES + x;

			p[0] = w >> 8;
			p[1] = w;
			p[ROWBYTES] = w >> 8;
			p[ROWBYTES + 1] = w;
		}
	}
}

static void halt_with(u8 pattern)
{
	hline_bytes(0, 0, ROWBYTES, pattern);
	for (;;)
		;
}

/* Decompressor error: say what it was, in capitals (the message box font). */
static void unpack_error(const char *x)
{
	static char buf[32];
	int i;

	for (i = 0; x[i] && i < 31; i++)
		buf[i] = (x[i] >= 'a' && x[i] <= 'z') ? x[i] - 32 : x[i];
	buf[i] = 0;
	message(buf);
	halt_with(0x55);
}

#ifdef MAC68030
/* ---- what the machine is, for the kernel's bootinfo ---- */
static short gestalt(u32 selector, u32 *response)
{
	register u32 d0 __asm__("d0") = selector;
	register u32 a0 __asm__("a0");

	__asm__ __volatile__(".short 0xA1AD"	/* _Gestalt */
			     : "+r"(d0), "=r"(a0)
			     :
			     : "d1", "d2", "a1", "memory", "cc");
	*response = a0;
	return d0;
}

/*
 * The II, IIx, IIcx and SE/30 have no Gestalt in ROM (it came with System
 * 6.0.4), and an unimplemented trap is a sad Mac.
 */
static bool have_gestalt(void)
{
	register u32 d0 __asm__("d0") = 0xAD;
	register u32 a0 __asm__("a0");
	u32 addr;

	__asm__ __volatile__(".short 0xA346"	/* _GetOSTrapAddress */
			     : "+r"(d0), "=r"(a0)
			     :
			     : "d1", "d2", "a1", "memory", "cc");
	addr = a0;
	d0 = 0x9F;				/* _Unimplemented */
	__asm__ __volatile__(".short 0xA746"	/* _GetToolTrapAddress */
			     : "+r"(d0), "=r"(a0)
			     :
			     : "d1", "d2", "a1", "memory", "cc");
	return addr != a0;
}

/*
 * Which FPU, as Gestalt says it (1: 68881, 2: 68882), by the size of its
 * idle state frame. It has to be right: with the wrong one Linux finds
 * every signal's FPU state invalid, and kills the program.
 */
static u32 fpu_kind(void)
{
	u32 frame[64];		/* (a 68882 busy frame is 0xD8 bytes) */
	register u32 *a0 __asm__("a0") = frame;

	__asm__ __volatile__(".short 0xF280, 0\n\t"	/* fnop */
			     ".short 0xF310\n\t"	/* fsave (a0) */
			     ".short 0xF350"		/* frestore (a0) */
			     : : "a"(a0) : "memory");
	return (frame[0] >> 16 & 0xFF) == 0x18 ? 1 : 2;
}

/* <asm/bootinfo.h>, <asm/bootinfo-mac.h> (uapi) */
#define BI_LAST		0x0000
#define BI_MACHTYPE	0x0001
#define BI_CPUTYPE	0x0002
#define BI_FPUTYPE	0x0003
#define BI_MMUTYPE	0x0004
#define BI_MEMCHUNK	0x0005
#define BI_RAMDISK	0x0006
#define BI_MAC_MODEL	0x8000
#define BI_MAC_VADDR	0x8001
#define BI_MAC_VDEPTH	0x8002
#define BI_MAC_VROW	0x8003
#define BI_MAC_VDIM	0x8004
#define BI_MAC_VLOGICAL	0x8005
#define BI_MAC_SCCBASE	0x8006
#define BI_MAC_MEMSIZE	0x8009
#define BI_MAC_ROMBASE	0x800b
#define MACH_MAC	3
#define CPU_68030	2
#define FPU_68881	1
#define FPU_68882	2
#define MMU_68030	2

static u32 bootinfo[48];	/* records, built here, copied to _end */
static u32 bi_words;

static void bi_rec(u16 tag, u32 a, u32 b, int n)
{
	u16 *h = (u16 *)&bootinfo[bi_words];

	h[0] = tag;
	h[1] = 4 + 4 * n;	/* size, header included */
	bootinfo[bi_words + 1] = a;
	if (n > 1)
		bootinfo[bi_words + 2] = b;
	bi_words += 1 + n;
}

static u32 memtop;		/* RAM is [0, MemTop) */

/*
 * Chicago 12 from the ROM (FONT 12), for the desktop, whose programs can't
 * read the ROM: the MMU. This ROM's resources are a list, seen in the ROM
 * itself: at 0x1A the offset of the first one's offset; in each, at 8 the
 * next's, at 12 its data's, at 16 its type and at 20 its ID. The 256 KB
 * ROMs (the II, IIx, IIcx and SE/30) have a resource map, as the Plus's.
 */
static u32 font_len;

/* FONT 12's offset in a ROM with a resource map at m, or 0 */
static u32 map_font(const u8 *rom, u32 m)
{
	const u8 *map = rom + m + 4;	/* (its offsets count from there) */
	const u8 *tl = map + *(const u16 *)(map + 24), *t, *e;
	int nt = *(const u16 *)tl + 1, i, j;

	for (i = 0; i < nt && i < 64; i++) {
		t = tl + 2 + 8 * i;
		if (*(const u32 *)t != 0x464F4E54)	/* 'FONT' */
			continue;
		for (j = 0; j <= *(const u16 *)(t + 4); j++) {
			e = tl + *(const u16 *)(t + 6) + 12 * j;
			if (*(const u16 *)e == 12)
				return *(const u32 *)(e + 4) & 0xFFFFFF;
		}
	}
	return 0;
}

static void rom_chicago(void)
{
	const u8 *rom = *(const u8 **)0x2AE, *f;	/* ROMBase */
	u32 a = *(const u32 *)(rom + 0x1A);
	int n;

	if (*(const u16 *)(rom + 8) == 0x0178) {	/* the 256 KB ROMs */
		a = a < 0x3F000 && !(a & 1) ? map_font(rom, a) : 0;
		if (a < 0x100 || a > 0x3F000 || (a & 1))
			return;
		goto found;
	}
	for (n = 0; n < 500; n++) {
		if (a < 0x100 || a > 0xFFF00 || (a & 1))
			return;
		if (!n) {
			a = *(const u32 *)(rom + a);
			continue;
		}
		if (*(const u32 *)(rom + a + 16) == 0x464F4E54 &&	/* 'FONT' */
		    *(const u16 *)(rom + a + 20) == 12)
			break;
		a = *(const u32 *)(rom + a + 8);
	}
	if (n == 500)
		return;
	a = *(const u32 *)(rom + a + 12);
	if (a > 0xFFF00 || (a & 1))
		return;
found:
	f = rom + a;
	/* its header, the strike (row words x height), two tables */
	font_len = 26 + *(const u16 *)(f + 24) * 2 * *(const u16 *)(f + 14) +
		   4 * (*(const u16 *)(f + 4) - *(const u16 *)(f + 2) + 3);
	if (font_len > FONT_MAX)
		font_len = 0;
	memcpy((void *)FONT_BUF, f, font_len);
}

static u8 *put_hex(u8 *p, u32 v)
{
	int i;

	for (i = 28; i >= 0; i -= 4)
		*p++ = "0123456789ABCDEF"[v >> i & 15];
	return p;
}

/*
 * After the root, whose stream ends at p, a cpio of one file: /etc/chicago.
 * Returns where it ends. (The kernel unpacks one after the other; a cpio
 * starts at a multiple of 4 from the first.)
 */
static u8 *add_chicago(const u8 *root, u8 *p)
{
	static const u32 field[13] = { 1, 0100644, 0, 0, 1, 0, 0, 0, 0, 0, 0, 12, 0 };
	int i;

	if (!font_len)
		return p;
	while ((p - root) & 3)
		*p++ = 0;
	memcpy(p, "070701", 6);
	p += 6;
	for (i = 0; i < 13; i++)
		p = put_hex(p, i == 6 ? font_len : field[i]);
	memcpy(p, "etc/chicago\0\0", 14);	/* 110 + 14: a multiple of 4 */
	p += 14;
	memcpy(p, (void *)FONT_BUF, font_len);
	return p + font_len;
}

/* While Mac OS still runs: everything the kernel needs to know. */
static void machine_info(void)
{
	u32 mach, proc, fpu, v;
	u32 vaddr = *(volatile u32 *)0x824;	/* ScrnBase */
	u32 vrow = ROWBYTES, vdim = SCREEN_H << 16 | SCREEN_W, vdepth = 1;
	u8 *pm = main_pixmap();

	if (!have_gestalt()) {
		/* What the ROM found: BoxFlag is the machine's Gestalt less 6 */
		mach = *(volatile u8 *)0xCB3 + 6;
		proc = *(volatile u8 *)0x12F + 1;	/* CPUFlag: 3 */
		fpu = fpu_kind();		/* (they all have one) */
	} else if (gestalt(0x6D616368, &mach) || gestalt(0x70726F63, &proc)) {	/* 'mach' 'proc' */
		message("NO GESTALT");
		halt_with(0xF0);
	}
	if (proc != 4) {			/* gestalt68030 */
		message("NEEDS A 68030");
		halt_with(0xF0);
	}
	if (have_gestalt() && gestalt(0x66707520, &fpu))	/* 'fpu ' */
		fpu = 0;
	memtop = *(volatile u32 *)0x108;	/* MemTop */

	if (pm) {
		vaddr = *(u32 *)pm;				/* baseAddr */
		vrow = *(u16 *)(pm + 4) & 0x3FFF;		/* rowBytes */
		v = *(u32 *)(pm + 10);				/* bounds bottom, right */
		vdim = v - *(u32 *)(pm + 6);			/* minus top, left */
		vdepth = *(u16 *)(pm + 32);			/* pixelSize */
	}

	bi_rec(BI_MACHTYPE, MACH_MAC, 0, 1);
	bi_rec(BI_CPUTYPE, CPU_68030, 0, 1);
	bi_rec(BI_FPUTYPE, fpu == 1 ? FPU_68881 : fpu == 2 ? FPU_68882 : 0, 0, 1);
	bi_rec(BI_MMUTYPE, MMU_68030, 0, 1);
	bi_rec(BI_MEMCHUNK, 0, memtop, 2);
	bi_rec(BI_MAC_MODEL, mach, 0, 1);
	bi_rec(BI_MAC_VADDR, physical(vaddr), 0, 1);
	bi_rec(BI_MAC_VDEPTH, vdepth, 0, 1);
	bi_rec(BI_MAC_VROW, vrow, 0, 1);
	bi_rec(BI_MAC_VDIM, vdim, 0, 1);
	bi_rec(BI_MAC_VLOGICAL, vaddr, 0, 1);
	bi_rec(BI_MAC_SCCBASE, *(volatile u32 *)0x1D8, 0, 1);	/* SCCRd */
	bi_rec(BI_MAC_MEMSIZE, memtop >> 20, 0, 1);
	bi_rec(BI_MAC_ROMBASE, *(volatile u32 *)0x2AE, 0, 1);	/* ROMBase */
	/* BI_RAMDISK and BI_LAST are added once the root is unpacked */
}
#endif

/* ---- main ---- */
#define CHUNK	(9 * 1024)	/* 18 sectors: an inner track is 12, outer 8-12 */

static void __attribute__((noreturn)) take_over(u8 *comp, u32 comp_len);

static struct ioparam pb;
static u32 done, total;

static short read_at(short drive, u8 *buf, u32 off, u32 len)
{
	pb.ioVRefNum = drive;
	pb.ioBuffer = (u32)buf;
	pb.ioReqCount = (len + 511) & ~511;	/* .Sony reads whole sectors */
	pb.ioPosOffset = off;
	return mac_read(&pb);
}

/* Read len bytes at off into buf, advancing the progress bar. */
static void read_part(short drive, u8 *buf, u32 off, u32 len)
{
	u32 got = 0;

	while (got < len) {
		u32 n = len - got;

		if (n > CHUNK)
			n = CHUNK;
		if (read_at(drive, buf + got, off + got, n) != 0)
			halt_with(0xF0);
		got += n;
		done += n;
		bar_fill(done, total, 0xAA);
	}
}

static u32 d2_len;		/* from the disk 2 found */
static char d2_msg[40] = "READING DISK 2: ";

static bool is_disk2(short drive, u8 *scratch)
{
	const struct d2_header *h = (const void *)scratch;
	const char *m = D2_MAGIC;
	int i, n;

	if (read_at(drive, scratch, s2_header.part2_off, D2_HDR_SIZE) != 0)
		return false;
	for (i = 0; i < 16; i++)
		if (h->magic[i] != m[i])
			return false;
	if (h->build_id != s2_header.build_id || h->len > s2_header.part2_len)
		return false;
	d2_len = h->len;
	for (n = 16, i = 0; i < 16 && h->kind[i]; i++)
		d2_msg[n++] = h->kind[i];
	d2_msg[n] = 0;
	return true;
}

/*
 * Find disk 2: already in another drive (an external drive, or Mini vMac
 * with both images mounted), or else eject disk 1 and wait for it.
 */
static short find_disk2(u8 *scratch)
{
	short boot = s2_header.drive, d;
	bool asked = false;
	u32 t;

	for (;;) {
		for (d = 1; d <= 8; d++) {
			if (d == boot && !asked)
				continue;
			if (is_disk2(d, scratch))
				return d;
		}
		if (!asked) {
			eject(boot);
			message("INSERT LINUX DISK 2");
			asked = true;
		} else if (read_at(boot, scratch, 0, 512) == 0) {
			/* Something readable but not disk 2 in the boot drive. */
			eject(boot);
			message("WRONG DISK: INSERT DISK 2");
		}
		for (t = TICKS; TICKS - t < 30;)
			;
	}
}

void stage2_main(void)
{
	u32 len1 = s2_header.payload_len - STAGE2_SIZE;
	u32 len2 = 0;
	u8 *comp;
	u8 *p;

	/* Everything below is laid out for 4 MB (MemTop is the Mac OS global). */
	if (*(volatile u32 *)0x108 < 0x400000) {
		message("NEEDS 4 MB OF RAM");
		halt_with(0xF0);
	}

	/*
	 * Compressed data ends by HEAP_ADDR (with room for the longest disk 2;
	 * a shorter one leaves a gap), and the image decompresses up to it.
	 */
	total = len1 + s2_header.part2_len;
	comp = (u8 *)((HEAP_ADDR - total) & ~511UL);
	if ((u32)comp < COMP_FLOOR)
		halt_with(0x0F);

#ifdef MAC68030
	screen_info();
#endif
	draw_icon();
	bar_frame();
	for (p = (u8 *)&pb; p < (u8 *)(&pb + 1); p++)
		*p = 0;
	pb.ioRefNum = -5;		/* .Sony */
	pb.ioPosMode = 1;		/* fsFromStart */

	read_part(s2_header.drive, comp, s2_header.payload_off + STAGE2_SIZE, len1);
	if (s2_header.part2_len) {
		/* Disk 1's last sector may spill into this area; that's fine. */
		short d = find_disk2((u8 *)HEAP_ADDR);

		len2 = d2_len;
		total = len1 + len2;
		message(d2_msg);
		read_part(d, comp + len1, s2_header.part2_off + D2_HDR_SIZE, len2);
	}

#ifdef MAC68030
	machine_info();
	rom_chicago();
#endif
	take_over(comp, total);
}

/*
 * Decompress the gzip streams at in (len bytes) to out, one after another.
 * The output grows up towards the input, which ends at most at HEAP_ADDR:
 * that's fine as long as it never passes what zlib has consumed, which is
 * checked before every 32 KB of output (also our chance to show progress).
 */
#define OUT_STEP	0x8000

static void gunzip_all(const u8 *in, u32 len, u8 *out, u32 out_total)
{
	const u8 *end = in + len;
	u8 *start = out;
	struct z_stream_s s;
	int r;

	s.workspace = malloc(zlib_inflate_workspacesize());
	if (!s.workspace)
		unpack_error("OUT OF MEMORY");
	while (in < end) {
		const u8 *p = in;
		u8 flg;

		if (end - p < 18 || p[0] != 0x1f || p[1] != 0x8b || p[2] != 8)
			unpack_error("NOT GZIP DATA");
		flg = p[3];
		p += 10;
		if (flg & 4)			/* FEXTRA */
			p += 2 + (p[0] | p[1] << 8);
		if (flg & 8)			/* FNAME */
			while (*p++)
				;
		if (flg & 16)			/* FCOMMENT */
			while (*p++)
				;
		if (flg & 2)			/* FHCRC */
			p += 2;
		if (zlib_inflateInit2(&s, -MAX_WBITS) != Z_OK)
			unpack_error("ZLIB INIT");
		s.next_in = p;
		s.avail_in = end - p;
		do {
			u32 room = (u32)s.next_in - (u32)out;

			if ((u32)s.next_in < (u32)out || room == 0)
				halt_with(0xCC);	/* would overrun its input */
			s.next_out = out;
			s.avail_out = room < OUT_STEP ? room : OUT_STEP;
			r = zlib_inflate(&s, Z_NO_FLUSH);
			out = s.next_out;
			bar_fill(out - start, out_total, 0xFF);
		} while (r == Z_OK);
		if (r != Z_STREAM_END)
			unpack_error("BAD COMPRESSED DATA");
		zlib_inflateEnd(&s);
		in = s.next_in + 8;		/* skip the CRC and size */
	}
}

static const u8 *unpack_in;
static u32 unpack_len;

static u32 be32(const u8 *p)
{
	return (u32)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3];
}

#ifndef MAC68030
/* On our own stack (see take_over): unpack the image and start Linux. */
static void __attribute__((__noreturn__, __noinline__, __used__)) unpack_and_start(void)
{
	/* The streams end with their total size, big endian. */
	u32 size = be32(unpack_in + unpack_len - 4);

	if (KERNEL_ADDR + size > (u32)unpack_in + unpack_len)
		halt_with(0xCC);	/* can't fit below its input */
	message("UNPACKING - ABOUT A MINUTE");
	gunzip_all(unpack_in, unpack_len - 4, (u8 *)KERNEL_ADDR, size);
	message("STARTING LINUX");
	__asm__ __volatile__("jmp (%0)" : : "a"(KERNEL_ADDR));
	__builtin_unreachable();
}
#else
static const u32 zero;

static void __attribute__((__noreturn__, __noinline__, __used__)) unpack_and_start(void)
{
	/* After the streams: the length of the kernel's, its _end, its size. */
	const u8 *e = unpack_in + unpack_len - 12;
	const u8 *root = unpack_in + be32(e);
	u32 kernel_end = be32(e + 4), size = be32(e + 8);
	const u8 *end;
	u32 scr = physical(*(volatile u32 *)0x824);	/* ScrnBase */

	/*
	 * Mac OS's MMU off: from here on physical addresses, which its tables
	 * mapped one to one. Data cache off, instruction cache on (stage 2
	 * isn't overwritten; the cache is cleared before the jump).
	 */
	__asm__ __volatile__("pmove	%0,%%tc\n\t"
			     "pmove	%0,%%tt0\n\t"
			     "pmove	%0,%%tt1\n\t"
			     "pflusha\n\t"
			     "movec	%1,%%cacr"
			     : : "m"(zero), "d"(0x0809) : "memory");
	screen_phys = scr;
	message("UNPACKING");
	gunzip_all(unpack_in, root - unpack_in, (u8 *)KERNEL_ADDR, size);
	/*
	 * The root stays where it was read, for the kernel to unpack: with it
	 * unpacked here there were two copies in RAM for a while, and 4 MB
	 * hadn't room. The BSS (head.S doesn't clear it), the bootinfo and
	 * head.S's first page tables must end below it.
	 */
	if (kernel_end + ROOT_GAP > (u32)root)
		halt_with(0xCC);
	memset((u8 *)KERNEL_ADDR + size, 0, kernel_end - KERNEL_ADDR - size);
	/* (over the three numbers and the heap, both done with) */
	end = add_chicago(root, (u8 *)e);
	bi_rec(BI_RAMDISK, (u32)root, end - root, 2);
	bootinfo[bi_words] = BI_LAST << 16;
	memcpy((void *)kernel_end, bootinfo, 4 * (bi_words + 1));
	message("STARTING LINUX");
	/* Caches off and cleared; head.S expects them so */
	__asm__ __volatile__("movec	%0,%%cacr\n\t"
			     "jmp	(%1)"
			     : : "d"(0x0808), "a"(KERNEL_ADDR));
	__builtin_unreachable();
}
#endif

static void __attribute__((noreturn)) take_over(u8 *comp, u32 comp_len)
{
	unpack_in = comp;
	unpack_len = comp_len;

#ifndef MAC68030
	/* Stop the VIA and SCC from interrupting once Linux lowers the mask. */
	*(volatile u8 *)(0xEFE1FE + (14 << 9)) = 0x7f;	/* VIA IER: all off */
	*(volatile u8 *)(0xEFE1FE + (13 << 9)) = 0x7f;	/* VIA IFR: clear */
#endif

	/*
	 * No more Mac OS from here on: its low memory is about to be
	 * overwritten. Switch to our own stack in one go with the call, so
	 * that nothing (such as gunzip_all's locals) lives on the old one.
	 */
	__asm__ __volatile__("move.w #0x2700,%%sr\n\t"
			     "move.l %0,%%sp\n\t"
			     "jmp unpack_and_start" : : "i"(STACK_TOP) : "memory");
	__builtin_unreachable();
}
