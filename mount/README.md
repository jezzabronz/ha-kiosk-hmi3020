# Flush wall mount

Two printed parts that let the ED-HMI3020-101C sit flat against a plasterboard wall, in portrait, with nothing visible but the panel. A bracket screws to the side of a stud inside a small opening in the wall; a second part fixes to the back of the panel and carries two M5 screw heads, which hang in keyhole slots on the bracket. The panel lifts off again in a second, which is handy when you need to get at it.

![Finished mount](images/01-finished.png)

It's portrait only. The unit mount's feet screw into the top and bottom of the panel's rear housing, and the two keyholes are one above the other, so there's no way to hang it landscape.

There's an [interactive 3D walkthrough](https://jezzabronz.github.io/ha-kiosk-hmi3020/mount/viewer.html) of the whole fit, built from these STL files: step through it, turn it around, see through the wall or cut a section through the keyholes. It's [`viewer.html`](viewer.html) in this folder if you'd rather download it; it fetches its 3D library from a CDN, so it needs an internet connection.

## The parts

| File | What it is | Size (approx.) |
|---|---|---|
| [`Wall Mount.stl`](Wall%20Mount.stl) | Wall bracket. Screws to the stud and carries the keyholes. | 55.5 × 122 × 61 mm |
| [`unit mount.stl`](unit%20mount.stl) | Unit mount. Fixes to the back of the panel and carries the M5 screws. | 77.5 × 141.5 × 33 mm |

I printed both at 0.2 mm layers with a 0.4 mm nozzle. The unit mount is ABS, because it sits against the back of the panel and the panel runs warm. The wall bracket stays cool, so PLA is fine for it.

Hardware:

- 4 × M3 × 12 mm pan-head screws, to replace the panel's four M3 countersunk screws
- 2 × M5 nuts and 2 × M5 machine screws, 14–16 mm long
- Countersunk wood screws for the stud
- The Ethernet cable, run to where the panel goes. With PoE it's the only cable.

## 1. Cut the opening

Decide where you want the middle of the screen, then cut a hole **160 mm high and 110 mm wide**, centred on that height, with a stud along its left-hand edge. The bracket is designed to screw into the side of that stud. Bring the Ethernet cable out through the hole.

![Wall opening](images/02-wall-opening.png)

## 2. Fix the wall bracket

Hold the bracket in the opening against the stud, centred on the height of the hole, and screw it to the stud with countersunk wood screws. The screw holes run through angled tunnels that open on the front of the bracket and meet the stud at 30°, so you can get a screwdriver to them through the opening.

![Wood screws at 30° into the stud](images/03-bracket-wood-screws.png)

## 3. Fit the M5 screws to the unit mount

Do this before the unit mount goes on the panel, because the nuts go in from the side that ends up against the panel.

Put an M5 nut into each of the two hex holes. From the other side, screw an M5 machine screw into each nut and tighten it; that pulls the nut fully into its captive pocket. Then back the screws off until the heads stand proud.

How far the heads stand proud sets how deep the panel sits in the wall. Set both the same. You can come back and adjust them if the panel doesn't end up flush.

| Nuts into the hex holes | Screws in, before tightening | Nuts pulled home, screws backed off |
|---|---|---|
| ![](images/04-nuts-into-hex-holes.png) | ![](images/05-screws-before-tightening.png) | ![](images/06-nuts-home-screws-backed-off.png) |

## 4. Fit the unit mount to the panel

Take the RS485 connector off the panel and remove the earth screw. The panel doesn't need earthing once it's on the wall.

Undo the four M3 countersunk screws on the back of the panel, put the unit mount in place, and fix it through its screw holes with the four M3 × 12 mm pan-head screws.

![Unit mount on the panel](images/07-unit-mount-to-panel.png)

## 5. Hang it

Plug in the Ethernet cable. Line the two screw heads up with the round part of the keyholes, push the panel in, and press it down so the heads drop into the narrow part of the slots.

The bracket is dimensioned so the unit mount sits hard against it, with no gap, and the panel flat against the wall. If the panel stands off the wall or won't seat, lift it off, turn both M5 screws by the same amount and hang it again.

| Hanging on the keyholes | Section through the keyholes |
|---|---|
| ![](images/08-hanging-on-keyholes.png) | ![](images/09-section-flush.png) |

To take it down, lift the panel up to free the heads and pull it straight out.

## About the renders

The bracket and unit mount in the renders and the viewer are these STL files, placed where they meet. The panel is a simplified block: EDATEC's published drawings don't show the shape of its back, so its rear housing is a stand-in.
