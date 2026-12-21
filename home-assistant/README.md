# Home Assistant side

Everything in Home Assistant and on the network that the wall panels need, taken from a working two-panel install. The rest of this repo covers what runs on the panels; this folder covers what Home Assistant and the UniFi network need so they work.

Placeholders: `<KIOSK_USER_ID>`, `weather.home`, and the example kiosk network `192.168.50.0/29` (the same one as in [`kiosk-site.conf.example`](../kiosk-site.conf.example)). No tokens are included. Never commit a real token.

| File | What it is |
|---|---|
| [`kiosk-helpers.yaml`](kiosk-helpers.yaml) | Display toggles, reload/reboot buttons, WallPanel command entity, doorbell flag |
| [`doorbell-automation.yaml`](doorbell-automation.yaml) | Wakes the panels and opens the camera pop-up when the doorbell rings |
| [`dashboard-wallpanel.yaml`](dashboard-wallpanel.yaml) | WallPanel and Kiosk Mode settings for the dashboard, and the screensaver view |
| [`doorbell-popup.yaml`](doorbell-popup.yaml) | Bubble Card camera pop-up, shown to the kiosk user only |
| [`kiosk-health-dashboard.yaml`](kiosk-health-dashboard.yaml) | Kiosk Health dashboard: temperatures, load, PoE power, reload/reboot/force-reboot buttons |
| [`screensaver-card.js`](screensaver-card.js) | The custom `screensaver-card` (living-sky clock, weather and energy) |

## 1. Overview

| | Kiosk1 | Kiosk2 |
|---|---|---|
| Location | Entry | Hallway |
| Hardware | EDATEC ED-HMI3020-101C (Raspberry Pi 5), 10.1" 800×1280 portrait | same |
| OS / browser | Raspberry Pi OS Bookworm Lite, Chromium kiosk | same |
| Network | Dedicated kiosk network, wired | same |
| Power | PoE from a UniFi USW-24-PoE port (`Entry Kiosk`) | PoE (`HallKiosk`) |
| Address | `192.168.50.2` (self-assigned) | `192.168.50.3` |

How the pieces fit:

