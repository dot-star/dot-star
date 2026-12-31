-- Show where the focused Space sits in the swipe order, as experiments toggled independently:
--   Add a strip on the right edge of the last full-screen Space, where swiping right goes no further (edge_bars).
--   Add a strip on the left edge of the first full-screen Space, where swiping left leaves the full-screen apps (edge_bars).
--   Add a thin band along the bottom edge of every full-screen Space in that Space's strip color (bottom_bar, needs edge_bars).
--   Add a matching band along the top edge of every full-screen Space (top_bar, needs edge_bars).
--   Paint each Space's bars the next color in a cycle rather than one shared color (cycle_colors, needs edge_bars).
--   Add a row of dots in the title bar's upper-right corner of every full-screen Space, the focused Space filled; click a dot to jump to its Space; also called paginated dots or Space dots (page_dots, needs edge_bars).
--   Show the dots on a desktop too, centered in the menu bar, centered along the bottom edge or placed as on a full-screen Space, left of the clock in the corner (desktop_dots, needs page_dots).
--   Move the dots on a full-screen Space to the title bar's upper-left corner or centered along the bottom edge, leaving the upper right to the clock (page_dots_side, needs page_dots).
--   Size the centered desktop dots small, shrunk to fit the menu bar, or full, the size a full-screen Space shows (desktop_dots_size, needs desktop_dots).
--   Add a hint at the middle of a desktop's right edge while a Space lies beyond it, so swiping right reads as possible; a chevron, a large chevron, a double chevron, a block or a chevron on a dark tab (swipe_hint, needs edge_bars).
--   Show the dark pill behind the dots, to check where their canvas sits (page_dots_pill, needs page_dots).
--   Stack the dots in a column down the upper-right corner, in swipe order from the top (vertical_dots, needs page_dots).
--   Show on each dot the state of the Claude session whose window sits on that Space (session_state, needs page_dots).
--   Pop up a bubble with a session's objective while the pointer rests on its dot, so you can tell sessions apart without opening one (objective_bubble, needs session_state).
--   Hold the objective bubble still under the row's center, a fixed-width box there, its left edge at the row's start or follow the pointer (objective_bubble_anchor, needs objective_bubble).
--   Outline the objective bubble with a dark ring and a faint light one inside it, a faint white hairline, a solid white ring, the hover frame's blue, its session's state color or nothing (objective_bubble_outline, needs objective_bubble).
--   Give each session in an ordinary window on a desktop its own ring after the home triangle, set off from the full-screen Spaces' rings by a divider; click one to focus its window (session_state).
--   Follow a row's own rings with every other screen's, each screen after a divider and an icon naming it, so a session on one screen shows on every screen's dots (session_state).
--   Shrink a minimized session window's ring into the bottom of its slot, grouped after the others behind a divider, and on a desktop join the rings Fn+Left/Right cycles through (the front app's windows there, by Cmd+`) with a rail beneath them (window_marks, needs session_state).
--   Switch to a Space whose session turned ready, once you've been idle a while (follow_ready, needs session_state).
--   Show a countdown left of the dots to when follow_ready arms, for debugging (follow_countdown, needs follow_ready).
--   Mark the dots with letters in the order a closing session hops to them, by state then last seen, so they don't read as the Ctrl+number Space keys; for debugging (follow_order, needs session_state).
--   Lead each dot's Ctrl+number digit with a ⌃, so it reads as a key to press rather than a page number (hotkey_caret, needs page_dots).
--   Point an arrow at the focused Space's dot from the screen's middle, below a row along the top and above one along the bottom (focus_arrow, needs page_dots).
--   Size the focus arrow large, to spot at a glance, or small, matching the column's focus triangle (focus_arrow_size, needs focus_arrow).
--   Drop each forked session's dot below the row and link it to the dot of the session it forked from (session_lineage, needs session_state).
--   Number the waiting sessions in a yellow badge on each ring's upper left, 1 for the one to go to first, the top three bright and the rest dimmed (need_badges, needs session_state).
--   Link each fork to its parent with a bracket beneath the row or a straight line between the rings (lineage_style, needs session_lineage).
-- Hand follow_closed_full_screen_space the ranked Spaces with hopOrder, so a closing session hops to the one most in need of you.
-- Toggle from the shell with `space_position_experiment`; each flag persists across reloads.
-- Create nothing the dots need while page_dots is off (canvases, helper process, timers, session reads), so CPU use can be compared with and without them; toggling it reloads Hammerspoon.
-- Pick the session dots' decision style, pending style, focus marker, lineage style and ready fade the same way; each style persists too.
-- Set how long you must be idle before follow_ready switches Spaces the same way, with follow_idle_seconds.
-- Hold Option alone with the pointer on the dots to lift them to the screen's middle until you let go, so a click reaches the window they cover.
-- Option+click a session's dot to bring its parent and forks on the same Space forward with it, minimized ones included, the clicked session's window on top.
-- Re-place the bars after a display change or a wake, which move the screens without switching Spaces.
-- Draw the rings that loop in a helper process (show_space_position_core_animation.lua), which costs less than repainting a canvas per frame; the canvases draw them whenever the helper is down.
-- Redraw a beat after each Space change too, so bars of a full-screen Space that just closed get deleted.

-- Group the settings' defaults, choices and key prefix in one table, keeping the chunk under Lua's limit of 200 locals.
local SETTINGS = {}
-- Apply each experiment's default until it's toggled; a saved setting wins after that.
SETTINGS.DEFAULT_ENABLED = {
    bottom_bar = true,
    cycle_colors = false,
    desktop_dots = true,
    edge_bars = true,
    focus_arrow = false,
    follow_countdown = true,
    follow_order = true,
    follow_ready = true,
    hotkey_caret = true,
    need_badges = true,
    objective_bubble = true,
    page_dots = true,
    page_dots_pill = false,
    session_lineage = true,
    session_state = true,
    swipe_hint = true,
    top_bar = true,
    vertical_dots = false,
    window_marks = true,
}
-- Apply each style's default until it's set; a saved choice wins after that.
SETTINGS.DEFAULT_STYLES = {
    decision_style = 'heartbeat',
    desktop_dots_size = 'small',
    desktop_dots_style = 'bottom',
    focus_arrow_size = 'large',
    focus_marker = 'frame',
    lineage_style = 'line',
    objective_bubble_anchor = 'fixed',
    objective_bubble_outline = 'double',
    page_dots_side = 'left',
    pending_style = 'pulse',
    ready_fade = 'rank_shallow',
    swipe_hint_style = 'double',
}
SETTINGS.STYLE_CHOICES = {
    decision_style = { 'blink', 'flash', 'heartbeat', 'nudge' },
    desktop_dots_size = { 'full', 'small' },
    desktop_dots_style = { 'bottom', 'center', 'corner' },
    focus_arrow_size = { 'large', 'small' },
    focus_marker = { 'center', 'frame', 'underline' },
    lineage_style = { 'bracket', 'line' },
    -- Offer anchors that keep your eyes in one spot while the text changes, beside the pointer-following one to compare against.
    objective_bubble_anchor = { 'center', 'fixed', 'pointer', 'start' },
    objective_bubble_outline = { 'double', 'hairline', 'hover', 'none', 'solid', 'state' },
    -- Offer the bottom for a display whose camera notch hides the middle of the title bar.
    page_dots_side = { 'bottom', 'left', 'right' },
    pending_style = { 'dashed', 'dot', 'pulse' },
    ready_fade = { 'age', 'halving', 'newest_few', 'newest_few_thin', 'rank', 'rank_shallow' },
    swipe_hint_style = { 'block', 'chevron', 'double', 'large', 'tab' },
}
-- Apply each number's default until it's set; a saved value wins after that.
SETTINGS.DEFAULT_NUMBERS = {
    -- Wait out a pause for thought, so a session finishing while you're mid-task never pulls you off it.
    follow_idle_seconds = 30,
}
SETTINGS.PREFIX = 'show_space_position.'
-- Group the edge bars' sizes, colors and canvas behavior in one table, keeping the chunk under Lua's limit of 200 locals.
local EDGE_BAR = {}
EDGE_BAR.WIDTH = 5
-- Keep the top and bottom bands thinner than the edge strips, so they hint at the Space's color without eating into the terminal.
EDGE_BAR.BAND_HEIGHT = 4
-- Group the swipe hint's sizes and colors in one table, keeping the chunk under Lua's limit of 200 locals.
local SWIPE_HINT = {
    -- Size the swipe hint to the old last-page bumper, which read at a glance without crowding the desktop.
    WIDTH = 28,
    HEIGHT = 140,
    -- Keep the chevron shorter than the block, so it reads as an arrow rather than a bracket.
    CHEVRON_HEIGHT = 56,
    CHEVRON_WIDTH = 5,
    -- Outline the chevron in black, so it holds its shape over a light wallpaper or window.
    OUTLINE_WIDTH = 4,
    OUTLINE_COLOR = { white = 0, alpha = 1 },
    -- Back the tab style's chevron with a dark half-pill, a blob big and contrasty enough to spot through a squint on any wallpaper.
    TAB_WIDTH = 44,
    TAB_RADIUS = 14,
    TAB_COLOR = { white = 0, alpha = 1 },
    TAB_CHEVRON_HEIGHT = 70,
    TAB_CHEVRON_DEPTH = 16,
    TAB_CHEVRON_WIDTH = 10,
    -- Grow the large style's chevron to the hint's full height with a heavy stroke, so it survives a squint without a backing tab.
    LARGE_CHEVRON_DEPTH = 28,
    LARGE_CHEVRON_WIDTH = 12,
    -- Pair two full-height chevrons, doubling the yellow area and reading as fast-forward toward the next Space.
    DOUBLE_CHEVRON_DEPTH = 24,
    DOUBLE_CHEVRON_WIDTH = 10,
    -- Space the chevrons wider than their outlined stroke, so a gap of desktop shows between them.
    DOUBLE_SPACING = 26,
}
SWIPE_HINT.LARGE_OUTLINE_WIDTH = SWIPE_HINT.LARGE_CHEVRON_WIDTH + 2 * SWIPE_HINT.OUTLINE_WIDTH
SWIPE_HINT.LARGE_WIDTH = SWIPE_HINT.LARGE_CHEVRON_DEPTH + SWIPE_HINT.LARGE_OUTLINE_WIDTH
SWIPE_HINT.DOUBLE_OUTLINE_WIDTH = SWIPE_HINT.DOUBLE_CHEVRON_WIDTH + 2 * SWIPE_HINT.OUTLINE_WIDTH
SWIPE_HINT.DOUBLE_WIDTH = SWIPE_HINT.DOUBLE_SPACING + SWIPE_HINT.DOUBLE_CHEVRON_DEPTH + SWIPE_HINT.DOUBLE_OUTLINE_WIDTH
-- Paint each Space's pair the next color, so pairs are told apart and a recreated pair shows up as a color change.
EDGE_BAR.COLORS = {
    { red = 1, green = 0.2, blue = 0.2, alpha = 0.9 },
    { red = 0.2, green = 0.8, blue = 0.2, alpha = 0.9 },
    { red = 0.2, green = 0.5, blue = 1, alpha = 0.9 },
    { red = 0.9, green = 0.2, blue = 0.9, alpha = 0.9 },
    { red = 0.1, green = 0.9, blue = 0.9, alpha = 0.9 },
    { red = 1, green = 0.9, blue = 0.1, alpha = 0.9 },
}
-- Paint every Space's bars this one color while cycle_colors is off, so the bars read as a single landmark.
EDGE_BAR.UNIFORM_COLOR = { red = 1, green = 0.9, blue = 0.1, alpha = 0.9 }
local DOT_GAP = 14
-- Inset a desktop's centered dots from the menu bar's edges, so they read as sitting in the bar rather than filling it.
local MENU_BAR_DOTS_MARGIN = 2
-- Fill the native title bar Ghostty keeps for its tabs with the dots' pill.
local TITLE_BAR_HEIGHT = require('ghostty_title_bar').HEIGHT
-- Run each dot from the screen's top edge down to the bottom of the tab strip centered in the title bar, pushing the underline and hotkeys below it.
local DOT_SIZE = (TITLE_BAR_HEIGHT + require('ghostty_title_bar').TAB_STRIP_HEIGHT) / 2
-- Pad a column's ends as much as its sides, so the first and last dots sit evenly in it.
local DOTS_PADDING = (TITLE_BAR_HEIGHT - DOT_SIZE) / 2
-- Group the countdown's sizes, colors and helpers in one table, keeping the chunk under Lua's limit of 200 locals.
local COUNTDOWN = {
    -- Leave room for the countdown's longest text, so it never clips against the dots.
    WIDTH = 60,
    TEXT_SIZE = 22,
    -- Stroke the countdown's debug outline green, apart from the dots' red, yellow and cyan boxes beside it.
    OUTLINE_COLOR = { red = 0, green = 1, blue = 0, alpha = 1 },
    OUTLINE_HIDDEN_COLOR = { red = 0, green = 1, blue = 0, alpha = 0 },
    -- Heat the countdown from dim gray up to white a third of the way in, then hold white until follow_ready arms.
    -- Keep the early seconds dim, so a countdown that resets on every keystroke stays out of the way.
    COLOR_STOPS = {
        { heat = 0, color = { red = 0.3, green = 0.3, blue = 0.3, alpha = 1 } },
        { heat = 1 / 3, color = { red = 1, green = 1, blue = 1, alpha = 1 } },
        { heat = 1, color = { red = 1, green = 1, blue = 1, alpha = 1 } },
    },
}
-- Read each Claude session's state word and window record from where `announce_window_state.py` writes them.
local SESSION_STATE_DIR = require('claude_state_dir') .. '/'
-- Group the session dots' sizes, colors and timings in one table, keeping the chunk under Lua's limit of 200 locals.
local SESSION_DOT = {}
-- Thicken a session dot's ring past the plain dots' hairline stroke, so its color reads at a glance.
SESSION_DOT.RING_WIDTH = 3.5
SESSION_DOT.RING_RADIUS = DOT_SIZE / 2 - SESSION_DOT.RING_WIDTH / 2
-- Thicken the home triangle past the plain dots' hairline, tuned by eye apart from the rings since its corners read differently from a ring's even line.
SESSION_DOT.HOME_TRIANGLE_WIDTH = 3
-- Keep the orbit slow, so a long run of tool calls doesn't tug at the eye.
SESSION_DOT.ORBIT_SECONDS = 2
-- Time each decision_style's and pending_style's loop, each tuned by eye to its own motion.
SESSION_DOT.LOOP_SECONDS = {
    blink = 1.2,
    flash = 1.5,
    heartbeat = 1.4,
    nudge = 2.4,
    pulse = 1.5,
}
-- Ripple the ready ping out once, long enough to catch the eye without lingering.
SESSION_DOT.PING_SECONDS = 1
-- Hold a session's ready back until it lasts this long, outlasting a Stop hook that blocks the stop and sends Claude back to work.
SESSION_DOT.READY_SETTLE_SECONDS = 3

-- TODO: Raise frame rate once animating costs WindowServer less (see show_space_position_benchmark.md).

-- Trade smooth motion for a lighter WindowServer load, which follows the frame rate more than what each frame draws.
SESSION_DOT.FRAMES_PER_SECOND = 5

-- Hand each moving ring and line a numeric frame it never draws with, since the canvas otherwise parses the frame's percentage default with a new number formatter on every repaint.
SESSION_DOT.UNDRAWN_FRAME = { x = 0, y = 0, w = 0, h = 0 }
-- Color each state like a traffic light: amber busy, red decision, green ready.
-- Keep pending colorless, so a session not yet known never reads as one at work.
SESSION_DOT.STATE_COLORS = {
    busy = { red = 1, green = 0.69, blue = 0, alpha = 1 },
    decision = { red = 1, green = 0.23, blue = 0.19, alpha = 1 },
    ready = { red = 0.2, green = 0.78, blue = 0.35, alpha = 1 },
    pending = { white = 0.55, alpha = 1 },
    none = { white = 0.55, alpha = 1 },
}
-- Hold a green ring at full brightness while its session finished recently enough to still be fresh in your head, fading by rank or age only after that.
SESSION_DOT.READY_FRESH_SECONDS = 5 * 60
-- Size each ready_fade style's fade, so the few sessions you're working in stand out from the ones finished long ago.
SESSION_DOT.READY_FADE = {
    -- Dim the oldest green ring nearly into the black band, spreading the rest evenly up to the newest.
    RANK_FLOOR = 0.15,
    -- Dim the oldest green ring only to where it still reads as green against the black band.
    RANK_SHALLOW_FLOOR = 0.35,
    -- Keep as many green rings at full brightness as sessions you work in at once.
    NEWEST_FEW_COUNT = 3,
    NEWEST_FEW_ALPHA = 0.2,
    -- Leave the thin ring brighter than the plain fade, since its hairline stroke covers less of the band.
    NEWEST_FEW_THIN_ALPHA = 0.3,
    NEWEST_FEW_THIN_WIDTH = 1.5,
    -- Reach the floor once a finished session has likely left your head.
    AGE_FADED_SECONDS = 2 * 60 * 60,
    AGE_FLOOR = 0.15,
    -- Dim each green ring to this share of the next newer one's brightness.
    HALVING_RATIO = 0.6,
    HALVING_FLOOR = 0.1,
}
-- Rank the states, so a Space shared by several sessions shows the one most in need of you.
SESSION_DOT.STATE_URGENCY = {
    busy = 1,
    ready = 2,
    decision = 3,
}
-- Rank where a hop off a closing session lands: a decision blocks you, a finished session waits on you, and an empty Space beats one still working.
local HOP_STATE_PRIORITY = {
    decision = 1,
    ready = 2,
    none = 3,
    busy = 4,
}
local FOCUS_MARK_COLOR = { white = 1, alpha = 1 }
-- Group the black band's color and frame in one table, keeping the chunk under Lua's limit of 200 locals.
local BAND = {
    -- Back the dots band and each follow-order badge in one black, so a badge reads as a notch cut from its ring.
    COLOR = { red = 0, green = 0, blue = 0, alpha = 1 },
    -- Hang the focus arrow off BAND rather than its own local, keeping the chunk under Lua's limit of 200 locals.
    FOCUS_ARROW = {
        -- Size each focus_arrow_size choice: large to spot at a glance, small to read as one mark with the column's focus triangle.
        SIZES = {
            large = { WIDTH = 28, HEIGHT = 18 },
            small = { WIDTH = 14, HEIGHT = 10 },
        },
        -- Clear the arrow's tip off the row's edge, so it points at the dot rather than touching the canvas.
        GAP = 3,
        -- Outline the arrow in black, so it holds its shape over a light window or wallpaper.
        OUTLINE_WIDTH = 3,
    },
}
-- Group the dot frame's sizes and color in one table, keeping the chunk under Lua's limit of 200 locals.
local DOT_FRAME = {
    -- Frame the dot under the pointer, so a click's target shows before you commit to it.
    -- Tint it apart from the focus frame, so the pointer's target never reads as the Space you're on.
    HOVER_COLOR = { red = 0.35, green = 0.65, blue = 1, alpha = 1 },
    -- Frame the focused Space's dot in the frame focus_marker style.
    FOCUS_COLOR = { white = 1, alpha = 0.8 },
    WIDTH = 2.5,
    -- Keep the frame off the title bar's edges, tall enough to take in the focus underline.
    MARGIN = 2,
}
-- Group the objective bubble's look in one table, keeping the chunk under Lua's limit of 200 locals.
local OBJECTIVE_BUBBLE = {
    -- Size the text past the system default, so an objective reads at a glance from the row.
    FONT = { name = hs.styledtext.defaultFonts.system.name, size = 20 },
    TEXT_COLOR = { white = 1, alpha = 1 },
    FILL_COLOR = { white = 0.12, alpha = 0.92 },
    PADDING = 6,
    CORNER_RADIUS = 6,
    -- List each objective_bubble_outline style's rings from the outside in.
    OUTLINES = {
        -- Pair a dark ring with a light one, so one of them stands out on any background.
        double = {
            { color = { white = 0, alpha = 0.6 }, width = 3 },
            { color = { white = 1, alpha = 0.3 }, width = 1 },
        },
        hairline = {
            { color = { white = 1, alpha = 0.35 }, width = 1 },
        },
        -- Match the hover frame around the dot, so the bubble reads as belonging to the dot you point at.
        hover = {
            { color = DOT_FRAME.HOVER_COLOR, width = 2 },
        },
        none = {},
        solid = {
            { color = { white = 1, alpha = 1 }, width = 1.5 },
        },
    },
}
-- Reach the stroke's outer edge to the dot's click zone, half the gap on each side, so the frame shows exactly what a click hits.
DOT_FRAME.SIDE_PADDING = DOT_GAP / 2 - DOT_FRAME.WIDTH / 2
local FOLLOW_ORDER = {
    -- Size the follow-order letter to read at a glance on its ring's corner.
    TEXT_SIZE = 13,
    FONT = 'Menlo-Bold',
    -- Mark only the first few picks in the follow order, so the row shows where a close lands next without badging every dot.
    LIMIT = 3,
    -- Clear a badge's backing past its letter on every side, so the ring it notches never touches the letter.
    BADGE_PAD = 2,
    -- Shift each badge right of the ring's 45-degree point, picked by eye so the letter reads as hanging off the ring rather than sitting on it.
    BADGE_SHIFT = 2,
}
local BADGE_TEXT_HEIGHT = FOLLOW_ORDER.TEXT_SIZE + 2
-- Find the follow-order letters' cap midline below their frame's top, to center a badge's letter on its point and seat the focus underline in the strip under the dot; text hangs from the frame's top by the font's ascender.
local followOrderFontInfo = hs.styledtext.fontInfo({ name = FOLLOW_ORDER.FONT, size = FOLLOW_ORDER.TEXT_SIZE })
FOLLOW_ORDER.MIDLINE = followOrderFontInfo.ascender - followOrderFontInfo.capHeight / 2
-- Return the letter marking `rank` in the follow order.
function FOLLOW_ORDER.letterOf(rank)
    return string.char(string.byte('A') + rank - 1)
end
-- Fit each badge's backing to the widest letter the follow order shows, plus the pad; capitals carry no descender, so the cap height bounds every letter.
do
    local widest = 0
    for rank = 1, FOLLOW_ORDER.LIMIT do
        local letter = hs.styledtext.new(FOLLOW_ORDER.letterOf(rank), { font = { name = FOLLOW_ORDER.FONT, size = FOLLOW_ORDER.TEXT_SIZE } })
        widest = math.max(widest, hs.drawing.getTextDrawingSize(letter).w)
    end
    FOLLOW_ORDER.BADGE_WIDTH = widest + 2 * FOLLOW_ORDER.BADGE_PAD
    FOLLOW_ORDER.BADGE_HEIGHT = followOrderFontInfo.capHeight + 2 * FOLLOW_ORDER.BADGE_PAD
end
-- Hang the need badges off SESSION_DOT rather than their own local, keeping the chunk under Lua's limit of 200 locals.
-- Size them like the follow-order badges, so the two corners read as one family.
SESSION_DOT.NEED_BADGE = {
    COLOR = { red = 1, green = 0.84, blue = 0.04, alpha = 1 },
    -- Hold the first few ranks bright, since three sessions are as many as you'll line up to visit next.
    TOP_COUNT = 3,
    -- Fade the third-ranked badge only slightly, so the top ranks still read as an order.
    TOP_FLOOR = 0.7,
    -- Dim every badge past the top ranks only to where its yellow still carries the black number.
    FLOOR = 0.45,
    TEXT_COLOR = { white = 0, alpha = 1 },
    -- Map each badge's text to its measured backing width, since a two-digit rank needs more room than one.
    widths = {},
}
local HOTKEY = {
    -- Size the Ctrl+N digits to read at a glance inside a dot without touching its ring.
    TEXT_SIZE = 14,
    COLOR = { white = 1, alpha = 1 },
    -- Ring each digit in black, so it stays legible where a ring, arc or rule crosses it.
    OUTLINE_WIDTH = 1.5,
    OUTLINE_COLOR = { white = 0, alpha = 1 },
}
HOTKEY.TEXT_HEIGHT = HOTKEY.TEXT_SIZE + 2
-- Write how long each dot has held its state a line under the focus underline's strip, or above the dot where `rowLayout.agesAbove`, smaller and dimmer so it reads as a footnote to the dot.
local STATE_AGE = {
    TEXT_SIZE = 12,
    FONT = 'Menlo',
    COLOR = { white = 0.6, alpha = 1 },
    -- Drop the minutes once the hours alone tell you how long the session has sat; past that, the minutes are noise that widens the label.
    HOURS_ONLY_SECONDS = 10 * 3600,
}
STATE_AGE.TEXT_HEIGHT = STATE_AGE.TEXT_SIZE + 2
-- Group the fork bracket's sizes and color in one table, keeping the chunk under Lua's limit of 200 locals.
local LINEAGE = {
    -- Drop a fork's dot, letter and age far enough to read as a step down at a glance, yet short of a whole new line.
    DROP = 10,
    -- Clear the bracket off the ages above it and the band's bottom rule below it.
    BUS_GAP = 4,
    -- Stack overlapping brackets' buses far enough apart to read as two lines rather than one thick one.
    LANE_SPACING = 5,
    WIDTH = 2.5,
    -- Keep the bracket the gray of an empty ring, so it reads as structure rather than a state.
    COLOR = { white = 0.55, alpha = 1 },
}
-- Grow a row holding a fork by the drop and the bracket's strip beneath it.
LINEAGE.ROW_GROWTH = LINEAGE.DROP + 2 * LINEAGE.BUS_GAP
-- Wait out macOS rearranging Spaces after a display change, a wake or a Space closing, which often runs on past the event reporting it.
local SETTLE_SECONDS = 1

local pinCanvasesToSpaces = require('pin_canvases_to_spaces')
-- Load the alternate clock first, whose update_clock_position re-places it beside the dots' column.
require('display_alternate_clock')
require('remember_focused_windows')
local coreAnimation = require('show_space_position_core_animation')
local numberedSpaceKeys = require('numbered_space_keys')
local screenSpaces = require('screen_spaces')
local spaceTypes = require('space_types')

EDGE_BAR.BEHAVIOR = pinCanvasesToSpaces.BEHAVIOR

showSpacePosition = {}

-- Map each Space id to its own { left, right, top, bottom, swipeHint, dots } set of bars, hint and dots.
local edgeBarsBySpace = {}
local edgeBarPairsCreated = 0
local settleTimer = nil
local stateAgeTimer = nil
local frameTimer = nil
-- Remember when follow_ready last switched Spaces, so a second session turning ready in the same idle stretch leaves you on the first.
local lastFollowAt = nil
local readyRedrawTimer = nil
-- Redraw every Space's session dots; assigned once the drawing functions below exist.
local redrawSessionDots
local currentSpace = nil
-- Map each screen to the Space showing on it, read once per render since each read copies every display's Space list.
local onScreenSpaces = {}
local catchUpTimer = nil
local countdownTimer = nil
-- Remember what every row was last placed from, so a state write that changes nothing on any row skips placing them all again.
local placedSessionKey = nil
-- Group the lineage helpers in one table, keeping the chunk under Lua's limit of 200 locals; its functions follow the drawing helpers below.
local sessionLineage = {}

-- Return an empty record of what's known about each ring's session, keyed by Space id or window key.
-- Keep every per-ring session table here, so a sample row swaps the whole record for its own and never draws a live session's state; show_space_position_test.py fails on one kept outside.
local function newSessionRecord()
    return {
        -- Map each ring to its most urgent session state; nil until the first read, so a reload doesn't ping every ready dot.
        states = nil,
        -- Map each ring to when its dot turned ready, to ripple its one ping.
        pingStartedAt = {},
        -- Map each ring to when its dot took on the state it shows, for the age under it; a busy session's rewrite of the same word leaves it alone.
        stateSince = {},
        -- Map each ring to when its session turned ready while follow_ready wasn't armed, so arming later still takes you there.
        missedReadyAt = {},
        -- Map each ring to when its session's ready was first read, so the dot shows it only once it has settled.
        readySince = {},
        -- Map each ring to the window of its most urgent session, from the last read.
        windows = {},
        -- Map each ring to the id of its most urgent session, from the last read.
        ids = {},
        -- Hold the last read's states before ready-settling, with their windows and change times, so the follow-order badges rank what hopOrder ranks without re-reading the folder per Space.
        reading = nil,
        -- Map each ring to when you were last on it, so the green checks can be ranked by how fresh each is in your head.
        lastSeenAt = {},
        -- Map each forked session's ring to a ring of the session it forked from, from the last read.
        parents = {},
        -- Map each minimized window's ring key to true, from the last placement.
        minimized = {},
    }
end

local sessionRecord = newSessionRecord()
-- Group the rings of sessions in ordinary windows in one table, keeping the chunk under Lua's limit of 200 locals.
-- Key each such ring by its window rather than its desktop, so every session there gets a ring of its own; a Space id is a number, so a string key never collides with one.
local WINDOW_DOT = {
    -- Inset the divider by the same amount at both ends, so it reads as a rule between rings rather than a cut through the band.
    DIVIDER_INSET = 4,
    DIVIDER_WIDTH = 2.5,
    -- Keep the divider the gray of an empty ring, so it reads as structure rather than a state.
    DIVIDER_COLOR = { white = 0.55, alpha = 1 },
    -- Widen the gap at each divider past the gap between dots, so the groups it splits read apart at a glance and no frame reaches the rule.
    DIVIDER_EXTRA_GAP = 20,
    -- Widen the gap at a screen boundary by a whole slot past its divider, room for the icon naming the screen whose rings follow.
    SCREEN_EXTRA_GAP = DOT_SIZE + DOT_GAP,
    -- Stroke the screen icon thinner than a ring, so it reads as a label rather than a session.
    SCREEN_ICON_STROKE = 2,
    -- Check focus often enough that the frame follows a Cmd+` press without a visible lag.
    FOCUS_POLL_SECONDS = 0.2,
    -- Shrink a minimized window's ring enough to read as tucked away while its state color still shows.
    MINIMIZED_SCALE = 0.5,
    -- Keep the cycle rail a quiet white, so it reads as a grouping rather than a state.
    RAIL_COLOR = { white = 1, alpha = 0.5 },
    RAIL_WIDTH = 1.5,
    PIP_COLOR = { white = 1, alpha = 0.85 },
    PIP_RADIUS = 2,
    -- Clear the ring's stroke by a hair, so each pip reads as hanging under its ring rather than touching it.
    PIP_GAP = 1,
}

