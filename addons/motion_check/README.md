# Motion Check (Godot 4)

Plays a move, or a scripted button sequence, on your character in a real level, from a real camera, and writes:

- `strip.png`: every Nth frame in one image, with a frame/time/keys label on each frame. A **ghost** (the source
  animation's own figure, yellow sticks) is drawn over your character (cyan sticks) at the same clip time, so any limb
  that is off sticks out. Frames where something measured wrong get a red border (orange = minor) and say what.
- `report.txt` / `report.json`: the flags, worst first, with frame numbers.
- `worst.png`: the frame nearest the worst flag, larger.
- `report.html`: everything above in one page (reference pictures, strip, transitions, flags, settings).

On the frames: **trails** (where hands, head and toes were over the last frames), **onion skin** (faint earlier poses),
run **B** in magenta when comparing. Under the frames: a **speed graph** of hips, head, hands and toes with red lines at
flagged frames, and a bar per input action showing when it was held (so a button mash lines up with what the body did).

It runs as a SceneTree script, so it needs no editor plugin and nothing in your scenes changes.

```
godot --path . --fixed-fps 60 --resolution 1280x720 --audio-driver Dummy \
      --script res://addons/motion_check/motion_check.gd -- config=res://path/move.cfg [setting=value ...]
```

`--fixed-fps 60` matters: every frame is one physics tick, so the numbers and the input script line up. Any setting can
be overridden on the command line (`every=2`, `input=res://other.txt`, `name=try2`). On Windows you can run it on a
hidden desktop so no window appears (any "run Godot hidden" wrapper works; it needs a real renderer, not `--headless`).

**Numbers only (CI, no GPU):** add `--headless`. Every check still runs and `report.txt/json/html` are written, but no
pictures are taken (`strip.png`, `worst.png` and the ghost picture need a renderer). Use this on build servers.

## Flags

| Flag | What it means | Main settings |
|---|---|---|
| POP | a body part's change of speed in one frame is far above what it does around that frame (snaps, one-frame glitches, transition jumps) | `pop_ratio` (4x local median); floors per part in the script |
| SLIDE | a toe that is on the ground moves sideways for `slide_frames`+ frames | `plant_h` (5 cm), `slide_min` (1 cm/frame) |
| GRIP | the gap between two hands changes while they should both hold the item | `grip_a`, `grip_b`, `grip_when` (expression), `grip_tol` (5 cm) |
| SPIN / TURN | the hip line turns more than `yaw_step` degrees in one frame / more than `yaw_max` from the first frame | `yaw_step` (8), `yaw_max` (0 = off) |
| CLIP | a hand, forearm, shin or the head is inside level collision | `clip_mask` |
| GHOST | hands, feet or head further than `ghost_tol` from the ghost's | `ghost_tol` (12 cm) |
| GHOST_YAW | the hips face more than `ghost_yaw_tol` degrees away from the ghost's | `ghost_yaw_tol` (20) |
| FLOAT / SINK | on the floor but both toes above it / a toe under it | `float_h` (8 cm), `float_frames`, `sink_h` (3 cm), `on_floor` (expression; default `is_on_floor()`) |
| STRETCH | a limb bone longer or shorter than usual (bad retarget, IK pulling) | `stretch_tol` (4%) |
| FOLD / KNEE_BACK | elbow or knee closed under `fold_min` degrees / a knee bending the wrong way | `fold_min` (20), `knee_back` (2 cm) |
| DIFF | a part further than `diff_tol` from run B (A/B, or left vs right with `mirror=true`) | `compare`, `mirror`, `diff_tol` (8 cm) |
| FINGER_OFF / FINGER_IN | a finger that should touch the held object is more than `touch_gap` off its surface / more than `touch_in` inside it | `hold`, `touch` or `grip`, `touch_gap` (1 cm), `touch_in` (6 mm), `finger_radius` (9 mm) |
| SLIP | the held object moves more than `slip_tol` or turns more than `slip_deg` in the hand (compared with the first held frame) | `slip_tol` (1 cm), `slip_deg` (4) |
| CAM_CLIP | first person (`fp=true`): a hand, forearm, finger or the held object comes closer to the camera than its near plane + `fp_near` | `fp_clip`, `fp_near` (4 cm) |
| OFFSCREEN | first person: something in `fp_keep` (default the held object) leaves the screen (`fp_safe` margin) | `fp_keep`, `fp_safe` (3%), `fp_when` |

**Transitions:** set `state` (an expression; an Animation it returns is named from the character's AnimationPlayers /
Trees and `state_lib`; an Array is joined) and every change is listed with the biggest one-frame jump just around it.
The state also shows on each frame.

The numbers catch glitches. Whether smooth motion *looks* right is still a person's call: that is what the strip is for.

## Config (`.cfg`, any section names)

| Setting | Meaning |
|---|---|
| `name`, `out` | output folder is `out/name/` (default `user://motion_check`) |
| `level`, `remove` | level scene, and node names in it to free first (spawners, lobbies) |
| `character`, `pos`, `yaw` | character scene and where it stands |
| `input` | the input script (below) |
| `camera` | a Camera3D path inside the character (e.g. its game camera), `orbit:yaw,pitch,dist,height` (around `facing`), or `top:height` |
| `every`, `cols`, `tile_w`, `max_tiles` | strip layout; with more frames than `max_tiles`, every Nth tile is kept |
| `skeleton`, `bones` | our skeleton (default: the one matching the most body parts) and its bone preset (`auto`, `godot_humanoid`, `ue_mannequin`, `mixamo`) |
| `facing`, `facing_axis` | node + axis that point forward (for orbit cameras) |
| `label` | expression shown on each frame, e.g. the current state |
| `refs` | folder with reference pictures (up to 4, shown in a row above the strip) and `notes.md` (what it should look like, what to avoid; shown on the strip and in the report) |
| `ghost_fbx`, `ghost_anim` | the source animation file and clip (default: its first clip) |
| `ghost_clock`, `ghost_visible` | expressions: the ghost's clip time (default `t`, seconds since `mark`) and when to show it |
| `ghost_align` | empty (default): stand the ghost on our hips when its clip starts, then let it travel on its own. Or a node path to follow every frame |
| `ghost_bones`, `ghost_mesh`, `ghost_body`, `own_sticks` | ghost bone preset; draw the ghost's mesh see-through; capsule body for animation-only files (`auto`); draw our sticks |
| `bone_map`, `bone_<part>` | any rig: a Godot BoneMap .tres (humanoid profile), or one bone per part, e.g. `bone_l_hand="hand_l"`. Same with `ghost_bone_map`, `ghost_bone_<part>`. Without them: presets (Godot humanoid, UE mannequin, Mixamo, Rigify), then a guess from the names |
| `trails`, `trail_len`, `onion`, `onion_step`, `graph` | the drawing extras above |
| `compare`, `mirror` | another run's `report.json` to compare against (it holds the run's track in his own space); `mirror=true` mirrors it left-right |
| `fail_on` | pass/fail rules: most flags allowed per kind, minor ones don't count, `"*"` for the rest. `{"POP": 0, "CLIP": 0, "*": 3}`. A fail exits with code 1, for CI |
| `html` | write report.html (default on) |
| `only` | report only these kinds of flag, e.g. `["FINGER_OFF", "SLIP"]` |
| `hold`, `hold_hand`, `hold_skeleton`, `hold_when` | the held object (an expression, e.g. `find_child("Light", true, false)`), the hand holding it (part or bone name), its skeleton if it isn't the body's (first-person arms; an expression) and when it counts as held |
| `grip`, `touch` | a saved grip (its fingers that touched are the ones checked) or a list of fingertip bones that must touch; default every finger |
| `fp`, `fp_when`, `fp_clip`, `fp_keep` | first-person checks with the `camera`; when they count; parts checked for clipping; parts that must stay on screen |

