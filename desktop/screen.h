/*
 * The screen's size: a constant on the Mac Plus (Makefile.nugget), the
 * server's word on the 68030 Macs, whose programs are the same ones on
 * them all: 640x400 on the PowerBook 170, 512x342 on the SE/30. (After
 * GrOpen.)
 */
#ifndef SCREEN_H
#define SCREEN_H
#include "nano-X.h"

#if MAC68030
static int screen_size(int high)
{
	static GR_SCREEN_INFO si;

	if (!si.cols)
		GrGetScreenInfo(&si);
	return high ? si.rows : si.cols;
}
#undef SCREEN_WIDTH
#undef SCREEN_HEIGHT
#define SCREEN_WIDTH	screen_size(0)
#define SCREEN_HEIGHT	screen_size(1)
#endif
#endif
