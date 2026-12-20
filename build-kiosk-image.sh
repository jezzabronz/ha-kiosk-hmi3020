#!/bin/bash
#
# build-kiosk-image.sh - turn a stock Raspberry Pi OS Lite image into a
# kiosk "bootstrap" image for the EDATEC ED-HMI3020-101C.
#
# Run this once, on a Linux PC. Flash the image it produces to each panel's
# drive. On first boot the panel installs the kiosk by itself (it runs
# install-kiosk.sh), reboots, claims its name and address, and comes up as a
# Home Assistant kiosk. Nothing is typed on the panel.
#
# Run "sudo ./build-kiosk-image.sh --help" for options.
#
set -euo pipefail

HERE="$(dirname "$(readlink -f "$0")")"
IMAGE=""
OUTPUT=""
SCRIPT="${HERE}/install-kiosk.sh"
SITE_CONF="${HERE}/kiosk-site.conf"
SITE_CONF_GIVEN=0
ADMIN_USER=""
PASSWORD_HASH=""
SSH_KEY=""
HA_TOKEN_FILE=""
TIMEZONE=""
MOUNTED_BOOT=""
MOUNTED_ROOT=""

usage() {
    cat << 'EOF'
build-kiosk-image.sh - make a kiosk bootstrap image from stock Raspberry Pi OS Lite

Usage:
  sudo ./build-kiosk-image.sh --image STOCK.img[.xz] --user NAME [options]
  sudo ./build-kiosk-image.sh --mounted BOOTDIR ROOTDIR --user NAME [options]

Required:
  --image FILE         Stock Raspberry Pi OS Lite (64-bit, Bookworm) image,
                       .img or .img.xz. It is copied, never modified.
  --user NAME          Admin user to create on every panel (your SSH login).
                       You are asked for its password; only a scrambled
                       (hashed) form is stored in the image.

Options:
  --output FILE        Image to write. Default: kiosk-bootstrap-YYYYMMDD.img
                       in the current folder.
  --script FILE        install-kiosk.sh to include. Default: the copy next to
                       this script.
  --site-conf FILE     Your site settings (dashboard address, kiosk network).
                       Default: kiosk-site.conf next to this script, if it
                       exists. See kiosk-site.conf.example.
  --password-hash H    Use this password hash instead of asking for a password
                       (make one with: openssl passwd -6).
  --ssh-key FILE       Public key to authorise for the admin user.
  --ha-token-file FILE A file holding a Home Assistant long-lived access token
                       (just the token). Switches on the Home Assistant
                       display switch on every panel. The token is stored in
                       the image, so keep the image file private.
  --timezone ZONE      Panel timezone, e.g. Europe/London.
                       Default: this PC's timezone.
  --mounted BOOT ROOT  Instead of an image file, apply the changes to a drive
                       that is already flashed with stock Raspberry Pi OS and
                       mounted on this PC (its boot and root partitions).
  -h, --help           Show this help.

After building:
  Flash the output image to each drive (Raspberry Pi Imager: "Use custom";
  answer NO when it offers to apply OS customisation settings).
  The panel needs wired network with internet access on its first boot.
  If an install fails, the log is install-kiosk.log on the boot partition.

To update install-kiosk.sh or kiosk-site.conf later without rebuilding:
  replace it on the image's (or a flashed drive's) boot partition.
EOF
}
step() { printf '\n==> %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --image)         [ $# -ge 2 ] || die "--image needs a file"; IMAGE="$2"; shift ;;
        --output)        [ $# -ge 2 ] || die "--output needs a file"; OUTPUT="$2"; shift ;;
        --script)        [ $# -ge 2 ] || die "--script needs a file"; SCRIPT="$2"; shift ;;
        --site-conf)     [ $# -ge 2 ] || die "--site-conf needs a file"; SITE_CONF="$2"; SITE_CONF_GIVEN=1; shift ;;
        --user)          [ $# -ge 2 ] || die "--user needs a name"; ADMIN_USER="$2"; shift ;;
        --password-hash) [ $# -ge 2 ] || die "--password-hash needs a value"; PASSWORD_HASH="$2"; shift ;;
        --ssh-key)       [ $# -ge 2 ] || die "--ssh-key needs a file"; SSH_KEY="$2"; shift ;;
        --ha-token-file) [ $# -ge 2 ] || die "--ha-token-file needs a file"; HA_TOKEN_FILE="$2"; shift ;;
        --timezone)      [ $# -ge 2 ] || die "--timezone needs a zone"; TIMEZONE="$2"; shift ;;
        --mounted)       [ $# -ge 3 ] || die "--mounted needs BOOTDIR and ROOTDIR"
                         MOUNTED_BOOT="$2"; MOUNTED_ROOT="$3"; shift 2 ;;
        -h|--help)       usage; exit 0 ;;
        *)               die "Unknown option: $1 (try --help)" ;;
    esac
    shift
