"""
Check Python function signatures against `ai/contexts/code-style.md`.

Import-only (no shebang, not executable): `check_changed_lines_style.py` runs it.

- Never give a parameter a default; every caller passes each argument.
- Put each parameter on its own line once a function takes two or more.

Only a finding whose `def` line is itself added reaches the report, which
spares an old signature gaining one defaulted parameter (the exception the
rule keeps for existing call sites).
"""

import ast

from style_rules_findings import Finding

DEFAULT_RULE = "python-parameter-default"
ONE_PER_LINE_RULE = "python-parameters-one-per-line"


def find_python_violations(
    lines: list[str],
) -> list[Finding]:
    """
    Returns a finding for each signature breaking either rule.

    A file that doesn't parse yields nothing; the type checker reports it.

    :param lines: The file's lines, without trailing newlines.
    :return: Findings anchored on the `def` line only.
    """
    try:
        tree = ast.parse("\n".join(lines))
    except SyntaxError:
        return []
    findings: list[Finding] = []
    for node in ast.walk(tree):
        if isinstance(node, ast.FunctionDef | ast.AsyncFunctionDef):
            findings.extend(_check_signature(node=node))
    findings.sort(key=lambda finding: finding.first_line)
    return findings


def _check_signature(
    node: ast.FunctionDef | ast.AsyncFunctionDef,
) -> list[Finding]:
    """
    Returns the findings for one function's signature.

    :param node: The parsed `def`.
    :return: Up to one finding per rule, each spanning only the `def` line.
    """
    findings: list[Finding] = []
    arguments = node.args
    defaults = [*arguments.defaults, *[default for default in arguments.kw_defaults if default is not None]]
    if defaults:
        findings.append(
            Finding(
                rule=DEFAULT_RULE,
                first_line=node.lineno,
                last_line=node.lineno,
                message=f"`{node.name}` gives a parameter a default; make every caller pass it",
            )
        )
    parameters = [
        *arguments.posonlyargs,
        *arguments.args,
        *arguments.kwonlyargs,
        *[parameter for parameter in (arguments.vararg, arguments.kwarg) if parameter is not None],
    ]
    if len(parameters) >= 2:
        parameter_lines = [parameter.lineno for parameter in parameters]
        if node.lineno in parameter_lines or len(set(parameter_lines)) < len(parameter_lines):
            findings.append(
                Finding(
                    rule=ONE_PER_LINE_RULE,
                    first_line=node.lineno,
                    last_line=node.lineno,
                    message=f"put each of `{node.name}`'s parameters on its own line",
                )
            )
    return findings
