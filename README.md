# Nugget Linux

Mainline Linux on a stock Macintosh Plus: a 68000 at 7.83 MHz with no MMU,
4 MB of RAM, booting from 800K floppies. It has a shell, networking and a
small desktop with a mashup of Mac, Lisa and NeXT styling.

This branch is Nugget Linux 0.5 for more Macs: those with a 68030, such as the
PowerBook 170 and the SE/30. See [The 68030 Macs](#the-68030-macs).

![Nugget Linux](nugget-penguin.png)

## What you need

- A Macintosh Plus with 4 MB of RAM. The boot disk checks for this and stops
  with a message if there's less.
- An 800K floppy drive. A second (external) drive makes installing easier;
  a Floppy Emu works as either drive.
- For networking (optional), either:
  - an Asante EN/SC SCSI Ethernet adapter, or
  - SLIP over a serial cable on the printer port.

## The disks

There are two ways to run it:

| Disks | What you get |
|---|---|
| `linux-plus.dsk` | One 800K floppy: boot the Mac into a BusyBox shell from a single disk. No networking. |
| `linux-plus-set.dsk` + `linux-plus-set-2.dsk` | Two 800K floppies: full desktop with networking. Boot disk 1; it asks for disk 2. |

The networking kernel is too big for one floppy, which is why the desktop
needs two disks.

Write the images to 800K floppies, or load them in a Floppy Emu, and boot
the Plus from disk 1. Once it's running, `nuggetinstall` at the shell, or the
NuggetInstall app on the desktop, copies the disks onto blank floppies.

At the shell, type `desktop` to start the desktop (on the two-disk set).
For Ethernet, `eth-up 192.168.1.250` (your own address) or the Network
control panel on the desktop.

## The desktop

The Nugget Advanced Desktop System (NADS) is a custom ultra-light desktop environment built on Nano-X (Microwindows)
with a window manager and file manager written for the Plus. It has:

- a Finder-like file manager that reads and writes Mac (HFS) floppies, a
  menu bar, and a RAM disk
- Terminal, NugEdit (a text editor), Calculator, Eyes, NugMon (a system
  monitor), Doubles, Floppy Saver, NuggetInstall, and the Network, Settings
  and Wallpaper control panels
- the Plus ROM's own Chicago font and cursors

Settings saved from the desktop go in a `NugPrefs` folder on a Mac floppy
and come back when that disk is inserted.

The released two-disk set also includes FrogSurf, a web browser that uses
FrogFind. FrogSurf's source isn't in this repository; a build from this
source has Landmine in its place.

See [desktop/README.md](desktop/README.md) for how the desktop works.

## The 68030 Macs

The same system for Macs with a 68030, whose MMU it uses, on 1440K floppies:

| Disks | RAM | What you get |
|---|---|---|
| `linux-mac68030.dsk` | 4 MB | One floppy: the shell and the desktop. No networking. |
| `linux-mac68030-set.dsk` + `linux-mac68030-set-2.dsk` | 6 MB | Two floppies: networking and SCSI disks too. Boot disk 1; it asks for disk 2. |

The Mac needs a 1.44 MB drive (a SuperDrive). An FPU isn't needed.

| Mac | Tested |
|---|---|
| PowerBook 170 | on a real one |
| SE/30 | on a real one; no sound |
| IIx, IIcx | in MAME: shell, desktop, floppy, restart; networking on the IIcx |
| PowerBook 140, 145 | in MAME: shell, desktop, floppy. They may call themselves a PowerBook 170 |
| LC II | in MAME: shell, desktop, keyboard, mouse; calls itself an LC |
| IIci, IIsi | don't start: a sad Mac after the disks are read |
| PowerBook 160, 165c, 180, 180c | don't start: they stop after the disks are read |

If you have one of those tested only in MAME, we'd like to hear how it goes.
(MAME: 0.289 with patches of ours. In Debian's 0.276 the single disk starts on
the PowerBook 170; the set doesn't, and the SE/30 stays white.)

Type `desktop` at the shell to start the desktop. What works:

- the keyboard and the mouse or trackball; on the PowerBooks the brightness
  slider and the console's bell
- the floppy drive: reads, writes and formats 1440K, 720K, 800K and 400K disks.
  The desktop reads and writes Mac floppies. At the shell,
  `fdtype 1440 && fdformat /dev/fd0` formats one and `eject` ejects it
- a shell on the modem port (9600)
- Nugget's own programs for the Plus (bFLT) as well as ELF ones

On the two-disk set also:

- SLIP on the printer port: `net-up 57600`, or Network on the desktop. A cable
  with three wires will do
- SCSI disks, with Mac (HFS) and ext2 partitions:
  `mount -t hfs -o ro /dev/sda2 /mnt`
- Mac floppies at the shell: `hformat -l Name /dev/fd0`, `hmount`, `hcopy` ...
- setting up or repairing a hard disk: `pdisk` (Mac partition maps),
  `mkfs.ext2` and `e2fsck`. Take care: they write to the disk you name.
  (From these floppies, on real Macs we have only listed and checked disks;
  partitioning, formatting and repairs were tested in MAME)
- `tar`, `gzip`, `find` and `hexdump`

Not here: Ethernet (the EN/SC and its `eth-up` are for the Plus), Floppy Saver
and NuggetInstall (they use the Plus's floppy driver), and FrogSurf (its source
isn't public; `wget` fetches pages). Chicago is the Mac's own: the loader
copies it out of the ROM.

## Building

The build runs in Docker; besides that it needs bash and Python 3 (with
venv), and about 25 GB of disk. On macOS the Linux kernel tree needs a
case-sensitive volume.

Rootless Podman works too: the scripts use it where there's no `docker`
(or with `DOCKER=podman`), and run its containers with
`--userns=keep-id:uid=1000,gid=1000`, so that the image's build user is you.
For step 1, use `podman` for `docker` and add that option to the
toolchain's `run`.

1. Build the image and the toolchain (crosstool-ng, m68k uClinux with
   uClibc-ng and elf2flt):
   ```sh
   docker build -t macplus-build docker
   docker run --rm -v macplus-xtools:/home/build/x-tools -v macplus-work:/home/build/work \
     -v $PWD/docker:/scripts macplus-build /scripts/build-toolchain.sh
   ```
   For the 68030 Macs, run it again with `-e MAC68030=1`: an ELF toolchain,
   m68k Linux with an MMU for the 68030 and its 68882, and uClibc-ng. Its
   kernel is built with the image's Debian `m68k-linux-gnu` gcc.
2. Get the third-party sources and apply our patches:
   ```sh
   ./get-sources.sh
   ```
   It fetches mainline Linux v7.4-rc7 (`src/linux`),
   [Microwindows](https://github.com/ghaerr/microwindows) at `3b20527`
   (`desktop/microwindows`), hfsutils 3.2.6 (`hfs/hfsutils-3.2.6`, see
   [hfs/README.md](hfs/README.md)), and for the 68030 Macs' set e2fsprogs
   1.41.14 (`src/e2fsprogs`) and NetBSD's pdisk (`src/pdisk`). BusyBox is downloaded by the build.
   It needs git, wget and patch; without them, run it in the image:
   `docker run --rm -v $PWD:/out -w /out macplus-build ./get-sources.sh`
3. A Python with machfs, for writing HFS:
   `python3 -m venv .venv && .venv/bin/pip install machfs==1.3`
4. Build:
   ```sh
   ./make-floppy.sh plus        # floppy/linux-plus.dsk
   ./make-floppy.sh plus set    # floppy/linux-plus-set.dsk and -set-2.dsk
   ```
   `./make-floppy.sh mame [set]` builds the same disks for the MAME emulator,
   whose serial clock differs. The `mame/` directory has the test scripts.
   `./make-floppy.sh mac68030 [set]` builds the 68030 Macs'.

## Where things are

| Directory | What's in it |
|---|---|
| `patches/` | The kernel changes: the Mac Plus platform, the floppy (IWM), serial, SCSI Ethernet, keyboard, mouse and framebuffer drivers; for the 68030 Macs, the floppy (SWIM), SCSI, serial, power manager and console |
| `floppy/` | The boot blocks, the second-stage loader, and the disk image writer |
| `userland/` | The BusyBox configuration and patches, and our own commands (`nuggetinstall`, `eth-up`, `fetch` ...) |
| `desktop/` | The desktop: our apps and our changes to Microwindows |
| `hfs/` | Mac disk support (libhfs) and Floppy Saver |
| `docker/` | The build image and toolchain |
| `mame/` | Emulator tests and profiling scripts |
| `asante/` | Notes from working out the Asante EN/SC's protocol |
| `slip/` | A SLIP gateway for testing networking |

## Credits

- The 68000 port this started from is Colin Maykish's
  [Mackerel-08](https://github.com/crmaykish/mackerel-linux).
- The 68030 Macs' floppy driver builds on Finn Thain's rework of Linux's
  `swim.c`.
- Their console font is Tamzen 6x12 by Suraj Kurapati, after Tamsyn by Scott
  Fial.
- Linux, BusyBox, uClibc-ng, Microwindows (Nano-X), hfsutils and e2fsprogs are
  the work of their authors, under their own licenses.
- `pdisk` was written by Eryk Vershen at Apple; we build NetBSD's copy. Its
  notice (the years differ from file to file; two files say only "Copyright
  2000 by Eryk Vershen"):

  > Copyright 1992-1998 by Apple Computer, Inc.
  > All Rights Reserved
  >
  > Permission to use, copy, modify, and distribute this software and
  > its documentation for any purpose and without fee is hereby granted,
  > provided that the above copyright notice appears in all copies and
  > that both the copyright notice and this permission notice appear in
  > supporting documentation.
  >
  > APPLE COMPUTER DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE
  > INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS
  > FOR A PARTICULAR PURPOSE.
  >
  > IN NO EVENT SHALL APPLE COMPUTER BE LIABLE FOR ANY SPECIAL, INDIRECT, OR
  > CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM
  > LOSS OF USE, DATA OR PROFITS, WHETHER IN ACTION OF CONTRACT,
  > NEGLIGENCE, OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION
  > WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

## Notes

Developed using Claude.

## License

Our own code is under the GNU General Public License, version 2: see
[LICENSE](LICENSE). The kernel and BusyBox changes are GPL-2.0 as those
projects are. Third-party code keeps its own license.