done

[ "$(id -u)" -eq 0 ] || die "Run with sudo."
[ -n "$ADMIN_USER" ] || die "--user NAME is required (try --help)."
[[ "$ADMIN_USER" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "User name must be lowercase letters, digits, - or _."
[ "$ADMIN_USER" != "hakiosk" ] || die "hakiosk is the kiosk's own account; choose a different admin user."
[ -f "$SCRIPT" ] || die "install-kiosk.sh not found at $SCRIPT (use --script FILE)."
if [ "$SITE_CONF_GIVEN" -eq 1 ] && [ ! -f "$SITE_CONF" ]; then
    die "Site settings file not found: $SITE_CONF"
fi
if [ -n "$SSH_KEY" ]; then
    [ -f "$SSH_KEY" ] || die "SSH key file not found: $SSH_KEY"
    grep -qE '^(ssh-|ecdsa-|sk-)' "$SSH_KEY" || die "$SSH_KEY does not look like a public key."
fi
HA_TOKEN=""
if [ -n "$HA_TOKEN_FILE" ]; then
    [ -f "$HA_TOKEN_FILE" ] || die "Token file not found: $HA_TOKEN_FILE"
    HA_TOKEN="$(tr -d ' \t\r\n' < "$HA_TOKEN_FILE")"
    [[ "$HA_TOKEN" =~ ^[A-Za-z0-9._-]+$ ]] \
        || die "$HA_TOKEN_FILE should hold only a Home Assistant long-lived access token."
fi
if [ -z "$TIMEZONE" ]; then
    TIMEZONE="$(timedatectl show -p Timezone --value 2>/dev/null || true)"
    [ -n "$TIMEZONE" ] || TIMEZONE="$(cat /etc/timezone 2>/dev/null || true)"
    [ -n "$TIMEZONE" ] || TIMEZONE="Etc/UTC"
fi
if [ -n "$MOUNTED_BOOT" ]; then
    [ -z "$IMAGE" ] || die "Use either --image or --mounted, not both."
    [ -d "$MOUNTED_BOOT" ] && [ -d "$MOUNTED_ROOT" ] || die "--mounted folders not found."
else
    [ -n "$IMAGE" ] || die "--image FILE is required (try --help)."
    [ -f "$IMAGE" ] || die "Image not found: $IMAGE"
    for tool in losetup mount umount; do
        command -v "$tool" >/dev/null || die "Missing tool: $tool"
    done
fi
command -v openssl >/dev/null || [ -n "$PASSWORD_HASH" ] || die "Missing tool: openssl (or pass --password-hash)."

# ---------------------------------------------------------------------------
if [ -z "$PASSWORD_HASH" ]; then
    step "Password for admin user '${ADMIN_USER}'"
    read -r -s -p "Password: " pw1; echo
    read -r -s -p "Again:    " pw2; echo
    [ -n "$pw1" ] || die "Password cannot be empty."
    [ "$pw1" = "$pw2" ] || die "Passwords do not match."
    PASSWORD_HASH="$(printf '%s' "$pw1" | openssl passwd -6 -stdin)"
    unset pw1 pw2
fi
case "$PASSWORD_HASH" in
    \$*) ;;
    *) die "That does not look like a password hash (it should start with \$)." ;;
esac

# ---------------------------------------------------------------------------
LOOP=""
WORK=""
cleanup() {
    set +e
    if [ -n "$WORK" ]; then
        mountpoint -q "$WORK/boot" && umount "$WORK/boot"
        mountpoint -q "$WORK/root" && umount "$WORK/root"
        rmdir "$WORK/boot" "$WORK/root" "$WORK" 2>/dev/null
    fi
    [ -n "$LOOP" ] && losetup -d "$LOOP" 2>/dev/null
}
trap cleanup EXIT

