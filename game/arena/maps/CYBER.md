# Cyber city

100 m across, a 20 m street grid with 7 m streets (9 m under the arcades). Set the arena's `layout` to `res://arena/maps/cyber_layout.gd` before adding the arena to the tree, then apply `res://arena/looks/cyber/cyber_look.gd`.

North is up, one character is 2 x 2.5 m.

```
..................................................
..999944....999999....666666....999999....446666..
..999999====999999....66666666669999996666446666..
..999999====999999....66666666669999996666446666..
..999944....999999....66PP6666669999996666446666..
..999944....444444....666666....999999....446666..
..999944....444444....666666....======....446666..
...===.................===........................
...===.................===........................
..TTTTTT....TTTTT=....TTTTTT..............=99999..
..TTTTTT....TTTTT=====TTTTTT........44....=99999..
..TTTTTT====TTTTT=====TTTTTT.../////44....=99999..
..TTTTTT====TTTTT=====TTTTTT..........=====99999..
..TTTTTT....TTTTT=====TTTTTT....cc....=====99999..
..TTTTTT....TTTTT=....TTTTTT..............=99999..
..TTTTTT.....999.......===.................===....
..TTTTTT.....999.......===.................===....
..666666....=99999....TTTTTT....99999=....666666..
..666666....=99999====SSSSST....99999=....666666..
..666666=====99999====SSSSST====99999=====666666..
..666666=====99999====SSSSST====99999=====666666..
..666666....=99999....SSSSST====99999=....666666..
..666666....=99999....TTTTTT....99999=....666666..
....==.................===.......999......TTTTTT..
....==.................===.......999......TTTTTT..
..99999=..............TTTTTT....=TTTTT....TTTTTT..
..99999=====...cc.....TTTTTT=====TTTTT....TTTTTT..
..99999=====..........TTTTTT=====TTTTT====TTTTTT..
..99999=....44/////...TTTTTT=====TTTTT====TTTTTT..
..99999=....44........TTTTTT=====TTTTT....TTTTTT..
..99999=..............TTTTTT....=TTTTT....TTTTTT..
.......................===..................==....
.......................===..................==....
..666644....======....666666....444444....449999..
..666644....999999....666666....444444....449999..
..6666446666999999666666PP66....999999....449999..
..66664466669999996666666666....999999====999999..
..66664466669999996666666666....999999====999999..
..666644....999999....666666....999999....449999..
..................................................
```

`P` spawn (6 m roof), `S` spire 18 m, `T` 12 m, `9`, `6`, `4` roof heights, `c` 3 m block, `/` ramp, `=` bridge or arcade to pass under, `.` street.

Spawns are 76 m apart with the spire on the line between them: no sight line and no level flight joins them.

## Rules

A climbable box is at least 1.5 m each way and 1 m thick, with flat vertical faces except the two ramps. Upper boxes are flush with the lip below or 1.2 m or more back. The arena test checks both, and the eye-height cover rule. Bridge decks are 1.2 m thick with 4 m or more under them. The climber stops under bridges and arcades, which is intended.

## Ramps

`PlazaRampPlate` and `PlazaRampSouthPlate`: 21.8 degrees, 10 m run, 4 m rise, 3 m wide, up to a 4 m block. Under each are `PlazaRampCore1` to `3` (`PlazaRampSouthCore1` to `3`). All are on layer 1 in group `structure`.

## Jetpack

`JET_CEILING` is 14 m. The spire tower (18 m) is for the climber only. Landing spots are roofs, bridge decks and the solid blocks in `PERCHES`.

## Looks

`CyberLook.style` (in `looks/cyber/cyber_look.gd`), set before `apply()`: `dusk` (default), `concrete` (overcast, bare concrete) or `grid` (night, lit edges). Colours, shaders and the baked ground shade differ; meshes and draw calls do not. `looks/cyber/styles.gd` holds the values. Pictures without a window: run `looks/cyber/style_dump.tscn -- <folder>` headless, then `art/facade/style_render.py <folder> <pictures>` with Blender's Python. It copies the shaders, so change both together.

## Cost

`res://arena/looks/cyber/street_benchmark.tscn` counts what there is to draw (headless) and times fixed street views (with a window); `--style=grid` picks a look. The 60 m city had 95,874 triangles in 22 visible meshes; this one has 1,838 in 31. Frame times are not yet measured.
