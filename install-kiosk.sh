#!/bin/bash
#
# install-kiosk.sh - Home Assistant touch kiosk for the EDATEC ED-HMI3020-101C
#
# Starting point: Raspberry Pi OS Lite, 64-bit, with network access.
#                 Written for Bookworm (the release EDATEC specifies);
#                 also handles Trixie.
# Result: a panel that boots straight into Chromium showing Home Assistant,
#         beeps on touch, dims the backlight when idle, follows a display
#         toggle and reload/reboot buttons in Home Assistant, and on its
#         first boot on the kiosk network gives itself a name and a static
#         address.
#
# Run "sudo ./install-kiosk.sh --help" for options.
#
# Safe to run again: it rewrites its own files, keeps /etc/ha-kiosk.conf
# (adding any settings it is missing), and deletes nothing except the old
# ha-kiosk.service from the Electron setup.
#
set -euo pipefail

KIOSK_USER="hakiosk"
KIOSK_HOME="/home/${KIOSK_USER}"
KIOSK_DIR="${KIOSK_HOME}/ha-kiosk"
CONF="/etc/ha-kiosk.conf"
# A Home Assistant token can be handed over in this file on the boot
# partition (build-kiosk-image.sh --ha-token-file puts it there). It is moved
# into the settings file and deleted.
TOKEN_FILE="/boot/firmware/kiosk-ha-token.txt"

# Site settings. These are generic examples. Put your own in kiosk-site.conf
# next to this script (see kiosk-site.conf.example); build-kiosk-image.sh
# copies it onto the image's boot partition. They are used to create
# /etc/ha-kiosk.conf the first time this script runs on a panel.
HA_URL="http://homeassistant.local:8123/lovelace/0?wp_enabled=true"
KIOSK_NAME_PREFIX="Kiosk"
KIOSK_NET_PREFIX="192.168.50"
KIOSK_FIRST_HOST="2"
KIOSK_COUNT="3"
KIOSK_CIDR="29"
KIOSK_GATEWAY="192.168.50.1"
KIOSK_DNS="192.168.50.1"
SITE_CONF="$(dirname "$(readlink -f "$0")")/kiosk-site.conf"

NEW_URL=""
INSTALL_BSP=1
BSP_MODEL="hmi3020_101c"
IDENTITY=1
UPGRADE=1
GLANCES=1
GLANCES_PORT=61208

usage() {
    cat << 'EOF'
install-kiosk.sh - Home Assistant touch kiosk for the EDATEC ED-HMI3020-101C

Usage:
  sudo ./install-kiosk.sh [options]

Site settings (dashboard address, kiosk network) are read from
kiosk-site.conf next to this script, if it is there. See
kiosk-site.conf.example.

Options:
  --url URL            Dashboard address. Only needed to set or change it;
                       the address is stored in /etc/ha-kiosk.conf.
  --edatec-bsp=MODEL   EDATEC's board support package (display, touch and
                       buzzer drivers) is installed by default, for model
                       hmi3020_101c. Use this to give a different model name.
                       It is skipped if EDATEC packages are already present.
  --no-edatec-bsp      Do not install EDATEC's board support package.
  --no-identity        Do not arm the first-boot naming and addressing step.
                       Use this on a panel whose name and address you want
                       left exactly as they are.
  --no-upgrade         Skip the full system upgrade (apt-get full-upgrade) that
                       the script otherwise runs first. Useful on repeat runs.
  --no-glances         Do not install Glances. By default Glances is installed
                       and serves system health (CPU, memory, disk,
                       temperature) on port 61208 for Home Assistant's
                       Glances integration. It has no password, so anything
                       that can reach the panel on that port can read it.
  -h, --help           Show this help.

Home Assistant display switch (off until a token is set):
  Each panel follows a toggle in Home Assistant, by default
  input_boolean.<panel name>_display (for example input_boolean.kiosk1_display).
  Turning it on wakes the screen as a touch does; turning it off dims it.
  The panel turns it on when touched and off when it dims by itself.
  - Create the toggle in Home Assistant: Settings > Devices & services >
    Helpers > Create helper > Toggle, named "Kiosk1 display" and so on.
  - Put a long-lived access token (your Home Assistant profile > Security)
    in HA_TOKEN in /etc/ha-kiosk.conf, or in kiosk-ha-token.txt on the boot
    partition before running this script.

Home Assistant reload and reboot buttons (need the same token):
  Pressing input_button.<panel name>_reload reloads the dashboard page;
  pressing input_button.<panel name>_reboot restarts the panel.
  - Create them in Home Assistant: Settings > Devices & services > Helpers >
    Create helper > Button, named "Kiosk1 reload", "Kiosk1 reboot" and so on.
  - Only presses made while the panel is connected count. A press made while
    the panel is off or cannot reach Home Assistant is ignored, and so is a
    reboot press in the first 2 minutes after the panel starts.

First-boot naming and addressing (on by default):
  On its next boot on the kiosk network, the panel checks the panel
  addresses (KIOSK_COUNT of them, from KIOSK_FIRST_HOST up) in order, takes
  the first free one as a static address, and names itself Kiosk1, Kiosk2
  and so on to match. It does this once.
  - Every existing panel must be switched on when a new one first boots.
  - Power new panels on one at a time.
  - To force a number, put a line "KIOSK_NUMBER=2" in a file called
    kiosk.txt on the SD card's boot partition before the first boot.
  - To undo it later:  sudo ha-kiosk-identity --reset
EOF
}
step()  { printf '\n==> %s\n' "$*"; }
die()   { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --url)           [ $# -ge 2 ] || die "--url needs an address"; NEW_URL="$2"; shift ;;
        --url=*)         NEW_URL="${1#*=}" ;;
        --edatec-bsp)    INSTALL_BSP=1 ;;
        --edatec-bsp=*)  INSTALL_BSP=1; BSP_MODEL="${1#*=}" ;;
        --no-edatec-bsp) INSTALL_BSP=0 ;;
        --no-identity)   IDENTITY=0 ;;
        --no-upgrade)    UPGRADE=0 ;;
        --no-glances)    GLANCES=0 ;;
        -h|--help)       usage; exit 0 ;;
        *)               die "Unknown option: $1 (try --help)" ;;
    esac
    shift
done

[ "$(id -u)" -eq 0 ] || die "Run with sudo."

if [ -f "$SITE_CONF" ]; then
    # shellcheck disable=SC1090
    . "$SITE_CONF"
    echo "Site settings read from ${SITE_CONF}"
else
    echo "No kiosk-site.conf next to this script; using the example site settings."
fi
DEFAULT_URL="$HA_URL"

# LIVE=1 on a running system, 0 inside an image build (chroot), where
# services cannot be started and udev is not running.
LIVE=0
[ -d /run/systemd/system ] && LIVE=1

# ---------------------------------------------------------------------------
export DEBIAN_FRONTEND=noninteractive
step "Updating the system"
apt-get update
if [ "$UPGRADE" -eq 1 ]; then
    # Keep existing configuration files if a package asks which to use
    apt-get -y \
        -o Dpkg::Options::=--force-confdef \
        -o Dpkg::Options::=--force-confold \
        full-upgrade
else
    echo "Skipping system upgrade (--no-upgrade)."
fi

step "Installing packages"
apt-get install -y \
    xserver-xorg x11-xserver-utils xinit unclutter curl \
    python3-evdev python3-xlib python3-websocket iputils-arping alsa-utils \
    fonts-liberation fonts-noto-color-emoji
# Direct GPIO for the buzzer. Optional: the touch monitor falls back to the
# pinctrl command if these are missing.
apt-get install -y python3-gpiozero python3-lgpio \
    || echo "WARNING: GPIO libraries not installed; the buzzer will use pinctrl."
# Package is "chromium" on current releases, "chromium-browser" on older ones
apt-get install -y chromium || apt-get install -y chromium-browser

