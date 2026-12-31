# concept1

A first-person 1v1 duel for Windows: one heavy jetpack against one wall climber, in a small city. Built with Godot 4.8.

## Play

1. Open [Releases](../../releases/latest) and download the `.zip`.
2. Unzip it anywhere and run the `.exe` inside. Keep the `.exe` and `.pck` together.
3. Windows may show "Windows protected your PC". Click **More info**, then **Run anyway**. The build is not signed.

The game updates itself: when a newer release exists it downloads it in the background and restarts at the menu.

**Practice** plays against a bot. **Play** pairs you with the next person who presses Play. The server sleeps when nobody plays, so the first connection can take 30 seconds.

## Build from source

Open `game/` in Godot 4.8 (Compatibility renderer). Sources and licences of every asset are in [docs/ASSETS.md](docs/ASSETS.md).
