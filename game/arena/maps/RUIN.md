# Ruin district routes

The Freight Exchange turns across A1–A2 and down into B1. Its overhead bridge connects to B2 from the headhouse. The Boiler Works wraps around a loading court open to the north. It has a tall chimney, a draft stack and a coal shed. Broken Mill (D2) links into the southern works and the D1 loading wing. Waterworks (D5) overlooks the turning yard at E5. The former C1 lot is a low rail yard.

The interior routes have 4 m of ground-level clearance. Opposing walls on the central north–south streets are typically 4 m apart, or 3.25 m from a climber on the departing wall. Use the B3/D3 walls and the low pump and garage beside the silo to change quarters. Walk the freight bridge from A2 to B2. From the Boiler Works or the Waterworks, descend to the warehouse façades before crossing. The outer mill pier is 4.1 m from the D1 face; the loading wing joins the blocks farther south.

## Wider wall gaps

These are the height bands where the closest same-height walls of adjoining or diagonally adjoining lots are more than 9 m apart. Heights and distances are in metres. A wall that ends below the band has no receiving face there. Crossing a whole intervening lot also requires intermediate grips.

| Lots | Height band | Wall gap |
| --- | ---: | ---: |
| A2–B1 | 6.00–9.25 | 10.98–13.24 |
| A3–A4 | 9.00–10.98 | 9.29–9.33 |
| A4–A5 | 3.00–4.70 | 9.10 |
| A4–B4 | 12.00–15.58 | 9.32–10.04 |
| A4–B5 | 6.00–8.40 | 12.35 |
| A5–B4 | 0.00–4.70 | 9.48–9.88 |
| B2–C1 | 0.00–0.72 | 11.06 |
| B4–C3 | 12.00–13.80 | 10.66 |
| B4–C5 | 9.00–11.60 | 9.53 |
| C1–C2 | 0.62–0.72 | 9.85 |
| C1–D2 | 0.00–0.72 | 9.68–11.77 |
| C5–D5 | 9.00–11.60 | 9.34–9.80 |
| D2–E1 | 3.30–4.70 | 9.32 |

## Spawns

On 3 m roofs at opposite corners (A5 and E1), 72.7 m apart, with no sight line between them. This is the farthest same-height pair of roofs with two open edges.

## Layout selection

Set the arena scene's `layout` script before adding it to the tree. The layout provides the primary and supplemental boxes, roof cover, boundaries and spawn transforms. The warehouse look reads the ruin layout directly.

## Roof rule

An upper box is flush with the face below it, or at least 1.2 m behind the lip; the arena test checks this. Tops meant to be unreachable: the chimney above the boiler house (plinth, shaft, crown), the draft stack and its crown, and the sloped roof lights on the two workshops.

The climber still stops under the conveyor bridge and under the broken mill's floors, which is intended. The conveyor rails were removed because nobody could mantle past them. The silo's bays are drawn at most 0.18 m behind its collision box; its windows, like those on other buildings, are still 0.6 m deep.

## Jetpack perches

`PERCHES` in the layout lists ten landing spots: a coal gantry and a crane arm in the rail yard, two broken floor slabs in the turning yard, a chute head by the coal hoist, a silo catwalk, a sign frame and three landings on building faces. Each has a parapet on one side. All are merged into one mesh. The arena test checks that they are standable, that low, middle and high landings are within 25 m of every street point, and that none takes away a straight wall-to-wall transfer. Keep them off faces that look across a street.

`JET_CEILING` is 14 m, the tallest building roof plus 2. The boiler house roof (15.25 m) and the header tank top (14.6 m) are above it and are for the climber only.