Parts are named `hips chest head l_upperarm l_forearm l_hand r_upperarm r_forearm r_hand l_thigh l_calf l_foot l_toe
r_thigh r_calf r_foot r_toe`.

Expressions are Godot `Expression`s run on the character node, with `keys` (Dictionary of actions the script holds),
`f` (frames since `mark`) and `t` (seconds since `mark`).

## Grips (hands holding things)

A **grip** (`MCGripPose`, a `.tres`) is one hand's finger pose for one kind of object, plus where the object sits in
the hand. Make it once per object (flashlight, pistol, can, door handle) and reuse it under any clip.

1. Make a scene with your character and the object placed in its hand. Pose the fingers in the editor if you like.
2. Save the grip (hidden, no window). `curl=true` closes every finger on its hinge until it touches the object's surface
   (no twisting: every joint of a finger turns about the same axis); `curl=open` starts from open fingers:

```
godot --headless --path . --script res://addons/motion_check/grip/grip_tool.gd -- \
      scene=res://hands/flashlight_pose.tscn hand=hand_r object=Flashlight out=res://grips/flashlight.tres curl=true
```

3. In game: add an **MCGripHand** node under the Skeleton3D (after the animation), set its `grip`, and its `object` to
   the held item. Each frame it sets the finger bones from the grip and puts the object in the palm. Arm and wrist
   still come from the clip. It is a few rotations a frame, no physics, and looks only (nothing to send over a network).
