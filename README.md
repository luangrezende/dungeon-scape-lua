# Dungeon Scape

A small dungeon crawler for the [TIC-80](https://tic80.com) fantasy console, written in Lua. I first made it in 2018 and came back to it later to fix the bugs and add more levels.

**[Play it in the browser](https://luangrezende.github.io/dungeon-scape-lua/)**

![Dungeon Scape, level 2](assets/screenshot.png)

## How to play

Grab the key, open the door and reach the exit at the top of the room. You have 3 hearts for the whole run. Getting caught or stepping on raised spikes costs one and restarts the level.

| Key | Action |
| --- | --- |
| Arrows | Move |
| Z or X | Swing the sword |
| Down or Z | Start |

A goblin goes down after 3 sword hits. Every hit knocks it back and stuns it for a moment.

## Levels

1. **The Cell**: one key, one door. The goblin wakes up when the door opens.
2. **Spike Hall**: rows of spike traps that go up and down in waves.
3. **Twin Goblins**: two goblins awake from the start, and blocks to run around.
4. **Lights Out**: you only see a small circle around you. The goblin wakes up when you take the key.

The goblins find their way to you with a breadth-first search over the tile grid, so walls and doors don't confuse them.

## Files

```
game.lua         the whole game (source of truth)
game.tic         TIC-80 cartridge: code, sprites, map, sound
index.html       browser build (TIC-80 0.60.3 HTML export)
tools/build.py   packs game.lua into game.tic and index.html
assets/          screenshot
```

Level 1 comes from the map editor. Levels 2 to 4 are built in code at startup (`room`, `corridor`, `pillar`, `block` in `game.lua`), using the same wall tiles.

## Building

Edit `game.lua`, then run:

```
python tools/build.py
```

It replaces the code chunk inside `game.tic` and the cartridge embedded in `index.html`. The sprites, map and sounds are left as they are. To edit the art, open `game.tic` in TIC-80.

## License

Created by Luan Gomes.
