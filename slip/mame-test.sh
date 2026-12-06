#!/bin/bash
# Boot image.bin in MAME with the printer port wired to the SLIP gateway (Docker)
# and the modem port to serial-bridge.py, which types the commands given.
#   slip/mame-test.sh SECONDS 'net-up 9600' 'ping -c 3 10.0.2.2' ...
# Build image.bin first (./make-floppy.sh mame does). Under rootless Podman the
# gateway's dnsmasq can't bind port 53 (Permission denied) without the
# ip_unprivileged_port_start sysctl.
set -e
cd "$(dirname "$0")/.."
. docker/engine.sh
SECS=$1; shift
$DOCKER build -q -t macplus-slip slip >/dev/null
[ -n "$KEEP_GW" ] || $DOCKER rm -f macplus-slip >/dev/null 2>&1 || true
$DOCKER run -d --rm --name macplus-slip --cap-add NET_ADMIN --device /dev/net/tun \
  --sysctl net.ipv4.ip_forward=1 ${PODMAN:+--sysctl net.ipv4.ip_unprivileged_port_start=0} \
  -e SLIP_DEBUG -p 127.0.0.1:5555:5555 macplus-slip >/dev/null
sleep 2
cd mame
python3 serial-bridge.py --log serial.log --idle 300 "$@" > bridge.out 2>&1 &
BR=$!
sleep 2
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy MACPLUS_IMAGE=../image.bin \
  mame macplus -window -nomaximize -rompath roms -cfg_directory "$(mktemp -d)" -kbd "" -ramsize 4M \
  -modem null_modem -bitb1 socket.127.0.0.1:6502 \
  -printer null_modem -bitb2 socket.127.0.0.1:5555 \
  -video none -sound none -nothrottle $MAME_EXTRA \
  -seconds_to_run "$SECS" -autoboot_script ${MACPLUS_LUA:-boot-linux.lua} > mame.out 2>&1 || echo "MAME exit status $?"
kill $BR 2>/dev/null || true
$DOCKER logs macplus-slip 2>&1 | grep -v "^dnsmasq" | tail -5
[ -n "$KEEP_GW" ] || $DOCKER rm -f macplus-slip >/dev/null 2>&1 || true
tr -d '\r' < serial.log