if [ -n "$MOUNTED_BOOT" ]; then
    BOOT="$MOUNTED_BOOT"
    ROOT="$MOUNTED_ROOT"
else
    [ -n "$OUTPUT" ] || OUTPUT="kiosk-bootstrap-$(date +%Y%m%d).img"
    [ "$(readlink -f "$OUTPUT")" != "$(readlink -f "$IMAGE")" ] || die "--output must differ from --image."

    step "Copying the stock image to ${OUTPUT}"
    case "$IMAGE" in
        *.xz) command -v xz >/dev/null || die "Missing tool: xz"
              xz -dc "$IMAGE" > "$OUTPUT" ;;
        *)    cp --sparse=always "$IMAGE" "$OUTPUT" ;;
    esac
    # The image may hold a Home Assistant token; keep it private to this user
    chmod 600 "$OUTPUT"

    step "Opening the image"
    LOOP="$(losetup -fP --show "$OUTPUT")"
    sleep 1
    [ -b "${LOOP}p1" ] && [ -b "${LOOP}p2" ] || die "Expected two partitions in the image; found something else."
    WORK="$(mktemp -d)"
    mkdir "$WORK/boot" "$WORK/root"
    mount "${LOOP}p1" "$WORK/boot"
    mount "${LOOP}p2" "$WORK/root"
    BOOT="$WORK/boot"
    ROOT="$WORK/root"
fi

# ---------------------------------------------------------------------------
step "Checking this is Raspberry Pi OS"
[ -f "$BOOT/cmdline.txt" ] || die "No cmdline.txt on the boot partition; this is not a Raspberry Pi OS boot partition."
[ -f "$ROOT/etc/os-release" ] || die "No /etc/os-release on the root partition; this is not a Linux root partition."
CODENAME="$(sed -n 's/^VERSION_CODENAME=//p' "$ROOT/etc/os-release" | tr -d '"')"
echo "Release: ${CODENAME:-unknown}"
[ "$CODENAME" = "bookworm" ] || echo "WARNING: expected bookworm. Continuing, but this combination is untested."
[ -d "$ROOT/usr/share/zoneinfo" ] && [ ! -f "$ROOT/usr/share/zoneinfo/$TIMEZONE" ] \
    && die "Unknown timezone: $TIMEZONE"

# ---------------------------------------------------------------------------
step "Boot partition: install script, site settings, admin user, SSH"
cp "$SCRIPT" "$BOOT/install-kiosk.sh"
if [ -f "$SITE_CONF" ]; then
    cp "$SITE_CONF" "$BOOT/kiosk-site.conf"
    echo "Site settings included from ${SITE_CONF}."
else
    rm -f "$BOOT/kiosk-site.conf"
    echo "WARNING: no kiosk-site.conf; panels will use the example addresses in install-kiosk.sh."
fi
printf '%s:%s\n' "$ADMIN_USER" "$PASSWORD_HASH" > "$BOOT/userconf.txt"
: > "$BOOT/ssh"
rm -f "$BOOT/install-kiosk.log"
if [ -n "$SSH_KEY" ]; then
    cp "$SSH_KEY" "$BOOT/kiosk-admin.pub"
else
    rm -f "$BOOT/kiosk-admin.pub"
fi
# install-kiosk.sh moves the token into the panel's settings file and
# deletes this copy on first boot
if [ -n "$HA_TOKEN" ]; then
    printf '%s\n' "$HA_TOKEN" > "$BOOT/kiosk-ha-token.txt"
    echo "Home Assistant token included."
else
    rm -f "$BOOT/kiosk-ha-token.txt"
fi
unset HA_TOKEN

# ---------------------------------------------------------------------------
step "Root partition: timezone (${TIMEZONE}) and the first-boot installer"
echo "$TIMEZONE" > "$ROOT/etc/timezone"
ln -sfn "/usr/share/zoneinfo/$TIMEZONE" "$ROOT/etc/localtime"

mkdir -p "$ROOT/usr/local/sbin"
cat > "$ROOT/usr/local/sbin/ha-kiosk-bootstrap" << 'EOF'
#!/bin/bash
# ha-kiosk-bootstrap - run install-kiosk.sh once, on the first boot with
# network access. Put here by build-kiosk-image.sh.
set -u

SCRIPT="/boot/firmware/install-kiosk.sh"
LOG="/boot/firmware/install-kiosk.log"
KEY="/boot/firmware/kiosk-admin.pub"
DONE="/var/lib/ha-kiosk/bootstrap-done"