function WINDOW_DOT.keyOf(windowId)
    return 'window:' .. windowId
end

-- Return the ring key of the focused window, or nil when no window has focus.
function WINDOW_DOT.focusedKey()
    local window = hs.window.focusedWindow()
    if window == nil then
        return nil
    end
    return WINDOW_DOT.keyOf(window:id())
end

function WINDOW_DOT.isKey(key)
    return type(key) == 'string'
end

-- Return the Space `key`'s ring stands for: the key itself for a Space, else the desktop its window sat on at the last read, or nil before any read.
function WINDOW_DOT.spaceOf(key)
    if not WINDOW_DOT.isKey(key) then
        return key
    elseif sessionRecord.reading == nil then
        return nil
    end
    return sessionRecord.reading.spaceOf[key]
end

-- Map each setting name to a box holding its saved value, since each read crosses into the defaults store and the frame timer asks for several per frame.
local settingsCache = {}

-- Map each setting a sample row draws with to the value standing in for the saved one, while withSampleSessions draws it; nil otherwise.
local sampleSettings = nil

-- Return a setting's saved value, or nil when it was never set.
local function readSetting(name)
    if sampleSettings == nil then
        -- Read the saved value below, as every live draw does.
    elseif sampleSettings[name] ~= nil then
        return sampleSettings[name]
    end
    local box = settingsCache[name]
    if box == nil then
        box = { value = hs.settings.get(SETTINGS.PREFIX .. name) }
        settingsCache[name] = box
    end
    return box.value
end

local function writeSetting(
    name,
    value
)
    hs.settings.set(SETTINGS.PREFIX .. name, value)
    settingsCache[name] = nil
    -- Place every row on the next state write, since a setting can change how each one draws.
    placedSessionKey = nil
end

local function isEnabled(name)
    local value = readSetting(name)
    if value == nil then
        return SETTINGS.DEFAULT_ENABLED[name]
    end
    return value
end

-- Read page_dots once per load, so a toggle never leaves half the dots created while it waits on the reload.
showSpacePosition.pageDotsCreated = isEnabled('page_dots')

local function isStyleChoice(name, value)
    for _, choice in ipairs(SETTINGS.STYLE_CHOICES[name]) do
        if choice == value then
            return true
        end
    end
    return false
end

local function styleOf(name)
    local value = readSetting(name)
    if value == nil then
        return SETTINGS.DEFAULT_STYLES[name]
    elseif not isStyleChoice(name, value) then
        return SETTINGS.DEFAULT_STYLES[name]
    end
    return value
end

-- Return the height of the strip under the dots, where the focus underline sits.
-- Shrink it in every other focus_marker style to just clear the rings of the dot frames and the band's bottom rule, since nothing else draws there.
function BAND.focusStripHeight()
    if styleOf('focus_marker') == 'underline' then
        return BADGE_TEXT_HEIGHT
    end
    return DOT_FRAME.MARGIN + DOT_FRAME.WIDTH
end

-- Grow a row of dots below the title bar to fit the focus strip and state ages, overlapping the window's top edge there.
local function horizontalDotsHeight()
    return DOT_SIZE + BAND.focusStripHeight() + STATE_AGE.TEXT_HEIGHT
end

local function numberOf(name)
    local value = readSetting(name)
    if type(value) ~= 'number' then
        return SETTINGS.DEFAULT_NUMBERS[name]
    end
    return value
end

