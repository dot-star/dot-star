# Python style

Names the guide's scope, so a rule about docstrings, typing or tests goes to its own guide instead of landing here.

## Multi-line strings

The multi-line string rule in `code-style.md` leaves the per-language form to the matching guide; this is Python's.

- Black's string joining fits the pieces onto one line, which hides where each output line ends; the side-by-side literals look like a list that lost its commas.
- Black's magic trailing comma keeps a collection exploded; adjacent literals carry no comma, so nothing holds them apart.



```python




```

Shows black's actual output, so the reader sees the failure rather than imagining it.



```python






```

Carves out the case the rule doesn't target: one long value split to fit the line limit, where collapsing back onto one line is fine.
