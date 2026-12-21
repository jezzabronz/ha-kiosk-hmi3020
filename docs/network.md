# The kiosk network

The panels will work on any network that can reach Home Assistant. Give one an address, build the image with your normal network in `kiosk-site.conf` and `--no-identity` on the installer, and sign it in once with a USB keyboard.

I'd still give them a small network of their own, because two features depend on it:

- **Self-assigned names and addresses.** On first boot a panel checks a short list of addresses, keeps the first one nobody answers on as its static address, and names itself to match. That only works reliably where nothing else is handed those addresses or likely to grab one.
- **Automatic sign-in.** Home Assistant can sign anything on a trusted subnet in as the `kiosk` user, with no password. That's only sensible on a subnet nothing but the panels can join.

My network is UniFi, but nothing here needs UniFi. Any router or firewall that can give the panels their own subnet with its own DHCP will do: OPNsense, pfSense, MikroTik, OpenWrt and most "prosumer" gear can. Where a feature further down does depend on particular hardware (PoE power readings, power-cycling a port from Home Assistant), it's called out.

## What the network needs

**A subnet just big enough for the panels.** A /29 has six usable addresses, which covers the gateway, three panels and a two-address DHCP pool. For more than three panels, use a /28 and raise `KIOSK_COUNT` in `kiosk-site.conf`.

**DHCP, with the pool kept clear of the panel addresses.** A new panel boots on DHCP, then moves to a fixed address it picks from the panel range. If the pool overlaps that range, a panel can end up probing an address the router has already lent to something else.

**Routing to Home Assistant, not NAT.** Home Assistant needs to see each panel's own address, both for the trusted-network sign-in and so the Glances integration can reach the panels. Normal routing between VLANs or subnets does this. A double-NAT setup, or reaching Home Assistant through a reverse proxy, doesn't.

**These connections allowed**, if you firewall the network off:

| From | To | Port | Why |
|---|---|---|---|
| Panels | Home Assistant | 8123/tcp | Dashboard, and the websocket for the toggle and buttons |
| Panels | Internet | 80, 443/tcp; DNS; NTP | First-boot install (packages, EDATEC's drivers, Chromium) and updates. The installer also waits for the clock to sync before downloading. |
| Home Assistant | Panels | 61208/tcp | Glances, for the health dashboard. Not needed if you skip Glances. |
| Your admin PC | Panels | 22/tcp | SSH |

**Nothing else on it.** No Wi-Fi network on that subnet, and only the switch ports the panels plug into.

## Example layout

The example in [`kiosk-site.conf.example`](../kiosk-site.conf.example), and the one the rest of the docs use:

| Address | Used for |
|---|---|
| `192.168.50.0/29` | The kiosk network (mask 255.255.255.248) |
| `192.168.50.1` | Gateway, also the panels' DNS server |
| `192.168.50.2` – `.4` | Panels: Kiosk1, Kiosk2, Kiosk3, claimed on first boot |
| `192.168.50.5` – `.6` | DHCP pool, used by a new panel until it claims its address |

Which goes into `kiosk-site.conf` as:

```bash
KIOSK_NET_PREFIX="192.168.50"
KIOSK_FIRST_HOST="2"
KIOSK_COUNT="3"
KIOSK_CIDR="29"
KIOSK_GATEWAY="192.168.50.1"
KIOSK_DNS="192.168.50.1"
```

## How I set mine up on UniFi

The panels are on their own network (VLAN) in UniFi Network, a /29 laid out as above, with the DHCP range trimmed to the top two addresses. The network isn't attached to any Wi-Fi SSID.

They're powered from a USW-24-PoE. The two ports they use have a port profile with the kiosk network as the native VLAN, so the panels need no VLAN settings of their own, and I've named the ports `Entry Kiosk` and `HallKiosk`. Those names matter: the UniFi Network integration in Home Assistant names its entities after them, which is where the health dashboard gets each panel's PoE power draw and its power-cycle button.

Inter-VLAN routing is left to the UniFi gateway, so Home Assistant on the main LAN sees the panels' real addresses.

## Without UniFi

Everything up to the switch is generic: any router that can do the subnet and DHCP above is fine, and the panels don't care what's upstream.

What changes is power control. With UniFi Network, Home Assistant can read each port's PoE draw and power-cycle a port, which the health dashboard uses for a "force reboot" of a frozen panel. Other ways to get the same:

- another managed PoE switch that has a Home Assistant integration exposing per-port power control;
- a smart plug on the panel's PoE injector or USB-C supply.

Without either, the panels work exactly the same; you just lose the PoE readings and the force reboot, and a frozen panel needs its plug pulled by hand.
