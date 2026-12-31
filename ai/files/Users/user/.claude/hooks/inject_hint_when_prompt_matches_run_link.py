"""
Read a prompt holding nothing but a GitHub Actions run link as a request to look into the failure.

Import-only (no shebang, not executable): `inject_hint_when_prompt_matches.py`
is the hook that calls `run_link_hint`.

A link pasted among typed words gets no hint, since the words already say what
to do with it.
"""

import re

# Match the whole prompt. Accept any tail after the run id (`/job/<id>`, `/attempts/<n>`, `?pr=<n>`, `#step:<n>:<line>`).
RUN_URL_PATTERN = re.compile(r"https://github\.com/([^/\s]+)/([^/\s]+)/actions/runs/([0-9]+)(?:[/?#]\S*)?")

HINT = """The prompt is a bare link to GitHub Actions run {run_id} in {owner}/{repo} ({run_url}).
Read it as: look into the failure and propose a fix.
Pull the failing logs with `gh run view {run_id} --repo {owner}/{repo} --log-failed`; when the link names a job, that job is the one to explain.
Find the cause, then propose the fix and wait for a go-ahead before editing anything.
If the run passed or is still running, say so instead."""


def run_link_hint(prompt: str) -> str | None:
    """
    Returns how to read a bare run link.

    :param prompt: The prompt the user submitted.
    :return: The hint, or None for any other prompt.
    """
    match = RUN_URL_PATTERN.fullmatch(prompt.strip())
    if match is None:
        return None

    owner, repo, run_id = match.groups()
    return HINT.format(
        owner=owner,
        repo=repo,
        run_id=run_id,
        run_url=match.group(0),
    )
