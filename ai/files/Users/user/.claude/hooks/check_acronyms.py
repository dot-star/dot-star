#!/usr/bin/env python3
"""
Stop hook: flag unexplained niche acronyms in the last assistant message.

Per ~/.claude/CLAUDE.md (Output > spell out niche acronyms), prose should spell
out insider acronyms and keep only the skim-without-expansion set (API, AWS,
URL, PR). Scan the last turn's prose for all-caps tokens of 2-5 letters that are
neither whitelisted nor a plain English word, and block so Claude spells them
out before re-sending. Longer all-caps runs are file names (README, CHANGELOG)
or emphasis rather than acronyms, so they pass.

Code spans, fenced blocks, and blockquotes are stripped first: acronyms inside
code identifiers or quoted material are legitimately exempt. The dictionary
check absorbs all-caps emphasis words (NEVER, IMPORTANT) without whitelisting
each, and biases toward false-negatives over false-positives to keep friction
low.

Mixed-case insider acronyms (IaC, IoT) escape the all-caps scan, so a small
explicit flag-list catches those by exact match; a generic mixed-case pattern
would snag CamelCase identifiers and product names (GitHub, JavaScript).

Usage:
    Wired as a Stop hook in settings.json; reads the hook payload as JSON on
    stdin and prints a block decision on stdout when it finds an offender.

Example:
    echo '{"last_assistant_message": "Check the FAB."}' | check_acronyms.py
"""

import json
import re
import subprocess
import sys
from pathlib import Path

# Whitelist acronyms a reader skims without expansion. Extend as needed; the
# dictionary check below already covers all-caps English words, so list only
# true acronyms. List a hyphenated compound whole when its parts are niche alone.
WHITELIST = {
    "ADP",
    "AM",
    "API",
    "AWS",
    "BMI",
    "BMP",
    "BSD",
    "CD",
    "CD-ROM",
    "CDK",
    "CEO",
    "CI",
    "CLI",
    "CORS",
    "CPU",
    "CSS",
    "CSV",
    "CVE",
    "CWS",
    "DM",
    "DNS",
    "EDT",
    "EST",
    "ET",
    "EUX",
    "FAQ",
    "FINRA",
    "GNU",
    "GPU",
    "HN",
    "HR",
    "HTML",
    "HTTP",
    "HTTPS",
    "IAM",
    "ICO",
    "ID",
    "II",
    "III",
    "IP",
    "IV",
    "IX",
    "JPEG",
    "JS",
    "JSON",
    "JSONL",
    "KB",
    "KYC",
    "LGTM",
    "LLC",
    "MB",
    "OCA",
    "OIDC",
    "OK",
    "OS",
    "PDF",
    "PHP",
    "PM",
    "PNG",
    "PR",
    "PRD",
    "PTAL",
    "QA",
    "QR",
    "RAM",
    "RSS",
    "RSVP",
    "SCSS",
    "SDK",
    "SPCX",
    "SQL",
    "SSH",
    "SVG",
    "TBD",
    "TDD",
    "TODO",
    "TOML",
    "TV",
    "UI",
    "URI",
    "URL",
    "USB",
    "UTC",
    "UUID",
    "UV",
    "UX",
    "VI",
    "VII",
    "VIII",
    "VPN",
    "XI",
    "XII",
    "YAML",
}

# Flag mixed-case insider acronyms the all-caps scan misses (an embedded
# lowercase connector breaks the run); a generic mixed-case pattern would snag
# CamelCase identifiers and product names. Match exactly; extend as needed.
MIXED_CASE_FLAG = {
    "IaC",
    "IaaS",
    "IoT",
    "PaaS",
    "QoS",
    "SaaS",
}

DICT_PATH = "/usr/share/dict/words"

# Read machine-only acronyms from a gitignored file beside the hook, so they stay
# off the public repo. One acronym per line; `#` comments.
LOCAL_WHITELIST_PATH = Path(__file__).resolve().with_name("check_acronyms_whitelist.local.txt")

# Cap the scan at the length real acronyms run to; past it an all-caps token is
# a file name (README, CHANGELOG) or emphasis, not an acronym to spell out.
MAX_ACRONYM_LENGTH = 5


