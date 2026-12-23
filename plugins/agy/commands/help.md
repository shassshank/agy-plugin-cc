---
description: Show all /agy:* commands and what each one is for (--all for every flag, exit code and setting)
argument-hint: "[--all]"
allowed-tools: Bash(bash:*)
---

Run the wrapper's help branch, then print its stdout verbatim as a fenced
code block in your text response. Do not paraphrase, reorder, or summarize —
the wrapper is the authoritative source for the command list. The output MUST
appear as readable text in the reply, not just as a collapsed tool result.

The user's request:

```
$ARGUMENTS
```

```
bash "${CLAUDE_PLUGIN_ROOT}/scripts/agy-run.sh" help
```

Add `--all` only if the user passed it or asked about flags, exit codes or
environment variables. If they asked about one command, show the list and then
answer about that command in a line or two.
