"""
Decide which screenshot settings in a script would produce a blurry or lossy capture.

Import-only (no shebang, not executable): `remind_when_screenshot_skips_retina.py`
is the hook that reads the payload and prints the reminder.

A capture judged on a Retina display needs `deviceScaleFactor: 2` and a lossless
PNG; the default factor of 1 reads as blurry and JPEG or a later downscale throws
detail away. The check runs only on text that drives a headless browser to take
a screenshot, so a script that merely mentions screenshots stays quiet.
"""

import re

# Recognize a browser launch: a driver's `.launch(` call or Chrome's headless flag on a command line.
BROWSER_LAUNCH_PATTERN = re.compile(r"\w\.launch(?:PersistentContext|_persistent_context)?\(|(?:^|\s)--headless")

# Recognize a capture: a driver's `.screenshot(` call or Chrome's screenshot flag on a command line. Requiring that shape
# keeps code that only names these markers in strings (this check and its rules) quiet.
SCREENSHOT_CALL_PATTERN = re.compile(r"\w\.screenshot\(|(?:^|\s)--screenshot")

# Recognize a device scale factor however the driver spells it.
SCALE_FACTOR_MARKERS = (
    "--force-device-scale-factor",
    "deviceScaleFactor",
    "device_scale_factor",
)

# Match a scale factor set to 1, the blurry default spelled out.
SCALE_FACTOR_ONE_PATTERN = re.compile(
    r"(?:deviceScaleFactor|device_scale_factor|force-device-scale-factor)\s*[:=]\s*1(?![.\d])"
)

# Match a JPEG capture: a jpeg type, a .jpg path or a quality setting.
JPEG_PATTERN = re.compile(r"""type\s*[:=]\s*['"]jpe?g['"]|\.jpe?g['"]|\bquality\s*[:=]""")

# Match a later downscale with sips or ImageMagick.
DOWNSCALE_PATTERN = re.compile(r"\bsips\b[^\n]*(?:--resample|-Z\b)|\b(?:magick|convert)\b[^\n]*-resize\b")


def is_screenshot_script(text: str) -> bool:
    """
    Returns whether the text launches a headless browser and takes a screenshot.

    :param text: Script or command text.
    :return: True when both a browser driver and a capture appear.
    """
    if not BROWSER_LAUNCH_PATTERN.search(text):
        return False

    return SCREENSHOT_CALL_PATTERN.search(text) is not None


def touches_capture(text: str) -> bool:
    """
    Returns whether a fragment of a script touches anything the quality check reads.

    An edit's new text rarely holds the whole script, so any single piece (the
    launch, the capture call, its scale factor, format or a later downscale)
    is enough to warrant checking the file it lands in.

    :param text: Fragment of a script, such as an edit's replacement text.
    :return: True when any piece of the capture appears.
    """
    if any(marker in text for marker in SCALE_FACTOR_MARKERS):
        return True

    patterns = (
        BROWSER_LAUNCH_PATTERN,
        DOWNSCALE_PATTERN,
        JPEG_PATTERN,
        SCREENSHOT_CALL_PATTERN,
    )
    return any(pattern.search(text) for pattern in patterns)


def screenshot_issues(text: str) -> list[str]:
    """
    Returns each setting in a screenshot script that costs the capture quality.

    :param text: Script or command text.
    :return: One short description per issue; empty for a clean script.
    """
    if not is_screenshot_script(text):
        return []

    issues: list[str] = []
    if not any(marker in text for marker in SCALE_FACTOR_MARKERS):
        issues.append("no device scale factor, so the capture renders at 1x")
    elif SCALE_FACTOR_ONE_PATTERN.search(text):
        issues.append("device scale factor set to 1")

    if JPEG_PATTERN.search(text):
        issues.append("JPEG output or a quality setting; save lossless PNG")

    if DOWNSCALE_PATTERN.search(text):
        issues.append("downscales the capture afterward")

    return issues


def build_reminder(
    source: str,
    issues: list[str],
) -> str:
    """
    Builds the reminder naming each issue.

    :param source: Where the script came from (a file path, or "the command").
    :param issues: Descriptions from `screenshot_issues`.
    :return: Context text for Claude.
    """
    lines = [f"Screenshot quality: {source} captures at less than full quality:"]
    for issue in issues:
        lines.append(f"- {issue}")

    lines.append(
        "Set `deviceScaleFactor: 2` on the viewport (Puppeteer `page.setViewport`, Playwright "
        "`newPage`/`newContext`), save PNG, and never downscale afterward."
    )
    return "\n".join(lines)
