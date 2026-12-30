# File naming



-
- "Contains" asked for the inventory name the role rule forbids, and a file-name review that reads only this guide never reached that rule. The pointer routes every file name through the rule's next-likely-change test.



## Shapes by extension

- The test is whether the file does something, not how it gets invoked: a loaded module never runs on its own, yet its only job is the side effect loading it triggers, so an older "run rather than sourced" wording ruled out the very files that most need an action name. Listed beside its siblings in the load list, a noun-first name breaks the column of verbs a reader scans to see what the entry file turns on. The helper carve-out keeps modules that only serve other modules from being forced into an action they don't perform.
-
-
-
-
-
-
-
-

## Grouping rule





```












```

-
-
-





```





```





```


```



-
-
-
-
-

## When creating, proposing or reviewing any new file

1. Matching a group needs the group in view, and a name picked from memory of the folder misses it. The load list is the stricter neighbor: a directory can mix behavior modules with noun-named helpers, while the load list holds only the files that sit beside the new one in use, so its shape is the one to copy. Copying a sibling's shape only pays when that shape is the preferred one: a folder that predates a rule teaches the old form, and copying it spreads the old form to every new file.
2.
3.
4.
5. A `test_` prefix sorts every test into one block, away from the files it tests, and it's the form a sibling or a runner default (`unittest`'s `test*.py`) suggests most often, so the step names it outright. The hook backs the rule for new files only, so rewriting an existing `test_` file stays allowed and renaming that family stays its own cleanup.
6.
7. The `_test` suffix pays off only when the pair sorts together: from a separate folder the script looks untested, and moving or deleting it strands the test. An existing `tests/` folder is the pull toward the wrong spot, so the step names it outright. A framework suite is exempt because its runner finds tests by directory.
