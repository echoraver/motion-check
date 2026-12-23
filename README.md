# Motion Check

**See what your animation is actually doing in game.** Motion Check plays a move on your real character, in your real
level, from your real game camera, and catches the glitches people miss when they only watch it at full speed:
snaps between clips, foot sliding, hands leaving a held weapon, limbs in walls, a body spinning off where it should
face, and a pose that drifted away from the source animation it was retargeted from.

It runs hidden from the command line (no clicking, no recording) and gives you:

- **a frame strip** with every Nth frame, the keys held, and red borders on anything measured wrong;
- **a ghost**: the source animation's own figure drawn see-through over your character at the same clip time;
- **trails, onion skin and a speed graph** with a bar for each held button, so a button mash lines up with the body;
- **a report** (text, JSON and one HTML page) with every flag, worst first, and a row for every clip change;
- **pass/fail rules** with an exit code, so a CI job can block a broken animation.
- **grips for held items**: save a hand's grip on an object once (posed by hand, or with **auto-curl**, which closes
  each finger on its hinge until it touches), reuse it under any clip, and check it: fingers off or inside the object,
  the object slipping in the hand, and in first person, hands clipping the camera or the item leaving the screen.

![Ghost check: the game raises the arms to the sides, the source clip raises them forward](docs/ghost_wrong_pose.png)

*Above: the game plays the wrong clip. The yellow ghost is the source animation; each frame where the hands drift from
it is flagged with the distance.*

![Button mash: every press snaps straight to the other clip](docs/aim_mash_snap.png)

*Above: a scripted button mash. Every press and release snaps between clips; the speed graph spikes line up with the
button bar underneath.*

## Use it in your project

1. Copy `addons/motion_check` into your project.
2. Write a small config for the move (character scene, level, camera, input script). See
   [the addon README](addons/motion_check/README.md) for every setting, flag and the input script language
   (`press`, `release`, `tap`, `hold`, `mash`, `eval`, `mark`).
3. Run it:

```
godot --path . --fixed-fps 60 --script res://addons/motion_check/motion_check.gd -- config=res://checks/my_move.cfg
```

Works with any humanoid: Godot humanoid names, UE mannequin, Mixamo and Rigify are built in, a Godot `BoneMap` or
per-part bone names cover the rest. Add `--headless` for numbers only (no GPU needed). There is an optional editor dock
(`Project > Plugins > Motion Check`) that lists your configs and shows the latest strip.

## This repo

`demo/` holds a test dummy, a level and a few moves, all made in code (no outside assets), including clips broken on
purpose. `demo/tests/` checks that clean moves pass and that every planted glitch is caught:

```
godot --headless --path . --script res://demo/run_tests.gd
```

| Test | What it proves |
|---|---|
| `walk_clean` | a clean walk raises no pops, slides, floating or bad joints |
| `walk_slide` | feet sliding (body faster than the stride) is caught |
| `wave_pop` | a single bad frame in a clip is caught |
| `aim_mash_snap` | a button mash that snaps between clips is caught |
| `aim_mash_smooth` | the same mash done right (reversing from where it is) passes |
| `ghost_wrong_pose` | a pose that differs from the source animation is caught by the ghost |
| `hold_walk_aim` | a flashlight held with an auto-curled grip stays in the fingers through walk and aim |
| `hold_off` | fingers floating off the held object are caught |
| `hold_lag` | a held object slipping in the hand is caught |
| `fp_aim` | first person: the raised light stays on screen and clear of the camera |
| `fp_cam_clip` | first person: hands passing through the camera are caught |
| `broken_script` | a character script error fails the run instead of a clean PASS |
| `broken_expression` | a setting expression that can't be read fails the run |

Godot 4.4 or newer (tested on 4.7). MIT licence.
