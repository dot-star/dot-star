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

- **Last run:** Tue, Dec 29, 2026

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

## Open ideas to try

Things the past runs haven't tested yet, focused on WindowServer's share and the helper's cost:

- **Frame rate and motion design:** The live spinner still runs at 20 fps; testing lower rates or a slower, coarser, or non-spinning indicator is the biggest lever.
- **Align animation clocks:** Each animation reads the clock separately, so discrete transitions that drift across a frame boundary can trigger extra composites.
- **Shrink or merge still badge layers:** Each moving ring's badges currently become a separate full-row transparent layer stacked over the spinner instead of tight bounds or one shared layer.
- **Tighten morphing rings:** Decision and pending rings use full-row layers and animate every property even when only one changes, and heartbeat keeps redundant resting frames in its loop.
- **Opaque helper window:** The helper blends a transparent overlay over whatever sits behind the row on every tick; an opaque black window matching the dots' band would avoid blending with the app underneath.
- **Trim update-time work:** Re-syncing checks and re-encodes looping tracks even when nothing changed, and Space switches resend and re-render the row's still pictures.
- **Verify held live rows:** Confirm that pausing the live helper for benchmarks truly stops its WindowServer work.

## Next benchmark

Once the machine is quiet and unlocked, isolate what drives the stepped helper's cost:

- Compare individual states (`busy`, `decision`, `pending`) against the mixed row to see which motion costs the most.
- Compare 1, 3, and 6 busy spinners to separate flat per-tick cost from per-ring or row-span cost.
- Sweep lower frame rates (20, 15, 12, 10, 6, 4 fps) to find where the floor actually sits.
- Check whether held live rows add anything over the still baseline.

## Reading the numbers

- Round-to-round spread can be several points, so a difference smaller than that is a tie.
- A run is only valid with the screen unlocked: macOS skips drawing a locked screen, so webviews would read as nearly free.
- Other animation on screen (the demo panel, a video) lands in WindowServer's figure, so a quiet machine gives the cleanest read.
- The figures come from one machine and display; a different refresh rate or scale can shift the smooth renderers most.
