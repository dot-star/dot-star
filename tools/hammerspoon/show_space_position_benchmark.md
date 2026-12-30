# Benchmarking the session dots

Notes on how the session dots' CPU cost gets measured and what past runs showed. They describe the tools and the findings so far; they don't pick a renderer.

## What gets measured

The dots cost CPU in more than one process, so a run counts each one that does drawing work:

- **Hammerspoon** runs the Lua that lays out each frame and repaints the `hs.canvas`.
- **WindowServer** composites every window that changed onto the screen.
- **WebKit** (every `com.apple.WebKit` process) draws a webview renderer's page.
- **helper** is the Core Animation helper's own process; the render server that draws its frames runs inside WindowServer.

A figure is a share of one core over the measured window, read from `ps` CPU time before and after. The total is what the machine pays; any single process's share can look better or worse just by moving work into another process.

## How a run works

- `show_space_position_benchmark.sh` drives the run. `show_space_position_benchmark.lua` draws the row.
- The row is a realistic mix of ring states (several busy rings, a couple of ready ones, one decision), drawn through the live module's own code, so it costs what a live row costs.
- The live rows hold still for the run and move again when it ends, so their frames stay out of every figure.
- Each round shows the row under every renderer in turn, then with nothing animating. The "still" figure is the floor the others sit on.
- Each round starts at a different renderer, so whatever the first slot costs (a cold start, a machine still settling) doesn't land on one renderer every time.

## Renderers

- **canvas** is what the live dots fall back to while the helper is down: an `hs.timer` repaints a motion canvas every frame.
- The webview renderers hand the animation to WebKit via `show_space_position_webview.lua`. They build their frames from the live drawing code, so they look the same:
  - **flipbook** slides a strip of pre-drawn frames.
  - **rotate** spins a snapshot of each arc with a CSS transform.
  - **svg** animates SVG copies of the elements with CSS keyframes.
- Each webview renderer comes in a few forms:
  - `stepped` holds each frame at the sampled rate.
  - `smooth` eases at the display's refresh rate.
  - `_cropped` gives each moving ring its own small webview instead of one for the whole row.
- **canvas_cropped** copies the live frames onto a small canvas per moving ring.
- The Core Animation renderers hand the sampled frames to a native helper, `show_space_position_core_animation.swift`, whose loops the system's render server runs, in `stepped` and `smooth` forms.
  - `core_animation_stepped` is what the live dots use for every ring that loops.
  - `core_animation_bitmap` flips through bitmaps of the frames, drawn up front, so the render server never draws a shape.
  - `_capped` asks the render server to tick no faster than the frames.

## What past runs showed

- **Last run:** Wed, Dec 30, 2026

- The Lua work per frame is small. Most of the cost is in repainting and compositing.
- Moving the animation into a webview cuts Hammerspoon's own share a lot. The total barely moves, because WebKit and WindowServer pick up the work.
- The stepped webview renderers and the canvas land close together on total, within the noise between rounds.
- Smooth renderers cost clearly more: they redraw at the display's rate rather than the sampled one.
- Cropped renderers cost more, not less: each extra window adds its own compositing work, which outweighs the smaller area.
- The stepped Core Animation helper is the one route that has come in below the canvas: its own process does almost nothing, while WindowServer's share rises.
  - The saving has ranged from a few points to about a quarter of the canvas's total between runs.
- Drawing the helper's rings as bitmaps, capping its tick rate or doing both ties with the plain stepped helper, so neither shape drawing nor extra ticks explains WindowServer's share.
- Every route leaves WindowServer drawing the screen at the animation's rate, which sets a floor no renderer has gone under.
- Lowering the frame rate cuts the total for the canvas and the stepped helper alike, by more than switching renderer does.
  - The helper keeps its lead over the canvas at lower rates.
  - The helper has cost no less at 12 fps than at 15.
- **Cost is flat across ring types and counts** (measured Dec 30, 2026 on a 3440×1440 60 Hz display, `core_animation_stepped`, `still` baseline ~2.0–2.5% WindowServer):
  - At 20 fps, `1x busy`, `1x decision` (heartbeat), `1x pending` (pulse), `3x busy`, `2x busy` wide span, `6x busy`, and the mixed row all settled at **~15% WindowServer** (~12.5% above `still`).
  - Even `heartbeat`, which sits still for ~68% of its cycle, matched 6 spinning arcs—pointing to a flat per-composite wakeup cost rather than drawing each ring.
