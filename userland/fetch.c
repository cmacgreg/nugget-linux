/*
 * fetch: a tiny fastfetch for Nugget Linux on the Macintosh Plus.
 *
 * It was a shell script, which took 17 seconds in MAME (half a minute on
 * a Plus): the shell's read takes a byte per system call, about 2 ms each
 * here, and interpreting even simple lines is slow on a 68000. In C each
 * file is one read, and the program starts in a fraction of a second (its
 * code runs in place from the ROM disk). (The mtd0 line: "mtd0: 000e8000
 * 000e8000 "ROMfs"": its size, in hex, follows the name.)
 *
 * -DPB170: the PowerBook 170's, whose root is an initramfs (in the page
 * cache, so its size is meminfo's Unevictable) and whose CPU and FPU
 * /proc/cpuinfo names.
 */
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <sys/sysinfo.h>
#ifdef PB170
#include <sys/ioctl.h>
#include <linux/fb.h>
#endif

/*
 * No stdio: the C library's printf and scanf made it 79 KB, and the ROM
 * disk is in RAM -- every byte of it is memory programs don't get. So
 * output is collected in a buffer and written once, numbers by hand.
 */
static char out[1400];
static int len;

static void put(const char *s)
{
	while (*s && len < (int)sizeof(out))
		out[len++] = *s++;
}

static void putn(long v)
{
	char b[12];
	int i = sizeof(b) - 1;

	b[i] = 0;
	if (v < 0) {
		put("-");
		v = -v;
	}
	do
		b[--i] = '0' + v % 10;
	while ((v /= 10) && i);
	put(b + i);
}

/* a small file, whole, in one read */
static char *slurp(const char *path, char *buf, int size)
{
	int fd = open(path, O_RDONLY), n = 0;

	if (fd >= 0) {
		n = read(fd, buf, size - 1);
		close(fd);
	}
	buf[n > 0 ? n : 0] = 0;
	return buf;
}

/* the number (base 10 or 16) after "key" in buf, or -1 */
static long field(const char *buf, const char *key, int base)
{
	const char *p = strstr(buf, key);
	long v = 0;

	if (!p)
		return -1;
	for (p += strlen(key); *p == ' ' || *p == '\t'; p++)
		;
	for (;; p++) {
		int d = *p >= '0' && *p <= '9' ? *p - '0' :
			base == 16 && *p >= 'a' && *p <= 'f' ? *p - 'a' + 10 : -1;

		if (d < 0)
			return v;
		v = v * base + d;
	}
}

/* entries in a folder, not counting dot-files: getdents64 straight (opendir
 * brings malloc and sysconf with it) */
struct dent {
	unsigned long long ino;
	long long off;
	unsigned short reclen;
	unsigned char type;
	char name[1];
};

static int count(const char *dir)
{
	static char buf[1024];
	int fd = open(dir, O_RDONLY | O_DIRECTORY), n = 0, got, i;

	if (fd < 0)
		return 0;
	while ((got = syscall(SYS_getdents64, fd, buf, sizeof(buf))) > 0)
		for (i = 0; i < got; i += ((struct dent *)(buf + i))->reclen)
			if (((struct dent *)(buf + i))->name[0] != '.')
				n++;
	close(fd);
	return n;
}

/* the word after "key" in buf, into w (16 bytes), if it's there */
static void word(const char *buf, const char *key, char *w)
{
	const char *p = strstr(buf, key);
	int i;

	if (!p)
		return;
	for (p += strlen(key); *p == ' ' || *p == '\t'; p++)
		;
	for (i = 0; i < 15 && *p > ' '; i++)
		w[i] = *p++;
	w[i] = 0;
}

#ifdef PB170
#define HOST	"Apple "
#define NOMMU	"MMU"
#define DISPLAY	""
#define TERM	"fbcon, 6x12 font"
#else
#define HOST	"Apple Macintosh Plus"
#define NOMMU	"no MMU"
#define DISPLAY	"512x342, 1-bit, 60 Hz"
#define TERM	"fbcon 85x31, 6x11 font"
#endif