BSP_INSTALLED_NOW=0
if [ "$INSTALL_BSP" -eq 1 ]; then
    step "EDATEC board support package (${BSP_MODEL})"
    if [ -n "$(dpkg-query -W -f='${Package}\n' 'ed-*' 2>/dev/null || true)" ]; then
        echo "EDATEC packages already installed, skipping."
    elif curl -fsS https://apt.edatec.cn/bsp/ed-install.sh | bash -s "$BSP_MODEL"; then
        BSP_INSTALLED_NOW=1
        # EDATEC's installer restarts the panel by itself a few seconds after
        # it finishes. Wait for that here so the restart does not cut in
        # halfway through the steps below.
        if [ "$LIVE" -eq 1 ]; then
            cat << 'EOF'

EDATEC's installer restarts the panel when it finishes. Waiting for that...
After the restart, the install continues by itself on a panel made from the
kiosk image. If you started this script by hand, run it again.
EOF
            sleep 120
            echo "No restart happened; carrying on."
        fi
    else
        die "EDATEC install failed. Check the model name (--edatec-bsp=MODEL) and the network, or skip it with --no-edatec-bsp."
    fi
fi

# ---------------------------------------------------------------------------
step "Creating kiosk user"
if ! id -u "$KIOSK_USER" >/dev/null 2>&1; then
    useradd -m -s /bin/bash "$KIOSK_USER"
fi
for group in video input gpio render audio; do
    if getent group "$group" >/dev/null; then
        usermod -aG "$group" "$KIOSK_USER"
    fi
done

# ---------------------------------------------------------------------------
step "Configuring console boot and auto-login"
systemctl set-default multi-user.target
if systemctl list-unit-files lightdm.service >/dev/null 2>&1; then
    systemctl disable lightdm.service 2>/dev/null || true
fi

mkdir -p /etc/systemd/system/getty@tty1.service.d
cat > /etc/systemd/system/getty@tty1.service.d/autologin.conf << EOF
[Unit]
# Start the kiosk only once the panel has settled its name. The X server's
# access key is tied to the hostname, so a rename under a running session
# locks every newly started program out of the screen.
After=ha-kiosk-identity.service

