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
- The commit that did the work already names it, and so does the `Mark <todo> done` tick; the later deletion is housekeeping, so its subject only has to say which kind of housekeeping it is.
  - The `commit` skill scores a self-contained, concrete subject highest, which ranks the version naming the todo above the plain one; showing the losing form catches that pull by sight.
  - With the wording fixed there is nothing left to pick, so asking costs a reply and buys nothing. Asking for the sweep already authorized the deletion, and the commit stays local. Going first keeps the prune out of a series menu, where it shows as a `✅ K of M` row. Promote and land still wait for a pick.
- `Mark <todo> done` and `Prune done todo` both say the work happened. This subject names the todo, unlike a prune, because no earlier commit records why the line went away.
-
-
  -
  -
  - In a change that only adds to a list, the entry looks like the whole point, so cutting it feels like emptying the subject. The diff still carries the entry; the subject only has to say a list grew.
    -
    -
  - A digit is the easiest diff-carried value to spot by eye, so the rule becomes a scan of the draft instead of a judgment recalled from memory.
- A name is personal data, not a detail cut for brevity: framed as brevity, it lost to a descriptive subject whenever the change was about that person. History is permanent and a pushed repo is public. The log also travels further than the diff (`git log` on a shared screen, a status line), so a name kept to the diff stays out of view.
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
