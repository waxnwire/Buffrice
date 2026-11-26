# buffrice (v0.9.1)

A norns recreation of **Buff rice** by Uli Reuter, a SonicBirth plugin from about 2006.
The core algorithm was read directly from the original `model.sbc` circuit file.

## Install

1. Copy this folder to `~/dust/code/buffrice/` on the norns (e.g. via SMB: `dust/code/`).
2. **Restart the norns** (SYSTEM > RESTART) so SuperCollider recompiles and sees `Engine_BuffRice`.
3. Load `buffrice` from the SELECT menu. It listens to the norns inputs.

## Code map (where to look)

The Lua is split into small files, each with a comment at the top saying what it does and how it is
controlled. The main file is thin; everything else is in `lib/`.

| File | What is in it |
|---|---|
| `buffrice.lua` | entry point: module loader and the norns callbacks (`init`, `enc`, `key`, `redraw`); the full controls reference is in its header comment |
| `lib/Engine_BuffRice.sc` | the SuperCollider engine: all the audio (record / play, loop fade, modulators, mixer, smoothing) |
| `lib/config.lua` | constants and static tables: the PARAMS rows, factory presets, ratio sets, mod destinations, default envelopes. **The safest file to edit.** |
| `lib/curve.lua` | envelope curve maths (the same smooth curve as the engine) |
| `lib/core.lua` | shared state (`B.s`) and the helpers that send values to the engine; mixer mute / solo logic |
| `lib/params_setup.lua` | creates every parameter and connects it to the engine; saves drawn envelopes with PSETs |
| `lib/snapshots.lua` | snapshot store / recall / glide / quantize |
| `lib/nav.lua`, `lib/widgets.lua` | E1 page walk, progress bar, header; small drawing helpers |
| `lib/pages/master.lua`, `sends.lua`, `params.lua`, `envelope.lua`, `speed.lua`, `mod.lua`, `rice.lua` | **one file per norns screen page** (`enc`, `key`, `draw`). `rice.lua` is the performance view; its **layer list is at the top of the file** |
| `lib/viz/model.lua`, `viz/gfx.lua` | the RICE view's grain model (re-runs the engine's rules from your settings) and its pixel toolkit |
| `lib/viz/layers/*.lua` | **one file per element of the RICE picture**: `field`, `dust`, `frost`, `grains`, `sparks`, `gutter`, `meter`, `toast` |
| `lib/grid/grid.lua` | grid framework (page buttons, throttled redraw) |
| `lib/grid/ratio.lua`, `env.lua`, `snap.lua`, `perform.lua` | **one file per grid page** (`draw`, `key`) |

Every file starts with `local B = ...`: `B` is the shared context (`B.cfg` config, `B.core` helpers,
`B.s` state, ...), and a file ends by returning its module. To add a norns page, make a file in
`lib/pages/`, load it in `nav.lua`, and add its name to `C.PAGES` in `config.lua`.

## Controls

**E1 does all the page movement, everywhere.** It walks through every page in order: **MASTER**
first (the script opens there), then **SENDS**, then the **RICE** performance view, then rice 1
PARAMS > ENVELOPE > SPEED > MOD, then rice 2 PARAMS > ENVELOPE > ..., up to rice 4. The segmented bar along the
top of the screen shows where you are (one segment per page, 19 in all; the bright one is the current page, the medium ones are the other
pages of the same rice; the RICE page hides the bar because the output meter uses the top edge).

**Hold K1 for FINE:** smaller steps for E2 / E3 on any page.

