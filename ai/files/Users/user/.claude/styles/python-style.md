# Python style

Conventions for Python code layout that go beyond what `black` enforces. Docstrings, type annotations and test bodies have their own guides.

## Multi-line strings

Build a multi-line `str` or `bytes` value as `"".join([...])` (`b"".join` for bytes), one output line per list entry and a trailing comma after the last, never as adjacent literals inside parentheses.

- Black joins parenthesized adjacent literals onto one line whenever they fit, so the source stops mirroring the output and reads like a missing comma.
- The trailing comma is what keeps black from collapsing the list.

Avoid:

```python
content = (
    b"header\r\n"
    b"row\r\n"
)
```

Black rewrites it as `content = b"header\r\n" b"row\r\n"`.

Prefer:

```python
content = b"".join(
    [
        b"header\r\n",
        b"row\r\n",
    ]
)
```

Keep parenthesized adjacent literals for one long line split to fit the line limit, where the pieces aren't output lines.