local function sortedKeys(map)
    local names = {}
    for name in pairs(map) do
        names[#names + 1] = name
    end
    -- Compare as text, since a map of rings mixes Space ids with window keys and Lua won't compare a number with a string.
    table.sort(names, function(a, b)
        return tostring(a) < tostring(b)
    end)
    return names
end

local function experimentNames()
    return sortedKeys(SETTINGS.DEFAULT_ENABLED)
end

local function newOverlay(frame, behavior)
    local overlay = hs.canvas.new(frame)
    overlay:level(hs.canvas.windowLevels.overlay)
    overlay:behavior(behavior)
    return overlay
end

-- Return the focused Space's 1-based position, the Space count, the screen holding them, the focused Space's id and that screen's Spaces in swipe order.
local function focusedPosition()
    local focused = hs.spaces.focusedSpace()
    local screen = hs.screen.find(hs.spaces.spaceDisplay(focused)) or hs.screen.mainScreen()
    local spaces = screenSpaces.of(screen)
    for index, space in ipairs(spaces) do
        if space == focused then
            return index, #spaces, screen, focused, spaces
        end
    end
    return nil, #spaces, screen, focused, spaces
end

local function edgeBarFrame(screenFrame, x)
    return { x = x, y = screenFrame.y, w = EDGE_BAR.WIDTH, h = screenFrame.h }
end

-- Fade the whole canvas rather than its fill, the same as a band.
local function newEdgeBar(color)
    local bar = newOverlay({ x = 0, y = 0, w = EDGE_BAR.WIDTH, h = 1 }, EDGE_BAR.BEHAVIOR)
    bar:alpha(color.alpha)
    return bar
end

-- Fill the whole canvas, so resizing the band to a new screen width needs no redraw.
local function newBand(color)
    local bar = newOverlay({ x = 0, y = 0, w = 1, h = EDGE_BAR.BAND_HEIGHT }, EDGE_BAR.BEHAVIOR)
    bar:alpha(color.alpha)
    bar[1] = {
        type = 'rectangle',
        action = 'fill',
        fillColor = { red = color.red, green = color.green, blue = color.blue, alpha = 1 },
    }
    return bar
end

-- Fill the strip solid, flush against the screen edge its canvas sits on.
local function layoutEdgeBar(
    bar,
    color,
    height
)
    bar[1] = {
        type = 'rectangle',
        action = 'fill',
        fillColor = { red = color.red, green = color.green, blue = color.blue, alpha = 1 },
        frame = { x = 0, y = 0, w = EDGE_BAR.WIDTH, h = height },
    }
end

local function newSwipeHint()
    return newOverlay({ x = 0, y = 0, w = SWIPE_HINT.WIDTH, h = SWIPE_HINT.HEIGHT }, EDGE_BAR.BEHAVIOR)
end

local function newPageDots()
    local dots = newOverlay({ x = 0, y = 0, w = 1, h = TITLE_BAR_HEIGHT }, EDGE_BAR.BEHAVIOR)
    -- Keep Hammerspoon in the background on a click, so focusing the clicked Space's window isn't undone.
    dots:clickActivating(false)
    return dots
end

-- Hold a row's moving rings above its still row, so an animation frame repaints a few elements rather than the whole row.
-- Give it no mouse callback, which leaves it click-through to the row beneath.
local function newPageDotsMotion()
    local motion = newOverlay({ x = 0, y = 0, w = 1, h = TITLE_BAR_HEIGHT }, EDGE_BAR.BEHAVIOR)
    -- Stack above the still row, which shares the overlay level.
    motion:level(hs.canvas.windowLevels.overlay + 1)
    return motion
end

-- Hold the hover frame on its own canvas over the row, so a hover repaints one element rather than the whole row.
-- Give it no mouse callback, which leaves it click-through to the row beneath.
local function newPageDotsHover()
    local hover = newOverlay({ x = 0, y = 0, w = 1, h = TITLE_BAR_HEIGHT }, EDGE_BAR.BEHAVIOR)
    -- Stack above the moving rings, which sit one level over the still row.
    hover:level(hs.canvas.windowLevels.overlay + 2)
    return hover
end

-- Hold the objective bubble on its own canvas, unscaled and free to hang past the row, above every other dots canvas.
-- Give it no mouse callback, which leaves it click-through to whatever sits beneath.
local function newObjectiveBubble()
    local bubble = newOverlay({ x = 0, y = 0, w = 1, h = 1 }, EDGE_BAR.BEHAVIOR)
    bubble:level(hs.canvas.windowLevels.overlay + 3)
    return bubble
end

-- Hold the focus arrow on its own canvas outside the row, since a row along the top or bottom has no room for it on the screen-edge side.
-- Give it no mouse callback, which leaves it click-through to whatever sits beneath.
function BAND.newFocusArrow()
    local arrow = BAND.FOCUS_ARROW
    -- Start it at a placeholder size; BAND.placeFocusArrow sizes it to the focus_arrow_size style.
    local focusArrow = newOverlay({ x = 0, y = 0, w = 1, h = 1 }, EDGE_BAR.BEHAVIOR)
    focusArrow[1] = {
        type = 'segments',
        action = 'strokeAndFill',
        closed = true,
        coordinates = {},
        fillColor = FOCUS_MARK_COLOR,
        strokeColor = BAND.COLOR,
        strokeWidth = arrow.OUTLINE_WIDTH,
        strokeJoinStyle = 'round',
    }
    return focusArrow
end

-- Right-align the text, so it hugs the dots however long it runs.
function COUNTDOWN.new()
    local countdown = newOverlay({ x = 0, y = 0, w = COUNTDOWN.WIDTH, h = DOT_SIZE }, EDGE_BAR.BEHAVIOR)
    local textHeight = COUNTDOWN.TEXT_SIZE + 4
    countdown[1] = {
        type = 'text',
        text = '',
        textAlignment = 'right',
        textColor = COUNTDOWN.COLOR_STOPS[1].color,
        -- Use fixed-width digits, so the text doesn't shift as each second ticks.
        textFont = 'Menlo',
        textSize = COUNTDOWN.TEXT_SIZE,
        frame = { x = 0, y = (DOT_SIZE - textHeight) / 2, w = COUNTDOWN.WIDTH, h = textHeight },
    }
    -- Trace the whole canvas for debugging; placement shows it only while page_dots_pill is on.
    countdown[2] = {
        type = 'rectangle',
        action = 'stroke',
        strokeColor = COUNTDOWN.OUTLINE_HIDDEN_COLOR,
        strokeWidth = 1,
    }
    return countdown
end

-- Return how far the dots canvas runs past its first and last dots along the row or column.
-- Pad a row's ends by half the gap, so an end slot gets the same click zone and hover frame width as a middle one.
local function dotsEndPadding()
    if isEnabled('vertical_dots') then
        return DOTS_PADDING
    end
    return DOT_GAP / 2
end

-- Return the dots canvas's size; a column gives each slot the strip beneath its dot too, so the last dot's focus underline isn't clipped.
-- Grow a row by `growth`, the room anything hung beneath its labels takes, by the widened gap at each of `rowLayout.dividerSlots` and by the icon's slot at each of `rowLayout.screenSlots`.
local function pageDotsSize(
    count,
    growth,
    rowLayout
)
    local dividersGap = #rowLayout.dividerSlots * WINDOW_DOT.DIVIDER_EXTRA_GAP + #rowLayout.screenSlots * WINDOW_DOT.SCREEN_EXTRA_GAP
    if isEnabled('vertical_dots') then
        return { w = TITLE_BAR_HEIGHT, h = count * (DOT_SIZE + DOT_GAP) + 2 * DOTS_PADDING + dividersGap }
    end
    return { w = count * DOT_SIZE + (count - 1) * DOT_GAP + 2 * dotsEndPadding() + dividersGap, h = horizontalDotsHeight() + growth }
end

-- Keep the pill clear unless `pillVisible`, which shows where the canvas sits.
-- Draw it square-cornered, so it traces the canvas's edges even where the row hangs below the title bar.
local function pageDotsPill(pillVisible)
    local pillAlpha
    if pillVisible then
        pillAlpha = 1
    else
        pillAlpha = 0
    end
    return {
        type = 'rectangle',
        action = 'fill',
        -- Tint it a debug magenta, which stands out against both the gray tab strip and the black window below it.
        fillColor = { red = 1, green = 0, blue = 1, alpha = 0.35 * pillAlpha },
    }
end

local function pageDotCenter(
    slot,
    rowLayout
)
    local along = dotsEndPadding() + (slot - 1) * (DOT_SIZE + DOT_GAP) + DOT_SIZE / 2
    for _, dividerSlot in ipairs(rowLayout.dividerSlots) do
        if slot > dividerSlot then
            along = along + WINDOW_DOT.DIVIDER_EXTRA_GAP
        end
    end
    for _, screenSlot in ipairs(rowLayout.screenSlots) do
        if slot > screenSlot.slot then
            along = along + WINDOW_DOT.SCREEN_EXTRA_GAP
        end
    end
    if isEnabled('vertical_dots') then
        return { x = TITLE_BAR_HEIGHT / 2, y = along }
    end
    -- Hang a row from the canvas's top edge, or a line of ages below it where `rowLayout.agesAbove`.
    if rowLayout.agesAbove then
        return { x = along, y = STATE_AGE.TEXT_HEIGHT + DOT_SIZE / 2 }
    end
    return { x = along, y = DOT_SIZE / 2 }
end

-- Return the frame of the band the `count` dots run along.
local function pageDotsBandFrame(
    count,
    rowLayout
)
    local first = pageDotCenter(1, rowLayout)
    local last = pageDotCenter(count, rowLayout)
    -- Span the canvas's full width, so only the dots' top and bottom edges set it apart from the tint.
    return {
        x = 0,
        y = first.y - DOT_SIZE / 2,
        w = pageDotsSize(count, 0, rowLayout).w,
        h = last.y - first.y + DOT_SIZE,
    }
end

-- Return the frame of the dots' band plus the strip under it, where the focus underline and, in a row, state ages and anything in its `growth` sit; take in the ages above the band instead where `rowLayout.agesAbove`.
local function pageDotsBadgeFrame(
    count,
    growth,
    rowLayout
)
    local frame = pageDotsBandFrame(count, rowLayout)
    frame.h = frame.h + BAND.focusStripHeight()
    if isEnabled('vertical_dots') then
        return frame
    end
    if rowLayout.agesAbove then
        frame.y = frame.y - STATE_AGE.TEXT_HEIGHT
    end
    frame.h = frame.h + STATE_AGE.TEXT_HEIGHT + growth
    return frame
end

-- Return the frame of the dots' band plus the focus marker's strip under it, leaving out the state ages and fork brackets below, which read fine unbacked.
function BAND.shadeFrame(
    count,
    rowLayout
)
    local frame = pageDotsBandFrame(count, rowLayout)
    frame.h = frame.h + BAND.focusStripHeight()
    return frame
end

-- Return whether `slot` is among the `dropped` slots.
function BAND.isDropped(
    dropped,
    slot
)
    for _, droppedSlot in ipairs(dropped) do
        if droppedSlot == slot then
            return true
        end
    end
    return false
end

-- Group the `dropped` slots, in row order, into runs of neighbors, so side-by-side dropped dots share one tab.
function BAND.dropRuns(dropped)
    local runs = {}
    for _, slot in ipairs(dropped) do
        local run = runs[#runs]
        if run ~= nil and run.last == slot - 1 then
            run.last = slot
        else
            runs[#runs + 1] = { first = slot, last = slot }
        end
    end
    return runs
end

-- Return the frame of the tab the band runs down under the dropped dots from slot `first` to `last`, spanning their click zones.
-- Hang only those slots by the drop, so a dropped dot's focus marker stays on black while the band's rule stays clear of the other dots' ages.
function BAND.dropFrame(
    first,
    last,
    rowLayout
)
    local band = BAND.shadeFrame(1, rowLayout)
    local left = pageDotCenter(first, rowLayout).x - (DOT_SIZE + DOT_GAP) / 2
    local right = pageDotCenter(last, rowLayout).x + (DOT_SIZE + DOT_GAP) / 2
    return { x = left, y = band.y + band.h, w = right - left, h = LINEAGE.DROP }
end

-- Return whether a row with `dropped` slots runs its band down under every dot rather than a tab under each run, which a row where `rowLayout.agesAbove` does so the band sits flush on the screen's bottom edge.
function BAND.lowersWholeBand(
    dropped,
    rowLayout
)
    if not rowLayout.agesAbove then
        return false
    elseif #dropped == 0 then
        return false
    end
    return true
end

-- Return how far down from the band's top the slot at `slot` runs, past the band into its tab where `dropped` hangs it lower.
function BAND.slotHeight(
    dropped,
    slot,
    rowLayout
)
    local bandHeight = BAND.shadeFrame(1, rowLayout).h
    if BAND.lowersWholeBand(dropped, rowLayout) then
        return bandHeight + LINEAGE.DROP
    elseif BAND.isDropped(dropped, slot) then
        return bandHeight + LINEAGE.DROP
    end
    return bandHeight
end

-- Back the band the `count` dots run along, the focus marker's strip under it and a tab under each run of `dropped` slots, in black whether or not `pillVisible`, so they read the same against whatever sits behind them.
local function appendDotsBand(
    elements,
    count,
    dropped,
    rowLayout
)
    local frame = BAND.shadeFrame(count, rowLayout)
    if BAND.lowersWholeBand(dropped, rowLayout) then
        frame.h = frame.h + LINEAGE.DROP
        elements[#elements + 1] = {
            type = 'rectangle',
            action = 'fill',
            fillColor = BAND.COLOR,
            frame = frame,
        }
        return
    end
    elements[#elements + 1] = {
        type = 'rectangle',
        action = 'fill',
        fillColor = BAND.COLOR,
        frame = frame,
    }
    for _, run in ipairs(BAND.dropRuns(dropped)) do
        elements[#elements + 1] = {
            type = 'rectangle',
            action = 'fill',
            fillColor = BAND.COLOR,
            frame = BAND.dropFrame(run.first, run.last, rowLayout),
        }
    end
end

-- Rule off the black band's bottom edge in white unless `pillVisible`, whose debug boxes trace that edge already, so the band reads as a panel against a black window.
-- Step the rule down around each tab under a run of `dropped` slots.
-- Skip it where `rowLayout.agesAbove`, whose band runs along the screen's bottom with no window under it to stand apart from.
local function appendDotsBottomEdge(
    elements,
    pillVisible,
    count,
    dropped,
    rowLayout
)
    if pillVisible then
        return
    elseif rowLayout.agesAbove then
        return
    end
    local frame = BAND.shadeFrame(count, rowLayout)
    -- Inset by half the stroke, so the whole line lands inside the canvas and each tab.
    local inset = 0.5
    local y = frame.y + frame.h - inset
    local runs = BAND.dropRuns(dropped)
    if BAND.lowersWholeBand(dropped, rowLayout) then
        y = y + LINEAGE.DROP
        runs = {}
    end
    local coordinates = { { x = frame.x, y = y } }
    for _, run in ipairs(runs) do
        local tab = BAND.dropFrame(run.first, run.last, rowLayout)
        local tabY = tab.y + tab.h - inset
        local tabLeft = tab.x + inset
        local tabRight = tab.x + tab.w - inset
        coordinates[#coordinates + 1] = { x = tabLeft, y = y }
        coordinates[#coordinates + 1] = { x = tabLeft, y = tabY }
        coordinates[#coordinates + 1] = { x = tabRight, y = tabY }
        coordinates[#coordinates + 1] = { x = tabRight, y = y }
    end
    coordinates[#coordinates + 1] = { x = frame.x + frame.w, y = y }
    elements[#elements + 1] = {
        type = 'segments',
        action = 'stroke',
        closed = false,
        coordinates = coordinates,
        strokeColor = { white = 1, alpha = 1 },
        strokeWidth = 1,
    }
end

-- Outline the band the `count` dots run along, the whole canvas and each dot's slot, its `dropped` ones hung lower, while `pillVisible`, inside the tinted canvas, so the boxes show how far the labels hang past the dots.
local function appendDotsOutline(
    elements,
    pillVisible,
    count,
    growth,
    dropped,
    rowLayout
)
    if not pillVisible then
        return
    end
    elements[#elements + 1] = {
        type = 'rectangle',
        action = 'stroke',
        -- Stroke it red, apart from the cyan dots band it shares its top and sides with; draw it first so the cyan lands on top there.
        strokeColor = { red = 1, green = 0, blue = 0, alpha = 1 },
        strokeWidth = 1,
        -- Trace the whole canvas, so its edges show even where the tint fades into what's behind it.
        frame = {
            x = 0,
            y = 0,
            w = pageDotsSize(count, growth, rowLayout).w,
            h = pageDotsSize(count, growth, rowLayout).h,
        },
    }
    elements[#elements + 1] = {
        type = 'rectangle',
        action = 'stroke',
        -- Stroke it yellow, apart from the red and cyan boxes; draw it before the cyan so the cyan lands on top where they share edges.
        strokeColor = { red = 1, green = 1, blue = 0, alpha = 1 },
        strokeWidth = 1,
        frame = pageDotsBadgeFrame(count, growth, rowLayout),
    }
    elements[#elements + 1] = {
        type = 'rectangle',
        action = 'stroke',
        -- Stroke the black backing orange, apart from the yellow labels box it sits inside; its bottom edge is where the white rule lands once debugging is off.
        strokeColor = { red = 1, green = 0.5, blue = 0, alpha = 1 },
        strokeWidth = 1,
        frame = BAND.shadeFrame(count, rowLayout),
    }
    elements[#elements + 1] = {
        type = 'rectangle',
        action = 'stroke',
        -- Stroke it cyan, apart from the magenta canvas tint.
        strokeColor = { red = 0, green = 1, blue = 1, alpha = 1 },
        strokeWidth = 1,
        frame = pageDotsBandFrame(count, rowLayout),
    }
    -- Inset each slot box, so it closes on all four sides rather than vanishing into the band's edges and its neighbors' sides.
    local slotInset = 1
    local bandTop = BAND.shadeFrame(1, rowLayout).y
    for slot = 1, count do
        local center = pageDotCenter(slot, rowLayout)
        local frame
        if isEnabled('vertical_dots') then
            frame = {
                x = center.x - DOT_SIZE / 2,
                y = center.y - DOT_SIZE / 2,
                w = DOT_SIZE,
                h = DOT_SIZE,
            }
        else
            -- Trace the slot's click zone, which its focus and hover frames run around, down into its tab where it's dropped.
            frame = {
                x = center.x - (DOT_SIZE + DOT_GAP) / 2,
                y = bandTop,
                w = DOT_SIZE + DOT_GAP,
                h = BAND.slotHeight(dropped, slot, rowLayout),
            }
        end
        elements[#elements + 1] = {
            type = 'rectangle',
            action = 'stroke',
            -- Stroke each dot's slot a faint white hairline, thinner than the group boxes, so it shows each ring's footprint without crowding them.
            strokeColor = { white = 1, alpha = 0.6 },
            strokeWidth = 0.5,
            frame = {
                x = frame.x + slotInset,
                y = frame.y + slotInset,
                w = frame.w - 2 * slotInset,
                h = frame.h - 2 * slotInset,
            },
        }
    end
end

-- Return the slot under (`x`, `y`) among `count` dots placed by `rowLayout`, or nil past either end or in a divider's widened gap.
local function dotSlotAt(
    x,
    y,
    count,
    rowLayout
)
    for slot = 1, count do
        local center = pageDotCenter(slot, rowLayout)
        if isEnabled('vertical_dots') then
            -- Count the strip beneath a dot as its own, where its underline sits.
            local top = center.y - DOT_SIZE / 2
            if y >= top and y < top + DOT_SIZE + DOT_GAP then
                return slot
            end
        else
            -- Count half the gap on each side of a dot as its own.
            local left = center.x - (DOT_SIZE + DOT_GAP) / 2
            if x >= left and x < left + DOT_SIZE + DOT_GAP then
                return slot
            end
        end
    end
    return nil
end

-- Run a row's frame down `rowHeight` from `rowTop`, the top and height of its black band.
local function dotFrameElement(
    center,
    color,
    rowTop,
    rowHeight
)
    local frame
    if isEnabled('vertical_dots') then
        -- Take in the strip beneath the dot, where its underline sits.
        frame = {
            x = DOT_FRAME.MARGIN,
            y = center.y - DOT_SIZE / 2 - DOT_FRAME.MARGIN,
            w = TITLE_BAR_HEIGHT - 2 * DOT_FRAME.MARGIN,
            h = DOT_SIZE + DOT_GAP,
        }
    else
        local halfWidth = DOT_SIZE / 2 + DOT_FRAME.SIDE_PADDING
        -- Run the frame down the black band alone, since the state ages above or below it read fine unframed.
        -- Inset each edge by half the stroke, which straddles its line.
        local inset = DOT_FRAME.WIDTH / 2
        frame = {
            x = center.x - halfWidth,
            y = rowTop + inset,
            w = 2 * halfWidth,
            h = rowHeight - 2 * inset,
        }
    end
    return {
        type = 'rectangle',
        action = 'stroke',
        strokeColor = color,
        strokeWidth = DOT_FRAME.WIDTH,
        frame = frame,
    }
end

-- Write the digit of the Ctrl+N key that reaches the dot at `slot` inside the dot drawn at `center`, on top of whatever it holds.
local function appendHotkey(
    elements,
    slot,
    center,
    slotHotkeys
)
    local digit = slotHotkeys[slot]
    if digit == nil then
        return
    end
    local text = tostring(digit)
    if isEnabled('hotkey_caret') then
        text = '⌃' .. text
    end
    local frame = { x = center.x - DOT_SIZE / 2, y = center.y - HOTKEY.TEXT_HEIGHT / 2, w = DOT_SIZE, h = HOTKEY.TEXT_HEIGHT }
    -- Stroke a copy under the digit rather than stroking the digit itself, since a stroke straddles the glyph's edge and would eat half its width into the fill.
    -- Styled text sizes its stroke as a percentage of the font size, doubled here so the half outside the glyph spans the outline width.
    local outline = hs.styledtext.new(text, {
        font = { name = 'Menlo', size = HOTKEY.TEXT_SIZE },
        color = HOTKEY.OUTLINE_COLOR,
        strokeColor = HOTKEY.OUTLINE_COLOR,
        strokeWidth = 100 * 2 * HOTKEY.OUTLINE_WIDTH / HOTKEY.TEXT_SIZE,
        paragraphStyle = { alignment = 'center' },
    })
    elements[#elements + 1] = { type = 'text', text = outline, frame = frame }
    elements[#elements + 1] = {
        type = 'text',
        text = text,
        textColor = HOTKEY.COLOR,
        textFont = 'Menlo',
        textSize = HOTKEY.TEXT_SIZE,
        textAlignment = 'center',
        frame = frame,
    }
end

-- Draw one dot per Space in `color` on a pill, filling the dot at `index` and labeling each with its key in `slotHotkeys`.
local function layoutPageDots(
    dots,
    index,
    count,
    color,
    pillVisible,
    slotHotkeys,
    rowLayout
)
    local elements = { pageDotsPill(pillVisible) }
    appendDotsBand(elements, count, {}, rowLayout)
    appendDotsBottomEdge(elements, pillVisible, count, {}, rowLayout)
    appendDotsOutline(elements, pillVisible, count, 0, {}, rowLayout)
    -- Draw the dots fully opaque, so they hold up against glare.
    local opaque = { red = color.red, green = color.green, blue = color.blue, alpha = 1 }
    for position = 1, count do
        local dot = {
            type = 'circle',
            center = pageDotCenter(position, rowLayout),
            radius = DOT_SIZE / 2,
            strokeColor = opaque,
            strokeWidth = 1.5,
        }
        if position == index then
            dot.action = 'strokeAndFill'
            dot.fillColor = opaque
        else
            dot.action = 'stroke'
        end
        elements[#elements + 1] = dot
        appendHotkey(elements, position, pageDotCenter(position, rowLayout), slotHotkeys)
    end
    dots:replaceElements(elements)
end

local function withAlpha(color, alpha)
    local copy = {}
    for key, value in pairs(color) do
        copy[key] = value
    end
    copy.alpha = alpha
    return copy
end

-- Return how far through a cycle of `period` seconds the clock is, from 0 to 1.
local function phaseOf(seconds, period)
    return (seconds % period) / period
end

-- Rise from 0 to 1 and back once per cycle, easing at both ends.
local function wave(phase)
    return (1 - math.cos(2 * math.pi * phase)) / 2
end

-- Spike twice early in the cycle and rest for the remainder, like a heartbeat.
local function heartbeat(phase)
    local beatLength = 0.12
    if phase < beatLength then
        return math.sin(math.pi * phase / beatLength)
    elseif phase < 0.2 then
        return 0
    elseif phase < 0.2 + beatLength then
        return math.sin(math.pi * (phase - 0.2) / beatLength)
    end
    return 0
end

-- Hop three times early in the cycle and rest for the remainder, from 0 (resting) to 1 (top of a hop).
local function nudge(phase)
    if phase < 0.45 then
        return math.abs(math.sin(3 * math.pi * phase / 0.45))
    end
    return 0
end

local function ring(center, radius, color, strokeWidth)
    return {
        type = 'circle',
        action = 'stroke',
        center = center,
        radius = radius,
        strokeColor = color,
        strokeWidth = strokeWidth,
    }
end

local function disc(center, radius, color)
    return { type = 'circle', action = 'fill', center = center, radius = radius, fillColor = color }
end

local function line(points, color, width)
    return {
        type = 'segments',
        action = 'stroke',
        closed = false,
        coordinates = points,
        strokeColor = color,
        strokeWidth = width,
        strokeCapStyle = 'round',
        strokeJoinStyle = 'round',
    }
end

-- Draw the hint fully opaque, so it holds up against glare the same as the dots.
local function layoutSwipeHint(
    hint,
    color,
    style
)
    local opaque = { red = color.red, green = color.green, blue = color.blue, alpha = 1 }
    -- Drop the last style's elements from the end, since styles draw different counts and a leftover would show over the new one.
    while #hint > 0 do
        hint[#hint] = nil
    end
    if style == 'block' then
        hint[1] = { type = 'rectangle', action = 'fill', fillColor = opaque }
        return
    elseif style == 'double' then
        -- Stroke both outlines before either chevron, so the second outline never cuts across the first chevron.
        local doubleInset = SWIPE_HINT.DOUBLE_OUTLINE_WIDTH / 2
        local function chevronAt(left)
            return {
                { x = left, y = doubleInset },
                { x = left + SWIPE_HINT.DOUBLE_CHEVRON_DEPTH, y = SWIPE_HINT.HEIGHT / 2 },
                { x = left, y = SWIPE_HINT.HEIGHT - doubleInset },
            }
        end
        local chevrons = {
            chevronAt(doubleInset),
            chevronAt(doubleInset + SWIPE_HINT.DOUBLE_SPACING),
        }
        for _, points in ipairs(chevrons) do
            hint[#hint + 1] = line(points, SWIPE_HINT.OUTLINE_COLOR, SWIPE_HINT.DOUBLE_OUTLINE_WIDTH)
        end
        for _, points in ipairs(chevrons) do
            hint[#hint + 1] = line(points, opaque, SWIPE_HINT.DOUBLE_CHEVRON_WIDTH)
        end
        return
    elseif style == 'tab' then
        -- Run the pill past the canvas's right side, so only its left corners round and it sits flush on the screen edge.
        hint[1] = {
            type = 'rectangle',
            action = 'fill',
            fillColor = SWIPE_HINT.TAB_COLOR,
            frame = { x = 0, y = 0, w = SWIPE_HINT.TAB_WIDTH + SWIPE_HINT.TAB_RADIUS, h = SWIPE_HINT.HEIGHT },
            roundedRectRadii = { xRadius = SWIPE_HINT.TAB_RADIUS, yRadius = SWIPE_HINT.TAB_RADIUS },
        }
        local left = (SWIPE_HINT.TAB_WIDTH - SWIPE_HINT.TAB_CHEVRON_DEPTH) / 2
        local tabMiddle = SWIPE_HINT.HEIGHT / 2
        hint[2] = line({
            { x = left, y = tabMiddle - SWIPE_HINT.TAB_CHEVRON_HEIGHT / 2 },
            { x = left + SWIPE_HINT.TAB_CHEVRON_DEPTH, y = tabMiddle },
            { x = left, y = tabMiddle + SWIPE_HINT.TAB_CHEVRON_HEIGHT / 2 },
        }, opaque, SWIPE_HINT.TAB_CHEVRON_WIDTH)
        return
    elseif style == 'large' then
        -- Inset by half the outline's stroke on every side, so the round caps stay inside the canvas.
        local largeInset = SWIPE_HINT.LARGE_OUTLINE_WIDTH / 2
        local largePoints = {
            { x = largeInset, y = largeInset },
            { x = largeInset + SWIPE_HINT.LARGE_CHEVRON_DEPTH, y = SWIPE_HINT.HEIGHT / 2 },
            { x = largeInset, y = SWIPE_HINT.HEIGHT - largeInset },
        }
        hint[1] = line(largePoints, SWIPE_HINT.OUTLINE_COLOR, SWIPE_HINT.LARGE_OUTLINE_WIDTH)
        hint[2] = line(largePoints, opaque, SWIPE_HINT.LARGE_CHEVRON_WIDTH)
        return
    end
    -- Stroke the outline first, wider by its width on each side, so the chevron drawn over it leaves a black rim.
    local outlineWidth = SWIPE_HINT.CHEVRON_WIDTH + 2 * SWIPE_HINT.OUTLINE_WIDTH
    -- Point the chevron at the screen edge, inset by half the outline's stroke so the round caps stay inside the canvas.
    local inset = outlineWidth / 2
    local middle = SWIPE_HINT.HEIGHT / 2
    local points = {
        { x = inset, y = middle - SWIPE_HINT.CHEVRON_HEIGHT / 2 },
        { x = SWIPE_HINT.WIDTH - inset, y = middle },
        { x = inset, y = middle + SWIPE_HINT.CHEVRON_HEIGHT / 2 },
    }
    hint[1] = line(points, SWIPE_HINT.OUTLINE_COLOR, outlineWidth)
    hint[2] = line(points, opaque, SWIPE_HINT.CHEVRON_WIDTH)
end

local function arc(center, radius, color, startAngle, endAngle)
    return {
        type = 'arc',
        action = 'stroke',
        center = center,
        radius = radius,
        startAngle = startAngle,
        endAngle = endAngle,
        arcRadii = false,
        strokeColor = color,
        strokeWidth = SESSION_DOT.RING_WIDTH,
        strokeCapStyle = 'round',
    }
end

-- Return the faint ring a busy dot's arc circles.
local function busyTrackElement(center)
    return ring(center, SESSION_DOT.RING_RADIUS, withAlpha(SESSION_DOT.STATE_COLORS.busy, 0.3), SESSION_DOT.RING_WIDTH)
end

-- Return the bright arc that circles a busy dot's track.
local function busyArcElement(
    center,
    seconds
)
    local start = phaseOf(seconds, SESSION_DOT.ORBIT_SECONDS) * 360
    return arc(center, SESSION_DOT.RING_RADIUS, SESSION_DOT.STATE_COLORS.busy, start, start + 100)
end

-- Circle a bright arc around a faint ring.
local function busyElements(center, seconds)
    return {
        busyTrackElement(center),
        busyArcElement(center, seconds),
    }
end

local function decisionElements(style, center, seconds)
    local color = SESSION_DOT.STATE_COLORS.decision
    if style == 'blink' then
        local alpha = 1
        if phaseOf(seconds, SESSION_DOT.LOOP_SECONDS.blink) > 0.6 then
            alpha = 0.15
        end
        return { ring(center, SESSION_DOT.RING_RADIUS, withAlpha(color, alpha), SESSION_DOT.RING_WIDTH) }
    elseif style == 'flash' then
        return {
            disc(center, SESSION_DOT.RING_RADIUS, withAlpha(color, 0.7 * wave(phaseOf(seconds, SESSION_DOT.LOOP_SECONDS.flash)))),
            ring(center, SESSION_DOT.RING_RADIUS, color, SESSION_DOT.RING_WIDTH),
        }
    elseif style == 'heartbeat' then
        local beat = heartbeat(phaseOf(seconds, SESSION_DOT.LOOP_SECONDS.heartbeat))
        return { ring(center, SESSION_DOT.RING_RADIUS + beat, withAlpha(color, 0.45 + 0.55 * beat), SESSION_DOT.RING_WIDTH + beat) }
    elseif style == 'nudge' then
        local lift = 3 * nudge(phaseOf(seconds, SESSION_DOT.LOOP_SECONDS.nudge))
        return { ring({ x = center.x, y = center.y - lift }, SESSION_DOT.RING_RADIUS, color, SESSION_DOT.RING_WIDTH) }
    end
    error('unknown decision style: ' .. style)
end

-- Draw a check inside the ring unless `labeled`, whose hotkey digit takes the middle, rippling a ping out from it while `pingProgress` runs from 0 to 1.
-- Draw the ring and check at `readyAlpha`, so an older ready fades behind a newer one.
local function readyElements(
    center,
    pingProgress,
    labeled,
    readyAlpha
)
    local color = withAlpha(SESSION_DOT.STATE_COLORS.ready, readyAlpha)
    local ringWidth = SESSION_DOT.RING_WIDTH
    local showsCheck = not labeled
    if readyAlpha == 1 then
        -- Draw a ring at full brightness the same in every ready_fade style.
    elseif styleOf('ready_fade') == 'newest_few_thin' then
        -- Thin a faded ring and drop its check, so it reads as a trace of an old session rather than one waiting on you.
        ringWidth = SESSION_DOT.READY_FADE.NEWEST_FEW_THIN_WIDTH
        showsCheck = false
    end
    local elements = { ring(center, DOT_SIZE / 2 - ringWidth / 2, color, ringWidth) }
    if showsCheck then
        -- Grow the check with the dot; its points were drawn for a 20-point dot.
        local scale = DOT_SIZE / 20
        elements[#elements + 1] = line({
            { x = center.x - 3.5 * scale, y = center.y + 0.5 * scale },
            { x = center.x - 1 * scale, y = center.y + 3 * scale },
            { x = center.x + 3.5 * scale, y = center.y - 2.5 * scale },
        }, color, 2 * scale)
    end
    if pingProgress ~= nil then
        elements[#elements + 1] = ring(center, SESSION_DOT.RING_RADIUS + pingProgress * 8, withAlpha(color, 0.8 * (1 - pingProgress)), 2)
    end
    return elements
end

-- Draw a session ring in gray, so a session whose state isn't known yet shows up without claiming to be busy.
local function pendingElements(style, center, seconds)
    local color = SESSION_DOT.STATE_COLORS.pending
    if style == 'dashed' then
        local dashed = ring(center, SESSION_DOT.RING_RADIUS, color, SESSION_DOT.RING_WIDTH)
        dashed.strokeDashPattern = { 3, 3 }
        return { dashed }
    elseif style == 'dot' then
        return {
            ring(center, SESSION_DOT.RING_RADIUS, withAlpha(color, 0.3), SESSION_DOT.RING_WIDTH),
            disc(center, 2.5, color),
        }
    elseif style == 'pulse' then
        return { ring(center, SESSION_DOT.RING_RADIUS, withAlpha(color, 0.25 + 0.75 * wave(phaseOf(seconds, SESSION_DOT.LOOP_SECONDS.pulse))), SESSION_DOT.RING_WIDTH) }
    end
    error('unknown pending style: ' .. style)
end

-- Draw a Space with no session as a gray ring as thick as the session states' rings, so every ring in the row reads at one weight.
local function noneElements(center)
    return { ring(center, SESSION_DOT.RING_RADIUS, SESSION_DOT.STATE_COLORS.none, SESSION_DOT.RING_WIDTH) }
end

local function stateElements(
    state,
    center,
    seconds,
    pingProgress,
    labeled,
    readyAlpha
)
    if state == 'busy' then
        return busyElements(center, seconds)
    elseif state == 'decision' then
        return decisionElements(styleOf('decision_style'), center, seconds)
    elseif state == 'ready' then
        return readyElements(center, pingProgress, labeled, readyAlpha)
    elseif state == 'pending' then
        return pendingElements(styleOf('pending_style'), center, seconds)
    elseif state == 'none' then
        return noneElements(center)
    end
    error('unknown session state: ' .. state)
end

-- Mark `elements`, drawn around `center`, as the focused Space's in the focus_marker style.
local function addFocusMarker(elements, center)
    local marker = styleOf('focus_marker')
    if marker == 'center' then
        local whitened = false
        -- Whiten a mark already inside the ring rather than stacking the dot on it, so the check stays legible.
        for _, element in ipairs(elements) do
            if element.type == 'segments' then
                element.strokeColor = FOCUS_MARK_COLOR
                whitened = true
            end
        end
        if not whitened then
            elements[#elements + 1] = disc(center, 3, FOCUS_MARK_COLOR)
        end
    elseif marker == 'underline' then
        if isEnabled('vertical_dots') then
            -- Point up at the dot from the underline's slot, since a line under a dot in a column reads as a divider.
            local tip = center.y + DOT_SIZE / 2 + 3
            local base = tip + 7
            elements[#elements + 1] = {
                type = 'segments',
                action = 'fill',
                closed = true,
                coordinates = { { x = center.x, y = tip }, { x = center.x + 6, y = base }, { x = center.x - 6, y = base } },
                fillColor = FOCUS_MARK_COLOR,
            }
        else
            local y = center.y + DOT_SIZE / 2 + FOLLOW_ORDER.MIDLINE
            elements[#elements + 1] = line({ { x = center.x - 9, y = y }, { x = center.x + 9, y = y } }, FOCUS_MARK_COLOR, 2.5)
        end
    elseif marker == 'frame' then
        -- Leave the dot as is; layoutHoverFrame draws this frame on the hover canvas, which already trims a frame to the row.
        return
    else
        error('unknown focus marker: ' .. marker)
    end
end

-- Mark the dot of the Space you're on the way the focus_marker style says, on top of its state.
local function focusedElements(
    state,
    center,
    seconds,
    pingProgress,
    labeled,
    readyAlpha
)
    local elements = stateElements(state, center, seconds, pingProgress, labeled, readyAlpha)
    addFocusMarker(elements, center)
    return elements
end

local function sessionStateOf(space)
    if sessionRecord.states == nil then
        return 'none'
    end
    return sessionRecord.states[space] or 'none'
end

-- Return how long the Space's dot has held its state at `seconds`, spelled compactly, and the seconds until that text next changes; nil for a dot with no session state to age, or in a column, which has no line for it.
-- Count whole seconds only through the first minute, so the row redraws every second only while an age is that fresh.
local function stateAgeLabelOf(
    space,
    seconds
)
    local since = sessionRecord.stateSince[space]
    local state = sessionStateOf(space)
    if since == nil then
        return nil, nil
    elseif isEnabled('vertical_dots') then
        return nil, nil
    elseif state == 'none' then
        return nil, nil
    elseif state == 'pending' then
        return nil, nil
    end
    -- Count whole wall-clock seconds, so every dot's age ticks on the same beat rather than at its own start's fraction.
    local tick = math.floor(seconds)
    local untilTick = 1 - (seconds - tick)
    -- Floor a start a moment ahead of the clock, as a ready rounded up to its write's next second can be.
    local whole = math.max(0, tick - math.floor(since))
    if whole < 60 then
        return string.format('%ds', whole), untilTick
    elseif whole < 3600 then
        return string.format('%dm', whole // 60), 59 - whole % 60 + untilTick
    elseif whole < STATE_AGE.HOURS_ONLY_SECONDS then
        return string.format('%dh%dm', whole // 3600, whole % 3600 // 60), 59 - whole % 60 + untilTick
    elseif whole < 86400 then
        return string.format('%dh', whole // 3600), 3599 - whole % 3600 + untilTick
    end
    return string.format('%dd%dh', whole // 86400, whole % 86400 // 3600), 3599 - whole % 3600 + untilTick
end

-- Return how far the Space's ready ping has rippled, from 0 to 1, or nil once it's done.
local function pingProgressOf(space, seconds)
    local startedAt = sessionRecord.pingStartedAt[space]
    if startedAt == nil then
        return nil
    elseif seconds - startedAt >= SESSION_DOT.PING_SECONDS then
        return nil
    end
    return (seconds - startedAt) / SESSION_DOT.PING_SECONDS
end

-- Return how many green rings there are and how many of them turned ready after `since`.
function SESSION_DOT.readyRankOf(since)
    local greens = 0
    local newer = 0
    for other, otherSince in pairs(sessionRecord.readySince) do
        if sessionStateOf(other) ~= 'ready' then
            -- Skip a ready still settling, which draws no green ring yet.
        elseif otherSince > since then
            greens = greens + 1
            newer = newer + 1
        else
            greens = greens + 1
        end
    end
    return newer, greens
end

-- Return the alpha for a green ring with `newer` of the `greens` rings newer than it, spread evenly from full for the newest to `floor` for the oldest.
function SESSION_DOT.rankAlpha(
    newer,
    greens,
    floor
)
    if greens <= 1 then
        return 1
    end
    return 1 - (1 - floor) * newer / (greens - 1)
end

-- Return the alpha for the Space's green ring in the ready_fade style, from full for the session that turned ready last down to a floor for older ones.
local function readyAlphaOf(space)
    local since = sessionRecord.readySince[space]
    if since == nil then
        return 1
    end
    local fade = SESSION_DOT.READY_FADE
    local style = styleOf('ready_fade')
    local ageSeconds = hs.timer.secondsSinceEpoch() - since
    local newer, greens = SESSION_DOT.readyRankOf(since)
    if style == 'halving' then
        return math.max(fade.HALVING_FLOOR, fade.HALVING_RATIO ^ newer)
    elseif style == 'newest_few' then
        if newer < fade.NEWEST_FEW_COUNT then
            return 1
        end
        return fade.NEWEST_FEW_ALPHA
    elseif style == 'newest_few_thin' then
        if newer < fade.NEWEST_FEW_COUNT then
            return 1
        end
        return fade.NEWEST_FEW_THIN_ALPHA
    elseif ageSeconds < SESSION_DOT.READY_FRESH_SECONDS then
        return 1
    elseif style == 'age' then
        local fadedShare = (ageSeconds - SESSION_DOT.READY_FRESH_SECONDS) / (fade.AGE_FADED_SECONDS - SESSION_DOT.READY_FRESH_SECONDS)
        return 1 - (1 - fade.AGE_FLOOR) * math.min(1, fadedShare)
    elseif style == 'rank' then
        return SESSION_DOT.rankAlpha(newer, greens, fade.RANK_FLOOR)
    elseif style == 'rank_shallow' then
        return SESSION_DOT.rankAlpha(newer, greens, fade.RANK_SHALLOW_FLOOR)
    end
    error('unknown ready fade: ' .. style)
end

-- Return whether the Space's dot moves: an orbit, a decision's beat, a pending pulse or a ping still rippling.
local function dotAnimates(
    space,
    seconds
)
    local state = sessionStateOf(space)
    if state == 'busy' then
        return true
    elseif state == 'decision' then
        return true
    elseif pingProgressOf(space, seconds) ~= nil then
        return true
    elseif state == 'pending' then
        if styleOf('pending_style') == 'pulse' then
            return true
        end
    end
    return false
end

-- Return the set of slots whose dot moves, counting the home triangle as slot 1.
local function movingSlots(
    spaces,
    seconds
)
    local moving = {}
    for position, space in ipairs(spaces) do
        if dotAnimates(space, seconds) then
            moving[position + 1] = true
        end
    end
    return moving
end

-- Draw the home Space's triangle, so the row starts where the swipe does without the home Space reading as a session.
local function homeElements(center)
    -- Inset the corners by half the stroke, so the thick line stays inside the dot's slot.
    local half = DOT_SIZE / 2 - SESSION_DOT.HOME_TRIANGLE_WIDTH / 2
    local triangle = line({
        { x = center.x, y = center.y - half },
        { x = center.x + half, y = center.y + half * 0.8 },
        { x = center.x - half, y = center.y + half * 0.8 },
        -- Retrace the first side, so the closing corner gets the same round join as the others.
        { x = center.x, y = center.y - half },
        { x = center.x + half, y = center.y + half * 0.8 },
    }, SESSION_DOT.STATE_COLORS.none, SESSION_DOT.HOME_TRIANGLE_WIDTH)
    return { triangle }
end

-- Pin a dot's place in the follow order to its ring's upper right, on a backing that notches the ring so the letter reads clear of it.
-- Hold the badge inside the canvas's top edge, which the ring touches.
local function followOrderElements(center, rank)
    local reach = SESSION_DOT.RING_RADIUS * math.sqrt(0.5)
    local badge = {
        x = center.x + reach + FOLLOW_ORDER.BADGE_SHIFT,
        y = math.max(FOLLOW_ORDER.BADGE_HEIGHT / 2, center.y - reach),
    }
    return {
        {
            type = 'rectangle',
            action = 'fill',
            fillColor = BAND.COLOR,
            frame = {
                x = badge.x - FOLLOW_ORDER.BADGE_WIDTH / 2,
                y = badge.y - FOLLOW_ORDER.BADGE_HEIGHT / 2,
                w = FOLLOW_ORDER.BADGE_WIDTH,
                h = FOLLOW_ORDER.BADGE_HEIGHT,
            },
        },
        {
            type = 'text',
            text = FOLLOW_ORDER.letterOf(rank),
            textColor = FOCUS_MARK_COLOR,
            textFont = FOLLOW_ORDER.FONT,
            textSize = FOLLOW_ORDER.TEXT_SIZE,
            textAlignment = 'center',
            frame = { x = badge.x - DOT_SIZE / 2, y = badge.y - FOLLOW_ORDER.MIDLINE, w = DOT_SIZE, h = BADGE_TEXT_HEIGHT },
        },
    }
end

-- Return whether the Space's session waits on you, so it counts toward the need rank.
function SESSION_DOT.waitsOnYou(space)
    local state = sessionStateOf(space)
    if sessionRecord.stateSince[space] == nil then
        return false
    elseif state == 'decision' then
        return true
    elseif state == 'ready' then
        return true
    end
    return false
end

-- Return `spaces`' waiting sessions ranked by need, as { ranks = space to rank, count = how many }; empty while need_badges is off.
-- Rank a decision ahead of a finished session, since it blocks the session outright, then whichever has waited longest.
function SESSION_DOT.needOrderOf(spaces)
    local order = { ranks = {}, count = 0 }
    if not isEnabled('need_badges') then
        return order
    end
    local waiting = {}
    for _, space in ipairs(spaces) do
        if SESSION_DOT.waitsOnYou(space) then
            waiting[#waiting + 1] = space
        end
    end
    table.sort(waiting, function(a, b)
        local aDecides = sessionStateOf(a) == 'decision'
        local bDecides = sessionStateOf(b) == 'decision'
        if aDecides ~= bDecides then
            return aDecides
        elseif sessionRecord.stateSince[a] ~= sessionRecord.stateSince[b] then
            return sessionRecord.stateSince[a] < sessionRecord.stateSince[b]
        end
        -- Break a tie by key, so two sessions that turned ready together never swap ranks between redraws.
        return tostring(a) < tostring(b)
    end)
    for rank, space in ipairs(waiting) do
        order.ranks[space] = rank
    end
    order.count = #waiting
    return order
end

-- Return the width of a need badge holding `text`, measuring each text once.
function SESSION_DOT.needBadgeWidth(text)
    local badge = SESSION_DOT.NEED_BADGE
    local width = badge.widths[text]
    if width == nil then
        local styled = hs.styledtext.new(text, { font = { name = FOLLOW_ORDER.FONT, size = FOLLOW_ORDER.TEXT_SIZE } })
        width = hs.drawing.getTextDrawingSize(styled).w + 2 * FOLLOW_ORDER.BADGE_PAD
        badge.widths[text] = width
    end
    return width
end

-- Pin a dot's need rank to its ring's upper left in yellow, mirroring the follow-order letter on the upper right; fade it as the rank falls among `count`.
-- Hold the badge inside the canvas's top edge, which the ring touches.
function SESSION_DOT.needBadgeElements(
    center,
    rank,
    count
)
    local style = SESSION_DOT.NEED_BADGE
    local reach = SESSION_DOT.RING_RADIUS * math.sqrt(0.5)
    local text = tostring(rank)
    local width = SESSION_DOT.needBadgeWidth(text)
    local badge = {
        x = center.x - reach - FOLLOW_ORDER.BADGE_SHIFT,
        y = math.max(FOLLOW_ORDER.BADGE_HEIGHT / 2, center.y - reach),
    }
    local alpha = style.FLOOR
    if rank <= style.TOP_COUNT then
        alpha = SESSION_DOT.rankAlpha(rank - 1, math.min(count, style.TOP_COUNT), style.TOP_FLOOR)
    end
    -- Fade the yellow toward the band's black rather than toward clear, so the ring under the badge never shows through it.
    local fill = {
        red = style.COLOR.red * alpha,
        green = style.COLOR.green * alpha,
        blue = style.COLOR.blue * alpha,
        alpha = 1,
    }
    local radius = FOLLOW_ORDER.BADGE_HEIGHT / 2
    return {
        {
            type = 'rectangle',
            action = 'fill',
            fillColor = fill,
            roundedRectRadii = { xRadius = radius, yRadius = radius },
            frame = {
                x = badge.x - width / 2,
                y = badge.y - FOLLOW_ORDER.BADGE_HEIGHT / 2,
                w = width,
                h = FOLLOW_ORDER.BADGE_HEIGHT,
            },
        },
        {
            type = 'text',
            text = text,
            textColor = style.TEXT_COLOR,
            textFont = FOLLOW_ORDER.FONT,
            textSize = FOLLOW_ORDER.TEXT_SIZE,
            textAlignment = 'center',
            frame = { x = badge.x - DOT_SIZE / 2, y = badge.y - FOLLOW_ORDER.MIDLINE, w = DOT_SIZE, h = BADGE_TEXT_HEIGHT },
        },
    }
end

-- Return each fork's position among the row's `spaces` mapped to its parent's, for forks whose parent has a ring in the same row.
-- Return none while session_lineage is off or in a column, which has no room to drop a dot.
function sessionLineage.ofRow(spaces)
    local parentOf = {}
    if not isEnabled('session_lineage') then
        return parentOf
    elseif isEnabled('vertical_dots') then
        return parentOf
    end
    local positionOf = {}
    for position, space in ipairs(spaces) do
        positionOf[space] = position
    end
    for position, space in ipairs(spaces) do
        local parentPosition = positionOf[sessionRecord.parents[space]]
        if parentPosition == nil then
            -- Skip a session that wasn't forked, or whose parent sits on the home Space, another screen or no Space at all.
        elseif parentPosition == position then
            -- Skip a fork sharing its parent's Space, where a bracket would join the ring to itself.
        else
            parentOf[position] = parentPosition
        end
    end
    return parentOf
end

-- Return one family per parent in `parentOf`, in row order, each with its forks, the positions its bracket spans and the lane its bus runs in, and the number of lanes.
-- Give a family the first lane no earlier family's span reaches, so brackets that overlap or meet at a shared ring never merge into one line.
function sessionLineage.families(parentOf)
    local familyOf = {}
    local families = {}
    for position, parentPosition in pairs(parentOf) do
        local family = familyOf[parentPosition]
        if family == nil then
            family = { parent = parentPosition, forks = {}, left = parentPosition, right = parentPosition }
            familyOf[parentPosition] = family
            families[#families + 1] = family
        end
        table.insert(family.forks, position)
        family.left = math.min(family.left, position)
        family.right = math.max(family.right, position)
    end
    table.sort(families, function(a, b)
        return a.left < b.left
    end)
    local laneRights = {}
    for _, family in ipairs(families) do
        local lane = #laneRights + 1
        for candidate, laneRight in ipairs(laneRights) do
            if laneRight < family.left then
                lane = candidate
                break
            end
        end
        laneRights[lane] = family.right
        family.lane = lane
    end
    return families, #laneRights
end

-- Return how far a row with the forks in `parentOf` grows past a plain row, a lane deeper for each bracket stacked under another.
-- Grow it by the drop alone in the line style, which draws nothing beneath the ages.
function sessionLineage.growth(parentOf)
    local _, laneCount = sessionLineage.families(parentOf)
    if laneCount == 0 then
        return 0
    elseif styleOf('lineage_style') == 'line' then
        return LINEAGE.DROP
    end
    return LINEAGE.ROW_GROWTH + (laneCount - 1) * LINEAGE.LANE_SPACING
end

-- Return the dot slots of the rings `parentOf` drops as forks, in row order, counting the home triangle as slot 1.
function sessionLineage.droppedSlots(parentOf)
    local slots = {}
    for position in pairs(parentOf) do
        slots[#slots + 1] = position + 1
    end
    table.sort(slots)
    return slots
end

-- Return the center of the ring at `position` in the row, one slot past the home triangle and dropped when `parentOf` holds it as a fork.
function sessionLineage.center(
    position,
    parentOf,
    rowLayout
)
    local center = pageDotCenter(position + 1, rowLayout)
    if parentOf[position] ~= nil then
        center.y = center.y + LINEAGE.DROP
    end
    return center
end

-- Draw one bracket per parent in `parentOf`: a bus beneath the row in the family's lane, a riser down to it from under the parent's age and one up from it to under each fork's age.
-- Draw a straight line from each fork's ring to its parent's instead in the line style.
function sessionLineage.elements(
    parentOf,
    rowLayout
)
    if styleOf('lineage_style') == 'line' then
        return sessionLineage.lines(parentOf, rowLayout)
    end
    local elements = {}
    for _, family in ipairs(sessionLineage.families(parentOf)) do
        local busY = horizontalDotsHeight() + LINEAGE.DROP + LINEAGE.BUS_GAP + (family.lane - 1) * LINEAGE.LANE_SPACING
        elements[#elements + 1] = sessionLineage.riser(family.parent, parentOf, busY, rowLayout)
        for _, fork in ipairs(family.forks) do
            elements[#elements + 1] = sessionLineage.riser(fork, parentOf, busY, rowLayout)
        end
        local left = sessionLineage.center(family.left, parentOf, rowLayout).x
        local right = sessionLineage.center(family.right, parentOf, rowLayout).x
        elements[#elements + 1] = line({ { x = left, y = busY }, { x = right, y = busY } }, LINEAGE.COLOR, LINEAGE.WIDTH)
    end
    return elements
end

-- Draw a line from the ring of each fork in `parentOf` to its parent's ring.
-- Pass each line behind the stroke of every ring it spans, which an aging ring's fading color would otherwise let it show through.
function sessionLineage.lines(
    parentOf,
    rowLayout
)
    local elements = {}
    local spanned = {}
    -- Tuck both ends under their rings' strokes, so the line reads as joining the two rings.
    local trim = SESSION_DOT.RING_RADIUS
    for position, parentPosition in pairs(parentOf) do
        for between = math.min(position, parentPosition), math.max(position, parentPosition) do
            spanned[between] = true
        end
        local from = sessionLineage.center(parentPosition, parentOf, rowLayout)
        local to = sessionLineage.center(position, parentOf, rowLayout)
        local dx = to.x - from.x
        local dy = to.y - from.y
        local length = math.sqrt(dx * dx + dy * dy)
        local start = { x = from.x + dx / length * trim, y = from.y + dy / length * trim }
        local finish = { x = to.x - dx / length * trim, y = to.y - dy / length * trim }
        elements[#elements + 1] = line({ start, finish }, LINEAGE.COLOR, LINEAGE.WIDTH)
    end

    -- Back each spanned ring's stroke in the band's black after every line, leaving its middle open so the line still crosses it.
    for _, position in ipairs(sortedKeys(spanned)) do
        elements[#elements + 1] = ring(sessionLineage.center(position, parentOf, rowLayout), SESSION_DOT.RING_RADIUS, BAND.COLOR, SESSION_DOT.RING_WIDTH)
    end
    return elements
end

-- Draw a bracket's riser at the ring at `position`, from under its age, or its focus strip where `rowLayout.agesAbove`, which a dropped ring carries lower, to the bus at `busY`.
function sessionLineage.riser(
    position,
    parentOf,
    busY,
    rowLayout
)
    local center = sessionLineage.center(position, parentOf, rowLayout)
    local stackBottom = center.y + DOT_SIZE / 2 + BAND.focusStripHeight()
    if not rowLayout.agesAbove then
        stackBottom = stackBottom + STATE_AGE.TEXT_HEIGHT
    end
    return line({ { x = center.x, y = stackBottom }, { x = center.x, y = busY } }, LINEAGE.COLOR, LINEAGE.WIDTH)
end

-- Draw the ring of the Space at `position` in the row showing its session's state, marking it when it's the ring at `index`; draw its ping only when `animate`, since a still frame would freeze one mid-ripple.
-- Drop the ring when `parentOf` holds it as a fork.
local function sessionDotElements(
    index,
    position,
    space,
    seconds,
    animate,
    slotHotkeys,
    parentOf,
    rowLayout
)
    local center = sessionLineage.center(position, parentOf, rowLayout)
    local state = sessionStateOf(space)
    local pingProgress = nil
    if animate then
        pingProgress = pingProgressOf(space, seconds)
    end
    local labeled = slotHotkeys[position + 1] ~= nil
    local readyAlpha = readyAlphaOf(space)
    if position == index then
        return WINDOW_DOT.sinkIfMinimized(focusedElements(state, center, seconds, pingProgress, labeled, readyAlpha), space, center)
    end
    return WINDOW_DOT.sinkIfMinimized(stateElements(state, center, seconds, pingProgress, labeled, readyAlpha), space, center)
end

-- Remove every element from `canvas`, skipping the repaint when it's already empty.
local function clearCanvas(canvas)
    while #canvas > 0 do
        canvas[#canvas] = nil
    end
end

-- Return whether `a` and `b` hold the same value, comparing tables key by key.
local function sameValue(
    a,
    b
)
    if a == b then
        return true
    elseif type(a) ~= 'table' then
        return false
    elseif type(b) ~= 'table' then
        return false
    end
    for key, value in pairs(a) do
        if not sameValue(value, b[key]) then
            return false
        end
    end
    for key in pairs(b) do
        if a[key] == nil then
            return false
        end
    end
    return true
end

-- Return whether every element in `elements` has the same type and keys as its counterpart in `previous`.
local function sameElementShapes(
    previous,
    elements
)
    if #previous ~= #elements then
        return false
    end
    for position, element in ipairs(elements) do
        local old = previous[position]
        if old.type ~= element.type then
            return false
        end
        for key in pairs(old) do
            if element[key] == nil then
                return false
            end
        end
        for key in pairs(element) do
            if old[key] == nil then
                return false
            end
        end
    end
    return true
end

-- Move `canvas` from `previous` to `elements` by setting only the attributes that changed, which costs a fraction of replacing every element.
-- Replace them all when an element came, went or changed shape, or the canvas no longer holds `previous`.
local function updateElements(
    canvas,
    previous,
    elements
)
    if previous == nil then
        canvas:replaceElements(elements)
        return
    elseif #canvas ~= #previous then
        canvas:replaceElements(elements)
        return
    elseif not sameElementShapes(previous, elements) then
        canvas:replaceElements(elements)
        return
    end
    for position, element in ipairs(elements) do
        local old = previous[position]
        for key, value in pairs(element) do
            if not sameValue(old[key], value) then
                canvas[position][key] = value
            end
        end
    end
end

-- Return what the ring at `position` draws while it moves: the ring itself, then its hotkey label and its badges on top.
function SESSION_DOT.movingRingElements(
    index,
    position,
    space,
    followOrder,
    needOrder,
    seconds,
    slotHotkeys,
    parentOf,
    rowLayout
)
    local center = sessionLineage.center(position, parentOf, rowLayout)
    if sessionStateOf(space) == 'busy' then
        -- Draw only the arc, since the still row holds the busy dot's track, focus mark and digit.
        local elements = WINDOW_DOT.sinkIfMinimized({ busyArcElement(center, seconds) }, space, center)
        SESSION_DOT.appendBadges(elements, center, followOrder[space], needOrder.ranks[space], needOrder.count)
        return elements
    end
    local elements = sessionDotElements(index, position, space, seconds, true, slotHotkeys, parentOf, rowLayout)
    -- Label the ring here rather than on the still row, so the digit stays on top of it.
    appendHotkey(elements, position + 1, center, slotHotkeys)
    SESSION_DOT.appendBadges(elements, center, followOrder[space], needOrder.ranks[space], needOrder.count)
    return elements
end

-- Add a moving ring's badges to `elements` rather than leave them to the still row, so the ring never paints over the letter or the number.
function SESSION_DOT.appendBadges(
    elements,
    center,
    followRank,
    needRank,
    needCount
)
    -- Leave an unranked dot without a letter.
    if followRank ~= nil then
        for _, element in ipairs(followOrderElements(center, followRank)) do
            elements[#elements + 1] = element
        end
    end

    -- Leave a dot not waiting on you without a number.
    if needRank ~= nil then
        for _, element in ipairs(SESSION_DOT.needBadgeElements(center, needRank, needCount)) do
            elements[#elements + 1] = element
        end
    end
end

-- Draw each moving ring in `moving` with its hotkey label and its badges on the row's motion canvas, so an animation frame repaints only those.
-- Return the elements drawn, for the next frame to update from `previous`.
local function layoutSessionDotsMotion(
    motion,
    previous,
    index,
    spaces,
    followOrder,
    needOrder,
    seconds,
    moving,
    slotHotkeys,
    parentOf,
    rowLayout
)
    local elements = {}
    for position, space in ipairs(spaces) do
        -- Skip a still dot, which the still row draws with its badges.
        if moving[position + 1] then
            for _, element in ipairs(SESSION_DOT.movingRingElements(index, position, space, followOrder, needOrder, seconds, slotHotkeys, parentOf, rowLayout)) do
                elements[#elements + 1] = element
            end
        end
    end
    if #elements == 0 then
        clearCanvas(motion)
        return elements
    end
    for _, element in ipairs(elements) do
        if element.frame == nil then
            element.frame = SESSION_DOT.UNDRAWN_FRAME
        end
    end
    updateElements(motion, previous, elements)
    return elements
end

-- Return the window behind a window ring's key, or nil when it's gone or out of reach.
function WINDOW_DOT.windowOf(key)
    if sessionRecord.reading == nil then
        return nil
    end
    local windowId = sessionRecord.reading.windows[key]
    if windowId == nil then
        return nil
    end
    return rememberedWindows.find(windowId)
end

-- Return the ring keys of the last read's session windows that are minimized, each mapped to true.
function WINDOW_DOT.minimizedKeys()
    local minimized = {}
    if not isEnabled('window_marks') then
        return minimized
    elseif sessionRecord.reading == nil then
        return minimized
    end
    for key in pairs(sessionRecord.reading.windows) do
        if WINDOW_DOT.isKey(key) then
            local window = WINDOW_DOT.windowOf(key)
            if window == nil then
                -- Leave a window out of reach unmarked rather than guess.
            elseif window:isMinimized() then
                minimized[key] = true
            end
        end
    end
    return minimized
end

-- Report whether the window behind `key` belongs to `front`, the frontmost app.
function WINDOW_DOT.belongsTo(
    key,
    front
)
    local window = WINDOW_DOT.windowOf(key)
    if window == nil then
        return false
    end
    local application = window:application()
    if application == nil then
        return false
    end
    return application:pid() == front:pid()
end

-- Return the row positions of the rings Fn+Left/Right steps through on `rowSpace`: the front app's unminimized windows on that desktop, which Cmd+` cycles.
-- Return none on a full-screen Space, where the keys switch Spaces instead, or when fewer than two rings would join, since a lone ring has nowhere to cycle to.
function WINDOW_DOT.cyclePositions(
    spaces,
    rowSpace
)
    if not isEnabled('window_marks') then
        return {}
    elseif spaceTypes.of(rowSpace) ~= 'user' then
        return {}
    end
    local front = hs.application.frontmostApplication()
    if front == nil then
        return {}
    end
    local positions = {}
    for position, key in ipairs(spaces) do
        if not WINDOW_DOT.isKey(key) then
            -- Skip a full-screen Space's ring.
        elseif sessionRecord.minimized[key] then
            -- Skip a minimized window, which Cmd+` passes over.
        elseif WINDOW_DOT.spaceOf(key) ~= rowSpace then
            -- Skip a window on another desktop.
        elseif WINDOW_DOT.belongsTo(key, front) then
            positions[#positions + 1] = position
        end
    end
    if #positions < 2 then
        return {}
    end
    return positions
end

-- Shrink a minimized window's ring `elements`, drawn around `center`, into the bottom of its slot, the way a window drops into the Dock; leave any other ring as is.
-- Scale the elements rather than redraw them smaller, so every state's animation shrinks with them.
function WINDOW_DOT.sinkIfMinimized(
    elements,
    key,
    center
)
    if not sessionRecord.minimized[key] then
        return elements
    end
    local scale = WINDOW_DOT.MINIMIZED_SCALE
    local sunkY = center.y + DOT_SIZE / 2 * (1 - scale)
    local matrix = hs.canvas.matrix.translate(center.x, sunkY):scale(scale):translate(-center.x, -center.y)
    for _, element in ipairs(elements) do
        element.transformation = matrix
    end
    return elements
end

-- Return a pip under each ring at `positions` joined by a rail, so the rings Fn+Left/Right cycles through read as one loop; nothing in a column, which has no room beneath its rings.
function WINDOW_DOT.railElements(
    positions,
    parentOf,
    rowLayout
)
    if #positions == 0 then
        return {}
    elseif isEnabled('vertical_dots') then
        return {}
    end
    local pips = {}
    for _, position in ipairs(positions) do
        local center = sessionLineage.center(position, parentOf, rowLayout)
        pips[#pips + 1] = { x = center.x, y = center.y + DOT_SIZE / 2 + WINDOW_DOT.PIP_GAP + WINDOW_DOT.PIP_RADIUS }
    end
    local elements = { line(pips, WINDOW_DOT.RAIL_COLOR, WINDOW_DOT.RAIL_WIDTH) }
    for _, pip in ipairs(pips) do
        elements[#elements + 1] = disc(pip, WINDOW_DOT.PIP_RADIUS, WINDOW_DOT.PIP_COLOR)
    end
    return elements
end

-- Name the group a ring in the row belongs to, which a divider sets apart from its neighbors.
function WINDOW_DOT.groupOf(key)
    if not WINDOW_DOT.isKey(key) then
        return 'space'
    elseif sessionRecord.minimized[key] then
        return 'minimized'
    end
    return 'window'
end

-- Return the slot of each ring in the row's `spaces` that ends its group, which a divider follows; none for a row of one group.
-- End a group at each of `screenSlots` too, where another screen's rings start, even when both sides hold the same kind of ring.
function WINDOW_DOT.dividerSlots(
    spaces,
    screenSlots
)
    local startsScreen = {}
    for _, screenSlot in ipairs(screenSlots) do
        startsScreen[screenSlot.slot] = true
    end
    local slots = {}
    for _, screenSlot in ipairs(screenSlots) do
        if screenSlot.slot == 1 then
            -- Split the home triangle from the first other screen's rings when this screen has none of its own.
            slots[#slots + 1] = 1
        end
    end
    for position = 1, #spaces - 1 do
        -- Count the home triangle as slot 1.
        local slot = position + 1
        if startsScreen[slot] then
            slots[#slots + 1] = slot
        elseif WINDOW_DOT.groupOf(spaces[position]) ~= WINDOW_DOT.groupOf(spaces[position + 1]) then
            slots[#slots + 1] = slot
        end
    end
    return slots
end

-- Return the screen slot in `rowLayout` whose icon follows `slot`, or nil when another kind of gap or none does.
function WINDOW_DOT.screenSlotAfter(
    slot,
    rowLayout
)
    for _, screenSlot in ipairs(rowLayout.screenSlots) do
        if screenSlot.slot == slot then
            return screenSlot
        end
    end
    return nil
end

-- Return the center of the icon slot that opens at `screenSlot`, the whole slot just before the first ring of the screen it names.
function WINDOW_DOT.screenIconCenter(
    screenSlot,
    rowLayout
)
    local after = pageDotCenter(screenSlot.slot + 1, rowLayout)
    if isEnabled('vertical_dots') then
        return { x = after.x, y = after.y - WINDOW_DOT.SCREEN_EXTRA_GAP }
    end
    return { x = after.x - WINDOW_DOT.SCREEN_EXTRA_GAP, y = after.y }
end

-- Return a laptop or a monitor outline at each of `rowLayout.screenSlots`, naming the screen whose rings follow it.
function WINDOW_DOT.screenIconElements(rowLayout)
    local elements = {}
    local color = WINDOW_DOT.DIVIDER_COLOR
    local stroke = WINDOW_DOT.SCREEN_ICON_STROKE
    for _, screenSlot in ipairs(rowLayout.screenSlots) do
        local center = WINDOW_DOT.screenIconCenter(screenSlot, rowLayout)
        local display
        if screenSlot.builtIn then
            -- Sit a laptop's lid on a base wider than it, the outline a laptop reads as at a glance.
            display = { x = center.x - 10, y = center.y - 9, w = 20, h = 13 }
            elements[#elements + 1] = line({ { x = center.x - 14, y = center.y + 6 }, { x = center.x + 14, y = center.y + 6 } }, color, stroke + 1)
        else
            -- Stand a monitor on a short neck and foot, the outline a desktop display reads as at a glance.
            display = { x = center.x - 12, y = center.y - 10, w = 24, h = 15 }
            elements[#elements + 1] = line({ { x = center.x, y = center.y + 5 }, { x = center.x, y = center.y + 9 } }, color, stroke)
            elements[#elements + 1] = line({ { x = center.x - 6, y = center.y + 9 }, { x = center.x + 6, y = center.y + 9 } }, color, stroke)
        end
        elements[#elements + 1] = {
            type = 'rectangle',
            action = 'stroke',
            strokeColor = color,
            strokeWidth = stroke,
            roundedRectRadii = { xRadius = 2, yRadius = 2 },
            frame = display,
        }
    end
    return elements
end

-- Return a rule in the middle of each divider's gap in the row `rowLayout` places, its `dropped` slots hung lower.
-- Run a row's rule as deep as the slots on both sides of it, the same depth their focus frames reach, less the inset at each end, so it splits the groups top to bottom.
function WINDOW_DOT.dividerElements(
    dropped,
    rowLayout
)
    local elements = {}
    for _, slot in ipairs(rowLayout.dividerSlots) do
        local before = pageDotCenter(slot, rowLayout)
        local after = pageDotCenter(slot + 1, rowLayout)
        local screenSlot = WINDOW_DOT.screenSlotAfter(slot, rowLayout)
        if screenSlot ~= nil then
            -- Hold the rule between the last ring and the screen's icon, which takes the slot before the screen's first ring.
            after = WINDOW_DOT.screenIconCenter(screenSlot, rowLayout)
        end
        local middle = { x = (before.x + after.x) / 2, y = (before.y + after.y) / 2 }
        local reach = DOT_SIZE / 2 - WINDOW_DOT.DIVIDER_INSET
        local points
        if isEnabled('vertical_dots') then
            points = { { x = middle.x - reach, y = middle.y }, { x = middle.x + reach, y = middle.y } }
        else
            local top = BAND.shadeFrame(1, rowLayout).y
            local depth = math.min(BAND.slotHeight(dropped, slot, rowLayout), BAND.slotHeight(dropped, slot + 1, rowLayout))
            points = { { x = middle.x, y = top + WINDOW_DOT.DIVIDER_INSET }, { x = middle.x, y = top + depth - WINDOW_DOT.DIVIDER_INSET } }
        end
        elements[#elements + 1] = line(points, WINDOW_DOT.DIVIDER_COLOR, WINDOW_DOT.DIVIDER_WIDTH)
    end
    return elements
end

-- Draw the home triangle, then one ring per Space in `spaces` showing its session's state, marking the ring at `index` and badging each ranked in `followOrder`.
-- Leave each slot in `moving` empty for the motion canvas to draw.
-- Label each slot with its key in `slotHotkeys`, counting the home triangle as slot 1.
-- Drop each fork in `parentOf` and bracket it to its parent.
local function layoutSessionDots(
    dots,
    index,
    spaces,
    followOrder,
    needOrder,
    pillVisible,
    seconds,
    moving,
    slotHotkeys,
    parentOf,
    rowLayout,
    cyclePositions
)
    local growth = sessionLineage.growth(parentOf)
    local dropped = sessionLineage.droppedSlots(parentOf)
    -- Count the home triangle too.
    local elements = { pageDotsPill(pillVisible) }
    appendDotsBand(elements, #spaces + 1, dropped, rowLayout)
    appendDotsBottomEdge(elements, pillVisible, #spaces + 1, dropped, rowLayout)
    appendDotsOutline(elements, pillVisible, #spaces + 1, growth, dropped, rowLayout)
    for _, element in ipairs(sessionLineage.elements(parentOf, rowLayout)) do
        elements[#elements + 1] = element
    end
    for _, element in ipairs(WINDOW_DOT.dividerElements(dropped, rowLayout)) do
        elements[#elements + 1] = element
    end
    for _, element in ipairs(WINDOW_DOT.screenIconElements(rowLayout)) do
        elements[#elements + 1] = element
    end
    for _, element in ipairs(WINDOW_DOT.railElements(cyclePositions, parentOf, rowLayout)) do
        elements[#elements + 1] = element
    end
    local home = homeElements(pageDotCenter(1, rowLayout))
    -- Mark the home triangle while you're on the home Space, which sits before the first ring.
    if index == 0 then
        addFocusMarker(home, pageDotCenter(1, rowLayout))
    end
    for _, element in ipairs(home) do
        elements[#elements + 1] = element
    end
    appendHotkey(elements, 1, pageDotCenter(1, rowLayout), slotHotkeys)
    for position, space in ipairs(spaces) do
        local center = sessionLineage.center(position, parentOf, rowLayout)
        local moves = moving[position + 1] == true
        -- Hold a busy dot's track, focus mark and digit here even while it moves, since only its arc changes and the arc never crosses the digit.
        local busyMoves = moves and sessionStateOf(space) == 'busy'
        if not moves then
            for _, element in ipairs(sessionDotElements(index, position, space, seconds, false, slotHotkeys, parentOf, rowLayout)) do
                elements[#elements + 1] = element
            end
        elseif busyMoves then
            local track = WINDOW_DOT.sinkIfMinimized({ busyTrackElement(center) }, space, center)
            if position == index then
                addFocusMarker(track, center)
            end
            for _, element in ipairs(track) do
                elements[#elements + 1] = element
            end
        end
        if followOrder[space] == nil then
            -- Leave an unranked dot unbadged.
        elseif moves then
            -- Leave a moving dot's badge to the motion canvas, which draws it over the ring.
        else
            for _, element in ipairs(followOrderElements(center, followOrder[space])) do
                elements[#elements + 1] = element
            end
        end
        if needOrder.ranks[space] == nil then
            -- Leave a dot not waiting on you unbadged.
        elseif moves then
            -- Leave a moving dot's need badge to the motion canvas, which draws it over the ring.
        else
            for _, element in ipairs(SESSION_DOT.needBadgeElements(center, needOrder.ranks[space], needOrder.count)) do
                elements[#elements + 1] = element
            end
        end
        local ageText = stateAgeLabelOf(space, seconds)
        local ageY = center.y + DOT_SIZE / 2 + BAND.focusStripHeight()
        if rowLayout.agesAbove then
            -- Hold a dropped fork's age on the row's line, so every age above the row reads as one line.
            ageY = pageDotCenter(position + 1, rowLayout).y - DOT_SIZE / 2 - STATE_AGE.TEXT_HEIGHT
        end
        if ageText ~= nil then
            -- Widen the text to the dot's whole slot, so an age wider than the dot still fits on one line.
            elements[#elements + 1] = {
                type = 'text',
                text = ageText,
                textColor = STATE_AGE.COLOR,
                textFont = STATE_AGE.FONT,
                textSize = STATE_AGE.TEXT_SIZE,
                textAlignment = 'center',
                frame = {
                    x = center.x - (DOT_SIZE + DOT_GAP) / 2,
                    y = ageY,
                    w = DOT_SIZE + DOT_GAP,
                    h = STATE_AGE.TEXT_HEIGHT,
                },
            }
        end
        if not moves then
            appendHotkey(elements, position + 1, center, slotHotkeys)
        elseif busyMoves then
            appendHotkey(elements, position + 1, center, slotHotkeys)
        end
    end
    dots:replaceElements(elements)
end

-- Return a key that changes whenever a session row's still frame would, so an unchanged row skips its redraw.
local function sessionDotsKey(
    index,
    spaces,
    followOrder,
    needOrder,
    pillVisible,
    moving,
    seconds,
    parentOf,
    rowLayout,
    cyclePositions
)
    local parts = {
        index,
        'cycle=' .. table.concat(cyclePositions, ','),
        'need=' .. needOrder.count,
        tostring(pillVisible),
        tostring(rowLayout.agesAbove),
        styleOf('decision_style'),
        styleOf('pending_style'),
        styleOf('focus_marker'),
        styleOf('lineage_style'),
        styleOf('ready_fade'),
        tostring(isEnabled('vertical_dots')),
        tostring(isEnabled('hotkey_caret')),
    }
    for position, space in ipairs(spaces) do
        -- Lead with the ring's key, so a window ring swapping places with a Space ring of the same state still moves the divider.
        parts[#parts + 1] = table.concat({
            tostring(space),
            sessionStateOf(space),
            tostring(followOrder[space]),
            tostring(needOrder.ranks[space]),
            tostring(moving[position + 1] == true),
            readyAlphaOf(space),
            tostring(stateAgeLabelOf(space, seconds)),
            tostring(parentOf[position]),
            tostring(sessionRecord.minimized[space] == true),
        }, ':')
    end
    return table.concat(parts, ' ')
end

-- Return whether the Core Animation helper draws the ring keyed `space` in `pair`'s row: a ring that loops, once the helper shows the row.
function SESSION_DOT.helperDraws(
    pair,
    space
)
    if not pair.helperShows then
        return false
    end
    return showSpacePosition.loopSecondsOf(sessionStateOf(space)) ~= nil
end

-- Return the slots in `moving` whose ring the motion canvas draws, leaving out the helper's.
function SESSION_DOT.canvasSlots(
    pair,
    moving
)
    local slots = {}
    for position, space in ipairs(pair.sessionSpaces) do
        if not moving[position + 1] then
            -- Skip a still dot, which the still row draws.
        elseif not SESSION_DOT.helperDraws(pair, space) then
            slots[position + 1] = true
        end
    end
    return slots
end

-- Redraw a pair's still row only when its key changed, then its moving rings, from what its last placement recorded.
local function drawSessionDots(
    pair,
    pillVisible,
    seconds
)
    local moving = movingSlots(pair.sessionSpaces, seconds)
    -- Rank at each draw rather than at placement, since a ready that settles after placement redraws without placing the row again.
    local needOrder = SESSION_DOT.needOrderOf(pair.sessionSpaces)
    local key = sessionDotsKey(pair.sessionIndex, pair.sessionSpaces, pair.followOrder, needOrder, pillVisible, moving, seconds, pair.sessionParentOf, pair.rowLayout, pair.cyclePositions)
    if pair.sessionKey ~= key then
        layoutSessionDots(
            pair.dots,
            pair.sessionIndex,
            pair.sessionSpaces,
            pair.followOrder,
            needOrder,
            pillVisible,
            seconds,
            moving,
            pair.slotHotkeys,
            pair.sessionParentOf,
            pair.rowLayout,
            pair.cyclePositions
        )
        pair.sessionKey = key
    end
    pair.motionElements = layoutSessionDotsMotion(
        pair.dotsMotion,
        pair.motionElements,
        pair.sessionIndex,
        pair.sessionSpaces,
        pair.followOrder,
        needOrder,
        seconds,
        SESSION_DOT.canvasSlots(pair, moving),
        pair.slotHotkeys,
        pair.sessionParentOf,
        pair.rowLayout
    )
end

-- Return each looping ring in `pair`'s row with its loop's seconds and its elements at every frame, sampled from the loop's start.
function SESSION_DOT.loopingRings(pair)
    local needOrder = SESSION_DOT.needOrderOf(pair.sessionSpaces)
    local rings = {}
    for position, space in ipairs(pair.sessionSpaces) do
        local loopSeconds = showSpacePosition.loopSecondsOf(sessionStateOf(space))
        if loopSeconds ~= nil then
            local frameCount = math.max(1, math.floor(loopSeconds * SESSION_DOT.FRAMES_PER_SECOND + 0.5))
            local frames = {}
            for frame = 1, frameCount do
                local seconds = (frame - 1) * loopSeconds / frameCount
                frames[frame] = SESSION_DOT.movingRingElements(
                    pair.sessionIndex,
                    position,
                    space,
                    pair.followOrder,
                    needOrder,
                    seconds,
                    pair.slotHotkeys,
                    pair.sessionParentOf,
                    pair.rowLayout
                )
            end
            rings[#rings + 1] = {
                -- Play each frame for exactly one tick, so rings with different loops change frames together rather than waking WindowServer apart.
                loopSeconds = frameCount / SESSION_DOT.FRAMES_PER_SECOND,
                frames = frames,
            }
        end
    end
    return rings
end

local function readFile(filePath)
    local file = io.open(filePath, 'r')
    if file == nil then
        return nil
    end
    local contents = file:read('a')
    file:close()
    return contents
end

-- Return the Spaces holding a session's recorded window and that window's id; no Spaces once the window is gone, so a crashed session can't leave a stuck dot.
local function sessionSpaces(sessionId)
    local record = readFile(SESSION_STATE_DIR .. sessionId .. '.window')
    if record == nil then
        return {}
    end
    local windowId = tonumber(record:match('^%d+'))
    if windowId == nil then
        return {}
    end
    return hs.spaces.windowSpaces(windowId) or {}, windowId
end

-- Return the ring keys of a session's recorded window, each mapped to the Space it sits on, and that window's id: a full-screen Space keys by itself, a desktop by the window.
function WINDOW_DOT.sessionKeys(sessionId)
    local spaces, windowId = sessionSpaces(sessionId)
    local keys = {}
    for _, space in ipairs(spaces) do
        if spaceTypes.of(space) == 'fullscreen' then
            keys[space] = space
        else
            keys[WINDOW_DOT.keyOf(windowId)] = space
        end
    end
    return keys, windowId
end

-- Return each forked session's ring keys mapped to a ring key of the session it forked from, from the parent ids `announce_window_state.py` records.
-- Leave out a fork whose parent's window is gone, so a closed parent drops the bracket rather than pointing at nothing.
function sessionLineage.read()
    local parents = {}
    if hs.fs.attributes(SESSION_STATE_DIR) == nil then
        return parents
    end
    for fileName in hs.fs.dir(SESSION_STATE_DIR) do
        local sessionId = fileName:match('^(.+)%.parent$')
        local parentId = nil
        if sessionId ~= nil then
            parentId = (readFile(SESSION_STATE_DIR .. fileName) or ''):match('^[%w-]+')
        end
        if parentId ~= nil then
            -- Parenthesize to pass only the keys: sessionKeys also returns the window id, which next would take as the key to resume after.
            local parentKey = next((WINDOW_DOT.sessionKeys(parentId)))
            if parentKey ~= nil then
                for key in pairs(WINDOW_DOT.sessionKeys(sessionId)) do
                    parents[key] = parentKey
                end
            end
        end
    end
    return parents
end

-- Return each ring key's most urgent session state, from the state words the hooks record, the window of the session it came from, when that state was recorded and the Space the key's window sits on.
local function readSessionStates()
    local states = {}
    local windows = {}
    local changedAt = {}
    local spaceOf = {}
    local ids = {}
    if hs.fs.attributes(SESSION_STATE_DIR) == nil then
        return states, windows, changedAt, spaceOf, ids
    end
    for fileName in hs.fs.dir(SESSION_STATE_DIR) do
        local sessionId = fileName:match('^(.+)%.state$')
        local state = nil
        if sessionId ~= nil then
            state = (readFile(SESSION_STATE_DIR .. fileName) or ''):match('%a+')
        end
        if SESSION_DOT.STATE_URGENCY[state] ~= nil then
            local keys, windowId = WINDOW_DOT.sessionKeys(sessionId)
            for space, windowSpace in pairs(keys) do
                spaceOf[space] = windowSpace
                if states[space] == nil then
                    states[space] = state
                    windows[space] = windowId
                    changedAt[space] = hs.fs.attributes(SESSION_STATE_DIR .. fileName, 'modification')
                    ids[space] = sessionId
                elseif SESSION_DOT.STATE_URGENCY[state] > SESSION_DOT.STATE_URGENCY[states[space]] then
                    states[space] = state
                    windows[space] = windowId
                    changedAt[space] = hs.fs.attributes(SESSION_STATE_DIR .. fileName, 'modification')
                    ids[space] = sessionId
                end
            end
        end
    end
    return states, windows, changedAt, spaceOf, ids
end

-- Return where your idle stretch stands: 'waiting' until it's long enough to follow, 'armed' once it is, 'spent' after a follow in it.
local function followPhase(now)
    local idle = hs.host.idleTime()
    if idle < numberOf('follow_idle_seconds') then
        return 'waiting'
    elseif lastFollowAt == nil then
        return 'armed'
    elseif now - lastFollowAt < idle then
        -- Spend the stretch once a follow ran since your last input.
        return 'spent'
    end
    return 'armed'
end

-- Return whether follow_ready should switch you to `space`, which just turned ready.
local function shouldFollow(space, now)
    if not isEnabled('follow_ready') then
        return false
    elseif WINDOW_DOT.spaceOf(space) == hs.spaces.focusedSpace() then
        return false
    elseif followPhase(now) ~= 'armed' then
        return false
    end
    return true
end

-- Return the ring key of the session `key`'s lineage starts from, following parents up past every fork of a fork.
function sessionLineage.rootOf(key)
    local root = key
    local seen = {}
    while sessionRecord.parents[root] ~= nil do
        if seen[root] then
            -- Stop on a cycle, which stale parent files could leave.
            break
        end
        seen[root] = true
        root = sessionRecord.parents[root]
    end
    return root
end

-- Return the ring keys of every session in `key`'s lineage: the session it started from and all its forks, `key` included.
function sessionLineage.familyOf(key)
    local root = sessionLineage.rootOf(key)
    local family = { root }
    for member in pairs(sessionRecord.parents) do
        if member == root then
            -- Skip the root, already listed, which only a cycle puts among the forks.
        elseif sessionLineage.rootOf(member) == root then
            family[#family + 1] = member
        end
    end
    return family
end

-- Bring forward the window of every other session in `key`'s lineage on `window`'s Space, unminimizing any that are minimized, then focus `window` so it lands on top.
-- Leave a relative on another Space alone, since focusing it would switch Spaces away from `window`.
function WINDOW_DOT.raiseLineage(
    key,
    window
)
    local windowSpace = WINDOW_DOT.spaceOf(key)
    for _, member in ipairs(sessionLineage.familyOf(key)) do
        local memberWindow = nil
        if sessionRecord.windows[member] ~= nil then
            memberWindow = rememberedWindows.find(sessionRecord.windows[member])
        end
        if member == key then
            -- Skip the clicked session, focused last so it lands on top.
        elseif memberWindow == nil then
            -- Skip a relative whose window is gone or out of reach.
        elseif WINDOW_DOT.spaceOf(member) ~= windowSpace then
            -- Skip a relative on another Space.
        else
            if memberWindow:isMinimized() then
                memberWindow:unminimize()
            end
            memberWindow:focus()
        end
    end
    window:focus()
end

-- Switch to `space`, a Space or a window ring's key, by focusing its session's window, falling back to the Space it stands for when it has no session or that window isn't reachable from here.
-- Raise the rest of that session's lineage with it when `withLineage`.
local function focusSpace(
    space,
    windowId,
    withLineage
)
    local window = nil
    if windowId ~= nil then
        window = rememberedWindows.find(windowId)
    end
    local fallback = WINDOW_DOT.spaceOf(space)
    if window == nil then
        if fallback ~= nil then
            hs.spaces.gotoSpace(fallback)
        end
    elseif withLineage then
        WINDOW_DOT.raiseLineage(space, window)
    else
        window:focus()
    end
end

local function followTo(space, windowId, now)
    lastFollowAt = now
    focusSpace(space, windowId, false)
end

-- Follow the newest session that turned ready while you were busy, once you've been idle long enough to arm.
local function followMissedReady()
    local now = hs.timer.secondsSinceEpoch()
    if followPhase(now) ~= 'armed' then
        return
    end
    local newest = nil
    for space, readyAt in pairs(sessionRecord.missedReadyAt) do
        if newest == nil or readyAt > sessionRecord.missedReadyAt[newest] then
            newest = space
        end
    end
    if newest ~= nil then
        sessionRecord.missedReadyAt[newest] = nil
        followTo(newest, sessionRecord.windows[newest], now)
    end
end

local function stopCatchUp()
    if catchUpTimer then
        catchUpTimer:stop()
        catchUpTimer = nil
    end
end

-- Watch for arming once a second while a missed ready waits, and only then.
local function updateCatchUpTimer()
    if not isEnabled('follow_ready') then
        stopCatchUp()
    elseif next(sessionRecord.missedReadyAt) == nil then
        stopCatchUp()
    elseif catchUpTimer == nil then
        catchUpTimer = hs.timer.doEvery(1, function()
            followMissedReady()
            updateCatchUpTimer()
        end)
    end
end

-- Return what a Space shows while its ready settles: a turn's orbit keeps spinning, anything else waits as pending.
local function heldReadyState(space)
    if sessionRecord.states == nil then
        return 'pending'
    elseif sessionRecord.states[space] == 'busy' then
        return 'busy'
    elseif sessionRecord.states[space] == 'decision' then
        return 'busy'
    end
    return 'pending'
end

-- Hold back a ready not yet settled, so a stop a Stop hook blocks never draws a check, pings or follows.
local function settleReadyStates(
    states,
    changedAt,
    now
)
    for space, state in pairs(states) do
        if state ~= 'ready' then
            sessionRecord.readySince[space] = nil
        elseif sessionRecord.readySince[space] == nil and sessionRecord.states == nil then
            -- Start the clock at the state file's write, so an old check skips its ping but a fresh one still waits.
            -- Round the whole-second write time up; count a file gone mid-read as fresh.
            if changedAt[space] == nil then
                sessionRecord.readySince[space] = now
            else
                sessionRecord.readySince[space] = changedAt[space] + 1
            end
            if now - sessionRecord.readySince[space] < SESSION_DOT.READY_SETTLE_SECONDS then
                states[space] = heldReadyState(space)
            end
        elseif sessionRecord.readySince[space] == nil then
            sessionRecord.readySince[space] = now
            states[space] = heldReadyState(space)
        elseif now - sessionRecord.readySince[space] < SESSION_DOT.READY_SETTLE_SECONDS then
            states[space] = heldReadyState(space)
        end
    end
    -- Forget the Spaces whose session went away.
    for space in pairs(sessionRecord.readySince) do
        if states[space] == nil then
            sessionRecord.readySince[space] = nil
        end
    end
end

-- Redraw when the soonest held-back ready settles or a fresh green ring goes stale and starts fading, since no state file write marks either moment.
local function scheduleReadyRedraw(now)
    if readyRedrawTimer then
        readyRedrawTimer:stop()
        readyRedrawTimer = nil
    end
    local soonest = nil
    for _, since in pairs(sessionRecord.readySince) do
        for _, delay in ipairs({ SESSION_DOT.READY_SETTLE_SECONDS, SESSION_DOT.READY_FRESH_SECONDS }) do
            local remaining = since + delay - now
            if remaining <= 0 then
                -- Skip a moment already passed.
            elseif soonest == nil then
                soonest = remaining
            elseif remaining < soonest then
                soonest = remaining
            end
        end
    end
    if soonest ~= nil then
        readyRedrawTimer = hs.timer.doAfter(soonest, function()
            readyRedrawTimer = nil
            redrawSessionDots()
        end)
    end
end

-- Re-read every session's state, starting a ping on each Space that just turned ready and following it there when you're away, or once you are.
local function refreshSessionStates()
    local states, windows, changedAt, spaceOf, ids = readSessionStates()
    local rawStates = {}
    for space, state in pairs(states) do
        rawStates[space] = state
    end
    sessionRecord.reading = { states = rawStates, windows = windows, changedAt = changedAt, spaceOf = spaceOf }
    local now = hs.timer.secondsSinceEpoch()
    settleReadyStates(states, changedAt, now)
    if sessionRecord.states ~= nil then
        for space, state in pairs(states) do
            if state == 'ready' and sessionRecord.states[space] ~= 'ready' then
                sessionRecord.pingStartedAt[space] = now
                if shouldFollow(space, now) then
                    followTo(space, windows[space], now)
                elseif WINDOW_DOT.spaceOf(space) ~= hs.spaces.focusedSpace() then
                    sessionRecord.missedReadyAt[space] = now
                end
            end
        end
    end
    -- Forget a missed ready once its session moves on.
    for space in pairs(sessionRecord.missedReadyAt) do
        if states[space] ~= 'ready' then
            sessionRecord.missedReadyAt[space] = nil
        end
    end
    -- Start a Space's state clock when its drawn state changes; start the first read's at the state file's write, the best guess a reload has.
    for space, state in pairs(states) do
        if sessionRecord.states == nil then
            sessionRecord.stateSince[space] = changedAt[space] or now
        elseif sessionRecord.states[space] == state then
            -- Keep the clock of a state that held.
        elseif state == 'ready' then
            -- Count a ready from when it was first read, not from when it settled.
            sessionRecord.stateSince[space] = sessionRecord.readySince[space]
        else
            sessionRecord.stateSince[space] = now
        end
    end
    -- Forget the Spaces whose session went away.
    for space in pairs(sessionRecord.stateSince) do
        if states[space] == nil then
            sessionRecord.stateSince[space] = nil
        end
    end
    sessionRecord.states = states
    sessionRecord.windows = windows
    sessionRecord.ids = ids
    sessionRecord.parents = sessionLineage.read()
    updateCatchUpTimer()
    scheduleReadyRedraw(now)
end

local function setEdgeBarVisible(bar, visible)
    if visible and not bar:isShowing() then
        bar:show()
    elseif not visible and bar:isShowing() then
        bar:hide()
    end
end

-- Return whether the Space at `index` opens a run of full-screen Spaces, so swiping left from it leaves them.
local function startsFullScreenRun(spaces, index)
    if index == 1 then
        return false
    elseif spaceTypes.of(spaces[index]) ~= 'fullscreen' then
        return false
    elseif spaceTypes.of(spaces[index - 1]) == 'fullscreen' then
        return false
    end
    return true
end

-- Return whether the focused Space gets a right bar, which marks the last Space, where a swipe right goes no further; desktops stay clear so bars mark only the full-screen apps.
local function showsRightBar(focused, index, count)
    if spaceTypes.of(focused) ~= 'fullscreen' then
        return false
    elseif index ~= count then
        return false
    end
    return true
end

-- Return whether the focused Space gets a bottom band; desktops stay clear, the same as for the right bar.
local function showsBottomBar(focused)
    if not isEnabled('bottom_bar') then
        return false
    elseif spaceTypes.of(focused) ~= 'fullscreen' then
        return false
    end
    return true
end

-- Return whether the focused Space gets a top band; desktops stay clear, the same as for the right bar.
local function showsTopBar(focused)
    if not isEnabled('top_bar') then
        return false
    elseif spaceTypes.of(focused) ~= 'fullscreen' then
        return false
    end
    return true
end

-- Return whether the focused Space gets the swipe hint, which marks a desktop with a Space beyond it; full-screen Spaces have their dots for that.
local function showsSwipeHint(focused, index, count)
    if not isEnabled('swipe_hint') then
        return false
    elseif spaceTypes.of(focused) == 'fullscreen' then
        return false
    elseif index == count then
        return false
    end
    return true
end

-- Return whether the focused Space gets the dots; desktops stay clear, the same as for the right bar, unless desktop_dots is on.
local function showsPageDots(focused)
    if not isEnabled('page_dots') then
        return false
    elseif spaceTypes.of(focused) == 'fullscreen' then
        return true
    elseif isEnabled('desktop_dots') then
        return true
    end
    return false
end

-- Return whether the focused Space gets the countdown, which rides along with the dots.
local function showsCountdown(focused)
    if not isEnabled('follow_countdown') then
        return false
    elseif not isEnabled('follow_ready') then
        return false
    end
    return showsPageDots(focused)
end

-- Return whether the focused Space gets the focus arrow, which rides along with a row of dots.
-- Leave a column without one, since its focus marker already points at the dot.
function BAND.showsFocusArrow(focused)
    if not isEnabled('focus_arrow') then
        return false
    elseif isEnabled('vertical_dots') then
        return false
    end
    return showsPageDots(focused)
end

-- Return the color a pair paints: its own from the cycle, or the shared one while cycle_colors is off.
local function edgeBarColor(cycleColor)
    if isEnabled('cycle_colors') then
        return cycleColor
    end
    return EDGE_BAR.UNIFORM_COLOR
end

-- Count the ids nextHelperId has handed out.
SESSION_DOT.helperIdsUsed = 0

function SESSION_DOT.nextHelperId()
    SESSION_DOT.helperIdsUsed = SESSION_DOT.helperIdsUsed + 1
    return SESSION_DOT.helperIdsUsed
end

-- Take `pair`'s rings off the helper, for its canvas to draw again.
function SESSION_DOT.leaveHelper(pair)
    pair.helperShows = false
    pair.helperKey = nil
    if SESSION_DOT.helper ~= nil then
        SESSION_DOT.helper:remove(pair.helperId)
    end
end

local function deleteEdgeBarPair(pair)
    SESSION_DOT.leaveHelper(pair)
    pair.left:delete()
    pair.right:delete()
    pair.top:delete()
    pair.bottom:delete()
    pair.swipeHint:delete()
    if not showSpacePosition.pageDotsCreated then
        return
    end
    pair.dots:delete()
    pair.dotsMotion:delete()
    pair.dotsHover:delete()
    pair.objectiveBubble:delete()
    pair.countdown:delete()
    pair.focusArrow:delete()
end

-- Return a `color` frame around the dot at `slot` on `canvas` drawn at `scale`, running down the band's tab when `slot` is among the `dropped` slots, or down the whole lowered band.
local function canvasDotFrameElement(
    canvas,
    slot,
    color,
    scale,
    dropped,
    rowLayout
)
    local size = canvas:frame()
    local band = BAND.shadeFrame(1, rowLayout)
    local rowHeight = BAND.slotHeight(dropped, slot, rowLayout)
    local element = dotFrameElement(pageDotCenter(slot, rowLayout), color, band.y, rowHeight)
    -- Trim an end slot's frame to the canvas, so the stroke stays inside the clickable row like a CSS border; the stroke straddles its line, so inset by half of it.
    local inset = DOT_FRAME.WIDTH / 2
    local left = math.max(element.frame.x, inset)
    local top = math.max(element.frame.y, inset)
    local right = math.min(element.frame.x + element.frame.w, size.w / scale - inset)
    local bottom = math.min(element.frame.y + element.frame.h, size.h / scale - inset)
    element.frame = { x = left, y = top, w = right - left, h = bottom - top }
    return element
end

-- Frame the dots at `focusSlot` and `hoverSlot` on the hover canvas drawn at `scale`, its `dropped` slots hung lower, skipping each one that's nil.
local function layoutHoverFrame(
    hover,
    hoverSlot,
    focusSlot,
    scale,
    dropped,
    rowLayout
)
    local elements = {}
    if focusSlot ~= nil then
        elements[#elements + 1] = canvasDotFrameElement(hover, focusSlot, DOT_FRAME.FOCUS_COLOR, scale, dropped, rowLayout)
    end
    -- Draw the hover frame last, so it lands on top while the pointer sits on the focused dot.
    if hoverSlot ~= nil then
        elements[#elements + 1] = canvasDotFrameElement(hover, hoverSlot, DOT_FRAME.HOVER_COLOR, scale, dropped, rowLayout)
    end
    if #elements == 0 then
        clearCanvas(hover)
    else
        hover:replaceElements(elements)
    end
end

-- Drop the pairs of Spaces that no longer exist.
local function pruneEdgeBars()
    pinCanvasesToSpaces.pruneClosedSpaces(edgeBarsBySpace, deleteEdgeBarPair)
end

-- Return the ring keys of a screen's own `screenSpaces`, in row order: each session in an ordinary window on one of them, oldest window first, then each Space.
local function sessionRingKeys(screenSpaces)
    local spaces = {}
    if sessionRecord.reading ~= nil then
        local onScreen = {}
        for _, space in ipairs(screenSpaces) do
            onScreen[space] = true
        end
        for key, space in pairs(sessionRecord.reading.spaceOf) do
            if not WINDOW_DOT.isKey(key) then
                -- Skip a full-screen Space, which gets its ring below.
            elseif onScreen[space] then
                spaces[#spaces + 1] = key
            end
        end
        -- Group the minimized windows after the rest, so a minimize or restore shifts its ring across the divider between them.
        -- Order each group by window id, which grows with each new window, so a ring keeps its place as others come and go.
        table.sort(spaces, function(a, b)
            local aMinimized = sessionRecord.minimized[a] == true
            local bMinimized = sessionRecord.minimized[b] == true
            if aMinimized ~= bMinimized then
                return bMinimized
            end
            return sessionRecord.reading.windows[a] < sessionRecord.reading.windows[b]
        end)
    end

    -- Leave the home Space out; it's where the swipe starts, not a page worth a ring, so it gets the home triangle instead.
    for position, space in ipairs(screenSpaces) do
        if position > 1 then
            spaces[#spaces + 1] = space
        end
    end
    return spaces
end

-- Append every other screen's own rings to `rings`, the row of the screen holding `rowSpaces`, so a session on one screen shows on every screen's dots.
-- Return a screen slot where each other screen's rings start, skipping a screen with none, which would leave its icon naming nothing.
function WINDOW_DOT.appendOtherScreens(
    rings,
    rowSpaces
)
    local screenSlots = {}
    local screens = hs.screen.allScreens()
    -- Order the screens as they sit on the desk, left to right, so every row lists them the same way.
    table.sort(screens, function(a, b)
        local aFrame = a:fullFrame()
        local bFrame = b:fullFrame()
        if aFrame.x ~= bFrame.x then
            return aFrame.x < bFrame.x
        end
        return aFrame.y < bFrame.y
    end)
    for _, screen in ipairs(screens) do
        local spaces = screenSpaces.of(screen)
        local keys = sessionRingKeys(spaces)
        if spaces[1] == rowSpaces[1] then
            -- Skip the row's own screen, whose rings lead the row.
        elseif #keys == 0 then
            -- Skip a screen with no rings.
        else
            -- Mark the slot of the last ring so far, counting the home triangle as slot 1, which the screen's divider and icon follow.
            screenSlots[#screenSlots + 1] = {
                slot = #rings + 1,
                builtIn = screen:name():find('Built-in', 1, true) ~= nil,
            }
            for _, key in ipairs(keys) do
                rings[#rings + 1] = key
            end
        end
    end
    return screenSlots
end

-- Rank hop targets from a given read; assigned beside hopOrder below, which ranks a fresh one.
local hopOrderFrom

-- Return each of `spaces` mapped to its place in line for a hop off `closing`, the order follow_closed_full_screen_space walks; empty while follow_order is off.
local function followOrderOf(spaces, closing)
    local order = {}
    if not isEnabled('follow_order') then
        return order
    end
    -- Rank the refresh's read rather than a fresh one per Space; fall back to reading when no refresh has run yet.
    local reading = sessionRecord.reading
    if reading == nil then
        local states, windows, changedAt, spaceOf = readSessionStates()
        reading = { states = states, windows = windows, changedAt = changedAt, spaceOf = spaceOf }
    end
    for rank, next in ipairs(hopOrderFrom(reading, spaces, closing)) do
        if rank > FOLLOW_ORDER.LIMIT then
            break
        elseif next.fullScreen then
            order[next.space] = rank
        elseif next.windowId ~= nil then
            -- Badge the ring of the window a hop to the desktop focuses, since the desktop itself has no ring.
            order[WINDOW_DOT.keyOf(next.windowId)] = rank
        else
            order[next.space] = rank
        end
    end
    return order
end

-- Fit a pair's bars, hint and dots flush to the edges of `screen`, for the Space at `index` of `count` on it.
-- Return whether display_alternate_clock holds the top-right corner of a full-screen Space or, unless `fullScreen`, a desktop, which it does beside a row of dots there or alone once the dots move left or down.
local function clockHoldsCorner(fullScreen)
    if not isEnabled('page_dots') then
        return false
    elseif fullScreen and styleOf('page_dots_side') == 'left' then
        return true
    elseif fullScreen and styleOf('page_dots_side') == 'bottom' then
        return true
    elseif isEnabled('vertical_dots') then
        return false
    elseif fullScreen then
        return true
    elseif not isEnabled('desktop_dots') then
        return false
    elseif styleOf('desktop_dots_style') == 'center' then
        return false
    elseif styleOf('desktop_dots_style') == 'bottom' then
        -- Leave the clock where the centered dots leave it, since the dots moving down frees nothing it needs.
        return false
    end
    return true
end

-- Return whether `pair`'s Space centers its dots in the menu bar, clear of the clock and status icons on the right.
local function centersDots(pair)
    if pair.fullScreen then
        return false
    end
    return styleOf('desktop_dots_style') == 'center'
end

-- Return the side `pair`'s dots sit on: a full-screen Space's page_dots_side, the bottom for a desktop on that desktop_dots_style, or nil for any other desktop, which never puts them on the left, since the Apple menu sits there.
local function dotsSide(pair)
    if pair.fullScreen then
        return styleOf('page_dots_side')
    elseif styleOf('desktop_dots_style') == 'bottom' then
        return 'bottom'
    end
    return nil
end

-- Return whether `pair`'s row writes its state ages above the dots, which a row along the bottom does so the ages face the screen's middle, as they do under a row along the top.
function BAND.agesAboveDots(pair)
    if dotsSide(pair) ~= 'bottom' then
        return false
    elseif isEnabled('vertical_dots') then
        return false
    end
    return true
end

-- Return the scale and top inset that fit a row's dots inside `screen`'s menu bar, never growing them past full size.
local function menuBarDotsFit(screen)
    local barHeight = screen:frame().y - screen:fullFrame().y
    local scale = math.min(1, (barHeight - 2 * MENU_BAR_DOTS_MARGIN) / DOT_SIZE)
    -- Keep full size, hung from the screen's top, where the menu bar hides itself and leaves no height to fit.
    if scale <= 0 then
        return 1, 0
    end
    return scale, (barHeight - scale * DOT_SIZE) / 2
end

-- Return the width display_alternate_clock takes in the top-right corner of `pair`'s Space, so the dots can sit left of it.
local function cornerClockWidth(pair)
    if clockHoldsCorner(pair.fullScreen) then
        return alternateClockWidth()
    end
    return 0
end

-- Point `pair`'s focus arrow at the dot in `slot` from the screen's middle: down from above a row along the bottom, up from below one along the top.
-- Take the dots canvas's origin, `scale` and full-size `dotsSize` as placeEdgeBars just set them.
function BAND.placeFocusArrow(
    pair,
    slot,
    scale,
    dotsX,
    dotsY,
    dotsSize
)
    local arrow = BAND.FOCUS_ARROW
    local size = arrow.SIZES[styleOf('focus_arrow_size')]
    local margin = arrow.OUTLINE_WIDTH
    local width = size.WIDTH + 2 * margin
    local height = size.HEIGHT + 2 * margin
    local left = margin
    local right = margin + size.WIDTH
    local middle = margin + size.WIDTH / 2
    local top = margin
    local bottom = margin + size.HEIGHT
    local arrowY
    if dotsSide(pair) == 'bottom' then
        pair.focusArrow[1].coordinates = { { x = middle, y = bottom }, { x = right, y = top }, { x = left, y = top } }
        arrowY = dotsY - scale * (arrow.GAP + height)
    else
        pair.focusArrow[1].coordinates = { { x = middle, y = top }, { x = right, y = bottom }, { x = left, y = bottom } }
        arrowY = dotsY + scale * (dotsSize.h + arrow.GAP)
    end
    pair.focusArrow:frame({
        x = dotsX + scale * (pageDotCenter(slot, pair.rowLayout).x - width / 2),
        y = arrowY,
        w = scale * width,
        h = scale * height,
    })
end

-- Take the screen's Spaces in swipe order as `screenSpaces` from the caller, which already read them, since each read copies every display's Space list.
local function placeEdgeBars(
    pair,
    index,
    count,
    screen,
    screenSpaces
)
    local frame = screen:fullFrame()
    -- Start the first Space's bar below the menu bar, so it doesn't cover the clock; `frame()` drops the menu bar where this screen has one.
    local barTop
    if index == 1 then
        barTop = screen:frame().y
    elseif dotsSide(pair) == 'left' then
        -- Start the left bar below the title bar too, where the dots sit in the upper-left corner, the same as the right bar.
        barTop = frame.y + TITLE_BAR_HEIGHT
    else
        barTop = frame.y
    end
    local barFrame = { x = frame.x, y = barTop, w = frame.w, h = frame.y + frame.h - barTop }
    -- Start the right bar below the title bar, level with the top of the alternate clock that sits there on a full-screen Space.
    local rightBarTop = frame.y + TITLE_BAR_HEIGHT
    local rightBarFrame = { x = frame.x, y = rightBarTop, w = frame.w, h = frame.y + frame.h - rightBarTop }
    -- Redraw the elements only when a bar's height changes, so a plain Space switch never repaints the bars.
    if pair.leftHeight ~= barFrame.h then
        layoutEdgeBar(pair.left, pair.color, barFrame.h)
        pair.leftHeight = barFrame.h
    end
    if pair.rightHeight ~= rightBarFrame.h then
        layoutEdgeBar(pair.right, pair.color, rightBarFrame.h)
        pair.rightHeight = rightBarFrame.h
    end
    pair.left:frame(edgeBarFrame(barFrame, barFrame.x))
    pair.right:frame(edgeBarFrame(rightBarFrame, rightBarFrame.x + rightBarFrame.w - EDGE_BAR.WIDTH))
    pair.bottom:frame({ x = frame.x, y = frame.y + frame.h - EDGE_BAR.BAND_HEIGHT, w = frame.w, h = EDGE_BAR.BAND_HEIGHT })
    -- Redraw the hint only when its style changed, the same as the bars' height check.
    local swipeHintStyle = styleOf('swipe_hint_style')
    if pair.swipeHintStyle ~= swipeHintStyle then
        layoutSwipeHint(pair.swipeHint, pair.color, swipeHintStyle)
        pair.swipeHintStyle = swipeHintStyle
    end
    local swipeHintWidth = SWIPE_HINT.WIDTH
    if swipeHintStyle == 'tab' then
        swipeHintWidth = SWIPE_HINT.TAB_WIDTH
    elseif swipeHintStyle == 'large' then
        swipeHintWidth = SWIPE_HINT.LARGE_WIDTH
    elseif swipeHintStyle == 'double' then
        swipeHintWidth = SWIPE_HINT.DOUBLE_WIDTH
    end
    pair.swipeHint:frame({
        x = frame.x + frame.w - swipeHintWidth,
        y = frame.y + (frame.h - SWIPE_HINT.HEIGHT) / 2,
        w = swipeHintWidth,
        h = SWIPE_HINT.HEIGHT,
    })

    -- Run the top band the screen's full width with no dots to stop at.
    if not showSpacePosition.pageDotsCreated then
        pair.top:frame({ x = frame.x, y = frame.y, w = frame.w, h = EDGE_BAR.BAND_HEIGHT })
        return
    end

    -- Redraw the dots only when the Space moved, the count changed or the pill or column was toggled, the same as the bars' height check.
    local pillVisible = isEnabled('page_dots_pill')
    local vertical = isEnabled('vertical_dots')
    local caret = isEnabled('hotkey_caret')
    local dotsCount = count
    local dotsGrowth = 0
    local dotsDropped = {}
    -- Map each dot slot to its Space for a click; both rows run in swipe order, the session row's home triangle standing in for the first Space.
    pair.dotSpaces = screenSpaces
    -- Track the focused Space's slot apart from its swipe position, since the session row's window rings push its Space rings along.
    local slotIndex = index
    -- Track the slots the dividers follow, to widen the gap after each; the plain dots have none.
    local dividerSlots = {}
    -- Track the slots each other screen's icon follows; the plain dots show this screen alone.
    local screenSlots = {}
    if isEnabled('session_state') then
        -- Read which windows are minimized before ordering the rings, which groups them by it.
        sessionRecord.minimized = WINDOW_DOT.minimizedKeys()
        pair.sessionSpaces = sessionRingKeys(screenSpaces)
        screenSlots = WINDOW_DOT.appendOtherScreens(pair.sessionSpaces, screenSpaces)
        dividerSlots = WINDOW_DOT.dividerSlots(pair.sessionSpaces, screenSlots)
        pair.dotSpaces = { screenSpaces[1] }
        slotIndex = 1
        local focusedWindowKey = WINDOW_DOT.focusedKey()
        for _, space in ipairs(pair.sessionSpaces) do
            pair.dotSpaces[#pair.dotSpaces + 1] = space
            if space == screenSpaces[index] then
                slotIndex = #pair.dotSpaces
            -- Frame the focused session window's ring on its own desktop, so the frame follows Cmd+` between windows.
            elseif space == focusedWindowKey and WINDOW_DOT.spaceOf(space) == screenSpaces[index] then
                slotIndex = #pair.dotSpaces
            end
        end
    end

    -- Gather what places the row's slots in one table, which every layout helper takes as is.
    pair.rowLayout = {
        agesAbove = BAND.agesAboveDots(pair),
        dividerSlots = dividerSlots,
        screenSlots = screenSlots,
    }
    -- Label each slot with the Ctrl+N key that reaches its Space; a window ring has none.
    local keys = numberedSpaceKeys.keysFor(screenSpaces)
    pair.slotHotkeys = {}
    for slot, space in ipairs(pair.dotSpaces) do
        pair.slotHotkeys[slot] = keys[space]
    end
    if isEnabled('session_state') then
        local spaces = pair.sessionSpaces
        local rowIndex = slotIndex - 1
        local followOrder = followOrderOf(screenSpaces, screenSpaces[index])
        pair.sessionIndex = rowIndex
        pair.sessionSpaces = spaces
        pair.followOrder = followOrder
        pair.sessionParentOf = sessionLineage.ofRow(spaces)
        pair.cyclePositions = WINDOW_DOT.cyclePositions(spaces, screenSpaces[index])
        -- Count the home triangle too.
        dotsCount = #spaces + 1
        dotsGrowth = sessionLineage.growth(pair.sessionParentOf)
        dotsDropped = sessionLineage.droppedSlots(pair.sessionParentOf)
        drawSessionDots(pair, pillVisible, hs.timer.secondsSinceEpoch())
        -- Forget the plain dots, so turning session_state off redraws them.
        pair.dotsIndex = nil
    elseif pair.dotsIndex ~= index or pair.dotsCount ~= count or pair.dotsPill ~= pillVisible or pair.dotsVertical ~= vertical or pair.dotsCaret ~= caret or pair.dotsAgesAbove ~= pair.rowLayout.agesAbove then
        layoutPageDots(pair.dots, index, count, pair.color, pillVisible, pair.slotHotkeys, pair.rowLayout)
        pair.dotsIndex = index
        pair.dotsCount = count
        pair.dotsPill = pillVisible
        pair.dotsVertical = vertical
        pair.dotsCaret = caret
        pair.dotsAgesAbove = pair.rowLayout.agesAbove
        pair.sessionKey = nil
        -- Drop any moving rings left from session_state, which the plain dots replace.
        clearCanvas(pair.dotsMotion)
    end
    local dotsSize = pageDotsSize(dotsCount, dotsGrowth, pair.rowLayout)
    local scale = 1
    local dotsX
    local dotsY = frame.y
    if centersDots(pair) then
        -- Hang full-size dots from the screen's top, as a full-screen Space does.
        local inset = 0
        if styleOf('desktop_dots_size') == 'small' then
            scale, inset = menuBarDotsFit(screen)
        end
        -- Center the row between the menus on the left and the clock and status icons on the right.
        dotsX = frame.x + (frame.w - scale * dotsSize.w) / 2
        dotsY = frame.y + inset
    elseif dotsSide(pair) == 'left' then
        -- Sit the dots flush against the screen's left edge, leaving the right corner to the clock.
        dotsX = frame.x
    elseif dotsSide(pair) == 'bottom' then
        -- Center the row just above the bottom band, so the band runs unbroken beneath it.
        -- Sit it on the screen's edge where that Space shows no band, so no sliver of wallpaper shows under it.
        local bandHeight = 0
        if showsBottomBar(screenSpaces[index]) then
            bandHeight = EDGE_BAR.BAND_HEIGHT
        end
        dotsX = frame.x + (frame.w - dotsSize.w) / 2
        dotsY = frame.y + frame.h - bandHeight - dotsSize.h
    else
        -- Sit the dots flush against the screen's right edge, or left of the clock where it holds the corner.
        dotsX = frame.x + frame.w - cornerClockWidth(pair) - dotsSize.w
    end

    -- Lift the row to the screen's middle while DOTS_LIFT holds it, so a click reaches the window it covers.
    if pair.dotsLifted then
        dotsY = frame.y + (frame.h - scale * dotsSize.h) / 2
    end

    -- Shrink every dots canvas alike, so drawing, hovering and clicking all keep working in full-size coordinates.
    if pair.dotsScale ~= scale then
        local matrix = hs.canvas.matrix.scale(scale)
        pair.dots:transformation(matrix)
        pair.dotsMotion:transformation(matrix)
        pair.dotsHover:transformation(matrix)
        pair.countdown:transformation(matrix)
        pair.focusArrow:transformation(matrix)
        pair.dotsScale = scale
    end
    -- Stop the top band where the dots' canvas starts, so it doesn't run across the dots.
    local topBandX = frame.x
    local topBandWidth = frame.w
    if dotsSide(pair) == 'left' then
        -- Run the band from the dots' right end to the clock, which keeps the upper-right corner.
        topBandX = dotsX + scale * dotsSize.w
        topBandWidth = frame.x + frame.w - cornerClockWidth(pair) - topBandX
    elseif dotsSide(pair) == 'bottom' then
        -- Run the band from the left edge to the clock, with no dots left along the top to stop at.
        topBandWidth = frame.w - cornerClockWidth(pair)
    else
        topBandWidth = dotsX - frame.x
    end
    pair.top:frame({ x = topBandX, y = frame.y, w = topBandWidth, h = EDGE_BAR.BAND_HEIGHT })
    local dotsFrame = {
        x = dotsX,
        y = dotsY,
        w = scale * dotsSize.w,
        h = scale * dotsSize.h,
    }
    pair.dots:frame(dotsFrame)
    pair.dotsMotion:frame(dotsFrame)
    pair.dotsHover:frame(dotsFrame)
    -- Frame the focused dot only in the frame focus_marker style, at slot `slotIndex`, the session row's home triangle being slot 1.
    local focusSlot = nil
    if styleOf('focus_marker') == 'frame' then
        focusSlot = slotIndex
    end
    -- Redraw the frames when the column toggles, the row resizes or grows for a fork, a different ring drops, the divider moves, or the focus moves, which move a frame's slot center, depth or the end slots' trim.
    local droppedKey = table.concat(dotsDropped, ',')

    -- Key the gaps by the screen slots too, since a screen's icon widens the gap at a divider that stays put.
    local screenSlotNumbers = {}
    for _, screenSlot in ipairs(screenSlots) do
        screenSlotNumbers[#screenSlotNumbers + 1] = screenSlot.slot
    end
    local gapsKey = table.concat(dividerSlots, ',') .. '|' .. table.concat(screenSlotNumbers, ',')
    if pair.hoverVertical ~= vertical or pair.hoverCount ~= dotsCount or pair.hoverScale ~= scale or pair.focusSlot ~= focusSlot or pair.hoverGrowth ~= dotsGrowth or pair.hoverDroppedKey ~= droppedKey or pair.hoverAgesAbove ~= pair.rowLayout.agesAbove or pair.hoverDividersKey ~= gapsKey then
        pair.focusSlot = focusSlot
        pair.hoverDividersKey = gapsKey
        layoutHoverFrame(pair.dotsHover, pair.hoverSlot, pair.focusSlot, scale, dotsDropped, pair.rowLayout)
        pair.hoverVertical = vertical
        pair.hoverCount = dotsCount
        pair.hoverScale = scale
        pair.hoverGrowth = dotsGrowth
        pair.hoverDropped = dotsDropped
        pair.hoverDroppedKey = droppedKey
        pair.hoverAgesAbove = pair.rowLayout.agesAbove
    end
    -- Line the countdown up with the first dot's band, so it reads as part of the row.
    local firstBand = pageDotsBandFrame(1, pair.rowLayout)
    -- Put the countdown on the dots' inner side, away from the screen edge they sit against, its text hugging the dots.
    local countdownX
    if dotsSide(pair) == 'left' then
        countdownX = dotsX + scale * dotsSize.w
        pair.countdown[1].textAlignment = 'left'
    else
        countdownX = dotsX - scale * COUNTDOWN.WIDTH
        pair.countdown[1].textAlignment = 'right'
    end
    pair.countdown:frame({
        x = countdownX,
        y = dotsY + scale * firstBand.y,
        w = scale * COUNTDOWN.WIDTH,
        h = scale * firstBand.h,
    })
    if pillVisible then
        pair.countdown[2].strokeColor = COUNTDOWN.OUTLINE_COLOR
    else
        pair.countdown[2].strokeColor = COUNTDOWN.OUTLINE_HIDDEN_COLOR
    end
    BAND.placeFocusArrow(pair, slotIndex, scale, dotsX, dotsY, dotsSize)
end

-- Return the first line of the objective the session on `space` wrote for its statusline, or nil when it has none.
local function objectiveOf(space)
    local sessionId = sessionRecord.ids[space]
    if sessionId == nil then
        return nil
    end
    -- Name the directory by the id's first 7 characters, as claude_session_dir in `ai/files/Users/user/.claude/hooks/claude_session_dir.inc.sh` does.
    local shortId = sessionId:gsub('[^%w-]', ''):sub(1, 7)
    local firstLine = (readFile('/tmp/claude/' .. shortId .. '/objective') or ''):match('[^\n]*')
    local objective = firstLine:match('^%s*(.-)%s*$')
    if objective == '' then
        return nil
    end
    return objective
end

local function objectiveText(objective)
    return hs.styledtext.new(objective, { font = OBJECTIVE_BUBBLE.FONT, color = OBJECTIVE_BUBBLE.TEXT_COLOR })
end

-- Return the width of the widest objective among the row's dots, so a fixed bubble fits every one of them without resizing.
local function widestObjectiveWidth(pair)
    local widest = 0
    for _, space in ipairs(pair.dotSpaces) do
        local objective = objectiveOf(space)
        if objective ~= nil then
            widest = math.max(widest, math.ceil(hs.drawing.getTextDrawingSize(objectiveText(objective)).w))
        end
    end
    return widest
end

-- Return the bubble's left edge for a bubble `w` wide, per the objective_bubble_anchor style.
local function objectiveBubbleX(
    pair,
    w
)
    local anchor = styleOf('objective_bubble_anchor')
    local rowFrame = pair.dots:frame()
    if anchor == 'pointer' then
        return hs.mouse.absolutePosition().x - w / 2
    elseif anchor == 'start' then
        return rowFrame.x
    end
    return rowFrame.x + rowFrame.w / 2 - w / 2
end

-- Show the objective of the session on the dot at `slot` in a bubble by the row, or clear the bubble when that dot has none.
local function showObjectiveBubble(
    pair,
    slot
)
    local objective = nil
    if slot ~= nil and isEnabled('objective_bubble') then
        objective = objectiveOf(pair.dotSpaces[slot])
    end
    if objective == nil then
        clearCanvas(pair.objectiveBubble)
        return
    end
    local text = objectiveText(objective)
    local textSize = hs.drawing.getTextDrawingSize(text)
    local textW = math.ceil(textSize.w)
    local textH = math.ceil(textSize.h)
    local boxW = textW
    if styleOf('objective_bubble_anchor') == 'fixed' then
        boxW = math.max(textW, widestObjectiveWidth(pair))
    end
    local w = boxW + 2 * OBJECTIVE_BUBBLE.PADDING
    local h = textH + 2 * OBJECTIVE_BUBBLE.PADDING
    local screenFrame = (hs.mouse.getCurrentScreen() or hs.screen.mainScreen()):fullFrame()
    local rowFrame = pair.dots:frame()
    -- Pin the bubble to the row's edge rather than the pointer, so it holds one height as you sweep across dots.
    -- Hang it toward the screen's middle, so a row along the bottom edge doesn't push it off the screen.
    local y
    if rowFrame.y + rowFrame.h / 2 < screenFrame.y + screenFrame.h / 2 then
        -- Hang it from the black band, over any line of ages below it, so it reads as dropping from the dot you point at.
        local band = BAND.shadeFrame(1, pair.rowLayout)
        y = rowFrame.y + pair.dotsScale * (band.y + band.h)
    else
        -- Sit it on the dots themselves, over any line of ages above them, so it reads as rising from the dot you point at.
        local dotsTop = pageDotCenter(1, pair.rowLayout).y - DOT_SIZE / 2
        y = rowFrame.y + pair.dotsScale * dotsTop - h
    end
    local x = math.max(screenFrame.x, math.min(objectiveBubbleX(pair, w), screenFrame.x + screenFrame.w - w))
    pair.objectiveBubble:frame({ x = x, y = y, w = w, h = h })
    local elements = {
        {
            type = 'rectangle',
            action = 'fill',
            fillColor = OBJECTIVE_BUBBLE.FILL_COLOR,
            roundedRectRadii = { xRadius = OBJECTIVE_BUBBLE.CORNER_RADIUS, yRadius = OBJECTIVE_BUBBLE.CORNER_RADIUS },
        },
    }
    local outline = styleOf('objective_bubble_outline')
    local rings
    if outline == 'state' then
        -- Ring the bubble in the color its session's dot shows, read at hover time since the state changes under it.
        rings = { { color = SESSION_DOT.STATE_COLORS[sessionStateOf(pair.dotSpaces[slot])], width = 2 } }
    else
        rings = OBJECTIVE_BUBBLE.OUTLINES[outline]
    end
    for _, ring in ipairs(rings) do
        -- Inset each ring by half its width, since a stroke straddles its path and the canvas would clip the outer half.
        local inset = ring.width / 2
        elements[#elements + 1] = {
            type = 'rectangle',
            action = 'stroke',
            strokeColor = ring.color,
            strokeWidth = ring.width,
            roundedRectRadii = { xRadius = OBJECTIVE_BUBBLE.CORNER_RADIUS - inset, yRadius = OBJECTIVE_BUBBLE.CORNER_RADIUS - inset },
            frame = { x = inset, y = inset, w = w - 2 * inset, h = h - 2 * inset },
        }
    end
    elements[#elements + 1] = {
        type = 'text',
        text = text,
        frame = { x = OBJECTIVE_BUBBLE.PADDING, y = OBJECTIVE_BUBBLE.PADDING, w = textW, h = textH },
    }
    pair.objectiveBubble:replaceElements(elements)
end

-- Frame the dot at `slot`, or none when nil, and show its session's objective, redrawing only on a change.
local function hoverPageDot(
    pair,
    slot
)
    if pair.hoverSlot == slot then
        return
    end
    pair.hoverSlot = slot
    layoutHoverFrame(pair.dotsHover, slot, pair.focusSlot, pair.dotsScale, pair.hoverDropped, pair.rowLayout)
    showObjectiveBubble(pair, slot)
end

-- Return the dot slot under the pointer, or nil when the pointer is off the row.
local function pointerPageDotSlot(pair)
    local pointer = hs.mouse.absolutePosition()
    local frame = pair.dots:frame()
    if pointer.x < frame.x then
        return nil
    elseif pointer.x >= frame.x + frame.w then
        return nil
    elseif pointer.y < frame.y then
        return nil
    elseif pointer.y >= frame.y + frame.h then
        return nil
    end
    return dotSlotAt((pointer.x - frame.x) / pair.dotsScale, (pointer.y - frame.y) / pair.dotsScale, #pair.dotSpaces, pair.rowLayout)
end

-- Frame the dot under the pointer as it moves and jump to the Space of a clicked dot.
local function handlePageDotsMouse(
    pair,
    message,
    x,
    y
)
    if message == 'mouseExit' then
        hoverPageDot(pair, nil)
    elseif message == 'mouseEnter' then
        hoverPageDot(pair, dotSlotAt(x, y, #pair.dotSpaces, pair.rowLayout))
    elseif message == 'mouseMove' then
        hoverPageDot(pair, dotSlotAt(x, y, #pair.dotSpaces, pair.rowLayout))
    elseif message == 'mouseUp' then
        local slot = dotSlotAt(x, y, #pair.dotSpaces, pair.rowLayout)
        if slot == nil then
            return
        end
        local space = pair.dotSpaces[slot]
        -- Clear the frame first, since leaving the Space can skip the exit event and strand it for your return.
        hoverPageDot(pair, nil)

        -- Raise the clicked session's parent and forks with it on Option, the way Option+click raises an app's windows from the Dock.
        local withLineage = hs.eventtap.checkKeyboardModifiers().alt == true
        focusSpace(space, sessionRecord.windows[space], withLineage)
    end
end

-- Give `pair` the canvases its dots draw on.
function SESSION_DOT.createCanvases(pair)
    pair.dots = newPageDots()
    pair.dotsMotion = newPageDotsMotion()
    pair.dotsHover = newPageDotsHover()
    pair.objectiveBubble = newObjectiveBubble()
    pair.countdown = COUNTDOWN.new()
    pair.focusArrow = BAND.newFocusArrow()
    pair.dots:canvasMouseEvents(true, true, true, true)

    -- Map the pointer back to full-size coordinates, since the canvas reports it in its own shrunken ones.
    pair.dots:mouseCallback(function(_, message, _, x, y)
        handlePageDotsMouse(pair, message, x / pair.dotsScale, y / pair.dotsScale)
    end)
end

-- Give the focused Space its own pair on first visit; only a reorder of Spaces ever flips a pair's visibility.
local function renderEdgeBars(
    index,
    count,
    screen,
    focused,
    screenSpaces
)
    if not isEnabled('edge_bars') then
        for space, pair in pairs(edgeBarsBySpace) do
            deleteEdgeBarPair(pair)
            edgeBarsBySpace[space] = nil
        end
        return
    elseif index == nil then
        return
    end

    pruneEdgeBars()
    local pair = edgeBarsBySpace[focused]
    local cycleColor
    if pair == nil then
        edgeBarPairsCreated = edgeBarPairsCreated + 1
        cycleColor = EDGE_BAR.COLORS[(edgeBarPairsCreated - 1) % #EDGE_BAR.COLORS + 1]
    else
        cycleColor = pair.cycleColor
    end
    local color = edgeBarColor(cycleColor)
    -- Rebuild the pair when a cycle_colors toggle changed its color, keeping its cycle color for when cycling returns.
    if pair ~= nil and pair.color ~= color then
        deleteEdgeBarPair(pair)
        pair = nil
    end

    if pair == nil then
        pair = {
            left = newEdgeBar(color),
            right = newEdgeBar(color),
            top = newBand(color),
            bottom = newBand(color),
            swipeHint = newSwipeHint(),
            color = color,
            cycleColor = cycleColor,
            -- Name the row to the helper by a number no later pair reuses, so a late reply about a deleted row never lands on its replacement.
            helperId = SESSION_DOT.nextHelperId(),
            helperShows = false,
            fullScreen = spaceTypes.of(focused) == 'fullscreen',
        }
        if showSpacePosition.pageDotsCreated then
            SESSION_DOT.createCanvases(pair)
        end
        edgeBarsBySpace[focused] = pair
    end

    placeEdgeBars(pair, index, count, screen, screenSpaces)
    local rightVisible = showsRightBar(focused, index, count)
    setEdgeBarVisible(pair.left, startsFullScreenRun(screenSpaces, index))
    setEdgeBarVisible(pair.right, rightVisible)
    setEdgeBarVisible(pair.top, showsTopBar(focused))
    setEdgeBarVisible(pair.bottom, showsBottomBar(focused))
    setEdgeBarVisible(pair.swipeHint, showsSwipeHint(focused, index, count))
    if not showSpacePosition.pageDotsCreated then
        return
    end

    -- Frame whatever dot the pointer rests on as you land, which no mouse event reports when the Space switched under a still pointer.
    hoverPageDot(pair, pointerPageDotSlot(pair))
    setEdgeBarVisible(pair.dots, showsPageDots(focused))
    setEdgeBarVisible(pair.dotsMotion, showsPageDots(focused))
    setEdgeBarVisible(pair.dotsHover, showsPageDots(focused))
    setEdgeBarVisible(pair.objectiveBubble, showsPageDots(focused))
    setEdgeBarVisible(pair.countdown, showsCountdown(focused))
    setEdgeBarVisible(pair.focusArrow, BAND.showsFocusArrow(focused))
end

-- Return the pair of each Space on a screen right now whose session dots are showing.
-- Leave off-screen rows still, since repainting each Space's row every frame costs a core; a switch re-places the row it lands on.
local function shownSessionPairs()
    local shown = {}
    if not isEnabled('session_state') then
        return shown
    end
    for _, space in pairs(onScreenSpaces) do
        local pair = edgeBarsBySpace[space]
        if pair == nil then
            -- Skip a Space not visited yet, which has no pair.
        elseif pair.sessionSpaces == nil then
            -- Skip a pair still showing plain dots.
        elseif not pair.dots:isShowing() then
            -- Skip a desktop's pair, which never shows its dots.
        else
            shown[#shown + 1] = pair
        end
    end
    return shown
end

-- Return whether `pair`'s canvas has a dot to move, leaving out the rings the helper moves.
function SESSION_DOT.canvasAnimates(
    pair,
    seconds
)
    return next(SESSION_DOT.canvasSlots(pair, movingSlots(pair.sessionSpaces, seconds))) ~= nil
end

-- Return whether any of `sessionPairs` has a dot moving on its canvas.
local function anySessionDotsAnimate(sessionPairs, seconds)
    for _, pair in ipairs(sessionPairs) do
        if SESSION_DOT.canvasAnimates(pair, seconds) then
            return true
        end
    end
    return false
end

local function stopAnimating()
    if frameTimer then
        frameTimer:stop()
        frameTimer = nil
    end
end

-- Redraw a pair's session dots one frame on, returning whether its canvas still has any to move.
local function drawSessionDotsFrame(
    pair,
    pillVisible,
    seconds
)
    drawSessionDots(pair, pillVisible, seconds)
    return SESSION_DOT.canvasAnimates(pair, seconds)
end

-- Redraw every shown row of session dots one frame on; stop the timer on a still frame once nothing moves, so an idle machine never wakes for it.
local function animateFrame()
    local seconds = hs.timer.secondsSinceEpoch()
    local pillVisible = isEnabled('page_dots_pill')
    local moving = false
    for _, pair in ipairs(shownSessionPairs()) do
        if drawSessionDotsFrame(pair, pillVisible, seconds) then
            moving = true
        end
    end
    if not moving then
        stopAnimating()
    end
end

-- Redraw the shown rows when the soonest state age's text changes, then wait for the next; the frame timer may redraw them sooner, which only skips a redraw here.
local function scheduleStateAgeRedraw()
    if stateAgeTimer then
        stateAgeTimer:stop()
        stateAgeTimer = nil
    end
    local seconds = hs.timer.secondsSinceEpoch()
    local sessionPairs = shownSessionPairs()
    local soonest = nil
    for _, pair in ipairs(sessionPairs) do
        for _, space in ipairs(pair.sessionSpaces) do
            local _, untilChange = stateAgeLabelOf(space, seconds)
            if untilChange == nil then
                -- Skip a dot with no age shown.
            elseif soonest == nil then
                soonest = untilChange
            elseif untilChange < soonest then
                soonest = untilChange
            end
        end
    end
    if soonest ~= nil then
        -- Land just past the change, so a timer firing a hair early doesn't redraw the old text.
        stateAgeTimer = hs.timer.doAfter(soonest + 0.01, function()
            stateAgeTimer = nil
            local pillVisible = isEnabled('page_dots_pill')
            for _, pair in ipairs(shownSessionPairs()) do
                drawSessionDots(pair, pillVisible, hs.timer.secondsSinceEpoch())
            end
            scheduleStateAgeRedraw()
        end)
    end
end

-- Hand the helper every row with a looping ring as it now stands, a row's first time only while its Space is on screen, since its window stays on the Space it first shows on.
-- Keep a row it already shows current off screen too, so its rings slide in right on the next swipe.
function SESSION_DOT.syncHelper()
    if SESSION_DOT.helper == nil then
        return
    end
    SESSION_DOT.helper:hold(showSpacePosition.liveAnimationHeld == true)
    local onScreen = {}
    for _, pair in ipairs(shownSessionPairs()) do
        onScreen[pair] = true
    end
    for _, pair in pairs(edgeBarsBySpace) do
        if not isEnabled('session_state') then
            SESSION_DOT.leaveHelper(pair)
        elseif pair.sessionSpaces == nil then
            SESSION_DOT.leaveHelper(pair)
        elseif not pair.dots:isShowing() then
            SESSION_DOT.leaveHelper(pair)
        elseif pair.helperShows then
            SESSION_DOT.drawOnHelper(pair, onScreen[pair] == true)
        elseif onScreen[pair] then
            SESSION_DOT.drawOnHelper(pair, true)
        end
    end
end

-- Return a string that changes whenever `pair`'s looping rings or their placement change, to skip resampling frames on unchanged syncs.
function SESSION_DOT.helperKey(
    pair,
    onScreen,
    frame,
    level,
    needOrder
)
    local screenSlotNumbers = {}
    for _, screenSlot in ipairs(pair.rowLayout.screenSlots or {}) do
        screenSlotNumbers[#screenSlotNumbers + 1] = screenSlot.slot
    end
    local parts = {
        tostring(onScreen),
        frame.x,
        frame.y,
        frame.w,
        frame.h,
        level,
        pair.dotsScale,
        pair.sessionIndex,
        styleOf('decision_style'),
        styleOf('pending_style'),
        styleOf('focus_marker'),
        styleOf('lineage_style'),
        tostring(isEnabled('vertical_dots')),
        tostring(isEnabled('hotkey_caret')),
        tostring(pair.rowLayout.agesAbove),
        table.concat(pair.rowLayout.dividerSlots or {}, ','),
        table.concat(screenSlotNumbers, ','),
        needOrder.count,
    }
    for position, space in ipairs(pair.sessionSpaces) do
        local state = sessionStateOf(space)
        if showSpacePosition.loopSecondsOf(state) ~= nil then
            parts[#parts + 1] = table.concat({
                position,
                tostring(space),
                state,
                tostring(pair.followOrder[space]),
                tostring(needOrder.ranks[space]),
                tostring(pair.slotHotkeys[position + 1]),
                tostring(pair.sessionParentOf[position]),
                tostring(sessionRecord.minimized[space] == true),
            }, ':')
        end
    end
    return table.concat(parts, ' ')
end

function SESSION_DOT.drawOnHelper(
    pair,
    onScreen
)
    local frame = pair.dots:frame()
    local level = pair.dotsMotion:level()
    local needOrder = SESSION_DOT.needOrderOf(pair.sessionSpaces)
    local key = SESSION_DOT.helperKey(pair, onScreen, frame, level, needOrder)
    if pair.helperKey == key then
        return
    end
    pair.helperKey = key
    SESSION_DOT.helper:draw(pair.helperId, {
        onScreen = onScreen,
        frame = {
            x = frame.x,
            y = frame.y,
            w = frame.w,
            h = frame.h,
        },
        level = level,
        scale = pair.dotsScale,
        style = {
            -- Hold each frame as the canvas does, since easing between them redraws at the display's rate and costs more.
            stepped = true,
            bitmap = false,
            capped = false,
            framesPerSecond = SESSION_DOT.FRAMES_PER_SECOND,
        },
        rings = SESSION_DOT.loopingRings(pair),
    })
end

-- Run the frame timer while any shown row of session dots has something moving on its canvas and no benchmark holds it, and only then.
local function updateAnimation()
    SESSION_DOT.syncHelper()
    if showSpacePosition.liveAnimationHeld then
        stopAnimating()
    elseif not anySessionDotsAnimate(shownSessionPairs(), hs.timer.secondsSinceEpoch()) then
        stopAnimating()
    elseif frameTimer == nil then
        frameTimer = hs.timer.doEvery(1 / SESSION_DOT.FRAMES_PER_SECOND, animateFrame)
    end
end

-- Redraw each of `changedPairs` once its rings changed hands between its canvas and the helper.
function SESSION_DOT.changeHands(changedPairs)
    local seconds = hs.timer.secondsSinceEpoch()
    for _, pair in ipairs(changedPairs) do
        drawSessionDots(pair, isEnabled('page_dots_pill'), seconds)
    end
    updateAnimation()
end

-- Clear a row's looping rings off its canvas once the helper has them on screen, so they never blink out in between.
function SESSION_DOT.handleHelperShown(helperId)
    for _, pair in pairs(edgeBarsBySpace) do
        if pair.helperId == helperId then
            pair.helperShows = true
            SESSION_DOT.changeHands({ pair })
            return
        end
    end
end

-- Draw every row's rings on its canvas again when the helper dies, until a restarted one shows them.
function SESSION_DOT.handleHelperLost()
    local changedPairs = {}
    for _, pair in pairs(edgeBarsBySpace) do
        pair.helperKey = nil
        if pair.helperShows then
            pair.helperShows = false
            changedPairs[#changedPairs + 1] = pair
        end
    end
    SESSION_DOT.changeHands(changedPairs)
end

-- Share the live frame rate and orbit period, so a demo row matches the live dots unless it's there to compare another.
showSpacePosition.FRAMES_PER_SECOND = SESSION_DOT.FRAMES_PER_SECOND
showSpacePosition.ORBIT_SECONDS = SESSION_DOT.ORBIT_SECONDS

-- Return how long `state`'s motion takes to come back around in the current style, or nil for a state that holds still, so a renderer that loops pre-drawn frames loops them seamlessly.
function showSpacePosition.loopSecondsOf(state)
    if state == 'busy' then
        return SESSION_DOT.ORBIT_SECONDS
    elseif state == 'decision' then
        return SESSION_DOT.LOOP_SECONDS[styleOf('decision_style')]
    elseif state == 'pending' then
        -- Return nil for a pending style that holds still, which has no loop.
        return SESSION_DOT.LOOP_SECONDS[styleOf('pending_style')]
    end
    return nil
end

-- Hold the live rows on their current frame while `held`, so a benchmark measures only its own row; keep it in memory, so a reload always lets them move again.
function showSpacePosition.holdLiveAnimation(held)
    showSpacePosition.liveAnimationHeld = held
    updateAnimation()
end

-- Keep show_space_position_demo.lua drawing through these sample row functions, never through a copy of the drawing code, so its looks and benchmarks match the live dots.
-- Widen them here when the demo needs something a live row draws that they don't reach yet.

-- Build a row of `sessionCount` made-up sessions on the canvases a live row uses, the ring at `focusPosition` marked as the Space you're on.
function showSpacePosition.newSampleRow(
    sessionCount,
    focusPosition
)
    local spaces = {}

    -- Label the home triangle and each ring with a Ctrl+number digit, as a live row does.
    local slotHotkeys = { 1 }
    for position = 1, sessionCount do
        -- Key each made-up session below zero, where no real Space id falls.
        spaces[position] = -position
        slotHotkeys[position + 1] = position + 1
    end
    return {
        dots = newPageDots(),
        dotsMotion = newPageDotsMotion(),
        dotsHover = newPageDotsHover(),
        sessionIndex = focusPosition,
        sessionSpaces = spaces,
        followOrder = {},
        sessionParentOf = {},
        rowLayout = {
            agesAbove = false,
            dividerSlots = {},
            screenSlots = {},
        },
        cyclePositions = {},
        slotHotkeys = slotHotkeys,
    }
end

-- Run `draw` with a record of `row`'s `sessions` standing in for the recorded one and `settings` for the saved settings, putting the real ones back after, even on an error.
-- Rely on Hammerspoon running every timer and watcher on one thread, so no live redraw ever lands mid-swap.
local function withSampleSessions(
    row,
    sessions,
    settings,
    draw
)
    local sample = newSessionRecord()
    sample.states = {}
    for position, session in ipairs(sessions) do
        local space = row.sessionSpaces[position]
        sample.states[space] = session.state
        sample.stateSince[space] = session.since
        sample.pingStartedAt[space] = session.pingStartedAt
        if session.state == 'ready' then
            sample.readySince[space] = session.since
        end
    end
    local savedRecord = sessionRecord
    local savedSettings = sampleSettings
    local savedOrbit = SESSION_DOT.ORBIT_SECONDS
    sessionRecord = sample
    sampleSettings = settings
    if settings.orbit_seconds ~= nil then
        SESSION_DOT.ORBIT_SECONDS = settings.orbit_seconds
    end
    local drew, problem = pcall(draw)
    sessionRecord = savedRecord
    sampleSettings = savedSettings
    SESSION_DOT.ORBIT_SECONDS = savedOrbit
    if not drew then
        error(problem, 0)
    end
end

-- Return the size `row` draws at with `settings`, so the demo can lay out its panel before placing the rows.
function showSpacePosition.sampleRowSize(
    row,
    settings
)
    local size = nil
    withSampleSessions(row, {}, settings, function()
        size = pageDotsSize(#row.sessionSpaces + 1, 0, row.rowLayout)
    end)
    return size
end

-- Place `row` with its top left corner at `origin` on the screen and show it, framing the focused ring as a live row does in the frame focus_marker style.
function showSpacePosition.placeSampleRow(
    row,
    sessions,
    settings,
    origin
)
    withSampleSessions(row, sessions, settings, function()
        local size = pageDotsSize(#row.sessionSpaces + 1, 0, row.rowLayout)
        local frame = { x = origin.x, y = origin.y, w = size.w, h = size.h }
        row.dots:frame(frame)
        row.dotsMotion:frame(frame)
        row.dotsHover:frame(frame)
        local focusSlot = nil
        if styleOf('focus_marker') == 'frame' then
            focusSlot = row.sessionIndex + 1
        end
        layoutHoverFrame(row.dotsHover, nil, focusSlot, 1, {}, row.rowLayout)
    end)
    row.dots:show()
    row.dotsMotion:show()
    row.dotsHover:show()
end

-- Draw `row` one frame on at `seconds`, as the live frame timer draws a row, returning whether any ring still moves.
-- Give each of `sessions` a state, the time it took that state as `since` and, for a ready, the time its ping started as `sessionRecord.pingStartedAt`.
function showSpacePosition.drawSampleRow(
    row,
    sessions,
    settings,
    seconds
)
    local moving = false
    withSampleSessions(row, sessions, settings, function()
        moving = drawSessionDotsFrame(row, isEnabled('page_dots_pill'), seconds)
    end)
    return moving
end

function showSpacePosition.deleteSampleRow(row)
    row.dots:delete()
    row.dotsMotion:delete()
    row.dotsHover:delete()
end

-- Return what follow_ready would do if a session turned ready now.
function COUNTDOWN.textOf(now)
    local phase = followPhase(now)
    if phase == 'waiting' then
        return string.format('%d', math.ceil(numberOf('follow_idle_seconds') - hs.host.idleTime()))
    elseif phase == 'armed' then
        return '0'
    elseif phase == 'spent' then
        return '-'
    end
    error('unknown follow phase: ' .. phase)
end

-- Return the countdown's color, hotter each second follow_ready nears arming.
function COUNTDOWN.colorOf(now)
    local phase = followPhase(now)
    local heat
    if phase == 'waiting' then
        local idleSeconds = numberOf('follow_idle_seconds')
        heat = 1 - math.ceil(idleSeconds - hs.host.idleTime()) / idleSeconds
    elseif phase == 'armed' then
        heat = 1
    elseif phase == 'spent' then
        heat = 0
    else
        error('unknown follow phase: ' .. phase)
    end
    for i = 2, #COUNTDOWN.COLOR_STOPS do
        local from, to = COUNTDOWN.COLOR_STOPS[i - 1], COUNTDOWN.COLOR_STOPS[i]
        if heat <= to.heat then
            local progress = (heat - from.heat) / (to.heat - from.heat)
            local color = {}
            for channel, start in pairs(from.color) do
                color[channel] = start + (to.color[channel] - start) * progress
            end
            return color
        end
    end
    error('heat past the last color stop: ' .. heat)
end

function COUNTDOWN.updateAll()
    local now = hs.timer.secondsSinceEpoch()
    local text = COUNTDOWN.textOf(now)
    local color = COUNTDOWN.colorOf(now)
    for _, pair in pairs(edgeBarsBySpace) do
        -- Write only what changed, since each write repaints the countdown and an armed one holds still for minutes.
        if pair.countdown:isShowing() then
            if pair.countdownText ~= text then
                pair.countdown[1].text = text
                pair.countdownText = text
            end
            if not sameValue(pair.countdownColor, color) then
                pair.countdown[1].textColor = color
                pair.countdownColor = color
            end
        end
    end
end

function COUNTDOWN.stopTimer()
    if countdownTimer then
        countdownTimer:stop()
        countdownTimer = nil
    end
end

-- Tick the countdowns once a second while follow_countdown is on, and only then.
function COUNTDOWN.updateTimer()
    if not isEnabled('follow_countdown') then
        COUNTDOWN.stopTimer()
    elseif not isEnabled('follow_ready') then
        COUNTDOWN.stopTimer()
    elseif countdownTimer == nil then
        countdownTimer = hs.timer.doEvery(1, COUNTDOWN.updateAll)
    end
end

local function render()
    if not showSpacePosition.pageDotsCreated then
        -- Skip reading the sessions, which only the dots show.
    elseif isEnabled('session_state') then
        refreshSessionStates()
    end
    local index, count, screen, focused, screenSpaces = focusedPosition()
    onScreenSpaces = hs.spaces.activeSpaces()
    -- Forget a missed ready once you've seen its Space, a window ring's included.
    for space in pairs(sessionRecord.missedReadyAt) do
        if WINDOW_DOT.spaceOf(space) == focused then
            sessionRecord.missedReadyAt[space] = nil
        end
    end
    renderEdgeBars(index, count, screen, focused, screenSpaces)
    if not showSpacePosition.pageDotsCreated then
        return
    end
    updateAnimation()
    scheduleStateAgeRedraw()
    COUNTDOWN.updateTimer()
    COUNTDOWN.updateAll()
end

-- Return a key that changes whenever the last session read would change a row: each Space's drawn state, and what the follow-order letters rank on.
local function sessionPlacementKey()
    local parts = {}
    for _, space in ipairs(sortedKeys(sessionRecord.reading.states)) do
        parts[#parts + 1] = space .. ':' .. sessionStateOf(space) .. ':' .. sessionRecord.reading.states[space] .. ':' .. tostring(sessionRecord.reading.windows[space])
        -- Rank a Space never seen since the reload by its state file's write time, which every rewrite of the same word still moves.
        if sessionRecord.lastSeenAt[space] == nil then
            parts[#parts + 1] = tostring(sessionRecord.reading.changedAt[space])
        end
    end
    -- Place every row again when a fork's parent changes, which drops or lifts its ring and grows or shrinks the row.
    for _, space in ipairs(sortedKeys(sessionRecord.parents)) do
        parts[#parts + 1] = space .. '<' .. sessionRecord.parents[space]
    end
    return table.concat(parts, ' ')
end

-- Move every Space's pair onto its screen's current edges; leave visibility to the next visit, since showing an off-Space canvas can pull it onto this one.
local function placeEveryEdgeBarSet()
    for screenId, spaces in pairs(hs.spaces.allSpaces() or {}) do
        local screen = hs.screen.find(screenId)
        if screen then
            for index, space in ipairs(spaces) do
                local pair = edgeBarsBySpace[space]
                if pair then
                    placeEdgeBars(pair, index, #spaces, screen, spaces)
                end
            end
        end
    end
    if sessionRecord.reading ~= nil then
        placedSessionKey = sessionPlacementKey()
    end
end

redrawSessionDots = function()
    if not isEnabled('session_state') then
        return
    end
    refreshSessionStates()
    placeEveryEdgeBarSet()
    updateAnimation()
    scheduleStateAgeRedraw()
end

-- Redraw every Space's session dots after a hook records a state, so each row is current before it's next seen.
local function renderSessionStates(changedPaths)
    if not isEnabled('session_state') then
        return
    end
    local stateChanged = false
    for _, changedPath in ipairs(changedPaths) do
        if changedPath:match('%.state$') then
            stateChanged = true
        end
    end
    if not stateChanged then
        return
    end
    refreshSessionStates()
    -- Skip placing every row when the write changed none, as a busy session's rewrite of the same word on each tool call does.
    if sessionPlacementKey() == placedSessionKey then
        return
    end
    placeEveryEdgeBarSet()
    updateAnimation()
    scheduleStateAgeRedraw()
end

-- Redraw the bars once macOS settles; restart the wait on each event, so a burst of them redraws once.
local function renderAfterSettle()
    if settleTimer then
        settleTimer:stop()
    end
    settleTimer = hs.timer.doAfter(SETTLE_SECONDS, function()
        settleTimer = nil
        render()
        placeEveryEdgeBarSet()
        updateAnimation()
    end)
end

-- Return how far from the screen's right edge display_alternate_clock should end its rows at the screen's top on a full-screen Space or, unless `fullScreen`, a desktop, or nil to leave them below.
-- Sit left of a column of dots on a full-screen Space, reserving the countdown's slot even while it's hidden, so the clock holds still as follow_ready toggles.
function showSpacePosition.clockRightInset(fullScreen)
    if not isEnabled('page_dots') then
        return nil
    elseif clockHoldsCorner(fullScreen) then
        return 0
    elseif not fullScreen then
        return nil
    end
    -- Measure a lone dot, whose width no divider or age line changes.
    local rowLayout = {
        agesAbove = false,
        dividerSlots = {},
        screenSlots = {},
    }
    return pageDotsSize(1, 0, rowLayout).w + COUNTDOWN.WIDTH
end

-- Turn an experiment on or off, pick a style or set a number, or report every one's current value when called with no name.
function showSpacePosition.set(name, value)
    if name == nil then
        local lines = {}
        for _, experiment in ipairs(experimentNames()) do
            lines[#lines + 1] = experiment .. ' ' .. (isEnabled(experiment) and 'on' or 'off')
        end
        for _, style in ipairs(sortedKeys(SETTINGS.DEFAULT_STYLES)) do
            lines[#lines + 1] = style .. ' ' .. styleOf(style)
        end
        for _, number in ipairs(sortedKeys(SETTINGS.DEFAULT_NUMBERS)) do
            lines[#lines + 1] = number .. ' ' .. numberOf(number)
        end
        return table.concat(lines, '\n')
    elseif SETTINGS.DEFAULT_NUMBERS[name] ~= nil then
        if type(value) ~= 'number' then
            return name .. ' takes a number of seconds, not ' .. tostring(value)
        elseif value < 0 then
            return name .. ' takes a number of seconds, not ' .. tostring(value)
        end
        writeSetting(name, value)
        return name .. ' ' .. value
    elseif SETTINGS.DEFAULT_STYLES[name] ~= nil then
        if not isStyleChoice(name, value) then
            return 'unknown ' .. name .. ': ' .. tostring(value) .. ' (expected one of: ' .. table.concat(SETTINGS.STYLE_CHOICES[name], ', ') .. ')'
        end
        writeSetting(name, value)
        render()
        -- Re-place the alternate clock, whose spot follows desktop_dots_style.
        update_clock_position()
        return name .. ' ' .. value
    elseif SETTINGS.DEFAULT_ENABLED[name] == nil then
        local names = experimentNames()
        for _, style in ipairs(sortedKeys(SETTINGS.DEFAULT_STYLES)) do
            names[#names + 1] = style
        end
        for _, number in ipairs(sortedKeys(SETTINGS.DEFAULT_NUMBERS)) do
            names[#names + 1] = number
        end
        return 'unknown experiment: ' .. name .. ' (expected one of: ' .. table.concat(names, ', ') .. ')'
    elseif type(value) ~= 'boolean' then
        return name .. ' takes on or off, not ' .. tostring(value)
    end

    writeSetting(name, value)
    if name == 'page_dots' and value ~= showSpacePosition.pageDotsCreated then
        -- Reload once this reply has reached the shell, which a reload would cut off; hold the timer so garbage collection can't stop it.
        showSpacePosition.reloadTimer = hs.timer.doAfter(0.5, function()
            hs.reload()
        end)
        return name .. ' ' .. (value and 'on' or 'off') .. ' (reloading Hammerspoon)'
    end
    render()
    -- Re-place the alternate clock, whose spot follows clockRightInset.
    update_clock_position()
    return name .. ' ' .. (value and 'on' or 'off')
end

-- Return whether the experiment `name` is on, its saved setting or else its default, so a hotkey can flip it.
function showSpacePosition.isEnabled(name)
    return isEnabled(name)
end

-- Return which session ring stands for `space` among its screen's `screenSpaces`, the numbering the dots row shows.
local function ringLabel(
    space,
    screenSpaces
)
    for ring, candidate in ipairs(sessionRingKeys(screenSpaces)) do
        if candidate == space then
            return 'ring ' .. ring
        end
    end
    return 'home, no ring'
end

-- Name `space` by its swipe-order position and its session ring (Space #3 (ring 2)), since the id hs.spaces hands out means nothing to a person.
function showSpacePosition.spaceNumber(space)
    for screen, spaces in pairs(hs.spaces.allSpaces() or {}) do
        for index, candidate in ipairs(spaces) do
            if candidate == space then
                return 'Space #' .. index .. ' (' .. ringLabel(space, spaces) .. ')'
            end
        end
    end
    return 'unknown Space ' .. tostring(space)
end

-- Fold each window ring of `reading` into the desktop its window sits on, keeping the most urgent state, so a hop ranks Spaces as it did before windows had rings.
-- Return the folded states, windows and change times, keyed by Space.
function WINDOW_DOT.rollUp(reading)
    local states = {}
    local windows = {}
    local changedAt = {}
    for key, state in pairs(reading.states) do
        local space = key
        if WINDOW_DOT.isKey(key) then
            space = reading.spaceOf[key]
        end
        if states[space] == nil then
            states[space] = state
            windows[space] = reading.windows[key]
            changedAt[space] = reading.changedAt[key]
        elseif SESSION_DOT.STATE_URGENCY[state] > SESSION_DOT.STATE_URGENCY[states[space]] then
            states[space] = state
            windows[space] = reading.windows[key]
            changedAt[space] = reading.changedAt[key]
        end
    end
    return states, windows, changedAt
end

local function indexOf(spaces, space)
    for index, candidate in ipairs(spaces) do
        if candidate == space then
            return index
        end
    end
    return nil
end

-- Return whether a hop off `closing` may land on `space`, whose session shows `state`.
local function isHopTarget(
    space,
    state,
    closing
)
    if space == closing then
        return false
    elseif state ~= 'none' then
        return true
    -- Land on an empty Space only when it's full screen, never the desktop the swipe starts from.
    elseif spaceTypes.of(space) == 'fullscreen' then
        return true
    end
    return false
end

-- Return how a hop picked a Space showing `state`, for the follow log.
local function hopPickedBy(state)
    if state == 'none' then
        return 'empty full screen'
    end
    return state .. ' session'
end

-- Return how far `position` sits from the closing Space at `closingIndex`, counting every Space to its right before any to its left.
local function hopDistance(
    position,
    closingIndex,
    count
)
    if position > closingIndex then
        return position - closingIndex
    end
    return count + closingIndex - position
end

-- Return where a hop off `closing` goes, first choice first, as { space, windowId, pickedBy } among `spaces`, the closing Space's screen.
-- Rank by HOP_STATE_PRIORITY, then by last seen, so a switch lands where your context for its objective is freshest.
-- Rank by last seen rather than by state change: a session started long ago that just finished is already stale in your head.
hopOrderFrom = function(reading, spaces, closing)
    local states, windows, changedAt = WINDOW_DOT.rollUp(reading)
    local closingIndex = indexOf(spaces, closing) or 0
    local order = {}
    for position, space in ipairs(spaces) do
        local state = states[space] or 'none'
        if isHopTarget(space, state, closing) then
            order[#order + 1] = {
                space = space,
                fullScreen = spaceTypes.of(space) == 'fullscreen',
                windowId = windows[space],
                pickedBy = hopPickedBy(state),
                priority = HOP_STATE_PRIORITY[state],
                recency = sessionRecord.lastSeenAt[space] or changedAt[space] or 0,
                distance = hopDistance(position, closingIndex, #spaces),
            }
        end
    end
    table.sort(order, function(a, b)
        -- Rank every full-screen Space ahead of the desktop, so a session there is the last resort rather than skipped.
        if a.fullScreen ~= b.fullScreen then
            return a.fullScreen
        elseif a.priority ~= b.priority then
            return a.priority < b.priority
        elseif a.recency ~= b.recency then
            return a.recency > b.recency
        end
        return a.distance < b.distance
    end)
    return order
end

-- Return where a hop off `closing` goes, as hopOrderFrom ranks it, from a fresh read so a state the watcher hasn't drawn yet still counts.
function showSpacePosition.hopOrder(spaces, closing)
    local states, windows, changedAt, spaceOf = readSessionStates()
    return hopOrderFrom({ states = states, windows = windows, changedAt = changedAt, spaceOf = spaceOf }, spaces, closing)
end

-- Stamp the Space you're leaving and the one you land on, so last seen means the last moment you were on it.
local function recordSpaceSeen()
    local now = hs.timer.secondsSinceEpoch()
    if currentSpace ~= nil then
        sessionRecord.lastSeenAt[currentSpace] = now
    end
    currentSpace = hs.spaces.focusedSpace()
    sessionRecord.lastSeenAt[currentSpace] = now
end

-- Send the rows on screen to the helper again after a switch, for it to replace a window a quick swipe stranded on another Space.
function SESSION_DOT.refreshHelper()
    if SESSION_DOT.helper == nil then
        return
    end
    for _, pair in ipairs(shownSessionPairs()) do
        SESSION_DOT.helper:refresh(pair.helperId)
    end
end

-- Hold each watcher in the global table so garbage collection can't stop it.
showSpacePosition.watcher = hs.spaces.watcher.new(function()
    recordSpaceSeen()
    render()
    SESSION_DOT.refreshHelper()
    -- Redraw again once a closed full-screen Space is gone for good, so its bars don't linger on the desktop it fell back to.
    renderAfterSettle()
end)
showSpacePosition.watcher:start()
showSpacePosition.screenWatcher = hs.screen.watcher.new(function()
    renderAfterSettle()
end)
showSpacePosition.screenWatcher:start()
showSpacePosition.wakeWatcher = hs.caffeinate.watcher.new(function(event)
    if event == hs.caffeinate.watcher.systemDidWake then
        renderAfterSettle()
    elseif event == hs.caffeinate.watcher.screensDidWake then
        renderAfterSettle()
    end
end)
showSpacePosition.wakeWatcher:start()

-- Redraw when focus moves to another window, which no Space event reports, so the frame follows it.
-- Poll rather than subscribe, since hs.window.filter delivered focus events late and dropped some.
function WINDOW_DOT.startFocusTimer()
    showSpacePosition.lastFocusedWindowKey = WINDOW_DOT.focusedKey()
    showSpacePosition.focusTimer = hs.timer.doEvery(WINDOW_DOT.FOCUS_POLL_SECONDS, function()
        local focusedWindowKey = WINDOW_DOT.focusedKey()
        if focusedWindowKey == showSpacePosition.lastFocusedWindowKey then
            return
        end
        showSpacePosition.lastFocusedWindowKey = focusedWindowKey
        render()
    end)
end

-- Create the hooks' folder if no session has yet, so the watcher has something to watch.
function SESSION_DOT.startStateWatcher()
    hs.fs.mkdir(SESSION_STATE_DIR)
    showSpacePosition.sessionStateWatcher = hs.pathwatcher.new(SESSION_STATE_DIR, renderSessionStates)
    showSpacePosition.sessionStateWatcher:start()
end

-- Group the Option lift's helpers in one table, keeping the chunk under Lua's limit of 200 locals.
local DOTS_LIFT = {}

-- Match Option alone, so Option+Shift and other chords never move the dots.
function DOTS_LIFT.optionAloneHeld(flags)
    if not flags.alt then
        return false
    elseif flags.cmd or flags.ctrl or flags.shift or flags.fn then
        return false
    end
    return true
end

-- Return the pair whose showing dots sit under the pointer, or nil when the pointer is off every row.
function DOTS_LIFT.pairUnderPointer()
    local pointer = hs.geometry.point(hs.mouse.absolutePosition())
    for _, space in pairs(onScreenSpaces) do
        local pair = edgeBarsBySpace[space]
        if pair == nil then
            -- Skip a Space not visited yet, which has no pair.
        elseif not pair.dots:isShowing() then
            -- Skip a pair whose dots are hidden.
        elseif pointer:inside(pair.dots:frame()) then
            return pair
        end
    end
    return nil
end

-- Re-place every row and re-frame the dot under the pointer in each of `changedPairs`, which no mouse event reports when the canvas moved under a still pointer.
function DOTS_LIFT.replace(changedPairs)
    placeEveryEdgeBarSet()
    updateAnimation()
    for _, pair in ipairs(changedPairs) do
        hoverPageDot(pair, pointerPageDotSlot(pair))
    end
end

-- Lift the row under the pointer as Option goes down; drop every lifted row once Option is let go or joined by another modifier.
function DOTS_LIFT.handleFlags(event)
    if DOTS_LIFT.optionAloneHeld(event:getFlags()) then
        local pair = DOTS_LIFT.pairUnderPointer()
        if pair == nil then
            -- Leave the dots alone when Option goes down away from them.
        elseif pair.dotsLifted then
            -- Skip a row already lifted, whose re-place would change nothing.
        else
            pair.dotsLifted = true
            DOTS_LIFT.replace({ pair })
        end
        return false
    end
    local dropped = {}
    for _, pair in pairs(edgeBarsBySpace) do
        if pair.dotsLifted then
            pair.dotsLifted = false
            dropped[#dropped + 1] = pair
        end
    end
    if #dropped > 0 then
        DOTS_LIFT.replace(dropped)
    end
    return false
end

if showSpacePosition.pageDotsCreated then
    WINDOW_DOT.startFocusTimer()
    SESSION_DOT.startStateWatcher()

    -- Hold the tap in the global table so garbage collection can't stop it.
    showSpacePosition.liftTap = hs.eventtap.new({ hs.eventtap.event.types.flagsChanged }, DOTS_LIFT.handleFlags)
    showSpacePosition.liftTap:start()

    -- Start the helper ahead of the first render; the canvases draw every ring until it's up.
    SESSION_DOT.helper = coreAnimation.new(SESSION_DOT.handleHelperShown, SESSION_DOT.handleHelperLost)
end
recordSpaceSeen()
render()
-- Re-place the alternate clock now that clockRightInset exists; it loaded first and placed itself without it.
update_clock_position()
