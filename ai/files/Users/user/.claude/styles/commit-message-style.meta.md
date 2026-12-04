# Commit message style



## Subject

-
-
-
  -
-
-
  -
  -
- You mark a todo done, and "done" is the satisfying word, where `Check off` or `Tick` names the checkbox mechanics instead. One fixed form also keeps these commits reading the same in the log.
  - Past todo-tick subjects drifted across `Check off`, `Mark ... done` and `Tick`; naming the rivals lets a reviewer catch the drift by sight. `Mark off` was the first candidate, set aside for `Mark ... done`.
-
-
  -
  -
  - A person's name is a list entry like any other, but naming only values and tokens let one slip into a subject as if it were a new kind of thing. The log also travels further than the diff (`git log` on a shared screen, a status line), so a name kept to the diff stays out of view.
    -
    -
  - A digit is the easiest diff-carried value to spot by eye, so the rule becomes a scan of the draft instead of a judgment recalled from memory.
- A subject naming the means hides the reason: `Menlo` reads as taste, so a later reader swaps in another font and reintroduces the jitter the switch fixed. The property is what has to survive, so it's what the log should carry.
-
  -
  -
-
-
- A drafter holding both repos in view writes the move as one event, but each log is read alone; the subject has to be true inside the repo that stores it.
  - The receiving repo also knows nothing about the source repo's name, so `Move ... from <repo>` points at something its reader can't open.
  - The source side keeps the destination because a deletion with no forwarding address reads as the feature being dropped on purpose. The forwarding address only works if the reader can follow it: a short repo name means something to the author and nothing to anyone else, while the full URL becomes a link in the host's commit view and still fits the subject length budget.
-
-

## Body



### Shape 1: labeled evidence block





```






```

```






```

```













```

### Shape 2: prose paragraph(s)





```




```

```





```

## What not to do

-
-
- A repo's checked-in `CLAUDE.md` (a team's shared instructions) reads as more specific than a personal style guide, so without the explicit override a session follows the repo's trailer line and the commit goes out with it anyway.
-
-
-