- The panels live on their **own small network** (section 2). Home Assistant trusts that network and **signs the panels in as the `kiosk` user automatically** (section 3), so a freshly flashed panel needs no keyboard.
- **Chromium** shows the Home Assistant dashboard, signed in as the non-admin user `kiosk`.
- **Kiosk Mode** (HACS) hides the header for the `kiosk` user. **WallPanel** (HACS) hides the sidebar and toolbar and shows a screensaver after 60 s idle. The screensaver is the `screensaver` view, which holds the custom `screensaver-card`.
- **ha-touch** (the panel's own service) holds a websocket to Home Assistant with the `kiosk` user's long-lived token. It follows three entities per panel: the display toggle and the reload and reboot buttons. Nothing in Home Assistant connects in to the panels for this.
- **Glances** runs on each panel (port 61208) and Home Assistant's Glances integration reads it for the Kiosk Health dashboard.
- The **UniFi Network** integration exposes each panel's PoE port, so Home Assistant can power-cycle a frozen panel.

## 2. Kiosk network (UniFi)

The panels sit on a network of their own, used by nothing else. A /29 is enough: one gateway, three panel addresses and a small DHCP pool.

| | Example | What it's for |
|---|---|---|
| Network | `192.168.50.0/29` (mask 255.255.255.248) | Kiosk panels only |
| Gateway | `192.168.50.1` | UniFi gateway, also the panels' DNS |
| Panel addresses | `.2`, `.3`, `.4` | Claimed by the panels themselves on first boot (Kiosk1, Kiosk2, Kiosk3) |
| DHCP pool | `.5`–`.6` | A new panel's first boot, before it claims its address |

In UniFi Network:

1. Create a new network (a VLAN) with that subnet, gateway and DHCP range. Keep the DHCP pool clear of the panel addresses.
2. Put the network only on the switch ports the panels plug into (a port profile with it as the native network). **Don't** give it a Wi-Fi SSID or put it on any other port: anything that gets an address on this network is signed in to Home Assistant automatically (section 3).
3. Power the panels from the switch's PoE ports. Name the ports (for example `Entry Kiosk`, `HallKiosk`): the UniFi Network integration uses the names for its entities, including a power-cycle button per port.
4. If you firewall the kiosk network off from the rest of the LAN, allow:
   - panels → Home Assistant on port **8123** (dashboard and websocket);
   - Home Assistant → panels on port **61208** (Glances);
   - panels → internet, at least for the first-boot install and updates.
5. Put the matching values in `kiosk-site.conf` (`KIOSK_NET_PREFIX`, `KIOSK_FIRST_HOST`, `KIOSK_CIDR`, `KIOSK_GATEWAY`, `KIOSK_DNS`) before building the image.

## 3. Automatic sign-in (trusted networks)

Because the kiosk network holds nothing but panels, Home Assistant can trust it and sign every panel in as the `kiosk` user with no login page. A freshly flashed panel comes up signed in, on its first boot and every boot after, as long as its address is on the kiosk network.

In `configuration.yaml` (this can't go in a package):

```yaml
homeassistant:
  auth_providers:
    - type: trusted_networks
      trusted_networks:
        - 192.168.50.0/29
      trusted_users:
        192.168.50.0/29: <KIOSK_USER_ID>
      allow_bypass_login: true
    - type: homeassistant
```

Then restart Home Assistant.

- **`trusted_networks` must come first.** Providers are tried in order; with `homeassistant` first the normal login page shows and the bypass never happens.
- **Keep `type: homeassistant`.** Listing `auth_providers` switches off any provider you leave out, so without it nobody could log in with a password. A mistake here can lock you out of the UI; keep shell or file access to `configuration.yaml` handy.
- `trusted_users` limits the kiosk network to the one `kiosk` user, and `allow_bypass_login` skips the login page when there's exactly one user to pick. Everyone else, everywhere else, still logs in normally.
- Home Assistant has to see the **panel's own address**:
  - Open Home Assistant directly by its LAN address in the panels' `HA_URL`, not through a reverse proxy or an external hostname.
  - Don't list the kiosk network in `http: trusted_proxies`; trusted-network sign-in fails if it's there.
  - If Home Assistant runs in Docker, use host networking. With bridge networking Home Assistant may see Docker's address instead of the panel's, and the trusted network never matches.
- Multi-factor authentication doesn't apply to trusted-network sign-ins, which is another reason to keep this network to the panels only.

## 4. Home Assistant user

- User `kiosk` (display name "Kiosk"): **not an administrator**, **local network only**.
- The panels' **long-lived access token** is created while logged in as `kiosk` (Profile → Security → Long-lived access tokens). It goes in `/etc/ha-kiosk.conf` on the panel as `HA_TOKEN`, or into the image with `build-kiosk-image.sh --ha-token-file`.
- The user's **id** is needed for `trusted_users` (section 3) and the doorbell pop-up (section 8). Find it under Settings → People → Users (with Advanced mode on in your profile).
- A `person.kiosk` entity is created with the user; it isn't used.

## 5. Helpers

[`kiosk-helpers.yaml`](kiosk-helpers.yaml) creates them as a package, or create the same entities in the UI (Settings → Devices & services → Helpers).

| Entity | Used by | Meaning |
|---|---|---|
| `input_boolean.kioskN_display` | ha-touch on panel N | On = wake the screen, off = dim it now. The panel turns it on when touched and off when it dims itself. |
| `input_button.kioskN_reload` | ha-touch | Reload the dashboard page, skipping the cache. |
| `input_button.kioskN_reboot` | ha-touch | Restart the panel. Ignored in the first 2 minutes after the panel starts. |
| `input_text.kiosk_wallpanel_command` | WallPanel (`command_entity`) | Commands to WallPanel. The doorbell automation writes `stop|<timestamp>` to close the screensaver; the timestamp makes every write a new value. |
| `input_boolean.doorbell_ringing` | doorbell pop-up | On for 2 minutes after each ring. |

**Label** `kiosk_display` ("Kiosk display", icon `mdi:tablet-dashboard`) on every `input_boolean.kioskN_display`, so automations can wake every panel with `target: {label_id: kiosk_display}` and a new panel only needs the label.

## 6. Doorbell automation

[`doorbell-automation.yaml`](doorbell-automation.yaml) wakes every panel, closes the WallPanel screensaver and opens the camera pop-up when a UniFi Protect doorbell rings.

- **Use the event entity, not the old binary sensor.** UniFi Protect deprecated `binary_sensor.<doorbell>_doorbell` (it breaks in Home Assistant 2027.1). The trigger is `event.received` on `event.<doorbell>_doorbell` with `event_type: ring`.
- **The pop-up can't follow the ring itself.** The old binary sensor was on for under a millisecond and the event entity has no on/off state, so the panels' browsers can miss it. `input_boolean.doorbell_ringing` holds a steady 2-minute "on" for the pop-up instead.
- **Reset first.** Turning `doorbell_ringing` off, waiting a second and turning it on again means a second press re-opens a pop-up that was closed.
- **WallPanel's command entity is one-way.** Writing `stop` closes the screensaver, but WallPanel keeps its own idle timer, so the screensaver returns after the normal idle time.
- `mode: restart`, so a second ring restarts the 2-minute window.

## 7. WallPanel, Kiosk Mode and the screensaver

Frontend resources (HACS unless noted):

| Plugin | Version in use | Role |
|---|---|---|
| WallPanel (`lovelace-wallpanel`) | v4.69.1 | Hides sidebar and toolbar, screensaver, `command_entity` |
| Kiosk Mode (`kiosk-mode`) | v16.0.0 | Hides the header for the `kiosk` user |
| Bubble Card | v3.4.3 | Doorbell pop-up and most of the panel view |
| button-card | v7.1.1 | Panel view and Kiosk Health |
| apexcharts-card | | Kiosk Health graphs |
| card-mod / UIX | UIX 9.2.0 | Styling (the pop-up uses `card_mod`) |
| advanced-camera-card | v8.2.0 | Camera views |
| `screensaver-card` | v5, [this folder](screensaver-card.js) | The screensaver. Add as a dashboard resource of type JavaScript module (for example save it as `/config/www/screensaver-card.js` and add `/local/screensaver-card.js`). |

[`dashboard-wallpanel.yaml`](dashboard-wallpanel.yaml) holds the `wallpanel:` and `kiosk_mode:` blocks for the top of the dashboard's raw config, and the `screensaver` view.

- `enabled: false`, so WallPanel stays off for normal users and browsers. The panels switch it on for themselves by opening the dashboard with `?wp_enabled=true` (the default `HA_URL` in `kiosk-site.conf`).
- `views: [{title: Screensaver}]` makes the screensaver show the `screensaver` view full screen; the `style:` overrides remove WallPanel's info-box padding.
- `show_images: false`: no photo slideshow; the screensaver card draws everything.
- `black_screen_after_time: 0` and `keep_screen_on_time: 0`: WallPanel never blanks the screen. Dimming is the panel's own job (ha-touch and `input_boolean.kioskN_display`).

`screensaver-card` shows a sky that follows the real sun and weather, a clock, the current weather, and live solar, house load and battery. `pixel_shift_x`/`pixel_shift_y` move it a few pixels each day at 03:00 against burn-in, and `night_text` dims the text after dark. Its options are listed at the top of the file.

The panels' own dashboard views (main panel home, solar) are large and specific to one house, so they aren't included; only the panel-specific parts are.

## 8. Doorbell pop-up

[`doorbell-popup.yaml`](doorbell-popup.yaml) goes in the panels' main view. It opens when `doorbell_ringing` turns on, **only for the `kiosk` user**, shows the doorbell camera live and full height, and closes itself after 120 s. Set `<KIOSK_USER_ID>` and your camera entity.

## 9. Kiosk Health dashboard

[`kiosk-health-dashboard.yaml`](kiosk-health-dashboard.yaml) is a separate dashboard (paste into a new dashboard's raw configuration editor) built from one large `custom:button-card`. For each panel it shows a CPU temperature ring, CPU, memory and disk bars, PoE power, load, SSD temperature, memory, network, uptime and a health banner (hot > 80 °C, warm > 70 °C, memory > 75/90 %, disk > 90 %, SSD > 70 °C, offline when Glances has no data). Below are 24-hour graphs (CPU temperature, CPU, memory, SSD temperature), a 7-day daily peak CPU temperature and PoE power draw.

Its data comes from:

- the **Glances** integration, one entry per panel (`<panel address>:61208`), devices named `Kiosk1` (area Entry) and `Kiosk2` (area Hallway), so sensors are `sensor.entry_kiosk1_*` and `sensor.hallway_kiosk2_*`;
- the **UniFi Network** integration: `sensor.usw_24_poe_entry_kiosk_poe_power`, `sensor.usw_24_poe_hallkiosk_poe_power`.

Under each panel are three buttons. **Reload** and **Reboot** press the `input_button`s, which ha-touch acts on; they fade when Glances shows the panel offline, as the panel would ignore the press. **Force reboot** power-cycles the panel's PoE port through UniFi, so it works on a frozen panel. Reboot and Force reboot ask for confirmation.

| UniFi entity | What it does |
|---|---|
| `button.usw_24_poe_entry_kiosk_power_cycle` | Power-cycle Kiosk1's PoE port |
| `button.usw_24_poe_hallkiosk_power_cycle` | Power-cycle Kiosk2's PoE port |
| `switch.usw_24_poe_entry_kiosk_poe`, `switch.usw_24_poe_hallkiosk_poe` | PoE on/off (disabled by default in the integration) |

## 10. Checklist for a new install

1. **UniFi:** create the kiosk network and put it on the panels' PoE ports only (section 2).
2. **HACS:** install WallPanel, Kiosk Mode, Bubble Card, button-card, apexcharts-card and card-mod (or UIX). Add `screensaver-card.js` as a JavaScript module resource.
3. **User:** create `kiosk` (not admin, local only). Log in as it once from a computer and create a long-lived token for the panels. Note its user id.
4. **Trusted network:** add the `auth_providers` block (section 3) with the kiosk network and the `kiosk` user id, and restart Home Assistant.
5. **Helpers:** create them (section 5) and put the `kiosk_display` label on each `input_boolean.kioskN_display`.
6. **Dashboard:** add the `wallpanel:` and `kiosk_mode:` blocks and the `screensaver` view; add the doorbell pop-up to the panel view.
7. **Automation:** add the doorbell automation.
8. **Integrations:** add Glances (one entry per panel, port 61208) and the UniFi Network integration.
9. Optionally import the Kiosk Health dashboard, adjusting sensor names to your Glances devices.
10. **Panels:** build the image with the token (`--ha-token-file`) and flash. Each panel claims its address, signs in by itself and shows the dashboard. Check with `sudo journalctl -u ha-touch.service -f` that it says `connected, following input_boolean.kioskN_display, input_button.kioskN_reload, input_button.kioskN_reboot`.

## 11. Gotchas

- A panel only signs in by itself while it has an address on the kiosk network. One that ends up elsewhere (wrong port, DHCP from another network) gets the normal login page.
- The UniFi Protect doorbell binary sensor is deprecated: use the event entity (section 6).
- A ring is too short for a browser to see: drive the UI from a helper that stays on.
- WallPanel's `command_entity` needs a value that changes each time, hence `stop|<timestamp>`.
- After the panel helpers are created, the panels pick them up without a restart. Presses made while a panel is offline are ignored, not queued.
- A completely frozen panel can't hear its buttons: use the PoE power cycle.
- An `event` entity in a history graph shows as one solid bar labelled with the last event time. For a timeline of rings, graph `input_boolean.doorbell_ringing` instead.