4. Check it with `hold=` (and `grip=`) in a Motion Check config through every move: FINGER_OFF/IN and SLIP flag any
   frame where it goes wrong. `demo/make_grip.gd` and `demo/tests/hold_*.cfg` are a worked example.

## Pass/fail

`fail_on={"POP": 0, "SLIDE": 0}` fails the run when there are more major flags of a kind than allowed (`"*"` covers
every kind not named). `expect={"POP": 1}` is the other way round: the run fails unless at least that many flags of
the kind are found, for tests that plant a glitch on purpose. A failed run prints `MOTION_CHECK FAIL ...` and exits
with code 1.

A **broken run** always fails, with or without rules: any script error while it runs (a character script that doesn't
compile still spawns, just without its code, so its moves would look "clean"), or a setting expression that never works (one that
works once something exists, like a held light made mid-run, is fine) or stops working. The report and the `MOTION_CHECK FAIL broken run: ...` line list each error once, with how many times it
happened. `expect_broken=true` turns that round, for tests that plant one.

## Input script

One command per line: `<frame> <command> [args]`. A frame of `+N` means N frames after the line above. `#` starts a comment.

```
60  eval find_child("Gadgets", true, false).equip(3)   # any expression on the character
140 tap cover 6           # press, release 6 frames later
265 mark                  # t = 0 here; recording starts here unless "record" says otherwise
270 press aim
+120 release aim
+20 mash aim 5 5 5        # 5 presses, 5 frames down, 5 up
+60 hold aim 50
+50 stop                  # stop recording
+1 end                    # write the strip and quit
```

Commands: `press`, `release`, `tap <action> [frames]`, `hold <action> <frames>`, `mash <action> <count> <down> <up>`,
`eval <expression>`, `mark`, `record`, `stop`, `end`. Actions go through `Input.action_press`, the same as a player.

## A/B and left vs right

Run the old version, then the new one with `compare=<old out>/report.json`: run B shows in magenta and DIFF flags where
they part. For a mirror check run the left-side move, then the right-side one with `compare=<left>/report.json
mirror=true`. Runs line up frame by frame from their `mark`, so start them the same way.

## Editor dock

Enable "Motion Check" in Project Settings > Plugins. The dock finds every config (a .cfg with `character=` and `input=`)
under a folder, runs the selected one in its own Godot process and shows the strip and report. Its wrapper field puts a
command in front of Godot (`{godot}` = this Godot, `res://` paths work), e.g. `xvfb-run {godot}` on Linux, or a
hidden-desktop launcher on Windows so no window pops up.