int main(void)
{
	char mem[1536], cpu[256], bogo[16] = "?";
#ifdef PB170
	char cpuname[16] = "?", fpuname[16] = "?";
	char hw[128], *model, *p;
	struct fb_var_screeninfo fb;
	int i;
#else
	char mtd[256];
#endif
	struct utsname u;
	struct sysinfo si;
	long up, mt, ma;

	uname(&u);
	sysinfo(&si);

	slurp("/proc/meminfo", mem, sizeof(mem));
	mt = field(mem, "MemTotal:", 10);
	ma = field(mem, "MemAvailable:", 10);
	if (ma < 0)
		ma = field(mem, "MemFree:", 10);

	slurp("/proc/cpuinfo", cpu, sizeof(cpu));
	word(cpu, "BogoMips:", bogo);
#ifdef PB170
	word(cpu, "CPU:", cpuname);
	word(cpu, "FPU:", fpuname);
	/* "Model:		Macintosh SE/30" */
	slurp("/proc/hardware", hw, sizeof(hw));
	model = strncmp(hw, "Model:\t\t", 8) ? "Macintosh" : hw + 8;
	if ((p = strchr(model, '\n')))
		*p = 0;
	if (!strncmp(model, "Macintosh PowerBook", 19))
		model += 10;
	i = open("/dev/fb0", O_RDONLY);
	if (i < 0 || ioctl(i, FBIOGET_VSCREENINFO, &fb) < 0)
		fb.xres = 0;
#else
	slurp("/proc/mtd", mtd, sizeof(mtd));
#endif

	put("\n   ______________       root@");
#ifdef PB170
	put(strstr(model, "PowerBook 170") ? u.nodename :
	    strstr(model, "SE/30") ? "se30" : "mac");	/* (/etc/mac's names) */
#else
	put(strcmp(u.nodename, "(none)") ? u.nodename : "macplus");
#endif
	put("\n  |  __________  |      ------------\n"
	    "  | |          | |      OS: Nugget Linux (" NOMMU ", BusyBox userland)\n"
	    "  | |  Nugget  | |      Host: " HOST);
#ifdef PB170
	put(model);
#endif
	put("\n  | |  >_      | |      Kernel: ");
	put(u.release);
	put(" m68k\n  | |__________| |      Uptime: ");
	up = si.uptime;
	if (up < 60) {
		putn(up);
		put(" secs");
	} else {
		if (up >= 86400) {
			putn(up / 86400);
			put(" days, ");
		}
		if (up / 3600 % 24) {
			putn(up / 3600 % 24);
			put(" hours, ");
		}
		putn(up / 60 % 60);
		put(" mins");
	}
	put("\n  |              |      Processes: ");
	putn(si.procs);
	put("\n  |      ____  - |      Shell: BusyBox hush\n"
	    "  |______________|      Display: " DISPLAY);
#ifdef PB170
	putn(fb.xres);
	put("x");
	putn(fb.yres);
	put(", ");
	putn(fb.bits_per_pixel);
	put("-bit");
#endif
	put("\n   |____________|       Terminal: " TERM "\n"
	    "                        CPU: Motorola ");
#ifdef PB170
	put(cpuname);
	put(" + ");
	put(fpuname);
	put(strstr(model, "PowerBook 170") ? " @ 25 MHz (" :
	    strstr(model, "SE/30") ? " @ 16 MHz (" : " (");
#else
	put("68000 @ 7.83 MHz (");
#endif
	put(bogo);
	put(" BogoMIPS)\n                        Memory: ");
	putn(mt - ma);
	put(" KiB / ");
	putn(mt);
	put(" KiB\n                        Disk (/): ");
#ifdef PB170
	putn(field(mem, "Unevictable:", 10));
	put(" KiB initramfs, in RAM\n                        Programs: ");
#else
	putn(field(mtd, "mtd0:", 16) / 1024);
	put(" KiB ROMfs, read-only\n                        Programs: ");
#endif
	putn(count("/bin") + count("/sbin") + count("/usr/bin") - 1);	/* not busybox */
	put(" applets\n\n                        \033[7m      \033[0m      \033[7m      \033[0m"
	    "      \033[7m      \033[0m      \n\n");
	write(1, out, len);
	return 0;
}
