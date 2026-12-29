/*
 * memtest - a RAM test for 68030 Macs, started like a Linux kernel by EMILE ("kernel" in
 * emile.conf) or by the floppy's loader (floppy.sh). It runs with the MMU, the data cache and the interrupts off, until the reset
 * button. Part 1 tests all RAM above itself; then it moves to the top of RAM and tests the rest.
 *
 * Built position independent (-mpcrel): no pointers in static data. All state is in struct st,
 * inside the 32 KB "home" that moves with the code.
 */
#include "font_8x16.c"

typedef unsigned long u32;
typedef unsigned short u16;
typedef unsigned char u8;

#define BLOCK	1024		/* longs between two looks at the timer (4 KB) */
#define NERR	12

struct range { u32 start, end; };
struct err { u32 addr, want, got, again; const char *test; };
struct st {
	u32 vec[256];
	struct range ram[8];
	int nram;
	u32 vaddr, depth, row, width, height, via, model;
	int x, y, foot;			/* foot: the row for the result; the SE/30 has 21 rows */
	u32 low, high, lowhome;		/* where part 1 runs and where part 2 runs */
	u32 pass, part, nerr, bits, lo, hi, ntest;
	u32 ticks, secs, seed, done, total;
	u16 last;
	struct err err[NERR];
};
#define ST(home) ((struct st *) ((home) + STATE))

void move_to(u32 new, u32 old, u32 fn);
void set_cacr(u32 v);
void set_vbr(u32 v);
extern char trap_entry[], _start[], _end[];
static void part1(u32 home);
static void part2(u32 home);

/* screen */

static void glyph(struct st *s, int x, int y, int c)
{
	const u8 *f = font_get(c);
	u32 base = s->vaddr + y * 16 * s->row;
	int i, j;

	for (i = 0; i < 16; i++, base += s->row) {
		if (s->depth == 1) {
			*(volatile u8 *) (base + x) = f[i];
			continue;
		}
		for (j = 0; j < 8; j++) {	/* 2 to 32 bits: all ones is black in Mac palettes */
			u32 bit = (x * 8 + j) * s->depth;
			volatile u8 *p = (volatile u8 *) (base + bit / 8);
			u8 m = s->depth >= 8 ? 0xff : ((1 << s->depth) - 1) << (8 - s->depth - bit % 8);
			int k, n = s->depth > 8 ? s->depth / 8 : 1;

			for (k = 0; k < n; k++)
				p[k] = (f[i] & (0x80 >> j)) ? p[k] | m : p[k] & ~m;
		}
	}
}

static void put(struct st *s, int c)
{
	if (c != '\n' && s->x < (int) (s->width / 8))
		glyph(s, s->x++, s->y, c);
	if (c == '\n') {
		while (s->x < (int) (s->width / 8))
			glyph(s, s->x++, s->y, ' ');
		s->x = 0; s->y++;
	}
}
static void at(struct st *s, int x, int y) { s->x = x; s->y = y; }
static void str(struct st *s, const char *p) { while (*p) put(s, (u8) *p++); }
static void hex(struct st *s, u32 v)
{
	int i;

	for (i = 28; i >= 0; i -= 4) {
		int d = (v >> i) & 15;
		put(s, d < 10 ? '0' + d : 'a' + d - 10);
	}
}
static void dec(struct st *s, u32 v, int w)
{
	char b[12];
	int i = 0;

	do b[i++] = '0' + v % 10; while (v /= 10);
	while (w-- > i) put(s, ' ');
	while (i) put(s, b[--i]);
}

/* time: VIA1 timer 2 counts down at 783360 Hz; looked at often enough (it wraps in 83 ms) */

static u16 t2(struct st *s)
{
	volatile u8 *v = (volatile u8 *) s->via;
	u8 h, l;

	do { h = v[0x1200]; l = v[0x1000]; } while (h != v[0x1200]);
	return h << 8 | l;
}

static void clock(struct st *s)
{
	u16 n = t2(s);

	s->ticks += (u16) (s->last - n);
	s->last = n;
	if (s->ticks >= 783360) {
		s->ticks -= 783360;
		s->secs++;
		at(s, 7, 4); dec(s, s->secs / 60, 4); str(s, " min "); dec(s, s->secs % 60, 2); str(s, " s");
		at(s, 40, 5); dec(s, s->total ? (s->done / 64) * 100 / (s->total / 64) : 0, 3); str(s, " %");
	}
}

