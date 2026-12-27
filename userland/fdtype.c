/*
 * fdtype: show or choose a floppy's format, before fdformat.
 *
 * The floppy driver probes a disk when it goes in: high density is 1.44 MB
 * (MFM); double density is 800K or 400K (GCR) if its sectors say so, else
 * 720K (MFM). To format a double-density disk in another of those, choose
 * it first (FDSETPRM, linux/fd.h); it holds until the disk is probed again
 * (eject).
 *
 *   fdtype [400|800|720|1440] [dev]     (default /dev/fd0)
 *   e.g. fdtype 720 && fdformat /dev/fd0
 */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <linux/fd.h>

int main(int argc, char **argv)
{
	struct floppy_struct p;
	const char *dev = "/dev/fd0";
	unsigned int kb = 0;
	int fd, i;

	for (i = 1; i < argc; i++) {
		if (argv[i][0] == '/')
			dev = argv[i];
		else if (!(kb = atoi(argv[i])) ||
			 (kb != 400 && kb != 800 && kb != 720 && kb != 1440)) {
			fprintf(stderr, "usage: fdtype [400|800|720|1440] [dev]\n");
			return 2;
		}
	}
	fd = open(dev, O_RDONLY | O_NONBLOCK);
	if (fd < 0) {
		perror(dev);
		return 1;
	}
	if (kb) {
		memset(&p, 0, sizeof(p));
		p.size = kb * 2;
		if (ioctl(fd, FDSETPRM, &p) < 0) {
			perror("FDSETPRM");
			return 1;
		}
	}
	if (ioctl(fd, FDGETPRM, &p) < 0) {
		perror("FDGETPRM");
		return 1;
	}
	printf("%uK: %u sides, %u tracks, %s\n", p.size / 2, p.head, p.track,
	       p.size == 800 || p.size == 1600 ? "GCR, 8 to 12 sectors" :
	       p.sect == 18 ? "MFM, 18 sectors" : "MFM, 9 sectors");
	return 0;
}
