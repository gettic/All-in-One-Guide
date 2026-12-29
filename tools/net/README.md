# The arrow's walking map

`AllinOneGuide/Data/Ground0.lua` (Eastern Kingdoms), `Ground1.lua` (Kalimdor) and `Ground2991.lua` (Zephras Isle) hold the ground you can walk on: convex
pieces, as few and as large as possible, with every wall, door, stair and cliff where the source has it. `Engine/Round.lua`
finds the way over them. They cover the whole world: new routes need no new map. Make them again only when the source or
the builder changes.

1. Get ForeverDB_Nav from https://github.com/foreverfraddons/forever-db (GPL-3.0).
2. In a work folder, put `spawns0.txt` and `spawns1.txt`: one `x y z` per line (world yards), places where mobs or people
   stand on that continent; `spots0.txt` and `spots1.txt`: the same for places of the routes. Ground that none of them can
   be reached from (roofs, closed-off hills) is left out. `goals0.txt` and `goals1.txt`: `x y z` per line, every place the
   routes lead to and its height (9999 = not known). Where several floors lie over each other there, the floor is written
   down (the `F` lines at the end): from the height, or else from somebody who stands close by. Somebody at the edge of a
   floor, where its ground doesn't quite reach, gets the floor at their height up to 7 yards away.
3. `g++ -O2 -march=native -std=c++17 -o ground ground.cpp`
4. `NAV=<folder of ForeverDB_Nav> ./ground 0 Ground0.lua`, the same with 1 and with 2991 (a few seconds
   each; 2991 is read from `ForeverDB_Nav_Instances`, the folder beside it, and has its own `goals2991.txt` and so on).
   With `HEIGHTS=<file>` it also writes how high each corner lies (for tests; the addon doesn't need it).

The builder adds what the source leaves out: the three lifts of the Undercity, and joins over cracks up to half a yard wide
inside a tile. Pieces that lie under other ground (a town below, a cave) come first in each tile; their number is the last
argument of `A`.

Water is kept up to 400 yards from land, so that the arrow leads over it where you have to swim. `R.SWIM` in Round.lua says how
much longer a yard of it counts.

Don't squeeze it into a grid: with squares of a yard, thin walls inside houses got lost, and a test on the same squares
didn't see it.
