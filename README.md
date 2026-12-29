# Nugget Linux

Mainline Linux on a stock Macintosh Plus: a 68000 at 7.83 MHz with no MMU,
4 MB of RAM, booting from 800K floppies. It has a shell, networking and a
small desktop with a mashup of Mac, Lisa and NeXT styling.

This branch, `v0.5-pb170`, is Nugget Linux 0.5 for one more Mac: the
[PowerBook 170](#the-powerbook-170).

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

## The PowerBook 170

The same system on a 68030 at 25 MHz with an MMU, on 1440K floppies:

| Disks | RAM | What you get |
|---|---|---|
| `linux-pb170.dsk` | 4 MB | One 1440K floppy: the shell and the desktop, at 640x400. No networking. |
| `linux-pb170-set.dsk` + `linux-pb170-set-2.dsk` | 6 MB | Two 1440K floppies: networking and the internal disk too. Boot disk 1; it asks for disk 2. |

Type `desktop` at the shell to start the desktop. What works:

- the keyboard, the trackball, the brightness slider and the console's bell
- the floppy drive: reads, writes and formats 1440K, 720K, 800K and 400K disks.
  The desktop reads and writes Mac floppies. At the shell,
  `fdtype 1440 && fdformat /dev/fd0` formats one and `eject` ejects it
- a shell on the modem port (9600)
- Nugget's own programs for the Plus (bFLT) as well as ELF ones

On the two-disk set also:

- SLIP on the printer port: `net-up 57600`, or Network on the desktop. A cable
  with three wires will do
- the internal SCSI disk, with Mac (HFS) and ext2 partitions:
  `mount -t hfs -o ro /dev/sda2 /mnt`
- Mac floppies at the shell: `hformat -l Name /dev/fd0`, `hmount`, `hcopy` ...
- setting up or repairing a hard disk: `pdisk` (Mac partition maps),
  `mkfs.ext2` and `e2fsck`
- `tar`, `gzip`, `find` and `hexdump`

Not here: Ethernet (the EN/SC and its `eth-up` are for the Plus), Floppy Saver
and NuggetInstall (they use the Plus's floppy driver), and FrogSurf (its source
isn't public; `wget` fetches pages). Chicago is the
PowerBook's own: the loader copies it out of the ROM.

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
   For the PowerBook 170, run it again with `-e PB170=1`: an ELF toolchain,
   m68k Linux with an MMU for the 68030 and its 68882, and uClibc-ng. Its
   kernel is built with the image's Debian `m68k-linux-gnu` gcc.
2. Get the third-party sources and apply our patches:
   ```sh
   ./get-sources.sh
   ```
   It fetches mainline Linux v7.4-rc7 (`src/linux`),
   [Microwindows](https://github.com/ghaerr/microwindows) at `3b20527`
   (`desktop/microwindows`), hfsutils 3.2.6 (`hfs/hfsutils-3.2.6`, see
   [hfs/README.md](hfs/README.md)), and for the PowerBook 170's set e2fsprogs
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
   `./make-floppy.sh pb170 [set]` builds the PowerBook 170's.

## Where things are

| Directory | What's in it |
|---|---|
| `patches/` | The kernel changes: the Mac Plus platform, the floppy (IWM), serial, SCSI Ethernet, keyboard, mouse and framebuffer drivers; for the PowerBook 170, the floppy (SWIM), SCSI, serial, power manager and console |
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
- Linux, BusyBox, uClibc-ng, Microwindows (Nano-X) and hfsutils are the work of
  their authors, under their own licenses.

## Notes

Developed using Claude.

## License

Our own code is under the GNU General Public License, version 2: see
[LICENSE](LICENSE). The kernel and BusyBox changes are GPL-2.0 as those
projects are. Third-party code keeps its own license.