static void nap(struct st *s, u32 secs)
{
	u32 e = s->secs + secs;

	while (s->secs < e)
		clock(s);
}

/* errors */

static void showerr(struct st *s)
{
	u32 i, n = s->nerr < NERR ? s->nerr : NERR;

	at(s, 0, 7);
	if (!s->nerr) {
		str(s, "No errors.\n");
		return;
	}
	str(s, "ERRORS: "); dec(s, s->nerr, 0); str(s, "   bits "); hex(s, s->bits);
	str(s, "   from "); hex(s, s->lo); str(s, " to "); hex(s, s->hi); str(s, "\n");
	str(s, "address   wanted    got       again     test\n");
	for (i = 0; i < n; i++) {
		at(s, 0, 9 + i);
		hex(s, s->err[i].addr); str(s, "  "); hex(s, s->err[i].want); str(s, "  ");
		hex(s, s->err[i].got); str(s, "  "); hex(s, s->err[i].again);
		str(s, "  "); str(s, s->err[i].test); str(s, "\n");
	}
}

static void __attribute__((noinline)) bad(struct st *s, volatile u32 *p, u32 want, u32 got, const char *name)
{
	u32 a = (u32) p;

	if (!s->nerr || a < s->lo) s->lo = a;
	if (!s->nerr || a > s->hi) s->hi = a;
	s->bits |= want ^ got;
	if (s->nerr < NERR) {
		struct err *e = &s->err[s->nerr];
		e->addr = a; e->want = want; e->got = got; e->again = *p; e->test = name;
	}
	s->nerr++;
	if (s->nerr <= NERR || !(s->nerr & 0x3ff))
		showerr(s);
}

/* One walk over the ranges: what is expected (rd) and what is written (wr). The loops do eight
 * longs at a time, or most of the time would go to counting. */

enum { NONE, FIXED, ADDR, NADDR, RANDOM, NRANDOM };

#define X8(x)	x x x x x x x x
#define NEXT(r)	((r) = (long) (r) < 0 ? (r) << 1 ^ 0x04c11db7 : (r) << 1)
#define CHECK(w) do { u32 want_ = (w), got_ = *p; if (__builtin_expect(got_ != want_, 0)) bad(s, p, want_, got_, name); } while (0)

static void __attribute__((noinline)) up(struct st *s, volatile u32 *p, volatile u32 *e, int rd, u32 want, int wr, u32 put, const char *name)
{
	if (rd && wr)
		do { X8(CHECK(want); *p++ = put;) } while (p != e);
	else if (rd)
		do { X8(CHECK(want); p++;) } while (p != e);
	else
		do { X8(*p++ = put;) } while (p != e);
}

static void __attribute__((noinline)) down8(struct st *s, volatile u32 *p, volatile u32 *e, u32 want, u32 put, const char *name)
{
	do { X8(p--; CHECK(want); *p = put;) } while (p != e);
}

static void __attribute__((noinline)) address(struct st *s, volatile u32 *p, volatile u32 *e, int rd, int wr, const char *name)
{
	if (wr == ADDR)
		do { X8(*p = (u32) p; p++;) } while (p != e);
	else if (rd == ADDR)
		do { X8(CHECK((u32) p); *p = ~(u32) p; p++;) } while (p != e);
	else
		do { X8(CHECK(~(u32) p); p++;) } while (p != e);
}

static u32 __attribute__((noinline)) rnd(struct st *s, volatile u32 *p, volatile u32 *e, int rd, int wr, u32 r, const char *name)
{
	if (wr == RANDOM)
		do { X8(NEXT(r); *p++ = r;) } while (p != e);
	else if (rd == RANDOM)
		do { X8(NEXT(r); CHECK(r); *p++ = ~r;) } while (p != e);
	else
		do { X8(NEXT(r); CHECK(~r); p++;) } while (p != e);
	return r;
}

