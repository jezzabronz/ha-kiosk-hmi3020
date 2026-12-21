# ha-kiosk-hmi3020

Turn an **EDATEC ED-HMI3020-101C** (Raspberry Pi 5 with a 10.1" touch screen) into a wall-mounted **Home Assistant** touch panel.

Build one image on a Linux PC, flash it to every panel, power them on, and each one installs itself, names itself and comes up showing your dashboard. Nothing is typed on the panel.

## What you get

- **Chromium kiosk** showing a Home Assistant dashboard full screen in portrait (800×1280), no cursor or scrollbars. Waits for Home Assistant before loading and restarts itself if the browser exits.
- **Touch sound** on every touch, from the built-in speaker or the on-board buzzer (GPIO 6).
- **Backlight dimming** after 30 seconds idle; full brightness again on touch.
- **Home Assistant display switch** (optional): each panel follows an `input_boolean` in Home Assistant, so automations can wake or dim a screen, and the toggle shows when someone is using a panel.
- **Reload and reboot buttons** (optional): press a button in Home Assistant to reload a panel's dashboard or restart the panel.
- **Self-assigned name and address**: on first boot each panel takes the first free address from a small range on the kiosk network as a static IP, and names itself `Kiosk1`, `Kiosk2`, … to match.
- **Glances** API on port 61208 so Home Assistant's Glances integration can watch CPU, memory, disk and temperature.
- Pointer parking, so Home Assistant's hover highlight doesn't stick on whatever you last tapped.
- Screensaver is left to [WallPanel](https://github.com/j-a-n/lovelace-wallpanel) inside Home Assistant, enabled for the panels only by `?wp_enabled=true` in the address.

## Files

| File | What it does |
|---|---|
| `install-kiosk.sh` | Installs and configures everything on a panel running Raspberry Pi OS Lite. Safe to run again. |
| `build-kiosk-image.sh` | Turns a stock Raspberry Pi OS Lite image into a bootstrap image that runs `install-kiosk.sh` on first boot. |
| `kiosk-site.conf.example` | Your dashboard address and kiosk network. Copy to `kiosk-site.conf` (git-ignored) and edit. |
| [`home-assistant/`](home-assistant/) | Home Assistant and UniFi network setup: kiosk network, automatic sign-in, helpers, doorbell pop-up, screensaver card, Kiosk Health dashboard. |
| [`mount/`](mount/) | 3D-printed flush wall mount (portrait): STL files, fitting guide, renders and a 3D viewer. |

## Home Assistant setup

The panels work best on a small network of their own (a /29 on UniFi is plenty). Home Assistant then trusts that network and signs every panel in as a non-admin `kiosk` user by itself, so a freshly flashed panel comes up on the dashboard with no keyboard. [home-assistant/README.md](home-assistant/README.md) covers the network, the sign-in, the helpers the panels follow, WallPanel and the screensaver, the doorbell pop-up and a Kiosk Health dashboard.

## Wall mounting

The panel can be mounted flush against a plasterboard wall, in portrait, with two 3D-printed parts: a bracket screwed to a stud and a mount on the back of the panel. It hangs on keyhole slots, so it lifts off for servicing. See [mount/README.md](mount/README.md), or step through it in the [interactive 3D viewer](https://jezzabronz.github.io/ha-kiosk-hmi3020/mount/viewer.html).

![Flush wall mount](mount/images/01-finished.png)

## Quick start: build an image for all panels

You need a Linux PC, the stock **Raspberry Pi OS Lite 64-bit (Bookworm)** image, and wired network with internet access for the panels' first boot.

```bash
git clone https://github.com/jezzabronz/ha-kiosk-hmi3020.git
cd ha-kiosk-hmi3020

cp kiosk-site.conf.example kiosk-site.conf
nano kiosk-site.conf          # your dashboard address and kiosk network

sudo ./build-kiosk-image.sh \
    --image 2025-xx-xx-raspios-bookworm-arm64-lite.img.xz \
    --user youradmin \
    --ssh-key ~/.ssh/id_ed25519.pub
    # optional: --ha-token-file kiosk-token.txt   (turns on the display switch)
```

Flash the resulting `kiosk-bootstrap-YYYYMMDD.img` to each panel's drive with Raspberry Pi Imager ("Use custom", and answer **No** to OS customisation). Then power the panels on **one at a time**, with any already-installed panels switched on:

1. The drive expands and the panel restarts (about a minute).
2. The kiosk installs itself (15–20 minutes), then restarts.
3. The panel claims its name and address and shows Home Assistant, already signed in if Home Assistant trusts the kiosk network ([Home Assistant setup](#home-assistant-setup)). Otherwise sign in once with a USB keyboard.

If it doesn't finish, read `install-kiosk.log` on the drive's boot partition.

To force a panel number, put `KIOSK_NUMBER=2` in a file called `kiosk.txt` on the boot partition before first boot.

## Installing on a panel that's already running

Copy `install-kiosk.sh` (and your `kiosk-site.conf`) to the panel and run:

```bash
sudo ./install-kiosk.sh            # first install
sudo ./install-kiosk.sh --no-upgrade   # repeat run, keeps your settings
sudo ./install-kiosk.sh --help     # all options
```

Use `--no-identity` on a panel whose name and address should be left alone.

## Settings on the panel

Everything lives in `/etc/ha-kiosk.conf`: dashboard address, window size, dim timeout and brightness, touch sound, buzzer pin, display switch token and entity, kiosk network. Edit it and reboot (or `sudo systemctl restart ha-touch.service` for touch, sound and dimming settings).

## Home Assistant display switch

1. In Home Assistant, create a non-admin user for the panels and a long-lived access token for it (Profile → Security).
2. Create a Toggle helper per panel: `Kiosk1 display` → `input_boolean.kiosk1_display`, and so on. Give them all the same label so one automation can switch every panel.
3. Put the token in `HA_TOKEN` in `/etc/ha-kiosk.conf` (or build the image with `--ha-token-file`) and restart `ha-touch.service`.

Turning a toggle on wakes that screen as a touch would; turning it off dims it. The panel turns its toggle on when touched and off when it dims by itself. The panel connects out to Home Assistant's websocket API at the dashboard's address, so no MQTT or add-on is needed. If Home Assistant can't be reached, the panel carries on by itself and reconnects.

Example: wake every panel when the doorbell rings.

```yaml
triggers:
  - trigger: state
    entity_id: binary_sensor.front_doorbell
    to: "on"
actions:
  - action: input_boolean.turn_on
    target:
      label_id: kiosk_display
```

## Reload and reboot buttons

These use the same token and connection as the display switch. Create two Button helpers per panel (**Settings → Devices & services → Helpers → Create helper → Button**):

| Helper name | Entity | What a press does |
|---|---|---|
| `Kiosk1 reload` | `input_button.kiosk1_reload` | Reloads the dashboard page, skipping the browser cache (Ctrl+Shift+R). Takes a few seconds. |
| `Kiosk1 reboot` | `input_button.kiosk1_reboot` | Restarts the panel. Back on the dashboard in about a minute. |

Give all the reload buttons one label and all the reboot buttons another, and one action can press every panel's button:

```yaml
actions:
  - action: input_button.press
    target:
      label_id: kiosk_reload
```

- Only presses made while the panel is connected count. A press made while a panel is off or can't reach Home Assistant is ignored, not saved up for later.
- A reboot press in the first 2 minutes after a panel starts is ignored, so nothing can keep a panel restarting.
- The entity names are set by `RELOAD_ENTITY` and `REBOOT_ENTITY` in `/etc/ha-kiosk.conf`. Empty one to switch that button off.
- A frozen panel can't hear the button. For that, cut its power with a smart plug or relay.

## Logs

```bash
sudo journalctl -u ha-touch.service -f          # touch, sound, dimming, display switch, buttons
sudo journalctl -u ha-kiosk-identity -b         # name and address claim
cat /home/hakiosk/ha-kiosk/kiosk.log            # browser session
```

## Security notes

- The kiosk runs as `hakiosk`. Its only sudo right is `systemctl reboot`, for the reboot button (`/etc/sudoers.d/ha-kiosk-reboot`). Anyone who has the Home Assistant token, or who can sign in to Home Assistant as a user allowed to press the button, can restart the panels.
- `/etc/ha-kiosk.conf` holds the Home Assistant token and is readable only by root and `hakiosk`. The token is never passed to the browser.
- An image built with `--ha-token-file` contains the token: store it like a password.
- Glances has no password; anything that can reach a panel on port 61208 can read its system stats. Use `--no-glances` if that matters on your network.

## Status

Chromium on the panel has been run on real hardware. The full image-and-first-boot flow and the display switch have been tested less; treat them as early. Issues and pull requests welcome.

## Licence

[MIT](LICENSE)
