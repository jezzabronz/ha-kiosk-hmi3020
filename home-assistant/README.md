# Home Assistant side

What Home Assistant needs for the panels, taken from my own two-panel setup. The panels themselves are covered in the [main README](../README.md) and the network in [docs/network.md](../docs/network.md).

Only the first three sections are needed to get a working panel. The rest (screensaver, doorbell pop-up, health dashboard) are things I've built around the panels, each with its own dependencies, and any of them can be skipped.

The config uses placeholders: `<KIOSK_USER_ID>` for the `kiosk` user's id, `weather.home` for your weather entity, and the example kiosk network `192.168.50.0/29`. Entity names that come from my own devices (my doorbell, camera, switch ports and Glances devices) are left as they are; change them to yours.

| File | What it is |
|---|---|
| [`kiosk-helpers.yaml`](kiosk-helpers.yaml) | Display toggles, reload/reboot buttons, WallPanel command entity, doorbell flag |
| [`dashboard-wallpanel.yaml`](dashboard-wallpanel.yaml) | WallPanel and Kiosk Mode settings for the dashboard, and the screensaver view |
| [`screensaver-card.js`](screensaver-card.js) | Custom card: living-sky clock, weather and energy for the screensaver ([section 5](#5-the-screensaver-card)) |
| [`doorbell-automation.yaml`](doorbell-automation.yaml) | Wakes the panels and opens the camera pop-up when the doorbell rings |
| [`doorbell-popup.yaml`](doorbell-popup.yaml) | Bubble Card camera pop-up, shown to the `kiosk` user only |
| [`kiosk-health-dashboard.yaml`](kiosk-health-dashboard.yaml) | Kiosk Health dashboard |

## 1. The kiosk user and its token

The panels sign in as their own Home Assistant user, `kiosk`. Create it under Settings → People → Users (turn on Advanced mode in your profile first if you don't see Users) with **Administrator off** and **Can only log in from the local network on**. Then log in as `kiosk` once from a computer and, in its profile under Security, create a long-lived access token.

That token is what the panel's `ha-touch` service uses to follow the display toggle and the reload and reboot buttons. Save it in a text file and pass it to `build-kiosk-image.sh --ha-token-file`, or put it in `HA_TOKEN` in `/etc/ha-kiosk.conf` on a running panel. Treat it like a password.

While you're on the user's page, note its **user id** (the long hex string in its details). The trusted-network sign-in and the doorbell pop-up both refer to it.

Home Assistant also creates a `person.kiosk` entity for the user. Nothing uses it.

## 2. Automatic sign-in

Without this, each panel shows Home Assistant's login page the first time, and you sign it in with a USB keyboard. With it, Home Assistant signs anything on the kiosk network in as `kiosk` automatically, so a freshly flashed panel goes straight to the dashboard on its first boot and every boot after.

This depends on the panels having **a subnet to themselves** (see [docs/network.md](../docs/network.md)): anything that gets an address there is signed in without a password.

It goes in `configuration.yaml`; Home Assistant doesn't allow `auth_providers` in a package.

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

Restart Home Assistant afterwards. A few things that matter here:

- `trusted_networks` has to come **before** `homeassistant`. Home Assistant offers the providers in order, and with the password login first you get the login page and the bypass never happens.
- Keep `type: homeassistant` in the list. Once `auth_providers` is set, any provider you don't list is switched off, and that includes normal password logins. Get this wrong and you can lock yourself out of the UI, so make sure you can still edit `configuration.yaml` some other way before restarting.
- `trusted_users` restricts the kiosk network to the one user, and `allow_bypass_login` skips the login page when there's exactly one user to choose. People logging in from anywhere else see the normal login page.
- Home Assistant has to see the **panel's own address**. Point the panels' `HA_URL` at Home Assistant's LAN address, not an external hostname through a reverse proxy, and don't list the kiosk network in `http: trusted_proxies`. If Home Assistant runs in Docker, run it with host networking; with bridge networking it can see Docker's address instead of the panel's.
- Multi-factor authentication doesn't apply to these sign-ins. Another reason to keep that network to the panels.

## 3. Helpers the panels follow

Each panel follows three helpers, named after the panel: a toggle for its screen and two buttons. [`kiosk-helpers.yaml`](kiosk-helpers.yaml) creates them for two panels as a package; creating the same entities under Settings → Devices & services → Helpers works just as well, and is what I did.

| Entity | What it does |
|---|---|
| `input_boolean.kiosk1_display` | On wakes the screen, off dims it now. The panel sets it on when touched and off when it dims itself. |
| `input_button.kiosk1_reload` | Reloads the dashboard page, skipping the cache |
| `input_button.kiosk1_reboot` | Restarts the panel; ignored for 2 minutes after the panel starts |

The panel picks them up as soon as they exist; no restart needed. If one is missing, the panel logs it and carries on without it.

I put a label, `kiosk_display`, on every panel's display toggle. Automations then target `label_id: kiosk_display` instead of a list of entities, and a new panel joins in by getting the label.

The same file has two more helpers, used by the doorbell further down: `input_text.kiosk_wallpanel_command` and `input_boolean.doorbell_ringing`.

## 4. Screensaver and a clean screen

**Depends on:** WallPanel (HACS) for the screensaver and for hiding the sidebar and toolbar; Kiosk Mode (HACS) for hiding the header; `screensaver-card.js` and a weather entity for what the screensaver shows.

[`dashboard-wallpanel.yaml`](dashboard-wallpanel.yaml) holds the `wallpanel:` and `kiosk_mode:` blocks that go at the top of the dashboard's raw config, and the `screensaver` view.

WallPanel is set to `enabled: false` there, so it stays out of the way for everyone else. The panels switch it on for themselves by opening the dashboard with `?wp_enabled=true` on the end of the address, which is the default `HA_URL` in `kiosk-site.conf`. After 60 seconds idle WallPanel shows the `screensaver` view full screen; the `style:` overrides strip the padding WallPanel normally puts around it. Its own screen blanking is turned off (`black_screen_after_time: 0`), because dimming is the panel's job: the backlight is controlled by `ha-touch` and the timings in `/etc/ha-kiosk.conf`, whatever the browser is showing.

Kiosk Mode hides the header for the `kiosk` user only, so the dashboard looks normal from anywhere else.

What WallPanel shows is the `screensaver` view, which holds the custom screensaver card described in the next section.

Other frontend resources I use, with the versions in use when this was written:

| Resource | Version | Used for |
|---|---|---|
| WallPanel (`lovelace-wallpanel`) | 4.69.1 | Screensaver, hidden sidebar and toolbar, `command_entity` |
| Kiosk Mode | 16.0.0 | Hidden header |
| Bubble Card | 3.4.3 | Doorbell pop-up, most of my panel view |
| button-card | 7.1.1 | Panel view, Kiosk Health |
| apexcharts-card | | Kiosk Health graphs |
| card-mod (or UIX) | UIX 9.2.0 | Styling the pop-up's camera |
| advanced-camera-card | 8.2.0 | Camera views on my panel view |

My own panel views aren't included. They're large and specific to my house, and you'll want your own anyway.

## 5. The screensaver card

**Depends on:** WallPanel (which decides when to show it), a weather entity, and Home Assistant's location (it works out the sun and moon from your latitude and longitude). Power sensors are optional.

![The screensaver on one of my panels](../docs/images/panel-screensaver.jpg)

[`screensaver-card.js`](screensaver-card.js) is a custom card made for these panels. Instead of a slideshow it shows a living sky behind a big clock, and the sky is meant to look like the one outside.

**The sky follows the real sun.** The card works out where the sun is for your location every minute, without needing the internet, and colours the sky to match: deep blue at night, violet and orange around dawn and dusk, clear blue through the day. While the sun is up it sits in the sky with a soft glow, and in clear weather slowly turning rays.

**The weather is drawn in, not just named.** The current condition from your weather entity sets how much cloud drifts across and how grey the sky goes, and the clouds move faster when it's windy. Rain falls in two layers of depth, snow and hail drift down, fog rolls across the bottom of the screen, and in a thunderstorm lightning forks across the sky every so often with a flash.

**At night there are stars and the real moon.** Stars fade in as the sky darkens, and the moon is drawn where it actually is, at its actual phase, lit from the correct side for the southern or northern hemisphere. Cloud cover hides both.

**In front of the sky:** the time with seconds, the date, and the current weather: an animated icon, temperature, condition, humidity, wind and pressure. Along the bottom is an optional energy line with solar generation (hidden when the panels aren't producing), house load and battery charge. Watts and kilowatts are both handled.

**It's made to be left on a wall.** After dark the text dims (`night_text`), so the panel isn't a bright rectangle in a dark hallway. This matters more than it sounds on this panel, because its backlight never switches fully off (see the [known issue](../README.md#known-issue-the-backlight-never-turns-fully-off)); a dark screensaver on a dimmed backlight is how the panels go dark at night. Once a day at 03:00 everything shifts a few pixels to a new position (`pixel_shift_x`, `pixel_shift_y`), cycling through nine positions, to avoid burn-in. Rain and snow are drawn at about 30 frames a second, which is plenty for weather and easy on the Pi. If the browser asks for reduced motion, the clouds and glow stop moving.

The card can also show an hourly forecast graph and a sun-and-moon chart with sunrise, sunset and moon phase. I turn both off on my panels (`show_forecast: false`, `show_sun_moon: false`), which leaves the clock and weather centred on their own. Each of those `show_` options also accepts an `input_boolean`, so an automation can switch them live.

What it looks like through a day (rendered from the card at the panel's 800×1280; times are a December day in the southern hemisphere):

| Clear morning | Rain | Sunset |
|---|---|---|
| ![](images/screensaver-clear-morning.jpg) | ![](images/screensaver-rain.jpg) | ![](images/screensaver-sunset.jpg) |
| **Clear night** | **Thunderstorm** | **Snow** |
| ![](images/screensaver-clear-night.jpg) | ![](images/screensaver-thunderstorm.jpg) | ![](images/screensaver-snow.jpg) |

### Setting it up

Add the file as a dashboard resource of type JavaScript module. I keep it at `/config/www/screensaver-card.js` and load it as `/local/screensaver-card.js`. Then put the card in the `screensaver` view ([`dashboard-wallpanel.yaml`](dashboard-wallpanel.yaml) has it). This is my configuration:

```yaml
type: custom:screensaver-card
weather: weather.home
sun: sun.sun
moon_phase: sensor.moon_phase   # optional: phase name in the sun-and-moon chart
fullscreen: true
show_forecast: false
show_sun_moon: false
split_thirds: false
show_high_low: false
show_energy: true
energy:                          # leave out if you have no power sensors
  solar: sensor.sigen_plant_pv_power
  house: sensor.sigen_plant_total_load_power
  battery_soc: sensor.sigen_plant_battery_state_of_charge
night_text: 0.6
text_shadow: 1
pixel_shift_x: 4
pixel_shift_y: 12
```

All the options are described at the top of the file. For trying it out there are `preview_time` (for example `"21:00"`, to see the sunset at lunchtime), `preview_weather` (for example `snowy`) and `preview_pv`; take them out again afterwards.

## 6. Doorbell pop-up

**Depends on:** a doorbell that shows up in Home Assistant as an `event` entity with a ring event, and a camera entity (mine is a UniFi Protect doorbell, but any doorbell integration that fires an event will do); Bubble Card and card-mod; WallPanel, if you want the screensaver to get out of the way.

When the doorbell rings, every panel wakes, the screensaver closes, and a full-height live view of the door opens. [`doorbell-automation.yaml`](doorbell-automation.yaml) does the waking; [`doorbell-popup.yaml`](doorbell-popup.yaml) is the pop-up, which goes in the panels' main view. Set `<KIOSK_USER_ID>` in it so only the panels show it, and swap in your own doorbell and camera entities.

Some of this is less obvious than it looks:

- **The pop-up doesn't follow the doorbell directly.** A ring is an event, not a state, and the older UniFi Protect binary sensor was only on for a fraction of a millisecond, so the panels' browsers can miss it. The automation turns `input_boolean.doorbell_ringing` on for two minutes instead, and the pop-up follows that.
- **It resets first.** The automation turns `doorbell_ringing` off, waits a second and turns it on again, so a second press re-opens a pop-up that someone already closed. `mode: restart` makes a second ring start the two minutes again.
- **WallPanel is told to close the screensaver** by writing `stop|<timestamp>` to `input_text.kiosk_wallpanel_command`, which WallPanel watches as its `command_entity`. The timestamp is there because WallPanel only acts when the value changes. It's one-way: WallPanel keeps its own idle timer, and the screensaver comes back after the normal idle time.
- If you're on UniFi Protect: use the doorbell's `event` entity, not `binary_sensor.<doorbell>_doorbell`, which is deprecated and stops working in Home Assistant 2027.1.

## Kiosk Health dashboard

**Depends on:** Glances on each panel (the installer sets it up unless you pass `--no-glances`) and Home Assistant's Glances integration; button-card and apexcharts-card. The PoE power figures and the force reboot need a switch that Home Assistant can read and control per port (UniFi Network in my case); without one, take those parts out.

[`kiosk-health-dashboard.yaml`](kiosk-health-dashboard.yaml) is a dashboard of its own: paste it into a new dashboard's raw configuration editor. Each panel gets a card with its CPU temperature, CPU, memory and disk use, PoE draw, load, SSD temperature, network traffic and uptime, and a banner across the top says whether anything needs a look (CPU over 70/80 °C, memory over 75/90 %, disk over 90 %, SSD over 70 °C, or no data from Glances). Underneath are 24-hour graphs and a week of daily peak CPU temperatures.

Add one Glances integration entry per panel, at the panel's address and port 61208. I named the devices `Kiosk1` and `Kiosk2` and put them in the Entry and Hallway areas, which is why the dashboard's sensors are `sensor.entry_kiosk1_*` and `sensor.hallway_kiosk2_*`. Search and replace those prefixes with yours.

Below each panel's card are three buttons:

- **Reload** and **Reboot** press the panel's `input_button`s. They fade out when Glances has no data, since an offline panel wouldn't hear them.
- **Force reboot** turns the panel's PoE port off and on again through the UniFi integration (`button.usw_24_poe_entry_kiosk_power_cycle` and `button.usw_24_poe_hallkiosk_power_cycle` here). It's the only one that works on a frozen panel. A smart plug's switch does the same job if your panels aren't on a controllable PoE switch.

Reboot and Force reboot both ask for confirmation.

## Checklist

For a fresh install, roughly in order:

1. Kiosk network set up ([docs/network.md](../docs/network.md)).
2. `kiosk` user created, token saved, user id noted.
3. `auth_providers` block added to `configuration.yaml` and Home Assistant restarted.
4. Helpers created, and the `kiosk_display` label on each display toggle.
5. Image built with the token and flashed; each panel comes up signed in. `sudo journalctl -u ha-touch.service -f` on a panel should show it connected and following its toggle and buttons.
6. Optional: WallPanel, Kiosk Mode and the screensaver; the doorbell automation and pop-up; Glances and the Kiosk Health dashboard.

## Things I've tripped over

- A panel only signs itself in while it has an address on the kiosk network. Plugged into the wrong port, it gets the ordinary login page.
- Presses of the reload and reboot buttons made while a panel is offline are dropped, not queued.
- A frozen panel can't hear its buttons at all; that's what the power cycle is for.
- A doorbell `event` entity in a history graph shows as one solid bar labelled with the last ring. For a timeline of rings, graph `input_boolean.doorbell_ringing` instead.