/* down: only for read and write of fixed values */
static void walk(struct st *s, struct range *r, int n, int down, int rd, u32 want, int wr, u32 val, const char *name)
{
	u32 seed = s->seed;
	int i;

	for (i = 0; i < n; i++) {
		struct range *g = &r[down ? n - 1 - i : i];
		u32 left = g->end - g->start, a = down ? g->end : g->start;

		while (left) {
			u32 k = left > BLOCK * 4 ? BLOCK * 4 : left;
			volatile u32 *p = (volatile u32 *) a, *e = (volatile u32 *) (down ? a - k : a + k);

			if (down)
				down8(s, p, e, want, val, name);
			else if (rd >= RANDOM || wr >= RANDOM)
				seed = rnd(s, p, e, rd, wr, seed, name);
			else if (rd >= ADDR || wr >= ADDR)
				address(s, p, e, rd, wr, name);
			else
				up(s, p, e, rd, want, wr, val, name);
			a = (u32) e;
			left -= k;
			s->done += k / 32;
			clock(s);
		}
	}
}

static void title(struct st *s, const char *t, u32 pattern, int show)
{
	at(s, 7, 5); str(s, t);
	if (show) { put(s, ' '); hex(s, pattern); }
	while (s->x < 39) put(s, ' ');
}

static void tests(struct st *s, struct range *r, int n)
{
	u32 i, size = 0, p;

	for (i = 0; i < (u32) n; i++)
		size += r[i].end - r[i].start;
	s->done = 0;
	size /= 32;			/* (in bytes the total passes 32 bits from 102 MB) */
	s->total = size * (4 + 5 * 6 + 4 + 4);

	title(s, "address", 0, 0);
	walk(s, r, n, 0, NONE, 0, ADDR, 0, "address");
	walk(s, r, n, 0, ADDR, 0, NADDR, 0, "address");
	walk(s, r, n, 0, NADDR, 0, NONE, 0, "address");
	s->done += size;

	/* March C-: finds stuck bits, bits that can't change, and cells that disturb another */
	for (i = 0; i < 5; i++) {
		p = i == 0 ? 0 : i == 1 ? 0x55555555 : i == 2 ? 0x33333333 : i == 3 ? 0x0f0f0f0f : 0x00ff00ff;
		title(s, "march", p, 1);
		walk(s, r, n, 0, NONE, 0, FIXED, p, "march up 1");
		walk(s, r, n, 0, FIXED, p, FIXED, ~p, "march up 2");
		walk(s, r, n, 0, FIXED, ~p, FIXED, p, "march up 3");
		walk(s, r, n, 1, FIXED, p, FIXED, ~p, "march down 4");
		walk(s, r, n, 1, FIXED, ~p, FIXED, p, "march down 5");
		walk(s, r, n, 0, FIXED, p, NONE, 0, "march up 6");
	}

	s->seed = s->seed * 69069 + 1;
	if (!s->seed) s->seed = 1;
	title(s, "random", s->seed, 1);
	walk(s, r, n, 0, NONE, 0, RANDOM, 0, "random");
	walk(s, r, n, 0, RANDOM, 0, NRANDOM, 0, "random");
	walk(s, r, n, 0, NRANDOM, 0, NONE, 0, "random");
	s->done += size;

	for (p = 0; ; p = ~p) {
		title(s, "hold 10 s", p, 1);
		walk(s, r, n, 0, NONE, 0, FIXED, p, "hold");
		nap(s, 10);
		walk(s, r, n, 0, FIXED, p, NONE, 0, "hold");
		if (p) break;
	}
}

/* clip the RAM list to [lo, hi) */
static int clip(struct st *s, struct range *r, u32 lo, u32 hi)
{
	int i, n = 0;

	for (i = 0; i < s->nram; i++) {
		u32 a = s->ram[i].start > lo ? s->ram[i].start : lo, b = s->ram[i].end < hi ? s->ram[i].end : hi;
		a = (a + 31) & ~31; b &= ~31;
		if (a < b) { r[n].start = a; r[n++].end = b; }
	}
	return n;
}

static void setup(u32 home, struct st *s)
{
	int i;

	for (i = 0; i < 256; i++)
		s->vec[i] = (u32) trap_entry;
	set_vbr((u32) s->vec);
	s->last = t2(s);
	at(s, 7, 3); dec(s, s->pass, 4); str(s, "   part "); dec(s, s->part, 0);
	str(s, ", running at "); hex(s, home); str(s, "\n");
	showerr(s);
}