- **Phase beating explains why 12 fps cost no less than 15 (and 6 fps cost more than 10):**
  - When `loopSeconds * fps` isn't an integer, rounding `frameCount` gives `busy` (2.0s) and `heartbeat` (1.4s) slightly different tick intervals, so they fall out of phase and trigger up to ~2× the WindowServer composites.
  - Confirmed by dropping `decision` from the row:
    - 12 fps: mixed row **16.0%** vs. `busy` alone **12.0%** (excluding one round-1 spike).
    - 6 fps: mixed row **13.0%** vs. `busy` alone **7.5%**.
    - 5 fps mixed (exact integers: `2.0×5=10`, `1.4×5=7`): **6.5%**, beating both 6 fps mixed (13.0%) and 4 fps mixed (9.5%).
    - 4 fps `busy` alone: **6.0%** (excluding one round-2 spike); 2 fps `busy` alone: **4.5%**.
- **Keeping rings in phase cuts the mixed row's cost at 12 and 6 fps:** every loop now lasts a whole number of ticks and the helper times every ring from one clock reading.
  - WindowServer above `still`, before and after, over three rounds each:
    - 12 fps: +15.0% before, +8.3% after (the before rounds ran on a noisier machine).
    - 6 fps: +8.3% before, +4.3% after.
    - 20 fps: a tie within the noise, since every loop there already lasted a whole number of ticks.
- **In-phase frame rate curve (mixed row after the phase-beating fix, WindowServer above ~1.9–2.5% `still`):** 20 fps ≈ +12.5%, 15 fps ≈ +11.9%, 12 fps ≈ +8.7%, 10 fps ≈ +9.3%, 6 fps ≈ +5.0%, 5 fps ≈ +4.3%, 4 fps ≈ +4.3%, 2 fps ≈ +1.2%.
- **Deduplicating discrete keyframes (and dropping single-value animations) is a big win when no spinner shares the row** (20 fps, 3 rounds each, head-to-head against `core_animation_stepped`):
  - `1x decision` (heartbeat): **22.9%** → **9.6%** (clean rounds 17.5–23.8% → **7.5%**; `still` ~2.5% with one 10% spike).
  - `1x decision` (blink): **17.9%** → **5.0%** (`still` 2.5%), cutting its animation cost by ~84%.
- **Opaque black helper window showed a possible small win at 20 fps and tied at 5 fps** (mixed row, 3 rounds each):
  - 20 fps: `stepped` **22.5%** (30.0, 18.8, 18.8%) vs. `opaque` **17.5%** (21.2, 17.5, 13.8%; `still` 2.1%).
  - 5 fps: `stepped` **7.1%** (7.5, 6.2, 7.5%) vs. `opaque` **8.3%** (6.2, 6.2, 12.5% spike; `still` 2.5%).
- **Tightening morphing layer bounds and dropping constant properties alone tied** (20 fps, 3 rounds each):
  - `1x decision` (heartbeat): **17.9%** vs. **17.5%** (`still` 2.5%).
  - Mixed row: **16.7%** vs. **16.7%** (`still` 3.8%).

## Open ideas to try

Things to do or test next, ranked by likely impact on WindowServer's share:

- **Lower the frame rate:** Dropping from 20 fps to 5–6 fps cuts the animation's WindowServer cost by ~60–65%; 2 fps cuts it by ~85–90%.
- **Opaque helper window (optional):** Beat the transparent overlay in all 3 rounds at 20 fps (~1–5% in clean rounds) and tied at 5 fps; probably only worth the extra complexity (moving the black band, track, and hotkey into the helper) if staying at a higher frame rate.
- **Shrink or merge still badge layers:** Lower priority for steady-state CPU since `1x` vs `6x` and tight morph bounds tied; still saves memory and update-time work.
- **Trim update-time work:** Re-syncing checks and re-encodes looping tracks even when nothing changed, and Space switches resend and re-render the row's still pictures.

## Next benchmark

Once the machine is quiet and unlocked:

- Compare `canvas` vs. `core_animation_stepped` at the chosen lower frame rate (e.g., 5 or 6 fps).
- If staying at 15–20 fps, re-run `opaque` vs. `stepped` with more rounds to confirm the size of the opaque-window saving.

## Reading the numbers

- Round-to-round spread can be several points, so a difference smaller than that is a tie.
- A run is only valid with the screen unlocked: macOS skips drawing a locked screen, so webviews would read as nearly free.
- Other animation on screen (the demo panel, a video) lands in WindowServer's figure, so a quiet machine gives the cleanest read.
- The figures come from one machine and display; a different refresh rate or scale can shift the smooth renderers most.
