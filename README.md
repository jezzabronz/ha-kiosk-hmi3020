# ha-kiosk-hmi3020

Scripts, Home Assistant config and a 3D-printed wall mount for turning EDATEC's **ED-HMI3020-101C** (a Raspberry Pi 5 with a 10.1" touch screen) into a Home Assistant wall panel.

I run two of these at home, one by the front entry and one in the hallway. They're mounted in portrait, flush with the plasterboard, powered over PoE, and each one shows the Home Assistant dashboard full screen. I build one image on a Linux PC and flash it to every panel's drive; on first boot a panel installs everything itself, gives itself a name and address, and comes up on the dashboard without a keyboard ever being plugged in.

| The screensaver | The dashboard |
|---|---|
| ![One of my panels showing the screensaver](docs/images/panel-screensaver.jpg) | ![One of my panels showing my dashboard](docs/images/panel-dashboard.jpg) |

On the left, the [screensaver](home-assistant/README.md#5-the-screensaver-card): a clock over a sky that follows the real sun, moon and weather outside, here on a rainy evening. On the right, the dashboard it gives way to when someone touches the screen. The dashboard is my own and isn't part of this repo; yours can be anything Home Assistant can show.

![Render of the panel on its 3D-printed mount: fitted flush, and pulled apart](docs/images/render-panel-on-mount.jpg)

Each panel sits flush in the wall on a 3D-printed mount: a bracket screwed to a stud inside a small opening, and a mount on the back of the panel that hangs on it by two screw heads in keyhole slots. Left, as it looks fitted; right, pulled apart. The [mount guide](mount/README.md) has the STL files and fitting steps, and the [3D walkthrough](https://jezzabronz.github.io/ha-kiosk-hmi3020/mount/viewer.html) lets you turn it around.

## How it fits together

The panel runs Raspberry Pi OS Lite with Chromium in kiosk mode, pointed at a Home Assistant dashboard. Alongside the browser, a small service (`ha-touch`) handles the things a browser can't: a click on every touch, dimming the backlight when nobody's using the screen, and a websocket connection to Home Assistant so automations can wake a panel, reload its page or restart it. Nothing in Home Assistant has to connect *in* to the panel for that; the panel connects out and listens.

The panels live on a small network of their own. That isn't compulsory, but it's what makes two of the nicest parts work: each panel can safely claim its own fixed address on first boot, and Home Assistant can sign anything on that network in as a limited `kiosk` user automatically. My network is UniFi; any router that can give the panels their own subnet will do. [docs/network.md](docs/network.md) explains what the network needs and how I set mine up.

On the Home Assistant side, the screensaver, the hidden header and sidebar, the doorbell pop-up and a health dashboard are all ordinary Home Assistant config, in [home-assistant/](home-assistant/).

## What you need

- **ED-HMI3020-101C panels.** Mine are the 4 GB version with EDATEC's PoE module, [ED-HMI3020-101C-04001-P](https://nz.element14.com/edatec/ed-hmi3020-101c-04001-p/panel-pc-10-1-tft-lcd-4gb-rpi/dp/4627193), bought from element14. For PoE you need one of the variants with the PoE module (order codes ending in `-P`); the others run from 5 V over USB-C. Before you buy, read about the [backlight](#known-issue-the-backlight-never-turns-fully-off).
- **A Linux PC** to build the image (it uses `losetup` and `mount`), and the stock **Raspberry Pi OS Lite 64-bit (Bookworm)** image, which is what EDATEC supports.
- **Home Assistant**, any install type, reachable from the panels by its LAN address.
- **A wired network with internet access** for each panel's first boot: it downloads packages and EDATEC's drivers.
- Recommended: **a small dedicated network** for the panels, as above.
- Optional: a 3D printer, for the [wall mount](mount/).

## Features, and what each one depends on

Only the dashboard itself is essential; everything else can be left out.

| Feature | Depends on | Notes |
|---|---|---|
| Full-screen dashboard in Chromium, no cursor or scrollbars, restarts itself if the browser dies | Home Assistant | Core |
| Click on every touch (built-in speaker, or the buzzer on GPIO 6) | Nothing extra | `TOUCH_SOUND=none` turns it off |
| Backlight dims to its lowest level after 30 s idle, wakes on touch | Nothing extra | It can't switch fully off on this panel; see the [known issue](#known-issue-the-backlight-never-turns-fully-off). Times and levels in `/etc/ha-kiosk.conf`. |
| Pointer parking, so Home Assistant's hover highlight doesn't stick where you last tapped | Nothing extra | |
| Panel names itself `Kiosk1`, `Kiosk2`… and claims a fixed address on first boot | A subnet with a few addresses outside the DHCP pool, and nothing else claiming them; NetworkManager (Bookworm's default) | `--no-identity` to skip |
| Automatic sign-in as the `kiosk` user | A subnet used only by the panels, and Home Assistant's `trusted_networks` login | Without it, sign in once per panel with a USB keyboard |
| Display toggle in Home Assistant (wake or dim a panel from automations) | A long-lived token for the `kiosk` user; an `input_boolean` per panel | Off until a token is set |
| Reload and reboot buttons in Home Assistant | The same token; two `input_button`s per panel | |
| Screensaver | [WallPanel](https://github.com/j-a-n/lovelace-wallpanel) (HACS) | Panels switch it on with `?wp_enabled=true` in their address, so other browsers are unaffected |
| [Living-sky clock and weather](home-assistant/README.md#5-the-screensaver-card) on the screensaver | WallPanel, [`screensaver-card.js`](home-assistant/screensaver-card.js), a weather entity, Home Assistant's location | Solar/house/battery line needs power sensors; leave `energy` out if you have none |
| Header hidden for the panels | Kiosk Mode (HACS) | |
| Doorbell pop-up with live camera | A doorbell that exposes an `event` entity (mine is UniFi Protect), a camera entity, Bubble Card, card-mod | |
| Kiosk Health dashboard | Glances on the panel (installed by default) and Home Assistant's Glances integration; button-card, apexcharts-card | PoE power figures need a switch integration that reports per-port power (mine is UniFi Network) |
| Force reboot of a frozen panel | Something Home Assistant can switch the panel's power with: a PoE switch port it controls (UniFi Network here), or a smart plug | |

## Setting it up

This is the order I'd do it in. Each step links to the detail.

1. **The network.** Give the panels their own small subnet and work out the addresses. [docs/network.md](docs/network.md)
2. **Home Assistant.** Create the `kiosk` user and its token, set up the trusted-network sign-in, and create the helpers the panels follow. Dashboard extras (screensaver, doorbell, health) can come later. [home-assistant/README.md](home-assistant/README.md)
3. **Build the image and flash the panels.** Below.
4. **Mount them.** [mount/README.md](mount/README.md), or the [interactive 3D walkthrough](https://jezzabronz.github.io/ha-kiosk-hmi3020/mount/viewer.html).

## Building the image

```bash
git clone https://github.com/jezzabronz/ha-kiosk-hmi3020.git
cd ha-kiosk-hmi3020

cp kiosk-site.conf.example kiosk-site.conf
nano kiosk-site.conf
```

`kiosk-site.conf` holds the two things that are specific to your house: the dashboard address the panels open, and the kiosk network's addresses. It's git-ignored, so your addresses never end up in a commit. Use Home Assistant's LAN address in `HA_URL` rather than an external hostname, and keep `?wp_enabled=true` on the end if you use WallPanel.

Then build:

```bash
sudo ./build-kiosk-image.sh \
    --image 2025-xx-xx-raspios-bookworm-arm64-lite.img.xz \
    --user youradmin \
    --ssh-key ~/.ssh/id_ed25519.pub \
    --ha-token-file kiosk-token.txt
```

`--user` is your own SSH login on the panels (you're asked for its password; only a hash goes in the image). `--ha-token-file` is a text file holding the `kiosk` user's long-lived token; leave it out and the panels work, but without the display toggle and buttons. The image then contains that token, so keep the `.img` somewhere private. `--help` lists the rest.

Flash the resulting `kiosk-bootstrap-YYYYMMDD.img` to each panel's drive. In Raspberry Pi Imager choose "Use custom", and answer **No** when it offers OS customisation, because the image already carries its own settings.

### First boot

Plug the panel into the kiosk network and power it on. Do panels **one at a time**, with any already-set-up panels switched on, so each new one can see which addresses are taken.

1. Raspberry Pi OS expands the drive and restarts (about a minute).
2. The installer runs: system update, EDATEC's drivers, Chromium, the kiosk services, Glances. This takes 15–20 minutes and ends with a restart. EDATEC's driver installer restarts the panel by itself partway through; that's expected, and the install picks up again afterwards.
3. The panel probes the panel addresses in order, keeps the first free one as a static address, and names itself to match (`.2` → `Kiosk1`, `.3` → `Kiosk2`…). Then Chromium opens the dashboard, already signed in if Home Assistant trusts the kiosk network.

If a panel doesn't get there, the install log is `install-kiosk.log` on the drive's boot partition, readable from any PC. To give a panel a particular number, put `KIOSK_NUMBER=2` in a file called `kiosk.txt` on the boot partition before its first boot.

### Installing on a panel that's already running

The same script works on a panel you set up by hand. Copy `install-kiosk.sh` (and your `kiosk-site.conf`) over and run it:

```bash
sudo ./install-kiosk.sh                 # first install
sudo ./install-kiosk.sh --no-upgrade    # repeat run, keeps /etc/ha-kiosk.conf
sudo ./install-kiosk.sh --help          # all options
```

It's safe to run again: it rewrites its own files and leaves your settings alone. Add `--no-identity` on a panel whose name and address you want left as they are.

## Day to day

### Settings on the panel

Everything a panel needs lives in `/etc/ha-kiosk.conf`: dashboard address, window size, dim timeout and brightness levels, touch sound, buzzer pin, the Home Assistant token and the entities it follows, and the kiosk network. Change it and reboot, or for touch, sound, dimming and Home Assistant settings just `sudo systemctl restart ha-touch.service`.

### The display toggle

Each panel follows an `input_boolean` named after it, `input_boolean.kiosk1_display` for Kiosk1 and so on. Turning it on wakes that screen as a touch would; turning it off dims it straight away. It works the other way too: the panel turns its toggle on when someone touches it and off when it dims by itself, so Home Assistant always shows which panels are in use. If Home Assistant goes away, the panel carries on by itself and reconnects when it can.

Put the same label on every panel's toggle and one action covers all of them. This wakes every panel when the doorbell rings:

```yaml
triggers:
  - trigger: event.received
    target:
      entity_id: event.front_doorbell
    options:
      event_type:
        - ring
actions:
  - action: input_boolean.turn_on
    target:
      label_id: kiosk_display
```

### Reload and reboot

Two `input_button`s per panel: `input_button.kiosk1_reload` reloads the dashboard (skipping the browser cache, like Ctrl+Shift+R), and `input_button.kiosk1_reboot` restarts the panel, which is back on the dashboard in about a minute. Labels work here as well, so one press can reload every panel after you've changed the dashboard.

A few rules keep these safe. Presses only count while the panel is connected; one made while it's off is ignored rather than saved up. A reboot press in the first two minutes after a panel starts is ignored, so a stuck automation can't keep it restarting. The entity names come from `RELOAD_ENTITY` and `REBOOT_ENTITY` in `/etc/ha-kiosk.conf`; empty one to switch that button off. And a panel that's frozen solid can't hear either button, which is what the force reboot on the [health dashboard](home-assistant/README.md#kiosk-health-dashboard) is for.

### Logs

```bash
sudo journalctl -u ha-touch.service -f       # touch, sound, dimming, Home Assistant connection, buttons
sudo journalctl -u ha-kiosk-identity -b      # first-boot name and address claim
cat /home/hakiosk/ha-kiosk/kiosk.log         # the browser session
```

## Known issue: the backlight never turns fully off

On my panels the backlight stays powered all the time. Setting the brightness to 0 takes it to its lowest level, but it never switches off, so the screen can't go completely black. I've reported it to the vendor as a defect. Until there's a fix, this panel isn't a good fit anywhere it needs to go fully dark, such as a bedroom.

What this project does about it is to make the dim state look as dark as it can, with two parts working together:

- **The dimming.** After the idle time (30 seconds by default, `DIM_TIMEOUT` in `/etc/ha-kiosk.conf`), `ha-touch` turns the backlight down to its minimum (`BRIGHTNESS_DIM_PCT`), and a touch or the display toggle in Home Assistant brings it straight back up.
- **The screensaver.** Shortly after (60 seconds idle by default), WallPanel replaces the dashboard with the screensaver, and at night the screensaver goes dark by itself: the sky turns deep blue with stars, and the clock and weather fade to `night_text`. A dark picture on a backlight at its minimum is about as close to off as this panel gets, and when it's dark it's fine.

If a fix comes, nothing here needs to change: a brightness of 0 is already what the panels ask for when idle.

## Security notes

- The kiosk session runs as its own user, `hakiosk`. Its only sudo right is `systemctl reboot`, for the reboot button. Anyone who can press that button in Home Assistant, or who holds the token, can restart the panels.
- `/etc/ha-kiosk.conf` holds the token and is readable only by root and `hakiosk`. The browser never sees it.
- The `kiosk` user in Home Assistant should be a normal user, not an administrator, limited to the local network. Anything on a trusted network is signed in as it without a password, which is why that network should hold nothing but panels.
- Glances has no password: anything that can reach a panel on port 61208 can read its system stats. Use `--no-glances` if that matters on your network, or firewall it to Home Assistant only.

## What's in the repo

| Path | What it is |
|---|---|
| `build-kiosk-image.sh` | Turns stock Raspberry Pi OS Lite into the first-boot image |
| `install-kiosk.sh` | The installer that runs on the panel, from the image or by hand |
| `kiosk-site.conf.example` | Template for your dashboard address and kiosk network |
| [`docs/network.md`](docs/network.md) | The kiosk network: what it needs, and my UniFi setup as an example |
| [`home-assistant/`](home-assistant/) | Home Assistant side: sign-in, helpers, screensaver, doorbell pop-up, health dashboard |
| [`mount/`](mount/) | 3D-printed flush wall mount: STL files, fitting guide, 3D viewer |

## Status

My two panels run this every day. The build-an-image-and-flash path has had less testing than installing by hand on a running panel, so treat it as early. Issues and pull requests are welcome.

## Licence

[MIT](LICENSE)
