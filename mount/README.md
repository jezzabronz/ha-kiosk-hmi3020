# Flush wall mount (portrait)

Two 3D-printed parts mount the ED-HMI3020-101C **in portrait** (long side vertical) so it sits flush against a plasterboard wall. The panel hangs on two M5 screw heads that lock into keyhole slots in a bracket screwed to a stud. Only the panel shows on the wall.

![Finished mount](images/01-finished.png)

**Portrait only:** the unit mount's feet fix to the top and bottom of the panel's rear housing, and the bracket's two keyholes sit one above the other. There is no landscape position.

**3D walkthrough:** [open the interactive viewer](https://jezzabronz.github.io/ha-kiosk-hmi3020/mount/viewer.html) for an animated, step-by-step 3D model of both parts with a simplified panel. You can turn the model, see through the wall, or cut a section. It's [`viewer.html`](viewer.html) in this folder, which also works if you download it and open it in a browser.

## Files

| File | What it is | Printed size (approx.) |
|---|---|---|
| [`Wall Mount.stl`](Wall%20Mount.stl) | Wall bracket: screws to the stud and holds the keyholes | 55.5 × 122 × 61 mm |
| [`unit mount.stl`](unit%20mount.stl) | Unit mount: fixes to the back of the panel and carries the M5 screws | 77.5 × 141.5 × 33 mm |
| [`viewer.html`](viewer.html) | Interactive 3D assembly walkthrough | |

## Printing

0.4 mm nozzle, 0.2 mm layer height. Print the **unit mount in ABS**: it sits against the panel, which runs warm. The **wall bracket can be PLA**, as it stays cool.

## Parts and tools

- Printed wall bracket and unit mount
- 4 × M3 × 12 mm pan-head screws (these replace the panel's 4 M3 countersunk screws)
- 2 × M5 nuts
- 2 × M5 machine screws, 14–16 mm long
- Countersunk wood screws to fix the bracket to the stud
- Ethernet cable run to the opening
- Plasterboard saw, drill, screwdrivers

## 1. Cut the wall opening

1. Choose the height at which you want the centre of the screen.
2. Cut a hole **160 mm high × 110 mm wide**, centred on that height, with a stud along its left-hand side.
3. Bring the Ethernet cable out through the opening.

![Wall opening](images/02-wall-opening.png)

## 2. Fix the wall bracket

1. Put the wall bracket in the opening against the stud, centred on the hole's height.
2. Screw it to the stud with countersunk wood screws. Drive them through the bracket's angled access tunnels, which enter from the front and meet the stud at **30°**, so a screwdriver can reach them through the wall opening.

![Wood screws at 30° into the stud](images/03-bracket-wood-screws.png)

## 3. Fit the M5 mounting studs to the unit mount

Do this **before** fixing the unit mount to the panel.

1. Put an **M5 nut** into each hex hole in the unit mount.
2. From the other side, screw an **M5 machine screw (14–16 mm)** into each nut. Tightening it pulls the nut fully into its captive pocket.
3. Back the screws out until the heads stand proud. **The amount they stand proud sets how deep the panel sits in the wall.** Set both the same, and adjust them later if the panel isn't flush.

| Nuts into the hex holes | Screws in, before tightening | Nuts pulled home, screws backed off |
|---|---|---|
| ![](images/04-nuts-into-hex-holes.png) | ![](images/05-screws-before-tightening.png) | ![](images/06-nuts-home-screws-backed-off.png) |

## 4. Prepare the panel and fit the unit mount

1. Remove the **RS485 connector** from the panel.
2. Remove the **earth screw** from the panel. The panel doesn't need earthing when it's wall-mounted.
3. Remove the **4 M3 countersunk screws** from the back of the panel.
4. Place the unit mount on the back of the panel. Fix it with the **4 M3 × 12 mm pan-head screws**, fitted through the mount's screw holes.

![Unit mount to panel](images/07-unit-mount-to-panel.png)

## 5. Hang the panel

1. Plug the **Ethernet cable** into the panel.
2. Feed the two M5 screw heads into the round part of the keyholes in the wall bracket.
3. Press the panel **down** so the heads lock into the narrow part of the slots. The bracket is dimensioned so the unit mount sits hard against it, with **no gap (0 mm)**.
4. Check the panel sits flush with the wall. If it doesn't, lift it off, adjust the M5 screws (step 3.3) and hang it again.

| Hanging on the keyholes | Section through the keyholes |
|---|---|
| ![](images/08-hanging-on-keyholes.png) | ![](images/09-section-flush.png) |

## Removal

Lift the panel up to free the screw heads from the keyholes, then pull it straight out. Unplug the Ethernet cable.

## About the renders

The bracket and unit mount in the renders and the viewer are these STL files, placed where they meet. The panel is a simplified block: EDATEC's published specs don't show the shape of its back, so the rear housing is a stand-in.