def load_dictionary() -> set[str]:
    """Returns the lowercased system word list, or an empty set if unavailable."""
    try:
        with open(DICT_PATH, encoding="utf-8", errors="ignore") as words:
            return {line.strip().lower() for line in words}
    except OSError:
        return set()


def load_local_whitelist() -> set[str]:
    """Returns the acronyms listed in the local whitelist, or an empty set if it's absent."""
    try:
        with open(LOCAL_WHITELIST_PATH, encoding="utf-8") as lines:
            entries = {line.split("#", 1)[0].strip() for line in lines}
    except OSError:
        return set()
    entries.discard("")
    return entries


def strip_exempt(text: str) -> str:
    """Drops regions where acronyms are allowed: code and quoted material."""

    # Strip fenced code blocks first so their contents don't survive as prose.
    text = re.sub(r"```.*?```", " ", text, flags=re.DOTALL)

    # Drop blockquote lines; quoted content carries the author's acronyms.
    kept_lines = [line for line in text.splitlines() if not re.match(r"\s*>", line)]
    text = "\n".join(kept_lines)

    # Strip inline code spans; the acronym would be a code identifier there.
    text = re.sub(r"`[^`]*`", " ", text)

    # Strip Jira issue keys; the project prefix is an identifier, not prose.
    text = re.sub(r"\b[A-Z]{2,}-\d+\b", " ", text)

    return text


def find_tokens(
    prose: str,
    whitelist: set[str],
) -> list[str]:
    """Returns all-caps tokens, keeping a whitelisted hyphenated compound whole."""
    part = r"[A-Z]{2," + str(MAX_ACRONYM_LENGTH) + r"}"
    tokens = []
    for compound, plural in re.findall(r"\b(" + part + r"(?:-" + part + r")*)(s?)\b", prose):
        parts = compound.split("-")
        if compound in whitelist:
            tokens.append(compound)
        elif plural:
            # Skip the last part: its trailing "s" hid it from the scan, as with a lone plural (APIs).
            tokens.extend(parts[:-1])
        else:
            tokens.extend(parts)
    return tokens


def find_offenders(
    prose: str,
    dictionary: set[str],
    whitelist: set[str],
) -> list[str]:
    """Returns unexplained acronyms in order, deduped."""
    offenders = []
    seen = set()
    for token in find_tokens(prose=prose, whitelist=whitelist):
        if token in whitelist:
            continue
        if token.lower() in dictionary:
            continue
        if token in seen:
            continue
        seen.add(token)
        offenders.append(token)

    # Catch mixed-case insider acronyms the all-caps scan can't see. Sort for a
    # deterministic order when several appear in one message.
    for token in sorted(MIXED_CASE_FLAG):
        if token in seen:
            continue
        if re.search(r"\b" + re.escape(token) + r"\b", prose):
            seen.add(token)
            offenders.append(token)

    return offenders


def main() -> int:
    try:
        data = json.load(sys.stdin)
    except (json.JSONDecodeError, ValueError):
        return 0
    if data.get("stop_hook_active"):
        return 0

    msg = data.get("last_assistant_message") or ""
    if not msg:
        return 0

    offenders = find_offenders(
        prose=strip_exempt(msg),
        dictionary=load_dictionary(),
        whitelist=WHITELIST | load_local_whitelist(),
    )
    if not offenders:
        return 0

    reason = (
        "Your last message uses unexplained acronym(s) in prose "
        "(per ~/.claude/CLAUDE.md Output > spell out niche acronyms): " + ", ".join(offenders) + "\n"
        "\n┌─ 🤖 for Claude ───────────────────────────────────────────────────────"
        "\n│ Reply with only the CLAUDE.md acronym table or whitelist [wl] them."
        "\n└───────────────────────────────────────────────────────────────────────"
    )

    # Mark the session busy for the page dots; no hook fires when Claude goes back to work.
    subprocess.run(
        [str(Path(__file__).with_name("announce_window_state.py")), "StopBlocked"],
        input=json.dumps(data),
        capture_output=True,
        text=True,
        check=False,
    )
    print(json.dumps({"decision": "block", "reason": reason}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
