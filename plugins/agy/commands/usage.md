---
description: Show the remaining Antigravity account quota (weekly and 5-hour limits) and when it resets
allowed-tools: Bash(bash:*)
---

Run the wrapper's usage branch, then print its stdout verbatim as a fenced
code block in your text response:

```
bash "${CLAUDE_PLUGIN_ROOT}/scripts/agy-run.sh" usage
```

The check itself starts no agy conversation and uses no quota. Models in the
same group share its limits.

- If a limit is nearly used up, say so in one line and suggest a lower
  `--effort`, a lower model tier, or waiting for the reset time shown.
- If the wrapper says agy is too old, tell the user to run `agy update`.
- If it reports `agy is not installed` or `not authenticated`, tell the user
  to run `/agy:setup`.
