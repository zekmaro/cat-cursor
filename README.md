# Desk Cat

A clay cat that lives on your Mac desktop, chases the pointer, swats when you click and naps when you stop.

- `./build.sh` builds `build/Desk Cat.app`; `./build.sh --model` first regenerates the cat from Blender.
- `blender/make_cat.py` generates the model. `--model` overwrites `blender/cat.blend`, so for hand edits
  save under another name and export USD to `Resources/cat.usdc` (Z up, no orientation conversion).
- The app animates parts by name (`body`, `head`, `leg_FL`, `tail_1`, `eye_L`…): keep names, parents and origins.
- `.build/release/DeskCat --filmstrip out.png` renders every behaviour to one picture.
- `Brain.swift` is behaviour, `CatRig.swift` is animation, `App.swift` is the window and menu.

## Windows

When the pointer rests for 5 seconds the cat climbs onto a nearby window, wanders along its top edge and naps there.
It rides gentle drags, and falls off if the window is thrown about, closed or covered. Windows need roughly 70 points
of screen above them (more for bigger cats), so maximised ones do not count.

- `Tests/check.sh` checks the behaviour on a pretend desktop.
- `.build/release/DeskCat --stats` prints mood, frame rate and CPU use; add `-chase NO` or `-windows NO` to try a setting.

## Reactions

Busy CPU (over 65% for 6 seconds): sweats and pants. Battery at 20% or less: droopy, slow, naps sooner. Charger plugged in:
hops. Music app playing (list in `Senses.swift`): headphones and dancing. Try them from *Preview a Reaction* in the menu.