static void part1(u32 home)
{
	struct st *s = ST(home);
	struct range r[8];

	s->pass++; s->part = 1;
	setup(home, s);
	tests(s, r, clip(s, r, s->low + HOME, 0xffffffff));
	move_to(s->high, home, (u32) part2 - (u32) _start);
}

static void part2(u32 home)
{
	struct st *s = ST(home);
	struct range r[8];

	s->part = 2;
	setup(home, s);
	tests(s, r, clip(s, r, 0, s->low + HOME));
	at(s, 0, s->foot); str(s, s->nerr ? "Errors found. Passes finished: " : "No errors. Passes finished: ");
	dec(s, s->pass, 0); str(s, "\n");
	move_to(s->low, home, (u32) part1 - (u32) _start);
}

void exception(u16 *frame)
{
	u32 vbr;
	struct st *s;

	__asm__ ("movec %%vbr, %0" : "=r" (vbr));
	s = (struct st *) vbr;
	at(s, 0, s->foot + (s->foot > 6)); str(s, "EXCEPTION: vector offset "); hex(s, frame[3] & 0xfff);
	str(s, " at "); hex(s, *(u32 *) (frame + 1)); str(s, " (stopped)\n");
	for (;;) ;
}

void first(u32 home, u32 homeend)
{
	struct st *s = ST(home);
	u16 *b = (u16 *) (((u32) _end + 3) & ~3), *e = b;	/* bootinfo: tag, size, data */
	u32 i, kb = 0, top = 0;
	u32 bi[256];						/* ST may be over it */

	for (i = 0; i < 256; i++)
		bi[i] = ((u32 *) b)[i];
	b = (u16 *) bi; e = (u16 *) (bi + 250);
	for (i = 0; i < sizeof *s / 4; i++)
		((u32 *) s)[i] = 0;
	while (b < e && b[0]) {
		u32 *d = (u32 *) (b + 2);

		switch (b[0]) {
		case 5:
			if (s->nram < 8) { s->ram[s->nram].start = d[0]; s->ram[s->nram++].end = d[0] + d[1]; }
			break;
		case 0x8000: s->model = d[0]; break;
		case 0x8001: s->vaddr = d[0]; break;
		case 0x8002: s->depth = d[0]; break;
		case 0x8003: s->row = d[0]; break;
		case 0x8004: s->width = d[0] & 0xffff; s->height = d[0] >> 16; break;
		case 0x8010: s->via = d[0]; break;
		}
		if (!b[1]) break;
		b = (u16 *) ((u8 *) b + b[1]);
	}
	if (!s->via) s->via = 0x50f00000;
	if (!s->depth) s->depth = 1;
	s->seed = 0x170;
	s->low = home;
	for (i = 0; i < (u32) s->nram; i++) {
		kb += (s->ram[i].end - s->ram[i].start) / 1024;
		if (s->ram[i].end > top) top = s->ram[i].end;
	}
	s->high = (top - HOME) & ~0xfff;
	s->foot = s->height / 16 >= 24 ? 22 : 6;	/* (row 6 is free, the errors start at 7) */
	set_cacr(0x0808); set_cacr(0x0001);
	for (i = 0; i < s->height / 16; i++) { at(s, 0, i); put(s, '\n'); }
	at(s, 0, 0); str(s, "Memory test, 68030 Mac (Gestalt "); dec(s, s->model, 0); str(s, "), ");
	dec(s, kb, 0); str(s, " KB:");
	for (i = 0; i < (u32) s->nram; i++) {
		put(s, ' '); hex(s, s->ram[i].start); put(s, '-'); hex(s, s->ram[i].end - 1);
	}
	at(s, 0, 1); str(s, "Runs until the reset button.");
	at(s, 0, 3); str(s, "Pass"); at(s, 0, 4); str(s, "Time"); at(s, 0, 5); str(s, "Test");
	if (!s->nram || !s->vaddr) { at(s, 0, 7); str(s, "No RAM list from the loader."); for (;;) ; }
	part1(home);
}
