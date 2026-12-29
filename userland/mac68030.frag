# 68030 Macs' busybox fragment (MAC68030=1), merged over macplus.frag:
# ELF with the MMU, from the m68k-mac68030-linux toolchain (68030 and 68882
# are its defaults), against its own C library
CONFIG_EXTRA_CFLAGS=""
CONFIG_EXTRA_LDFLAGS=""
CONFIG_SYSROOT=""
# With fork the shell can have job control: Ctrl-Z, fg, bg, and Ctrl-C
# stops only the job in front
CONFIG_HUSH_JOB=y
# Line editing: the arrow keys, history and Tab completion
CONFIG_FEATURE_EDITING=y
CONFIG_FEATURE_EDITING_MAX_LEN=512
CONFIG_FEATURE_EDITING_HISTORY=32
CONFIG_FEATURE_TAB_COMPLETION=y
CONFIG_FEATURE_EDITING_FANCY_PROMPT=y
# The disks (SCSI, floppy): checksums to compare copies, time for speeds,
# and mke2fs for a Linux disk
CONFIG_MD5SUM=y
CONFIG_TIME=y
CONFIG_MKFS_EXT2=y
# Moving files over the serial shell as text
CONFIG_BASE64=y
# Formatting floppies (the driver's FDFMTTRK)
CONFIG_FDFORMAT=y
# The Mac's own name, set at startup (/etc/hello)
CONFIG_HOSTNAME=y