say() {
    echo "[$(date '+%F %T')] $*" >> "$LOG"
    echo "ha-kiosk-bootstrap: $*"
    echo "*** Kiosk setup: $* ***" > /dev/tty1 2>/dev/null || true
}

[ -e "$DONE" ] && exit 0
[ -f "$SCRIPT" ] || { say "no $SCRIPT; nothing to do"; exit 0; }

say "waiting for the network"
ok=0
for _ in $(seq 1 60); do
    if getent hosts deb.debian.org >/dev/null 2>&1; then ok=1; break; fi
    sleep 5
done
if [ "$ok" -ne 1 ]; then
    say "no internet access yet; will try again in 5 minutes"
    exit 1
fi

# Package downloads fail if the clock is wrong; give time sync a moment
for _ in $(seq 1 24); do
    [ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" = "yes" ] && break
    sleep 5
done

# Authorise the admin's SSH key, if one was supplied
if [ -f "$KEY" ]; then
    admin="$(id -nu 1000 2>/dev/null || true)"
    if [ -n "$admin" ]; then
        home="$(getent passwd "$admin" | cut -d: -f6)"
        mkdir -p "$home/.ssh"
        touch "$home/.ssh/authorized_keys"
        if ! grep -qxF "$(cat "$KEY")" "$home/.ssh/authorized_keys"; then
            cat "$KEY" >> "$home/.ssh/authorized_keys"
        fi
        chmod 700 "$home/.ssh"
        chmod 600 "$home/.ssh/authorized_keys"
        chown -R "$admin:$admin" "$home/.ssh"
        say "SSH key authorised for $admin"
    fi
fi

say "installing the kiosk (takes 15-20 minutes, the panel restarts when done)"
if bash "$SCRIPT" >> "$LOG" 2>&1; then
    mkdir -p "$(dirname "$DONE")"
    date -Is > "$DONE"
    systemctl disable ha-kiosk-bootstrap.service >/dev/null 2>&1 || true
    say "install finished; restarting"
    sync
    systemctl --no-block reboot
    exit 0
fi

say "install FAILED; see $LOG. Will try again in 5 minutes"
exit 1
EOF
chmod 755 "$ROOT/usr/local/sbin/ha-kiosk-bootstrap"

mkdir -p "$ROOT/etc/systemd/system/multi-user.target.wants"
cat > "$ROOT/etc/systemd/system/ha-kiosk-bootstrap.service" << 'EOF'
[Unit]
Description=HA Kiosk first-boot install
After=network-online.target userconfig.service
Wants=network-online.target
ConditionPathExists=!/var/lib/ha-kiosk/bootstrap-done

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/ha-kiosk-bootstrap
TimeoutStartSec=infinity
Restart=on-failure
RestartSec=300

[Install]
WantedBy=multi-user.target
EOF
ln -sfn ../ha-kiosk-bootstrap.service \
    "$ROOT/etc/systemd/system/multi-user.target.wants/ha-kiosk-bootstrap.service"
rm -f "$ROOT/var/lib/ha-kiosk/bootstrap-done"

sync

# ---------------------------------------------------------------------------
step "Done"
if [ -n "$MOUNTED_BOOT" ]; then
    echo "Drive prepared. Unmount it safely, fit it to the panel and power on."
else
    cat << EOF
Image written: ${OUTPUT}

Flash it to each panel's drive. In Raspberry Pi Imager choose "Use custom",
pick this file, and answer NO to applying OS customisation settings.
EOF
fi
cat << EOF

First boot, with the panel on wired network with internet access:
  1. The drive is expanded and the panel restarts (about a minute).
  2. The kiosk installs by itself (15-20 minutes), then the panel restarts.
  3. The panel claims its name and address and shows Home Assistant.
     Sign in once with a USB keyboard.

Admin login on every panel: ${ADMIN_USER}
If it does not finish: read install-kiosk.log on the drive's boot partition.
EOF
if [ -n "$HA_TOKEN_FILE" ]; then
    cat << 'EOF'

Home Assistant display switch: on. In Home Assistant create a Toggle helper
for each panel, named "Kiosk1 display", "Kiosk2 display" and so on
(input_boolean.kiosk1_display ...), all with the same label so automations
can switch every panel at once.
The image contains the token: keep it private.
EOF
fi