[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin ${KIOSK_USER} --noclear %I \$TERM
EOF

# ---------------------------------------------------------------------------
step "Configuring X for the Pi display driver"
# A Pi 5 has separate devices for the built-in (DSI) screen, HDMI and 3D.
# Raspberry Pi's gldriver-test package works out at boot which one drives the
# screen and tells X. An earlier version of this script forced the HDMI
# device, which left the built-in screen switched off; remove that file.
apt-get install -y gldriver-test
rm -f /etc/X11/xorg.conf.d/99-vc4.conf

# ---------------------------------------------------------------------------
step "Allowing the kiosk user to set the backlight"
cat > /etc/udev/rules.d/99-backlight.rules << 'EOF'
ACTION=="add", SUBSYSTEM=="backlight", RUN+="/bin/chgrp video /sys/class/backlight/%k/brightness", RUN+="/bin/chmod g+w /sys/class/backlight/%k/brightness"
EOF
if [ "$LIVE" -eq 1 ]; then
    udevadm control --reload-rules
    udevadm trigger --subsystem-match=backlight --action=add || true
fi

# ---------------------------------------------------------------------------
step "Writing settings file ${CONF}"

# Set one KEY="VALUE" line in the settings file, in place (added at the end
# if the key is not there yet)
set_setting() {
    local tmp
    tmp="$(mktemp)"
    awk -v k="$1" -v v="$2" '
        index($0, k "=") == 1 { if (!done) print k "=\"" v "\""; done = 1; next }
        { print }
        END { if (!done) print k "=\"" v "\"" }' "$CONF" > "$tmp"
    cat "$tmp" > "$CONF"
    rm -f "$tmp"
}

if [ ! -f "$CONF" ]; then
    cat > "$CONF" << EOF
# Home Assistant kiosk settings. Edit, then reboot.

# Dashboard address
HA_URL="${NEW_URL:-$DEFAULT_URL}"

# Screen size and position of the browser window (width,height / x,y)
WINDOW_SIZE="800,1280"
WINDOW_POSITION="0,0"

# Where to park the invisible mouse pointer after each touch (x,y).
# A touch leaves the pointer where you tapped, and Home Assistant highlights
# whatever it is resting on. Pick a spot with nothing clickable; the default
# is the bottom-right corner. Leave empty ("") to switch parking off.
POINTER_PARK="799,1279"

# Seconds without a touch before the backlight dims
DIM_TIMEOUT="30"

# Brightness in use and when idle, in percent. Idle 0 = the lowest level
# (the ED-HMI3020-101C's backlight never switches fully off); set both to
# 100 to never dim.
BRIGHTNESS_FULL_PCT="100"
BRIGHTNESS_DIM_PCT="0"

# When the screen is idle (dimmed or off), should the touch that wakes it
# also reach the page ("no"), or only wake the screen ("yes")?
# Keep "no" with WallPanel: its screensaver needs that touch to dismiss
# itself, and it stops the touch from pressing anything underneath.
SWALLOW_WAKE_TOUCH="no"

# Sound on touch: "speaker" (built-in speaker), "buzzer" or "none".
# If the speaker cannot be used, the buzzer is used instead.
TOUCH_SOUND="speaker"

# Speaker sound: pitch in Hz, length in milliseconds, loudness 0 to 1
SOUND_FREQ="100"
SOUND_MS="15"
SOUND_VOLUME="0.5"

# Speaker output levels: OUT/HP run 0-39, DAC runs 0-175. Start low.
SPEAKER_CARD="rt5616codec"
SPEAKER_OUT_LEVEL="2"
SPEAKER_DAC_LEVEL="100"

# Buzzer GPIO pin and beep length in seconds (0.001 = 1 millisecond)
BUZZER_PIN="6"
BEEP_SECONDS="0.001"

# First-boot naming and addressing. Panel N is named <prefix>N and takes the
# address <net prefix>.<first host + N - 1>. These are only read on the boot
# where the panel claims its identity.
KIOSK_NAME_PREFIX="${KIOSK_NAME_PREFIX}"
KIOSK_NET_PREFIX="${KIOSK_NET_PREFIX}"
KIOSK_FIRST_HOST="${KIOSK_FIRST_HOST}"
KIOSK_COUNT="${KIOSK_COUNT}"
KIOSK_CIDR="${KIOSK_CIDR}"
KIOSK_GATEWAY="${KIOSK_GATEWAY}"
KIOSK_DNS="${KIOSK_DNS}"
EOF
    echo "Created."
elif [ -n "$NEW_URL" ]; then
    set_setting HA_URL "$NEW_URL"
    echo "Kept existing settings, updated HA_URL."
else
    echo "Kept existing settings."
fi

# Settings added after the first version of this script; added to older
# settings files too, so a repeat run picks them up.
if ! grep -q '^DISPLAY_ENTITY=' "$CONF"; then
    cat >> "$CONF" << 'EOF'

# Home Assistant display switch. The panel follows a toggle in Home Assistant:
# on = wake the screen (as a touch does), off = dim it now. The panel turns
# the toggle on when touched and off when it dims by itself.
# HA_TOKEN: a long-lived access token (Home Assistant: your profile >
#   Security > Long-lived access tokens). Empty = display switch off.
# DISPLAY_ENTITY: the toggle to follow. {hostname} is replaced by this
#   panel's name in lower case, so Kiosk1 follows input_boolean.kiosk1_display.
HA_TOKEN=""
DISPLAY_ENTITY="input_boolean.{hostname}_display"
EOF
    echo "Added the Home Assistant display switch settings."
fi
grep -q '^HA_TOKEN=' "$CONF" || set_setting HA_TOKEN ""
if ! grep -q '^REBOOT_ENTITY=' "$CONF"; then
    cat >> "$CONF" << 'EOF'

# Home Assistant buttons (input_button helpers; need HA_TOKEN). Pressing the
# button in Home Assistant makes this panel act. Empty = that button is off.
# {hostname} is replaced by this panel's name in lower case.
# RELOAD_ENTITY: reload the dashboard page (as Ctrl+Shift+R would).
# REBOOT_ENTITY: restart the panel. Ignored in the first 2 minutes after a
#   start, so a fault can never make the panel restart over and over.
RELOAD_ENTITY="input_button.{hostname}_reload"
REBOOT_ENTITY="input_button.{hostname}_reboot"
EOF
    echo "Added the Home Assistant reload and reboot button settings."
fi

if [ -f "$TOKEN_FILE" ]; then
    token="$(tr -d ' \t\r\n' < "$TOKEN_FILE")"
    if [[ "$token" =~ ^[A-Za-z0-9._-]+$ ]]; then
        set_setting HA_TOKEN "$token"
        echo "Home Assistant token taken from ${TOKEN_FILE}."
    else
        echo "WARNING: ${TOKEN_FILE} does not hold a valid token; ignoring it."
    fi
    unset token
    rm -f "$TOKEN_FILE"
fi

# The file holds the Home Assistant token: readable by root and the kiosk
# user only (the kiosk session and touch monitor run as that user)
chown "root:${KIOSK_USER}" "$CONF"
chmod 640 "$CONF"

# ---------------------------------------------------------------------------
step "Writing kiosk files to ${KIOSK_DIR}"
mkdir -p "$KIOSK_DIR"

cat > "${KIOSK_DIR}/touch_beep.py" << 'EOF'
#!/usr/bin/env python3
"""Touch monitor: sound on every touch, dim the backlight after inactivity,
and keep a Home Assistant display toggle in step with the screen.

Managed by install-kiosk.sh. Settings live in /etc/ha-kiosk.conf.
"""
import fcntl
import glob
import json
import math
import re
import socket
import struct
import subprocess
import sys
import threading
import time
import urllib.parse

from evdev import InputDevice, ecodes, list_devices

CONF = '/etc/ha-kiosk.conf'


def log(msg):
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def clean_value(value):
    """Return a setting's value without quotes or a trailing # comment."""
    value = value.strip()
    if value[:1] in ('"', "'"):
        end = value.find(value[0], 1)
        return value[1:end] if end > 0 else value[1:]
    return value.split('#', 1)[0].strip()


def load_settings():
    settings = {
        'SWALLOW_WAKE_TOUCH': 'no',
        'TOUCH_SOUND': 'speaker',
        'SOUND_FREQ': '100',
        'SOUND_MS': '15',
        'SOUND_VOLUME': '0.5',
        'SPEAKER_CARD': 'rt5616codec',
        'SPEAKER_OUT_LEVEL': '2',
        'SPEAKER_DAC_LEVEL': '100',
        'BUZZER_PIN': '6',
        'BEEP_SECONDS': '0.001',
        'DIM_TIMEOUT': '30',
        'BRIGHTNESS_FULL_PCT': '100',
        'BRIGHTNESS_DIM_PCT': '0',
        'HA_URL': 'http://homeassistant.local:8123/',
        'HA_TOKEN': '',
        'DISPLAY_ENTITY': 'input_boolean.{hostname}_display',
        'RELOAD_ENTITY': 'input_button.{hostname}_reload',
        'REBOOT_ENTITY': 'input_button.{hostname}_reboot',
    }
    try:
        with open(CONF) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith('#') or '=' not in line:
                    continue
                key, value = line.split('=', 1)
                key = key.strip()
                if key in settings:
                    settings[key] = clean_value(value)
    except OSError as e:
        log(f"Could not read {CONF} ({e}), using defaults")
    return settings


def number(key, fallback):
    """A numeric setting; a value that is not a number falls back, with a note."""
    try:
        return float(SETTINGS[key])
    except ValueError:
        log(f"{key}={SETTINGS[key]!r} in {CONF} is not a number; using {fallback}")
        return float(fallback)


SETTINGS = load_settings()
BUZZER_PIN = int(number('BUZZER_PIN', 6))
BEEP_SECONDS = number('BEEP_SECONDS', 0.001)
DIM_TIMEOUT = number('DIM_TIMEOUT', 30)
BRIGHTNESS_FULL_PCT = number('BRIGHTNESS_FULL_PCT', 100)
BRIGHTNESS_DIM_PCT = number('BRIGHTNESS_DIM_PCT', 0)
TOUCH_SOUND = SETTINGS['TOUCH_SOUND'].strip().lower()
SWALLOW_WAKE_TOUCH = SETTINGS['SWALLOW_WAKE_TOUCH'].strip().lower() in ('yes', 'true', '1', 'on')
SOUND_FREQ = number('SOUND_FREQ', 100)
SOUND_MS = number('SOUND_MS', 15)
SOUND_VOLUME = max(0.0, min(1.0, number('SOUND_VOLUME', 0.5)))
SPEAKER_CARD = SETTINGS['SPEAKER_CARD']
SPEAKER_OUT_LEVEL = SETTINGS['SPEAKER_OUT_LEVEL']
SPEAKER_DAC_LEVEL = SETTINGS['SPEAKER_DAC_LEVEL']
HA_URL = SETTINGS['HA_URL'].strip()
HA_TOKEN = SETTINGS['HA_TOKEN'].strip()
DISPLAY_ENTITY = SETTINGS['DISPLAY_ENTITY'].strip()
RELOAD_ENTITY = SETTINGS['RELOAD_ENTITY'].strip()
REBOOT_ENTITY = SETTINGS['REBOOT_ENTITY'].strip()
REBOOT_MIN_UPTIME = 120     # seconds after a start before a reboot press counts


class Backlight:
    def __init__(self):
        paths = sorted(glob.glob('/sys/class/backlight/*/brightness'))
        self.path = paths[0] if paths else None
        self.max = 255
        self.dimmed = None
        self.lock = threading.Lock()
        self.listeners = []     # called with True/False after each change
        if not self.path:
            log("Warning: no backlight device found, dimming disabled")
            return
        try:
            with open(self.path.replace('brightness', 'max_brightness')) as f:
                self.max = int(f.read().strip())
        except (OSError, ValueError):
            pass
        log(f"Backlight: {self.path} (max {self.max})")

    def _write(self, percent):
        level = round(self.max * percent / 100)
        if percent > 0:
            level = max(1, level)
        try:
            with open(self.path, 'w') as f:
                f.write(str(level))
        except OSError as e:
            log(f"Failed to set brightness: {e}")

    def set_dimmed(self, dimmed):
        if not self.path:
            return
        with self.lock:
            if dimmed == self.dimmed:
                return
            self.dimmed = dimmed
            self._write(BRIGHTNESS_DIM_PCT if dimmed else BRIGHTNESS_FULL_PCT)
            log("Dimmed" if dimmed else "Full brightness")
        for listener in self.listeners:
            listener(dimmed)


class Buzzer:
    def __init__(self, pin):
        self.pin = str(pin)
        self.busy = threading.Lock()
        self.device = None
        try:
            from gpiozero import OutputDevice
            self.device = OutputDevice(pin, initial_value=False)
            log("Buzzer: direct GPIO")
        except Exception as e:
            log(f"Buzzer: direct GPIO unavailable ({e}), using pinctrl")

    def _set(self, on):
        try:
            if self.device:
                self.device.on() if on else self.device.off()
            else:
                subprocess.run(['pinctrl', 'set', self.pin, 'op', 'dh' if on else 'dl'],
                               check=False)
        except Exception as e:
            log(f"Buzzer error: {e}")

    def _beep(self):
        try:
            self._set(True)
            time.sleep(BEEP_SECONDS)
        finally:
            self._set(False)
            self.busy.release()

    def beep(self):
        # Runs in the background so touches are never held up by the beep
        if self.busy.acquire(blocking=False):
            threading.Thread(target=self._beep, daemon=True).start()
        return True


class Speaker:
    """Plays a short tone through the built-in speaker.

    One aplay process stays open for the life of the service and is fed
    silence continuously, so the audio chip stays awake and a touch is heard
    straight away. The tone is dropped into that stream on each touch.
    The chip only accepts 48 kHz-family rates, so everything is 48 kHz.
    """
    RATE = 48000
    CHUNK_FRAMES = 480      # 10 ms of stereo 16-bit audio per write
    F_SETPIPE_SZ = 1031

    def __init__(self):
        self._setup_mixer()
        self.tone = self._make_tone()
        self.pending = b''
        self.lock = threading.Lock()
        self.failed = False
        self.proc = subprocess.Popen(
            ['aplay', '-q', '-D', f'hw:CARD={SPEAKER_CARD},DEV=0',
             '-t', 'raw', '-f', 'S16_LE', '-c', '2', '-r', str(self.RATE),
             '--period-size=480', '--buffer-size=1920', '-'],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, bufsize=0)
        try:
            # A small pipe keeps the delay between touch and sound short
            fcntl.fcntl(self.proc.stdin.fileno(), self.F_SETPIPE_SZ, 4096)
        except OSError:
            pass
        time.sleep(0.3)
        if self.proc.poll() is not None:
            raise RuntimeError(f"aplay exited with code {self.proc.returncode}")
        threading.Thread(target=self._feed, daemon=True).start()

    def _setup_mixer(self):
        settings = [
            ('OUT', 'on'), ('OUT Channel', 'on'),
            ('LOUT MIX DAC L1', 'on'), ('LOUT MIX DAC R1', 'on'),
            ('HP', 'on'), ('HPO MIX DAC1', 'on'),
            ('OUT', SPEAKER_OUT_LEVEL), ('HP', SPEAKER_OUT_LEVEL),
            ('DAC1', SPEAKER_DAC_LEVEL),
        ]
        for control, value in settings:
            subprocess.run(['amixer', '-c', SPEAKER_CARD, '-q', 'sset', control, str(value)],
                           check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def _make_tone(self):
        frames = max(1, int(self.RATE * SOUND_MS / 1000))
        amp = int(30000 * SOUND_VOLUME)
        data = bytearray()
        for i in range(frames):
            s = amp if math.sin(2 * math.pi * SOUND_FREQ * i / self.RATE) >= 0 else -amp
            data += struct.pack('<hh', s, s)
        return bytes(data)

    def _feed(self):
        size = self.CHUNK_FRAMES * 4
        silence = bytes(size)
        while True:
            with self.lock:
                if self.pending:
                    chunk, self.pending = self.pending[:size], self.pending[size:]
                    chunk += bytes(size - len(chunk))
                else:
                    chunk = silence
            try:
                self.proc.stdin.write(chunk)
            except (OSError, ValueError) as e:
                self.failed = True
                log(f"Speaker stopped ({e})")
                return

    def beep(self):
        if self.failed:
            return False
        with self.lock:
            self.pending = self.tone
        return True


def make_sounder():
    if TOUCH_SOUND == 'none':
        log("Touch sound: off")
        return None
    if TOUCH_SOUND == 'speaker':
        try:
            speaker = Speaker()
            log(f"Touch sound: speaker ({SOUND_FREQ:g} Hz, {SOUND_MS:g} ms)")
            return speaker
        except Exception as e:
            log(f"Speaker unavailable ({e}); using the buzzer")
    return Buzzer(BUZZER_PIN)


def run_x_keys(names):
    """Press and release a key combination on the kiosk screen, as a keyboard
    would. Returns an error message, or None on success."""
    try:
        from Xlib import X, XK, display as xdisplay
        from Xlib.ext import xtest
    except ImportError:
        return "python3-xlib is not installed"
    try:
        # The kiosk session lets every program of this user reach the screen
        # (startx.sh runs xhost for it), so no access key is needed
        d = xdisplay.Display(':0')
    except Exception as e:
        return f"cannot reach the screen ({e}); is the kiosk session running?"
    try:
        codes = [d.keysym_to_keycode(XK.string_to_keysym(n)) for n in names]
        if 0 in codes:
            return f"the screen has no key for one of {names}"
        for code in codes:
            xtest.fake_input(d, X.KeyPress, code)
        for code in reversed(codes):
            xtest.fake_input(d, X.KeyRelease, code)
        d.sync()
        return None
    except Exception as e:
        return str(e) or type(e).__name__
    finally:
        try:
            d.close()
        except Exception:
            pass


def reload_page():
    """Reload the dashboard, skipping the browser's cache (Ctrl+Shift+R)."""
    error = run_x_keys(['Control_L', 'Shift_L', 'r'])
    if error:
        log(f"Reload failed: {error}")
    else:
        log("Reloaded the dashboard")


def uptime():
    try:
        with open('/proc/uptime') as f:
            return float(f.read().split()[0])
    except (OSError, ValueError, IndexError):
        return 0.0


def reboot_panel():
    up = uptime()
    if up < REBOOT_MIN_UPTIME:
        log(f"Reboot press ignored: the panel started only {up:.0f} s ago "
            f"(presses count after {REBOOT_MIN_UPTIME} s)")
        return
    log("Rebooting")
    try:
        result = subprocess.run(['sudo', '-n', '/usr/bin/systemctl', 'reboot'],
                                capture_output=True, text=True, timeout=30)
    except Exception as e:
        log(f"Reboot failed: {e}")
        return
    if result.returncode != 0:
        log(f"Reboot failed: {(result.stderr or result.stdout).strip() or result.returncode}. "
            f"Rerun install-kiosk.sh to restore the reboot permission.")


class HAConnection:
    """This panel's link to Home Assistant.

    Display toggle: turning the toggle on in Home Assistant wakes the screen
    as a touch does; turning it off dims it. The panel turns the toggle on
    when it is touched and off when it dims by itself, so Home Assistant
    always shows whether the screen is lit.

    Buttons: pressing one of this panel's buttons (input_button helpers) in
    Home Assistant runs its action here, such as reloading the dashboard or
    restarting the panel. Only presses made while the panel is connected
    count. A button's state when the panel connects is only remembered, never
    acted on, so a press made while the panel was off or unreachable can
    never restart it, let alone over and over.

    The panel connects out to Home Assistant's websocket API (the same
    address as the dashboard) and reconnects by itself. While Home Assistant
    cannot be reached, the panel works on its own exactly as before.
    """
    PING_EVERY = 25         # seconds between keep-alive pings
    SILENCE_LIMIT = 70      # seconds without any message = connection is dead
    NOT_A_PRESS = ('unknown', 'unavailable')

    def __init__(self, ha_url, token, display_pattern, on_remote, buttons):
        import websocket    # python3-websocket; ImportError if missing
        self.websocket = websocket
        parts = urllib.parse.urlsplit(ha_url)
        scheme = 'wss' if parts.scheme == 'https' else 'ws'
        self.ws_url = f"{scheme}://{parts.netloc}/api/websocket"
        self.token = token
        self.display_pattern = display_pattern     # None = no display toggle
        self.on_remote = on_remote
        self.button_patterns = buttons  # [(setting name, pattern, action)]
        self.entity = None              # the display toggle in use
        self.buttons = {}               # entity -> (setting name, action)
        self.last_press = {}            # entity -> time of its last press
        self.ws = None
        self.send_lock = threading.Lock()
        self.state_lock = threading.Lock()
        self.wanted = None      # what the screen is doing: True = lit
        self.known = None       # what Home Assistant last showed or was told
        self.next_id = 1
        self.kick = threading.Event()
        threading.Thread(target=self._connect_loop, daemon=True).start()
        threading.Thread(target=self._send_loop, daemon=True).start()

    @staticmethod
    def resolve(pattern):
        """An entity id with {hostname} filled in (read at every connect, as
        a panel can be renamed on its first boot)."""
        host = socket.gethostname().split('.')[0].lower()
        host = re.sub(r'[^a-z0-9_]', '_', host)
        return pattern.replace('{hostname}', host).strip().lower()

    @staticmethod
    def valid(entity):
        return re.fullmatch(r'[a-z0-9_]+\.[a-z0-9_]+', entity) is not None

    def report(self, lit):
        """Tell Home Assistant whether the screen is lit. Never blocks."""
        with self.state_lock:
            self.wanted = lit
        self.kick.set()

    def _send(self, ws, message):
        with self.send_lock:
            message['id'] = self.next_id
            self.next_id += 1
            ws.send(json.dumps(message))
            return message['id']

    def _drop(self, ws):
        if self.ws is ws:
            self.ws = None
        try:
            ws.close()
        except Exception:
            pass

    def _send_loop(self):
        while True:
            kicked = self.kick.wait(self.PING_EVERY)
            self.kick.clear()
            ws = self.ws
            if ws is None:
                continue
            with self.state_lock:
                lit = self.wanted
                pending = self.entity is not None and lit is not None and lit != self.known
                if pending:
                    self.known = lit
            try:
                if pending:
                    self._send(ws, {
                        'type': 'call_service',
                        'domain': self.entity.split('.', 1)[0],
                        'service': 'turn_on' if lit else 'turn_off',
                        'target': {'entity_id': self.entity},
                    })
                elif not kicked:
                    self._send(ws, {'type': 'ping'})
            except Exception as e:
                log(f"Home Assistant: send failed ({e})")
                with self.state_lock:
                    self.known = None
                self._drop(ws)

    def _connect_loop(self):
        delay = 5
        while True:
            self.connected_ok = False
            try:
                self._session()
            except Exception as e:
                if self.connected_ok:
                    delay = 5
                log(f"Home Assistant: {str(e) or type(e).__name__}; retrying in {delay} s")
            time.sleep(delay)
            delay = min(delay * 2, 60)

    def _session(self):
        entity = None
        if self.display_pattern:
            entity = self.resolve(self.display_pattern)
            if not self.valid(entity):
                raise RuntimeError(f"DISPLAY_ENTITY {entity!r} is not a valid entity id")
        buttons = {}
        for name, pattern, action in self.button_patterns:
            button = self.resolve(pattern)
            if not self.valid(button):
                log(f"Home Assistant: {name} {button!r} is not a valid entity id; ignoring it")
            elif button == entity or button in buttons:
                log(f"Home Assistant: {name} {button!r} is already in use; ignoring it")
            else:
                buttons[button] = (name, action)
        watched = ([entity] if entity else []) + list(buttons)
        if not watched:
            raise RuntimeError("nothing to follow (DISPLAY_ENTITY and the buttons are all off)")

        ws = self.websocket.create_connection(self.ws_url, timeout=10)
        try:
            msg = json.loads(ws.recv())
            if msg.get('type') != 'auth_required':
                raise RuntimeError(f"unexpected reply from {self.ws_url}")
            ws.send(json.dumps({'type': 'auth', 'access_token': self.token}))
            msg = json.loads(ws.recv())
            if msg.get('type') != 'auth_ok':
                raise RuntimeError("Home Assistant refused the token (check HA_TOKEN)")
            self.entity = entity
            self.buttons = buttons
            self.first_snapshot = True
            with self.state_lock:
                self.known = None
            sub_id = self._send(ws, {'type': 'subscribe_entities', 'entity_ids': watched})
            ws.settimeout(self.SILENCE_LIMIT)
            self.ws = ws
            self.connected_ok = True
            log(f"Home Assistant: connected, following {', '.join(watched)}")
            while True:
                msg = json.loads(ws.recv())
                if msg.get('type') == 'result' and not msg.get('success', True):
                    error = msg.get('error') or {}
                    log(f"Home Assistant: request refused: {error.get('message', error)}")
                elif msg.get('type') == 'event' and msg.get('id') == sub_id:
                    self._handle(msg.get('event') or {})
        finally:
            self._drop(ws)

    def _handle(self, event):
        entity = self.entity
        if 'a' in event:
            # Current states: right after subscribing, and later for any
            # watched entity that is created while connected
            added = event['a']
            if entity and entity in added:
                with self.state_lock:
                    self.known = added[entity].get('s') == 'on'
                self.kick.set()     # bring Home Assistant in line with the screen
            for button in self.buttons:
                if button in added:
                    # Remembered, never acted on: this is not a new press
                    state = added[button].get('s')
                    if state not in self.NOT_A_PRESS:
                        self.last_press[button] = state
            if self.first_snapshot:
                self.first_snapshot = False
                if entity and entity not in added:
                    log(f"Home Assistant: {entity} does not exist. Create it under "
                        f"Settings > Devices & services > Helpers > Toggle.")
                for button in self.buttons:
                    if button not in added:
                        log(f"Home Assistant: {button} does not exist. Create it under "
                            f"Settings > Devices & services > Helpers > Button.")

        for changed, diff in (event.get('c') or {}).items():
            state = (diff.get('+') or {}).get('s')
            if state is None:
                continue            # an attribute change, not a state change
            if changed == entity:
                lit = state == 'on'
                with self.state_lock:
                    if lit == self.known:
                        continue    # our own change coming back
                    self.known = lit
                log(f"Home Assistant turned {entity} {'on' if lit else 'off'}")
                if self.on_remote:
                    self.on_remote(lit)
            elif changed in self.buttons:
                # A button's state is the time it was last pressed. Going
                # unavailable and back (Home Assistant reloading its helpers)
                # brings back the same time, which is not a press.
                if state in self.NOT_A_PRESS or state == self.last_press.get(changed):
                    continue
                self.last_press[changed] = state
                name, action = self.buttons[changed]
                log(f"Home Assistant: {changed} pressed")
                threading.Thread(target=action, daemon=True).start()


def make_ha_connection(on_remote):
    """on_remote: called when Home Assistant switches the display toggle, or
    None when this panel has no backlight to control."""
    if not HA_TOKEN:
        log("Home Assistant link: off (no HA_TOKEN in settings)")
        return None
    display = DISPLAY_ENTITY if on_remote else None
    if on_remote is None and DISPLAY_ENTITY:
        log("Home Assistant display switch: off (no backlight to control)")
    buttons = [(name, pattern, action) for name, pattern, action in (
        ('RELOAD_ENTITY', RELOAD_ENTITY, reload_page),
        ('REBOOT_ENTITY', REBOOT_ENTITY, reboot_panel),
    ) if pattern]
    if not display and not buttons:
        log("Home Assistant link: off (display switch and buttons all switched off)")
        return None
    try:
        return HAConnection(HA_URL, HA_TOKEN, display, on_remote, buttons)
    except ImportError:
        log("Home Assistant link: off (python3-websocket is not installed)")
        return None

def find_touchscreen():
    for path in list_devices():
        device = InputDevice(path)
        if 'touch' in device.name.lower():
            return device
    raise RuntimeError("Touchscreen device not found")


def main():
    log("Starting touch monitor...")
    backlight = Backlight()
    sounder = make_sounder()
    dim_timer = None
    ha = None
    state = threading.Lock()
    touching = False    # a finger is on the screen
    grabbed = False     # touches are being kept from the browser

    def restart_dim_timer():
        nonlocal dim_timer
        if dim_timer:
            dim_timer.cancel()
        dim_timer = threading.Timer(DIM_TIMEOUT, go_idle)
        dim_timer.daemon = True
        dim_timer.start()

    def go_idle():
        nonlocal grabbed
        with state:
            if touching:
                # Never go idle under a finger; try again later
                restart_dim_timer()
                return
            backlight.set_dimmed(True)
            if SWALLOW_WAKE_TOUCH and not grabbed:
                # While idle, keep touches to ourselves so the touch that
                # wakes the screen does not also press something on the page
                try:
                    touchscreen.grab()
                    grabbed = True
                except OSError as e:
                    log(f"Could not hold back the wake touch: {e}")

    def remote_change(lit):
        """Home Assistant switched the display toggle."""
        nonlocal grabbed
        if lit:
            with state:
                backlight.set_dimmed(False)
                restart_dim_timer()
                if grabbed and not touching:
                    # Awake again, so touches go straight to the page
                    try:
                        touchscreen.ungrab()
                    except OSError:
                        pass
                    grabbed = False
        elif touching:
            # Someone is using the screen; keep it lit and say so
            ha.report(True)
        else:
            go_idle()

    try:
        touchscreen = find_touchscreen()
        log(f"Using touchscreen: {touchscreen.name} at {touchscreen.path}")
        log("Wake touch: " + ("wakes the screen only" if SWALLOW_WAKE_TOUCH
                              else "also reaches the page"))

        ha = make_ha_connection(remote_change if backlight.path else None)
        if ha and backlight.path:
            backlight.listeners.append(lambda dimmed: ha.report(not dimmed))

        backlight.set_dimmed(False)
        restart_dim_timer()

        for event in touchscreen.read_loop():
            if event.type != ecodes.EV_KEY or event.code != ecodes.BTN_TOUCH:
                continue
            if event.value == 1:        # finger down
                with state:
                    touching = True
                if sounder and not sounder.beep():
                    # The speaker stopped working; fall back to the buzzer
                    sounder = Buzzer(BUZZER_PIN)
                    sounder.beep()
                backlight.set_dimmed(False)
                restart_dim_timer()
            elif event.value == 0:      # finger up
                with state:
                    touching = False
                    if grabbed:
                        # The wake touch is over; let touches through again
                        try:
                            touchscreen.ungrab()
                        except OSError:
                            pass
                        grabbed = False
    except KeyboardInterrupt:
        log("Shutting down...")
    except Exception as e:
        log(f"Error: {e}")
        sys.exit(1)


if __name__ == "__main__":
    main()
EOF

cat > "${KIOSK_DIR}/pointer_park.py" << 'EOF'
#!/usr/bin/env python3
"""Park the invisible mouse pointer in a quiet spot after each touch.

A touch leaves the pointer where the finger was. Home Assistant then shows
its hover highlight on whatever is under it, for example a blue circle on an
icon after the screensaver is dismissed. Moving the pointer away clears it.

Started by startx.sh inside the kiosk's X session. Managed by install-kiosk.sh.
"""
import sys
import threading

from evdev import InputDevice, ecodes, list_devices
from Xlib import display

PARK_DELAY = 0.4    # seconds after the finger lifts


def find_touchscreen():
    for path in list_devices():
        device = InputDevice(path)
        if 'touch' in device.name.lower():
            return device
    raise RuntimeError("Touchscreen device not found")


def main():
    try:
        x, y = (int(v) for v in sys.argv[1].split(','))
    except (IndexError, ValueError):
        x, y = 799, 1279

    xdisplay = display.Display()
    root = xdisplay.screen().root

    def park():
        try:
            root.warp_pointer(x, y)
            xdisplay.sync()
        except Exception as e:
            print(f"pointer_park: could not move the pointer: {e}", flush=True)

    # X starts with the pointer in the middle of the screen
    park()
    print(f"pointer_park: parking at {x},{y} after each touch", flush=True)

    timer = None
    for event in find_touchscreen().read_loop():
        if event.type != ecodes.EV_KEY or event.code != ecodes.BTN_TOUCH:
            continue
        if timer:
            timer.cancel()
        if event.value == 0:    # finger lifted
            timer = threading.Timer(PARK_DELAY, park)
            timer.daemon = True
            timer.start()


if __name__ == "__main__":
    main()
EOF

cat > "${KIOSK_DIR}/startx.sh" << 'EOF'
#!/bin/bash
# Kiosk X session. Managed by install-kiosk.sh.
# Settings live in /etc/ha-kiosk.conf.

HA_URL="http://homeassistant.local:8123/lovelace/0?wp_enabled=true"
WINDOW_SIZE="800,1280"
WINDOW_POSITION="0,0"
POINTER_PARK="799,1279"
[ -r /etc/ha-kiosk.conf ] && . /etc/ha-kiosk.conf
# The browser has no use for the Home Assistant token
unset HA_TOKEN

# Keep a log of this session and the one before it
LOG="$HOME/ha-kiosk/kiosk.log"
[ -f "$LOG" ] && mv -f "$LOG" "$LOG.1"
exec > "$LOG" 2>&1
echo "Kiosk session started $(date)"

PROFILE="$HOME/.config/chromium-kiosk"
# Chromium refuses to start if its profile looks locked by another computer,
# which is what a leftover lock looks like after the panel is renamed.
# Only one Chromium ever runs here, so a leftover lock is always stale.
rm -f "$PROFILE"/Singleton*

# Let this user's programs reach the screen whatever the hostname is
xhost "+SI:localuser:$(id -un)" >/dev/null

# Disable X screen blanking and power management
xset s off
xset -dpms
xset s noblank

# Hide cursor
unclutter -idle 0 -noevents -root &

# Keep the invisible pointer out of the way after each touch
if [ -n "$POINTER_PARK" ]; then
    python3 -u "$HOME/ha-kiosk/pointer_park.py" "$POINTER_PARK" &
fi

# Wait until Home Assistant answers
until curl -s -o /dev/null --max-time 3 "$HA_URL"; do
    sleep 3
done

CHROMIUM=$(command -v chromium || command -v chromium-browser)

exec "$CHROMIUM" \
    --kiosk "$HA_URL" \
    --window-position="$WINDOW_POSITION" \
    --window-size="$WINDOW_SIZE" \
    --user-data-dir="$PROFILE" \
    --no-first-run \
    --no-default-browser-check \
    --noerrdialogs \
    --disable-infobars \
    --disable-session-crashed-bubble \
    --disable-features=Translate \
    --hide-scrollbars \
    --touch-events=enabled \
    --disable-pinch \
    --overscroll-history-navigation=0 \
    --password-store=basic \
    --check-for-update-interval=31536000 \
    --disable-extensions \
    --disable-sync \
    --disable-component-update \
    --disable-background-networking
EOF

cat > "${KIOSK_HOME}/.xinitrc" << EOF
#!/bin/bash
exec ${KIOSK_DIR}/startx.sh
EOF

cat > "${KIOSK_HOME}/.bash_profile" << 'EOF'
# Managed by install-kiosk.sh
[ -f ~/.profile ] && . ~/.profile

# Auto-start the kiosk on tty1. If the browser exits, X exits, this shell
# ends, and the tty1 auto-login starts everything again. The pause stops a
# browser that keeps failing from tripping the login restart limit, which
# would leave the screen dead until the next reboot.
if [ -z "${DISPLAY:-}" ] && [ "$(tty)" = "/dev/tty1" ]; then
    startx
    sleep 10
    exit
fi
EOF

chown -R "${KIOSK_USER}:${KIOSK_USER}" \
    "$KIOSK_DIR" "${KIOSK_HOME}/.xinitrc" "${KIOSK_HOME}/.bash_profile"
chmod 750 "$KIOSK_DIR" "${KIOSK_DIR}/startx.sh" "${KIOSK_HOME}/.xinitrc"
chmod 640 "${KIOSK_DIR}/touch_beep.py" "${KIOSK_DIR}/pointer_park.py"

# ---------------------------------------------------------------------------
step "Installing the touch service"
cat > /etc/systemd/system/ha-touch.service << EOF
[Unit]
Description=HA Kiosk Touch Monitor (beep, backlight dimming, HA display switch and buttons)

[Service]
Type=simple
ExecStart=/usr/bin/python3 -u ${KIOSK_DIR}/touch_beep.py
WorkingDirectory=${KIOSK_DIR}
StandardOutput=journal
StandardError=journal
Restart=always
RestartSec=5
User=${KIOSK_USER}
Group=${KIOSK_USER}

[Install]
WantedBy=multi-user.target
EOF

# The reboot button in Home Assistant: the touch monitor runs as the kiosk
# user, which may run this one command as root and nothing else
SUDOERS_FILE="/etc/sudoers.d/ha-kiosk-reboot"
cat > "$SUDOERS_FILE" << EOF
# Managed by install-kiosk.sh. Lets the touch monitor restart the panel when
# its reboot button is pressed in Home Assistant. Nothing else.
${KIOSK_USER} ALL=(root) NOPASSWD: /usr/bin/systemctl reboot
EOF
chmod 440 "$SUDOERS_FILE"
if command -v visudo >/dev/null 2>&1 && ! visudo -cqf "$SUDOERS_FILE"; then
    rm -f "$SUDOERS_FILE"
    echo "WARNING: could not set up the reboot permission; the reboot button will not work."
fi

# The Electron-era kiosk service competed with the tty1 auto-login for the
# X server. Remove it if this unit was set up from the old guide.
if [ -f /etc/systemd/system/ha-kiosk.service ]; then
    echo "Removing old ha-kiosk.service"
    systemctl disable ha-kiosk.service 2>/dev/null || true
    rm -f /etc/systemd/system/ha-kiosk.service
fi

# ---------------------------------------------------------------------------
if [ "$GLANCES" -eq 1 ]; then
    step "Installing Glances (system health for Home Assistant)"
    apt-get install -y glances
    # The web/API mode needs extra Python modules that differ by release:
    # Bottle for Glances 3 (Bookworm), FastAPI + Uvicorn for Glances 4 (Trixie).
    for pkg in python3-fastapi python3-uvicorn python3-jinja2 python3-bottle; do
        apt-get install -y "$pkg" >/dev/null 2>&1 || true
    done

    # The packaged service runs a different mode; ours replaces it
    systemctl disable glances.service 2>/dev/null || true
    if [ "$LIVE" -eq 1 ]; then
        systemctl stop glances.service 2>/dev/null || true
    fi

    cat > /etc/systemd/system/ha-glances.service << EOF
[Unit]
Description=Glances API for Home Assistant
After=network.target

[Service]
Type=simple
# Runs as a throwaway unprivileged user; refreshes every 10 s to keep load low
DynamicUser=yes
CacheDirectory=ha-glances
Environment=HOME=/var/cache/ha-glances
ExecStart=/usr/bin/glances -w -p ${GLANCES_PORT} -t 10
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
    systemctl enable ha-glances.service
    if [ "$LIVE" -eq 1 ]; then
        systemctl daemon-reload
        systemctl --no-block restart ha-glances.service || true
    fi
elif [ -f /etc/systemd/system/ha-glances.service ]; then
    step "Glances"
    systemctl disable ha-glances.service 2>/dev/null || true
    if [ "$LIVE" -eq 1 ]; then
        systemctl stop ha-glances.service 2>/dev/null || true
    fi
    echo "Glances service switched off (--no-glances). The package is left installed."
fi

# ---------------------------------------------------------------------------
step "Installing the first-boot naming and addressing step"
cat > /usr/local/sbin/ha-kiosk-identity << 'EOF'
#!/bin/bash
# ha-kiosk-identity - give this panel its own name and static address.
# Managed by install-kiosk.sh. Runs once, on the first boot on the kiosk
# network. "ha-kiosk-identity --reset" puts the panel back on automatic
# addressing and lets it claim again on the next boot.
set -u

CONF="/etc/ha-kiosk.conf"
OVERRIDE="/boot/firmware/kiosk.txt"
MARKER="/var/lib/ha-kiosk/identity-done"
HOSTS="/etc/hosts"
CLOUD_DIR="/etc/cloud"
SSH_DIR="/etc/ssh"

# Fallbacks only; the real values come from /etc/ha-kiosk.conf
KIOSK_NAME_PREFIX="Kiosk"
KIOSK_NET_PREFIX="192.168.50"
KIOSK_FIRST_HOST="2"
KIOSK_COUNT="3"
KIOSK_CIDR="29"
KIOSK_GATEWAY="192.168.50.1"
KIOSK_DNS="192.168.50.1"
# shellcheck disable=SC1090
[ -r "$CONF" ] && . "$CONF"

DEV=""
CUR_IP=""
CON=""

log() { echo "ha-kiosk-identity: $*"; }

# Find the network device in use, its address and its connection profile
find_link() {
    DEV=$(ip -4 route show default 2>/dev/null \
        | awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}')
    [ -n "$DEV" ] || return 1
    CUR_IP=$(ip -4 -o addr show dev "$DEV" scope global 2>/dev/null \
        | awk '{print $4}' | cut -d/ -f1 | head -n1)
    [ -n "$CUR_IP" ] || return 1
    CON=$(nmcli -g GENERAL.CONNECTION device show "$DEV" 2>/dev/null)
    [ -n "$CON" ]
}

wait_for_link() {
    local i
    for i in $(seq 1 40); do
        find_link && return 0
        sleep 3
    done
    return 1
}

# Is this address inside the kiosk network (and not its network or
# broadcast address)?
on_kiosk_network() {
    local ip="$1" host block net
    [ "${ip%.*}" = "$KIOSK_NET_PREFIX" ] || return 1
    host="${ip##*.}"
    block=$((1 << (32 - KIOSK_CIDR)))
    net=$((KIOSK_FIRST_HOST / block * block))
    [ "$host" -gt "$net" ] && [ "$host" -lt $((net + block - 1)) ]
}

# True if nothing on the network answers for this address (ARP probe)
is_free() {
    arping -D -q -c 2 -w 3 -I "$DEV" "$1" >/dev/null 2>&1
}

has_address() {
    ip -4 -o addr show dev "$DEV" 2>/dev/null | grep -q " $1/"
}

set_static() {
    nmcli connection modify "$CON" \
        ipv4.addresses "$1/$KIOSK_CIDR" \
        ipv4.gateway "$KIOSK_GATEWAY" \
        ipv4.dns "$KIOSK_DNS" \
        ipv4.method manual \
        && nmcli connection up "$CON" >/dev/null
}

set_dhcp() {
    nmcli connection modify "$CON" \
        ipv4.gateway "" \
        ipv4.addresses "" \
        ipv4.dns "" \
        ipv4.method auto \
        && nmcli connection up "$CON" >/dev/null
}

read_override() {
    [ -r "$OVERRIDE" ] || return 0
    tr -d '\r' < "$OVERRIDE" \
        | sed -n 's/^[[:space:]]*KIOSK_NUMBER[[:space:]]*=[[:space:]]*"\{0,1\}\([0-9]\{1,\}\)"\{0,1\}[[:space:]]*$/\1/p' \
        | head -n1
}

[ "$(id -u)" -eq 0 ] || { log "must run as root"; exit 1; }

if [ "${1:-}" = "--reset" ]; then
    if find_link; then
        set_dhcp || log "could not switch $CON back to automatic addressing"
    fi
    rm -f "$MARKER"
    log "reset: automatic addressing restored; the panel will claim a name and address on its next boot"
    exit 0
fi

[ -e "$MARKER" ] && exit 0

if ! command -v nmcli >/dev/null 2>&1; then
    log "NetworkManager (nmcli) not found; cannot set an address. Nothing changed."
    exit 0
fi

if ! wait_for_link; then
    log "no network connection yet; will retry"
    exit 1
fi

if ! on_kiosk_network "$CUR_IP"; then
    log "address $CUR_IP is not on the kiosk network ${KIOSK_NET_PREFIX}.x/${KIOSK_CIDR}; nothing changed, will check again next boot"
    exit 0
fi

NUMBER="$(read_override)"
if [ -n "$NUMBER" ]; then
    if [ "$NUMBER" -lt 1 ] || [ "$NUMBER" -gt "$KIOSK_COUNT" ]; then
        log "KIOSK_NUMBER=$NUMBER in $OVERRIDE is outside 1-${KIOSK_COUNT}; ignoring it"
        NUMBER=""
    else
        log "using KIOSK_NUMBER=$NUMBER from $OVERRIDE"
    fi
fi

# Already holding one of the claimable addresses? Then it is ours.
if [ -z "$NUMBER" ]; then
    idx=$(( ${CUR_IP##*.} - KIOSK_FIRST_HOST + 1 ))
    if [ "$idx" -ge 1 ] && [ "$idx" -le "$KIOSK_COUNT" ]; then
        NUMBER="$idx"
        log "already on $CUR_IP; keeping it"
    fi
fi

# Otherwise take the lowest address nobody answers on
if [ -z "$NUMBER" ]; then
    sleep $((RANDOM % 15))
    for n in $(seq 1 "$KIOSK_COUNT"); do
        candidate="${KIOSK_NET_PREFIX}.$((KIOSK_FIRST_HOST + n - 1))"
        if is_free "$candidate"; then
            NUMBER="$n"
            break
        fi
        log "$candidate is in use"
    done
fi

if [ -z "$NUMBER" ]; then
    log "no free address among the ${KIOSK_COUNT} panel addresses; staying on $CUR_IP, will check again next boot"
    exit 0
fi

ADDR="${KIOSK_NET_PREFIX}.$((KIOSK_FIRST_HOST + NUMBER - 1))"
NAME="${KIOSK_NAME_PREFIX}${NUMBER}"
log "claiming $NAME at $ADDR on $DEV (connection: $CON)"

if ! set_static "$ADDR"; then
    log "could not apply the static address; restoring automatic addressing, will retry"
    set_dhcp
    exit 1
fi

for _ in $(seq 1 10); do
    has_address "$ADDR" && break
    sleep 2
done
if ! has_address "$ADDR"; then
    log "$ADDR did not come up; restoring automatic addressing, will retry"
    set_dhcp
    exit 1
fi

# Second look: did another new panel claim the same address at the same time?
if ! is_free "$ADDR"; then
    log "another device also answers on $ADDR; backing off, will retry"
    set_dhcp
    exit 1
fi

if ! arping -q -c 2 -w 3 -I "$DEV" "$KIOSK_GATEWAY" >/dev/null 2>&1; then
    log "gateway $KIOSK_GATEWAY not reachable from $ADDR; restoring automatic addressing, will retry"
    set_dhcp
    exit 1
fi

# Hostname
hostnamectl set-hostname "$NAME"
if grep -q '^127\.0\.1\.1' "$HOSTS" 2>/dev/null; then
    sed -i "s/^127\.0\.1\.1.*/127.0.1.1\t$NAME/" "$HOSTS"
else
    printf '127.0.1.1\t%s\n' "$NAME" >> "$HOSTS"
fi
# Stop cloud-init (used by Raspberry Pi Imager settings) from renaming it back
if [ -d "$CLOUD_DIR" ]; then
    mkdir -p "$CLOUD_DIR/cloud.cfg.d"
    printf 'preserve_hostname: true\nmanage_etc_hosts: false\n' \
        > "$CLOUD_DIR/cloud.cfg.d/99-ha-kiosk.cfg"
fi

# A panel made from a shared image has no SSH host keys yet; give it its own
if ! ls "$SSH_DIR"/ssh_host_*_key >/dev/null 2>&1; then
    log "generating SSH host keys"
    ssh-keygen -A >/dev/null 2>&1 || log "ssh-keygen failed"
    systemctl --no-block restart ssh >/dev/null 2>&1 || true
fi

mkdir -p "$(dirname "$MARKER")"
printf '%s %s %s\n' "$NAME" "$ADDR" "$(date -Is)" > "$MARKER"
log "done: this panel is $NAME at $ADDR"
EOF
chmod 755 /usr/local/sbin/ha-kiosk-identity

cat > /etc/systemd/system/ha-kiosk-identity.service << 'EOF'
[Unit]
Description=HA Kiosk first-boot identity (hostname + static address)
After=network-online.target NetworkManager.service
Wants=network-online.target
ConditionPathExists=!/var/lib/ha-kiosk/identity-done

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ha-kiosk-identity
Restart=on-failure
RestartSec=30

[Install]
WantedBy=multi-user.target
EOF

if [ "$IDENTITY" -eq 1 ]; then
    systemctl enable ha-kiosk-identity.service
else
    systemctl disable ha-kiosk-identity.service 2>/dev/null || true
    echo "Not armed (--no-identity): this panel keeps its current name and address."
fi

systemctl enable ha-touch.service
if [ "$LIVE" -eq 1 ]; then
    systemctl daemon-reload
    # --no-block: when this script runs from the first-boot installer, waiting
    # here for the service to start would wait on the installer itself
    systemctl --no-block restart ha-touch.service || true
fi

# ---------------------------------------------------------------------------
step "Done"
# shellcheck disable=SC1090
. "$CONF"
cat << EOF
Dashboard address : ${HA_URL}
Settings file     : ${CONF}
Kiosk files       : ${KIOSK_DIR}

Next:
  1. sudo reboot
  2. The screen stays black until Home Assistant answers, then shows the
     dashboard. Sign in once with a USB keyboard.
  3. Check: sudo journalctl -u ha-touch.service -n 20
EOF
if [ -n "${HA_TOKEN:-}" ]; then
    host="$(hostname | cut -d. -f1 | tr 'A-Z' 'a-z' | tr -c 'a-z0-9_\n' '_')"
    cat << EOF

Home Assistant display switch: on. This panel follows
  ${DISPLAY_ENTITY//\{hostname\}/$host}
(the name changes if the panel renames itself on its first boot; the touch
monitor log shows which toggle it follows). Create a Toggle helper with that
name in Home Assistant. To switch every panel at once, give each panel's
toggle the same label and target that label in automations.
EOF
    if [ -n "${RELOAD_ENTITY:-}${REBOOT_ENTITY:-}" ]; then
        cat << EOF

Home Assistant buttons: create a Button helper for each in Home Assistant.
EOF
        if [ -n "${RELOAD_ENTITY:-}" ]; then
            echo "  ${RELOAD_ENTITY//\{hostname\}/$host}  reloads the dashboard"
        fi
        if [ -n "${REBOOT_ENTITY:-}" ]; then
            echo "  ${REBOOT_ENTITY//\{hostname\}/$host}  restarts the panel"
        fi
    fi
else
    cat << EOF

Home Assistant display switch and buttons: off. To use them, put a long-lived access token
in HA_TOKEN in ${CONF} and run: sudo systemctl restart ha-touch.service
EOF
fi
if [ "$IDENTITY" -eq 1 ] && [ ! -e /var/lib/ha-kiosk/identity-done ]; then
    last_host=$((KIOSK_FIRST_HOST + KIOSK_COUNT - 1))
    cat << EOF

Name and address: on the next boot on the kiosk network this panel takes the
first free address from ${KIOSK_NET_PREFIX}.${KIOSK_FIRST_HOST}-${last_host} and the matching name
(${KIOSK_NAME_PREFIX}1-${KIOSK_COUNT}), so its address will change. Make sure every other
panel is switched on first.
See what it chose with: sudo journalctl -u ha-kiosk-identity -b
EOF
fi
if [ "$GLANCES" -eq 1 ]; then
    cat << EOF

Glances: in Home Assistant add the "Glances" integration with this panel's
address and port ${GLANCES_PORT}. Check it is serving with:
  systemctl status ha-glances.service
  curl -s http://localhost:${GLANCES_PORT}/api/4/status || curl -s http://localhost:${GLANCES_PORT}/api/3/status
EOF
fi
if [ "$BSP_INSTALLED_NOW" -eq 1 ]; then
    echo
    echo "EDATEC drivers were installed in this run; they take effect after the reboot."
fi