| Page | E2 | E3 | K2 | K3 |
|---|---|---|---|---|
| **SENDS** | pick a cell (DRY A, DRY B, R1 A, R1 B, ...) | level (K1 = fine) | cell off / on | clear that source's row |
| **RICE** | (nothing: it only shows) | (nothing) | (nothing) | (nothing) |
| **MASTER** | pick a fader (rice 1-4, master) | fader level | cycle that rice's input: LR > L > R (**K1+K2** = backwards) | mute that rice (**K1+K3** = solo) |
| **PARAMS** | pick a row (the top nine are this buffer's own master strip) | change value | previous factory preset | next factory preset |
| **ENVELOPE** | pick a point | move point up / down | **hold** + E3 = move point left / right | add a point after the selected one |
| **SPEED** | pick a ratio bar (last slot = fine) | bar weight / fine amount | previous ratio set | next ratio set |
| **MOD** | pick a row | change value | edit modulator 1 | edit modulator 2 |

Extra ENVELOPE shortcuts: **K1 + K3** deletes the selected point, **K1 + K2** resets the selected
curve to its default shape.

Everything is also in the PARAMETERS menu (MIDI-mappable, saved in PSETs).

## The RICE page: a performance view

A page that **only shows**; nothing on it is editable. It is feedback for when your hands are on a grid or a
MIDI controller. It draws the audio as little **grains of rice**, driven by your real settings:

- Four lanes, one per rice. A lane is a faint **rice field** (the buffer); a **grain** is one repeat of the
  window travelling through it, with a short comet tail.
- **Size = pitch.** A grain playing at half or quarter speed is big; at 2x or 4x it is small.
- **Brightness = the envelope you drew** (times the rice's level; a muted rice goes dark).
- **Wobble** = the live pitch warble: the grain rides up and down with the modulated cents.
- **Sparks** = clicks. When loop fade is near 0 the window repeats with a hard cut, and each cut flashes a
  spark; lots of sparks is crackle. With loop fade up you instead see two grains trading brightness (the crossfade).
- **Dithered ghost** = a skipped grain.   **Dust drifting in** = that voice is recording.
  **Frost rails, no dust** = frozen.   **Tick marks** = the window ends; the extra tick shows reversed playback.
- Held **grid PERFORM pads show instantly** (CUT, SCATTER, SKIP, REVERSE, DOUBLE, HALF) because the picture
  uses the same effective values the engine gets.
- **Gutter** (left of each lane): rice number, input (`1LR`, `2L`, `3R`) and flags `M` muted, `S` solo, `F` frozen.
- **Meter** (top edge): the real output level, left and right, from the norns system meters.
- **Toast** (bottom right, ~1.5 s): the last action: a PERFORM pad (`R1 CUT`, `ALL FREEZE ON`), a snapshot
  (`SNAP R1 S3`, `SCENE 5`), or a parameter changed from outside the norns UI, i.e. a MIDI controller
  (`R2 WIN START 0.32`). Changes you make with the norns encoders or the grid pages do not toast.

**What is real and what is modelled.** Every setting, every held pad and the output meter are real. *When*
each grain starts, and the random choices of each grain (its ratio, jitter and skip), are re-run by a model of
the engine's rules (`lib/viz/model.lua`); the model draws its own random numbers and its saw ramp is not locked
to the audio. So the picture is faithful to the settings, but a particular grain will not line up exactly with a
particular sound you hear. Locking it to the audio would need the engine to send events back (not done).

### Switching parts of it off (comment out a line)

Everything is in two tables at the top of **`lib/pages/rice.lua`**:

```lua
local LAYERS = {
  "field",    -- 10  the buffer as a rice field; brighter stretch = the window
  "dust",     --  8  specks drifting in while a voice is recording
  "frost",    --  9  frost rails on a frozen rice
  "grains",   --  2 3 4 5 7  the grains: size, brightness, wobble, ghosts
  "sparks",   --  6  a spark at every click
  "gutter",   --  1  rice number, input and flags at the left of each lane
  "meter",    -- 11  output level bars along the top edge
  "toast",    -- 12  the last grid / MIDI action
}
```

**Put `--` in front of a line to remove that element** (for example `-- "gutter",` or `-- "toast",`). The numbers
match the callouts in the mock-up image. Each layer is one file in `lib/viz/layers/` with a comment at the top
saying what it draws. The effects *inside* the grains layer have on/off switches in the `OPTIONS` table just below:
`size_by_pitch`, `brightness_by_envelope`, `wobble`, `ghosts`, `trails`, `crossfade`.

Where the page sits in the E1 walk is `C.VIEW_POS` in `lib/config.lua` (the SENDS page is `C.SENDS_POS`): the number
is the page's position in the walk, so the default `3` puts RICE right after MASTER and SENDS, `1` makes it the
home page the script opens on, and `99` puts it last.

It redraws about 30 times a second while it is on screen (other pages only redraw when something changes). A busy frame
uses at most 15 `screen.fill` calls and about 1,200 pixel calls.

## Sends to the fx mod (Send A and Send B)

buffrice can feed the norns **fx mod**'s two send buses, **Send A** and **Send B**, so the mod's effects (reverb,
delay, ...) can process buffrice. Install and enable the fx mod from the norns community library (SYSTEM > MODS),
restart, and choose the effects for Send A / Send B in the mod's own menu. Without the mod nothing changes: the sends
just go nowhere.

**Sources.** Each source has its own level for A and for B (0..1, default 0):

| Source | What it is |
|---|---|
| **DRY** | the raw norns input, before the rices (the norns input level setting applies) |
| **R1 .. R4** | each rice's output, taken **after its level, mute and pan** and **before the master level** |

So muting a rice also silences its sends (freezing does not), and the master fader only sets the main output.
Any rice can go to A, to B, to both, or to neither, and the dry input can too.

**Where to set them**
- the **SENDS page** (E1 position 2): a 5 x 2 matrix of bars. E2 picks a cell, E3 changes its level (K1 = fine),
  K2 switches the cell off and back on (it remembers its last level), K3 clears that source's row;
- each rice's **PARAMS page** has `send A` and `send B` rows (part of its master strip);
- the **PARAMETERS** menu: `send A` / `send B` in each rice's group, and `dry > send A` / `dry > send B` in the
  *master mixer* group. All of them are MIDI-mappable, saved in PSETs, and a MIDI change shows as a toast on the RICE page.
- **Scenes** (grid SNAP page, row 6) include all the sends; single-rice sound snapshots do not (sends are
  part of the mix, not the sound).

**How the engine finds the mod.** The fx mod publishes its send buses as the SuperCollider variables `~sendA` and
`~sendB`. When the engine loads (and again after 1 s and 4 s, and whenever the script starts) it looks for them and
writes a line per send to the SuperCollider log (maiden):

| Log line | Meaning |
|---|---|
| `buffrice: fx mod send A -> bus 24` | found; sends to A are live |
| `buffrice: fx mod send A not found, so sends to A go nowhere` | no mod (or not enabled yet): sends to A are off |
| `buffrice: fx mod send A (bus N) overlaps the norns input or output; not writing to it` | safety guard: see below |
| `buffrice: fx mod send A (bus N) is not a stereo bus; not writing to it` | safety guard: see below |

**The safety guards.** Some versions of the fx mod have been reported to place a send on the norns *input* bus.
buffrice records that input, so writing into it would feed the sends back into its own recording. If a send bus
overlaps the norns input or output, buffrice refuses to write to it (that send is off) and says so in the log.
It also refuses a send bus that is not stereo (it writes two channels, which would spill into the next bus).
The send synths run in the same group as the engine's other synths, ahead of the effects, as the mod expects.

**What I could not verify.** I could not read the fx mod's source or the forum thread from where I work, so this is built
from the interface the mod documents (`~sendA` / `~sendB`, two-channel buses that engines write into) and from how
other engines use it, and it has **not been tried against the real mod**. If the log says "not found" while the mod is
enabled, or a send is silent, copy the `buffrice: fx mod ...` lines from maiden and the mod's version, and it should be
quick to fix. The send levels, the SENDS page, scenes and the engine commands are tested without the mod.

## Grid (16 x 8, i.e. a 128)

Column 16, rows 1-4 are the page buttons (bright = current page): **1 RATIO, 2 ENV, 3 SNAP, 4 PERFORM**.
Columns 1-15 belong to the current page. Row 1 is the top row. All pages work alongside the norns
screen, and everything they change is a normal parameter, so the screen, the PARAMETERS menu and
MIDI all stay in sync.

### 1 RATIO: the ratio bar graph (your "octaves" page)
- **Columns 1..N** (N = the ratio set's slots, up to 13): one bar per ratio. Bar height (0-8) = weight.
  **Tap a cell** to set the height; **tap the top of a bar again to clear it**. The reverse slot (`R`)
  is drawn dimmer. A slot with no bar is never chosen.
- **Column 14:** rows 1-4 pick the rice; row 6 / row 7 = previous / next ratio set (weights restart on 1x).
- **Column 15:** the fine-warble slider (how much modulator 1 warbles the speed, 0 to 200 cents). Tap the
  top of it again to clear it.

### 2 ENV: draw the envelope
- **Columns 1..14** are 14 evenly spaced points of the curve; rows are height (top = 1.0, bottom = 0).
  **Tap a cell** to set that point's height. The engine joins the points with the same smooth curve
  as the norns screen. The first tap on a curve that isn't already 14 grid points samples it onto the
  grid first, so you start from the shape you already have. Fine adjustment stays on the norns screen.
- **Column 15:** rows 1-4 pick the rice; row 5 = curve A, row 6 = curve B; row 7 / row 8 = morph down / up
  (steps of 1/8; the down pad brightens as the morph moves toward A, the up pad toward B).

### 3 SNAP: snapshots for quick recall
- **Rows 1-4:** one row per rice, slots in columns 1-14. A rice snapshot holds that rice's whole *sound*:
  every grain / ratio / modulator parameter and both envelope curves. It leaves the buffer's mixer strip
  (input, level, in gain, pan, mute, solo, freeze) alone, so recalling a sound never mutes or re-pans a buffer.
- **Row 6:** full **scenes**: all four rices *including* their mixer strips, plus the master level.
- **Tap an empty slot = store. Tap a filled slot = recall.** Hold **STORE** (pad 1,8) + tap = overwrite.
  Hold **CLEAR** (pad 2,8) + tap = delete.
- **Row 7:** glide time (columns 1-8: instant, 0.25, 0.5, 1, 2, 4, 8, 16 s) and recall quantize
  (column 10 = immediately, 11 = on the next beat, 12 = on the next bar, using the norns clock).
  Numeric parameters glide; options (input, ratio set, mod shapes) and envelope curves switch at the start.
- LEDs: empty = very dim, filled = medium, last stored / recalled = bright.
- Snapshots are saved to disk automatically (`data/buffrice/snapshots.data`) and survive restarts.

### 4 PERFORM: hold-to-glitch (the Oval end of the loop-fade dial)
Columns 1-4 = rice 1-4, **column 6 = ALL rices**. Every column has the same eight rows:

| Row | Pad | Does |
|---|---|---|
| 1 | FREEZE (toggle) | stop recording; the buffers keep looping what they last captured |
| 2 | CUT (hold) | loop fade -> 0: a hard cut at every repeat of the window |
| 3 | SCATTER (hold) | window start / end jitter up, by the intensity |
| 4 | SKIP (hold) | skip probability up, by the intensity: dropouts |
| 5 | REVERSE (hold) | play the window backwards |
| 6 | DOUBLE (hold) | speed x2 |
| 7 | HALF (hold) | speed x0.5 (combine: REVERSE + DOUBLE = -2x) |
| 8 | MUTE (toggle) | mute / unmute |

**Column 8 is the INTENSITY bar** (1-8): how strong SCATTER (jitter 0..0.5) and SKIP (0..1) are.
Hold pads send their effect straight to the engine and **restore your real parameter values on release**;
they never change your parameters. FREEZE and MUTE toggle the real parameters (so they show on the screen
and are saved). If a rice pad and the ALL pad overlap, the effect stays on until both are released.
Leaving the page releases anything still held.

Redraws are throttled (about 20 per second), so big changes such as a snapshot glide don't slow
the norns down.

### MASTER page: mixer and inputs

A simple mixer, one fader per rice plus a master fader. Fader height = level (0..2), the small tick
marks are unity (1.0). Under each fader: the rice number and its input (`LR`, `L` or `R`); an `M` /
`S` appears when the rice is muted / soloed. A rice that is silent (muted, or another rice is soloed)
shows an empty bar.

- **Input** per rice: `LR` = stereo (L to the left channel, R to the right), `L` = left input only,
  `R` = right input only. **Any rice can take any input**; they all start on `LR`. A rice on `L` or `R`
  feeds both of its channels from that one input; use its `pan` (PARAMS page) to place it.
- Just an example: rices 1 + 2 on `L` (a synth), rices 3 + 4 on `R` (a guitar).
- **Every buffer also has its own master strip on its own PARAMS page**, as the top nine rows:
  `input`, `level`, `in gain`, `pan`, `send A`, `send B`, `mute`, `solo`, `freeze`. They are the same controls as its fader on this
  page. Each rice page header shows the buffer's input (`rice 2 L`), with a `*` when it is silent.
- Rices 2-4 start at level 0 (only rice 1 is audible); raise them here.
- Mute / solo / input / master level are also in the PARAMETERS menu and are saved in PSETs.

## What it does

Each **rice** is one copy of the original circuit: two buffers (A and B) fed from the live
input. Each is driven by its own saw wave (`toggle hz`; voice A is offset from B by `phase`).

- The saw is scaled by `overlap`, then passed through the envelope.
- While the scaled saw is <= 0 the voice **records** (silent). Otherwise it **plays**,
  looping between `win start` and `win end` (fractions of the **recorded part** of the buffer: see Buffer tools) at the final speed.
  `win end` < `win start` plays backwards; a negative speed also reverses.
- A + B -> highpass -> out gain -> pan.

4 rices run in parallel, each with its own parameters, ratios, modulators and envelopes.
Only rice 1 is audible at start (rices 2-4 have `out gain` 0).

### ENVELOPE page: drawing and morphing

Each rice has **two** envelope curves, **A** and **B**. A smooth curve passes through your points
(monotone cubic: it never overshoots, and a point you place as a peak stays a peak).

- **Bright curve** = the one you are editing. The boxed points are its points, the filled square is
  the selected point. **Dim curve** = the other envelope. **Dotted curve** = the morphed result you
  actually hear.
- E2 walks through A's points first, then B's, so there is no separate "switch curve" control.
- 2 to 10 points per curve. Point x positions can't pass their neighbours.
- **A** starts as the original Buff rice window, **B** as a "bubbling" shape.
- **`env morph`** (PARAMS page, 0..1) crossfades A -> B: 0 = only A, 1 = only B.
  It is also a modulation target ("-> env morph" on the MOD page), so a modulator can sweep the
  grain shape between the two curves.
- Drawn envelopes are saved and loaded with PSETs.

### Grains and per-grain randomness

Each time a voice starts playing it is a new **grain** and draws:
- a **speed ratio** from the weighted ratio table (SPEED page),
- random offsets for window start / end (`jit start`, `jit end`, up to +/-0.5 of the buffer),
- a **skip** decision (`skip prob` = chance the grain is silent).

Final speed = `win speed` x ratio x 2^(cents / 1200). Cents come from the modulators.

### Loop fade: from smooth to glitchy

While a voice plays, it loops the window (`win start` to `win end`). The drawn envelope shapes the
whole play phase (your "note"), but each **repeat of the window** used to restart with a hard jump,
which clicks. **`loop fade`** (PARAMS page, per rice, 0..1, default 0.5) fixes that by crossfading the
end of each repeat into the start of the next (equal-power).

| `loop fade` | Sound |
|---|---|
| **1.0** | every repeat is one long crossfade: smooth, washy, overlapping |
| **0.3 - 0.6** | clean loop point, still clearly rhythmic |
| **0.05 - 0.2** | short fade: a soft edge on each repeat |
| **0.0** | hard cut at every repeat: clicks, stutter, glitch (the Oval end of the dial) |

A start-smooth-then-get-glitchy workflow: begin around 0.5 to 1.0, then pull `loop fade` down (and
raise `jit start` / `jit end` and `skip prob`) to add cuts. You can also map it with MIDI.

Things to know:
- The crossfade is as long as `loop fade` x half the window. It **shortens each repeat by that
  amount**: the first part of the window is only heard blended under the end of the previous repeat.
  So with a high `loop fade` the window effectively starts a little later and loops a little faster.
- It works the same for reversed windows (`win end` < `win start`) and negative speeds.
- It costs a bit more CPU (a second read head per voice). If the norns CPU is tight, run fewer rices.

**Other click sources** (the loop fade does not cover these):
- The drawn **envelope** should start and end at height 0 (x = 0 and x = 1). Keep the ramps at least
  ~10 ms long (ramp time = x distance x play-phase length).
- Modulating `win start` / `win end` moves the read position while it is playing, which can click.
  Set those mod amounts to 0, or use `jit start` / `jit end` instead (they change once per grain).
- Square and sample-and-hold modulators on `overlap`, `phase` or `env morph` cause jumps; use sine,
  tri, smooth or walk there.
- Turning `phase`, `overlap`, `win start`, `win end` or `buf len` live jumps once, as you turn.

### Smoothing: what stops knob turns clicking

Changing a control mid-grain used to move the playhead or the envelope in one step, which clicks.
v0.6.1 smooths or latches everything that could do that:

| Control | Treatment |
|---|---|
| `win start`, `win end`, `buf len` | audio-rate smoothing, ~100 ms to settle |
| `overlap`, `phase`, `env morph`, `loop fade` | audio-rate smoothing, ~50 ms |
| modulator outputs and mod amounts | smoothed (~20 ms), which softens the steps of square / s&h / saw |
| grain on/off gate and drawn-envelope edits | ~5 ms (de-clicks a drawn envelope that doesn't start / end at 0) |
| `jit start`, `jit end`, `skip prob`, speed ratio, play direction | **latched when each grain starts**: a knob turned mid-grain takes effect on the *next* grain |
| gains, pan, hpf, input select, mute, master | already smoothed (unchanged) |

Trade-offs: a **big** turn of `win start` / `win end` / `loop fade` now sweeps for a moment (a short
pitch glide) instead of clicking. Turning `win speed` through 0 no longer flips the direction until
the next grain. If you want it snappier or softer, the times are the four `lag...` variables at the top
of the SynthDef in `lib/Engine_BuffRice.sc` (SuperCollider's lag time is the time to settle, so 0.1 =
about 100 ms).

Why audio rate: SuperCollider's ordinary control-rate lag (`Lag.kr`) only changes every 64 samples.
Feeding that staircase into a read position makes zipper noise, which measured *worse* than no smoothing,
so it is used only for gains, pan and hpf.

### SPEED: coarse ratios and fine warble

A vertical bar graph, one bar per ratio. Bar height = weight; weights are normalised, so the
percentage shown is the chance of that ratio per grain. A zero-weight slot is never chosen. If
every weight is zero it falls back to 1x.

Ratio sets (K2 / K3 cycle them; the weights restart with only 1x):
- octaves: 1/4, 1/2, 1, 2, 4, R
- oct+5ths: 1/2, 2/3, 1, 1.5, 2, 3, R
- pentatonic (12-TET): -12, 0, 2, 4, 7, 9, 12 semitones, R
- chromatic (12-TET): 0..11 semitones, R (labels: **T** = 10, **E** = 11)

`R` = reverse at 1x. Defaults: oct+5ths with only 1x, which behaves like v0.1.

The **fine** row (after the last bar) is the amount that **modulator 1** warbles the speed:
+/-1 = +/-200 cents. Its shape and rate are set on the MOD page (default: smooth random).

### MOD: two modulators per rice

Shapes: sine, tri, saw, square, s&h, smooth (random), walk.
- **walk** = random steps at the mod rate (`walk step`), gently pulled back to 0 (`walk pull`), reflected at +/-1.
- Rate is free in Hz, or **clock sync** with a cycle length in beats (8 .. 1/16).
- Each destination has a bipolar amount (-1..1). Full scale:

| Destination | Full scale (+/-1) |
|---|---|
| speed | +/-200 cents |
| win start, win end | +/-0.25 of the buffer |
| overlap | +/-0.5 |
| phase | +/-pi |
| toggle hz | x2^(+/-1) |
| pan | +/-1 |
| hpf | x2^(+/-3) |
| out gain | level x (1 +/- amount) |
| env morph | +/-1 (added to `env morph`, clipped to 0..1) |

## Factory presets (from the original)

loco, reverz3, tiny shy stutter bot, fragmentolettes, Darth asthma. K2 / K3 on PARAMS step through
them for the selected rice (they only touch the original controls).

There are **16 more presets** (soft focus, deep sea, slow smear, reverse pad, half-time drag, tape wobble, wow and flutter,
glass octaves, pentatonic rain, bubble bath, stutter gate, cut-up, skipping disc, chip shimmer, ping pong, granular fog),
defined at the end of the preset list in `lib/config.lua` with a small `add(...)` helper. Unlike the original five they are
complete sounds: they reset the rice's grain / pitch / modulator settings first (never the mixer strip), and can set the
ratio set, ratio weights (by bar label) and the two modulators.

## Buffer tools: stale audio, clicks, and how to look inside

**How a buffer fills.** Each rice has two buffers; every cycle one records, then plays. A record pass starts writing at
frame 0 and writes only for as long as the record phase lasts: *(record share of the cycle) / `toggle hz`* seconds, never more
than `buf len`. **The rest of the buffer is not touched.** It holds zeros at start, and afterwards whatever an earlier
pass left there when the settings were different (a slower `toggle hz`, another overlap or `buf len`, a different preset, a
modulator moving them). That old audio stays until a pass happens to be long enough to overwrite it.

**Why that clicks.** If the window reaches past the refreshed part it plays old audio, or silence, there, and the step
where fresh audio meets it is a click once per loop. In a simulation with the default settings a quarter of the play
time is silence; with the original preset `loco` (at `buf len` 1 s) it is 99%, because only 0.2 s of that second is re-recorded.

**The fix: `window plays`** (PARAMETERS > buffer tools)
- **recorded part** (default): `win start` / `win end` are fractions of what the last pass actually recorded, so the window
  can never reach stale audio. The recorded stretch also fades out over its last 8 ms, so fresh audio never ends in a step.
  `buf len` is now the *longest* recording a buffer keeps; the window follows the record time, which comes from
  `toggle hz` and `overlap`.
- **whole buffer (old)**: the previous behaviour, for comparison. If your sound is made with matched settings
  (`buf len` about equal to the refreshed time) the two are the same.

**Printing the buffers.** In PARAMETERS > buffer tools: `print: slices` (8-256, default 64), `print rice N buffers A+B` and
`print all buffers`. The result appears a moment later in maiden's **sclang** tab: a line per buffer, then an array of
numbers, the peak (largest absolute sample, both channels) of each equal slice of the first `buf len` seconds:

```
buffrice r1 buffer A: 48000 frames (1 s), peak of each of 64 equal slices:
[ 0.153, 0.171, 0.0, 0.0, 0.0, ... ]
```

How to read it: after you stop the input, the freshly recorded slices fall to 0. Slices that are still non-zero further along
are **stale audio**. Print again after changing `toggle hz` or `overlap` to see where the refreshed part ends.

## Changes

**v0.9.1**
- **Stale-audio fix:** windows now follow the recorded part of each buffer (switchable: `window plays`), and the recorded
  stretch fades out over its last 8 ms. This removes the clicks at the seam between fresh and old audio and the silent
  stretches that came from windows reaching into never-recorded buffer.
- **Buffer tools:** print each rice's buffers A and B as an array of slice peaks to maiden (`engine.dump`).
- Includes the 16 new presets and the preset helper code (`K.reset_sound`, label-based `weights`).

**v0.9**
- **Sends to the norns fx mod** (Send A / Send B): per-rice `send A` / `send B`, plus a dry (raw input) send to A and B.
  A new **SENDS** page (a 5 x 2 matrix), two new rows in each rice's master strip, and `engine.send_a`, `engine.send_b`,
  `engine.dry_send_a`, `engine.dry_send_b`, `engine.fx_rescan`.
- The engine finds the mod's buses itself and refuses any that overlap the norns input / output (feedback guard).
- Scenes store the sends; the progress bar now adapts its segment width (19 pages).
- `C.SENDS_POS` (new) and `C.VIEW_POS` (now the page's real position, default 3) in `lib/config.lua`.

**v0.8**
- **New RICE page**: a performance view of grains of rice (see above), with one file per element so you can
  comment out any of them. Position set by `C.VIEW_POS`.
- Toasts for grid pads, snapshots and MIDI parameter changes (`K.notify` / `K.touch` in `core.lua`).
- The grid PERFORM holds are now shared state (`S.perf`, `K.effective`), so the screen and the engine agree.
- The UI tick runs at 30 per second; progress bar now has one segment per page (18).

**v0.7**
- **Lua split into small files** (see the code map): one file per norns page, one per grid page, plus
  config, curve maths, shared helpers, parameter setup and snapshots. Behaviour of the existing pages
  is unchanged.
- **Grid support (16 x 8):** RATIO, ENV, SNAP and PERFORM pages.
- **Snapshots** (rice sounds and full scenes) with glide, clock quantize and saving to disk.
- **Freeze** per rice (stops recording; engine command `freeze`), also a row on each rice's PARAMS page
  and an `F` flag on the MASTER page.
- Envelope curves can now have up to 16 points (the grid ENV page uses 14).
- Redraws are throttled: parameter changes request a redraw instead of redrawing immediately.

**v0.6.1**
- Click / noise reduction: audio-rate smoothing of everything that moves a read position, the
  envelope or a phase; per-grain latching of jitter, skip, ratio and direction (table above).

**v0.6**
- New **`loop fade`** control (PARAMS page, per rice, default 0.5): crossfades each repeat of the
  window into the next so the loop point doesn't click. 0 = hard cut (glitch), 1 = fully smooth.
- Engine command `loop_fade`. The playback section of the SynthDef was rewritten (a second read
  head per voice).

**v0.5.2**
- **Fix:** norns reported `ERROR: parameter ID collision: master`. A norns param group's id is its
  name, and the master level control used the same id as its group. The group is now "master mixer"
  and the control is `buffrice_master`. The standalone `saw_mode` id is now `buffrice_saw_mode` as well.
  All other ids are already namespaced (`r1_...`). Old PSETs just ignore the renamed ids.

**v0.5.1**
- **Fix:** the engine failed to compile on the norns (`Function variable 'master' already declared`).
  A variable in the SynthDef clashed with the new master-level argument; the variable is renamed.
  If you installed v0.4 or v0.5, replace the whole folder and restart the norns.

**v0.5**
- Each buffer's PARAMS page now starts with its own master strip: input, level, in gain, pan, mute,
  solo (same controls as its MASTER fader). The header shows the input, and `*` when the buffer is silent.
- `out gain` is now called `level`. README wording makes clear any rice can use any input.

**v0.4**
- New **MASTER** page (position 1, the script opens on it): per-rice faders, input select (stereo /
  L / R), mute, solo, and a master level.
- Engine: new `in_sel` and `mute` per-rice commands, and `engine.master(level)`.

**v0.3**
- E1 now walks through all pages of all rices; K2 / K3 are free for per-page actions.
- ENVELOPE page is a drawn curve with movable points (was a text list).
- Two envelopes per rice with `env morph` (also a modulation target).
- Drawn envelopes are saved with PSETs.
- Chromatic labels use T / E for 10 / 11.
- Engine command `engine.env` is now `engine.env(rice, curve, "x1,y1,x2,y2,...")`.

**v0.2**
- Probabilistic ratio bar graph, fine warble, two modulators, per-grain jitter and skip.
- **Bug fix:** the `phase` control did nothing after startup (SuperCollider's LFSaw phase
  argument is init-only). It is now live.

## Assumptions to check by ear against the original

- **Saw polarity**: the original circuit does not state the saw range. I assumed -1..1
  (bipolar). `saw mode` in PARAMETERS switches to 0..1 for comparison.
- **Buffer length**: the original buffers appear to be 1 s. Here `buf len` is adjustable
  (0.05-4 s, default 1).
- **Playback restart**: each voice restarts from the window start when it begins playing.
- **Envelope interpolation**: the original used a drawn curve; the exact interpolation was not
  decoded. Monotone cubic (PCHIP) here.

## Status

The bar graph / ratio engine (v0.2) is confirmed working on a norns. Later versions have not been
confirmed to run and sound right on hardware yet (v0.4 and v0.5 each had a load error that was fixed).

Checked off-device:
- the Lua script runs headlessly against a mock norns API (all pages and rices, every key / encoder
  action, the mixer's input / mute / solo logic, parameter group sizes **and id collisions**, engine
  command names and argument types, screen bounds, text overlaps, PSET save/load);
- its envelope maths matches SciPy's PCHIP;
- the engine's grain logic, the crossfaded loop and the smoothing / latching were checked with Python
  simulations (with `loop fade` above 0 the step at the loop point is no larger than the audio's own
  movement; at 0 it jumps, as intended; a single coarse knob click mid-grain is about 1x the audio's
  own movement with the smoothing, versus 12-17x without);
- the RICE view is tested against the engine's rules (ratio draws and sizes, skips, direction, sparks, crossfade,
  warble, envelope brightness), every layer and option, the meter polls, draw-call budgets, and a 20-second
  random fuzz (no NaN); real frames drawn by the Lua were rendered and inspected;
- the buffer fill and the fix were simulated sample by sample (stale audio after a settings change, the click at the
  seam, matched-`len` equivalence); the new engine code passes bracket and name checks but has **not been compiled**;
- the SENDS page and every send parameter are tested (engine commands and arguments, levels, clamps, K2 / K3,
  toasts, scenes vs sound snapshots); the real fx mod was **not** available to test against;
- the engine source passes static checks for duplicate / undeclared names;
- the grid pages, snapshots (store / recall / overwrite / clear, glide timing, beat quantize, saving
  and loading) and the PERFORM overrides are exercised with a mock 16 x 8 grid and a simulated clock;
  the test run also flags any accidental global variable (a typo, or a forgotten `local`) and was
  checked against deliberately planted bugs.

SuperCollider itself is not available off-device, so engine compile errors can still only show up on
the norns. If something fails on first run, the maiden console message is the thing to look at.
