# The grid

100 m across, the second environment: night, dark blocks with lit edges. Map name `grid` pairs `maps/grid_layout.gd` with `looks/grid/grid_look.gd`. Taller and tighter than the city (CYBER.md), same rules.

North is up, one character is 2 x 2.5 m.

```
..................................................
..TTTTTT....999999....666666....TTTTTT....66TTTT..
..TTTTTT....999999====666666====TTTTTT....66TTTT..
..TTTTTT====999999====666666====TTTTTT....66TTTT..
..TTTTTT====999999....666P66====TTTTTT....66TTTT..
..TTTTTT....999999....666666....TTTTTT....66TTTT..
..TTTTTT....999999....666666....======....66TTTT..
....==......................................==....
....==...............=======................==....
..66==66...TTTTTTT...TTTTTTT...6666666......==....
..66==66===TTTTTTT===TTTTTTT...66SSSS6....cc==....
..66==66===TTTTTTT===TTTTTTT=====SSSS6....cc==....
..66==66...TTTTTTT===TTTTTTT...66SSSS6......==cc..
..66==66...TTTTTTT===TTTTTTT...6666666......==cc..
..66==66...TTTTTTT...TTTTTTT...6666666......==....
....==........==.......===..................==....
....==........==.......===..................==....
..TTTTTT...==TTTTT...=======...TTTTTT=....TTTTTT..
..TTTTTT...==TTTTT...=SSSSS=...TTTTTT=....TTTTTT..
..TTTTTT=====TTTTT====SSSSS====TTTTTT=====TTTTTT..
..TTTTTT=====TTTTT====SSSSS====TTTTTT=====TTTTTT..
..TTTTTT...==TTTTT...=SSSSS=...TTTTTT=....TTTTTT..
..TTTTTT...==TTTTT...=======...TTTTTT=....TTTTTT..
....==.................===........==.......==.....
....==.................===........==.......==.....
....==.....6666666...TTTTTTT...TTTTTTT....6==666..
..cc==.....6666666...TTTTTTT===TTTTTTT....6==666..
..cc==.....6SSSS66...TTTTTTT===TTTTTTT....6==666..
....==c....6SSSS=====TTTTTTT===TTTTTTT====6==666..
....==c....6SSSS66...TTTTTTT===TTTTTTT====6==666..
....==.....6666666...TTTTTTT...TTTTTTT....6==666..
....==...............=======...............==.....
....==.....................................==.....
..TTTT66....======....666666....999999....TTTTTT..
..TTTT66....TTTTTT....666666....999999....TTTTTT..
..TTTT66....TTTTTT====666P66....999999====TTTTTT..
..TTTT66....TTTTTT====666666====999999====TTTTTT..
..TTTT66....TTTTTT====666666====999999....TTTTTT..
..TTTT66....TTTTTT....666666....999999....TTTTTT..
..................................................
```

`P` spawn (6 m roof), `S` 22 m core tower and the two 16 m masts, `T` 12 m, `9`, `6` roof heights, `c` 3 or 4 m landing block, `=` bridge, deck or overhang with room beneath, `.` street.

- Core: a 12 m crown over a 10 m foot, so 2 m overhang all round, with the tower on it. 6 m streets around it.
- Decks at 4.8 to 6, 7.8 to 9 and 10.8 to 12 m, some stacked over one another, each with 4 m or more clear below.
- A 27 m bridge at 12 m down each side (two per half, four in all).
- Overhangs: the core crown, lots A4 and C2 and their turned copies, and a brow over each spawn street.
- A yard of landing blocks under one bridge each side. No ramps.

## Check

`res://arena/maps/grid_check.tscn` (headless) runs the arena test with this map in the city's place. It takes about 10 minutes.
