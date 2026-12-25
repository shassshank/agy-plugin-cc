# agy-plugin-cc — Google Antigravity CLI Plugin for Claude Code

<p align="center">
  <img src="./assets/hero.gif" width="100%" alt="Claude Code running agy plugin commands: /agy:ask returns an Antigravity reply, /agy:delegate hands a task to the agy:runner subagent in the background, /agy:status shows its step progress, /agy:review --base main lists findings, and /agy:image saves a generated PNG. A rail below names all ten /agy: commands: setup, ask, delegate, research, image, review, models, status, cleanup, help." />
</p>

Use Google's [Antigravity CLI (`agy`)](https://antigravity.google/) from
inside Claude Code. Delegate tasks to the `agy:runner` subagent, run quick
prompts, or get a second-opinion code review — without leaving your editor.

This plugin is for Claude Code users who already use (or want to start using)
Antigravity and want a smooth way to call it from the workflow they already
have. Intentionally small: no Node runtime, no broker, no review-gate hook —
just Bash and `agy`.

## What you get

- **`/agy:setup`** — verify `agy` is installed and authenticated; can install
  it for you if it is missing.
- **`/agy:ask [--model <model>] <prompt>`** — one-shot prompt through `agy -p`;
  returns the raw response. Read-only: agy can't edit your files.
- **`/agy:delegate [--background] [--model <model>] <task>`** — hand a task
  to the `agy:runner` subagent; agy edits files as needed. `--background`
  for long jobs.
- **`/agy:research [--background] [--model <model>] <topic>`** — delegate a
  deep-research investigation; wraps the topic in a structured prompt and
  routes through `agy:runner`.
- **`/agy:image [--name <slug>] [--output <path>] [--model <model>] <description>`** — generate an image with `agy`'s built-in
  `image-generator` subagent (Imagen under the hood).
- **`/agy:review [--model <model>] [--base <ref>] [focus]`** — ask Antigravity
  to review your uncommitted changes (including untracked files), or a whole
  branch with `--base main`. Read-only: agy reports problems, it doesn't fix
  them.
- **`/agy:models [--refresh]`** — list available models with curated recommendations.
- **`/agy:usage`** — remaining account quota (weekly and 5-hour limits) and
  when it resets. Uses no quota itself.
- **`/agy:status [--all] [<id>]`** — progress of running and recent agy runs (background
  delegations too): step checklist, tool calls, edited files, last activity.
- **`/agy:cleanup [--stop] [--all] [--conversations] [<id>]`** — remove this session's finished agy run records
  (`--stop` also ends its running runs; `--conversations` also deletes the
  agy conversations they started). Claude runs it itself when it is
  done with agy for a task.
- **`/agy:help [--all]`** — every command and what it is for; `--all` adds all
  flags, exit codes and settings.
- **`agy:runner` subagent** — thin forwarding wrapper around the Antigravity
  CLI; available as `subagent_type: "agy:runner"` for programmatic
  delegation.

## Requirements

- **Claude Code** with plugin-marketplace support
  (`/plugin marketplace add …`).
- **Antigravity CLI (`agy`)** installed locally. `/agy:setup` can install it
  on first run.
- **Auth** for `agy`: Google sign-in (`agy login`;
  stored in the OS keychain), `GEMINI_API_KEY` exported in your shell, or
  Application Default Credentials with `AGY_ADC_AUTH`. Tested on agy 1.6.4;
  1.6.2 or newer recommended.
- **Bash** and **git** in `PATH`. macOS, Linux, or WSL.

## Install

In Claude Code, run these three slash commands in order:

```text
/plugin marketplace add shassshank/agy-plugin-cc
/plugin install agy@agy-plugin-cc
/reload-plugins
```

Then verify everything is wired up:

```text
/agy:setup
```

If `agy` is missing, `/agy:setup` offers to install it via the official
installer:

```bash
curl -fsSL https://antigravity.google/cli/install.sh | bash
```

If `agy` is installed but not logged in, run `agy login` in your terminal
(`--no-browser` over SSH) — or export `GEMINI_API_KEY`.

## Updating

When a Claude Code session starts, the plugin checks whether a newer version
has been published to this repo and, if so, shows a one-line notice. To update:

```bash
claude plugin marketplace update agy-plugin-cc
claude plugin update agy@agy-plugin-cc
```

Then restart Claude Code. The check fetches
[`plugin.json`](./plugins/agy/.claude-plugin/plugin.json) from GitHub at most
once a day, times out after 3 seconds, and never blocks your session. Turn it
off with `export AGY_NO_UPDATE_CHECK=1`.

## Usage

### Ask a quick question

```text
/agy:ask explain the difference between Go channels and Rust async in one paragraph
```

Returns Antigravity's response verbatim, followed by a
`[agy] conversation: <id>` line.

### Follow up in the same agy conversation

Pass that id back with `--conversation` to continue where agy left off, with
its full history:

```text
/agy:ask --conversation 5c9b18f9-... now write tests for the function you proposed
/agy:delegate --conversation 5c9b18f9-... also update the README for that change
```

Set `AGY_PLAIN_OUTPUT=1` to get agy's raw text output without the
conversation line.

### Delegate a task to the `agy:runner` subagent

```text
/agy:delegate refactor the SQL queries in src/db/queries.go to use prepared statements
```

For long tasks, run in the background and let Claude Code notify you when it
finishes:

```text
/agy:delegate --background investigate why integration tests are flaky in CI
```

You can also delegate by talking to Claude:

```text
Ask agy to look at this file and suggest a simpler design.
```

The plugin's selection rules route through the `agy:runner` subagent
automatically.

### See progress, then clean up

Every run prints its conversation id the moment agy starts and ends with a
one-line summary:

```text
[agy] conversation: 298deab3-… (started) — progress: ~/.cache/agy-plugin-cc/runs/….log
…agy's reply…
[agy] conversation: 298deab3-… (follow up with --conversation 298deab3-…)
[agy] summary: 5/5 steps · 5 tool calls (write_file×2, read_file×2, run_command×1) · edited: f1.txt, f2.txt · 25s · 22.5k tokens
```

Check on running or background work at any time:

```text
/agy:status                      # running runs + those finished in the last hour
/agy:status 298deab3-…           # one run's timestamped progress log
```

```text
running   298deab3-… · started 14s ago · updated 5s ago
  task:  Do these as separate tracked steps: 1) create f1.txt …
  steps 1/5 — now: Create f2.txt · 2 tool calls · edited: f1.txt, f2.txt
  last:  → write_file f2.txt
```

When the agy work for a task is done, Claude runs `/agy:cleanup` on its own
to remove the finished run records it created. You can run it too:
`--stop` also ends this session's runs that are still going, and `--all`
clears records from every session. agy keeps its own conversation history,
so `--conversation <id>` follow-ups still work after cleanup. To delete
those conversations for good as well, ask for it explicitly:

```text
/agy:cleanup --conversations
```

Only conversations the removed runs started are deleted. One that a run
merely resumed with `--conversation` may be yours, so it is kept. On agy
1.6.4+ this also gives the freed space in agy's conversation database back
to your disk.

### Keep plugin runs out of your own agy history

Every plugin run is a headless agy conversation, so it appears in agy's
`/resume` list and Agent View next to your own. On agy 1.6.4+ you can hide
them: in `agy`, open `/config` and turn off `Show Headless Sessions`
(`"showHeadlessSessions": false` in agy's `settings.json`). This applies to
runs started on 1.6.4 or later. `/resume <id>`, `agy --continue` and the
plugin's `--conversation <id>` follow-ups still reach them. Remote Control
lists, notifications and conversation search already leave them out until you
send a message in one interactively.

### Check your quota

```text
/agy:usage
```

```text
Gemini Models
  Models within this group: Gemini Helium, Gemini Hydrogen
  Weekly Limit        81% left · resets in 6d 10h
  Five Hour Limit     96% left · resets in 4h 57m
```

### Review the current diff

Stage or make some changes, then:

```text
/agy:review
/agy:review focus on error handling and concurrency safety
/agy:review --base main          # everything on this branch since main
```

Untracked files are included, scoped to the whole repo even from a
subdirectory. Very large diffs are handed to agy as a temporary file instead
of being inlined in the prompt. Reviews stop after 15 minutes by default
(`--print-timeout <dur>` or `AGY_PRINT_TIMEOUT` to change; `0` = no limit);
a timed-out run exits `124` and can be continued with `--conversation <id>`.

### Pick a specific model

```text
/agy:delegate --model gemini-helium-high fix the off-by-one in pagination
/agy:delegate --model gemini-4-hydrogen-xhigh write a high-coverage test for the cache layer
/agy:ask --model gemini-4-hydrogen-xhigh "explain Go's escape analysis"
/agy:review --model gemini-helium-high
/agy:research --model gemini-4-hydrogen-xhigh compare CRDT libraries for offline sync
```

Pass either the model's exact identifier (e.g. `gemini-4-hydrogen-xhigh`,
`gemini-helium-high`) or canonical display label (e.g.
`"Gemini Hydrogen (XHigh)"`). Run `/agy:models` to view all available
models alongside curated recommendations. The list depends on your account
and sign-in method; Claude, Gemini Flash and GPT-OSS models appear only for
some.

Tune reasoning depth on any call with `--effort none|low|medium|high|xhigh|max`:

```text
/agy:ask --effort high is this lock-free queue actually linearizable?
```

If no `--model` is given, the wrapper omits the flag and `agy` uses its own
default. Project-local `AGENTS.md` and `GEMINI.md` files are read directly
by `agy` and unaffected by this plugin.

### Delegate a deep research investigation

```text
/agy:research what's the current state of WebGPU support across browsers in 2026?
/agy:research --background --model gemini-4-hydrogen-xhigh survey post-quantum signature schemes used in TLS
```

The command wraps your topic in a research-oriented preamble (background,
key findings, caveats, sources) and delegates to `agy:runner`. Long
investigations work well in `--background`.

### Generate an image

```text
/agy:image a minimalist dark-mode login mockup, blue accent color
/agy:image --name hero --output ./assets/hero.png isometric illustration of a developer at a desk
```

Hands the request to `agy`'s built-in `image-generator` subagent. The image
is written to the Antigravity artifacts dir (e.g.
`~/.gemini/antigravity-cli/brain/<uuid>/<name>.jpg`). Pass `--output` if
you want the wrapper to copy it next to your project; if the extension you
ask for differs (e.g. `.png`), it is converted with `sips` (macOS) or
ImageMagick.

## How it works

Under the hood, the plugin is a thin wrapper around your local `agy` install:

```
Claude Code  →  /agy:*  →  agy:runner subagent  →  agy-run.sh  →  agy -p "..."
```

- The plugin does **not** ship its own Antigravity runtime — it uses your
  local `agy` binary, your local auth, and your local config.
- The wrapper script
  ([`plugins/agy/scripts/agy-run.sh`](./plugins/agy/scripts/agy-run.sh))
  handles binary discovery, auth detection and exit codes. Auth is checked
  by asking agy itself (`agy models`, once per Claude session), since a
  Google sign-in lives in the OS keychain.
- It runs agy with `--output-format stream-json`;
  [`agy-stream.py`](./plugins/agy/scripts/agy-stream.py) turns the events
  into the early conversation id, the per-run progress log behind
  `/agy:status`, the reply and the `[agy] summary:` line. Actions agy was
  denied are printed as `[agy] denied actions` on stderr.
- Exit codes: `3` (with an `[agy] error:` line) when agy reports a
  model/agent error such as no model capacity — even when agy itself exits
  0 — or the run ended without a result; `124` when `--print-timeout` cut
  the run short.
- `/agy:ask` and `/agy:review` stay read-only by passing agy a per-run
  `--settings` override that denies its file-edit tools (`write_file`, `edit_file`),
  keeping your own permission rules. Headless agy otherwise runs in Auto
  mode (agy 1.5.7+), which approves workspace edits.
- The `agy:runner` subagent is a *forwarder*: it invokes the wrapper exactly
  once per request and returns Antigravity's output verbatim. It runs on
  `haiku`, since forwarding needs no heavy reasoning. No
  reinterpretation.

## Built-in guidance for Claude

A `SessionStart` hook ([`session-guide.sh`](./plugins/agy/scripts/session-guide.sh))
adds a short "which agy command and flag to use when" guide to Claude's
context on startup, resume, `/clear` and compaction. It tells Claude, for
example, to reuse `--conversation <id>` for follow-ups instead of `-c`, when
to raise `--effort`, when to use `--base` or `--json-schema`, how to
handle exit codes `3` and `124`, to check background work with
`/agy:status` and quota with `/agy:usage`, and to run `/agy:cleanup` when it is done with agy for a
task. The longer version lives in the
`agy:usage-guide` skill. Turn the hook off with
`export AGY_NO_SESSION_GUIDE=1`.

A second hook ([`session-models.sh`](./plugins/agy/scripts/session-models.sh))
adds the model ids your account can use right now, so Claude only picks models
that exist. It runs `agy models` when a session starts, resumes or is cleared
(about 2 seconds, at most 8) and reuses that list after compaction. If agy
can't answer, Claude gets the last known list, marked with its date. Turn it
off with `export AGY_NO_SESSION_MODELS=1`.

## Configuration

`agy` stores its preferences (selected model, theme, telemetry, trusted
workspaces) in `~/.gemini/antigravity-cli/settings.json`. Project-local
`AGENTS.md` / `GEMINI.md` files are read directly by `agy`. This plugin
doesn't override or shadow any of that — drop config files where `agy`
expects them and they'll be picked up.

Environment variables the plugin reads:

| Variable | Effect |
| :--- | :--- |
| `AGY_PRINT_TIMEOUT` | Time limit for every call (`0` = none); overrides the review (15m) and image (10m) defaults |
| `AGY_PROGRESS=1` | Also stream progress lines (steps, tool calls) to stderr live |
| `AGY_STREAM=0` | Use a single `--output-format json` result instead of stream-json (no progress log or summary) |
| `AGY_PLAIN_OUTPUT=1` | agy's raw text output, without the conversation line |
| `AGY_REVIEW_MAX_INLINE_BYTES` | Diff size above which `/agy:review` hands agy a file (default 200000) |
| `AGY_NO_SESSION_GUIDE=1` | Turn off the SessionStart usage guide |
| `AGY_NO_SESSION_MODELS=1` | Turn off adding the live model list at session start |
| `AGY_NO_UPDATE_CHECK=1` | Turn off the daily update check |

Local files the plugin writes: run records (progress log + status JSON,
owner-only) in `~/.cache/agy-plugin-cc/runs/`, kept two days or until
`/agy:cleanup`; and a per-session copy of `agy models` in
`~/.cache/agy-plugin-cc/`.

The `--model <model>` flag on `/agy:ask`, `/agy:delegate`, `/agy:research`,
`/agy:review`, and `/agy:image` forwards straight through to `agy`'s own native
`--model` flag for that one call — no config file is touched, so a TUI session
running in parallel is unaffected.

## FAQ

### Do I need an Antigravity subscription?

You need whatever account `agy` accepts: Google AI Pro, Ultra, Code Assist
Standard/Enterprise, or an enterprise GCP project. See the
[Antigravity docs](https://antigravity.google/docs/cli-overview) for details.

### Does this plugin send data anywhere other than what `agy` sends?

No. The plugin runs `agy` locally over a Bash wrapper. The wrapper only reads
filesystem paths and your shell environment. Your prompts go directly to
Google through `agy`'s normal channels. The only other request the plugin
makes is the daily update check — a plain download of `plugin.json` from
`raw.githubusercontent.com` that sends nothing about you or your code
(disable with `AGY_NO_UPDATE_CHECK=1`).

### Why a Bash wrapper and not an MCP server?

Starting agy costs about 2 seconds per call, which is small next to tasks
that run for minutes, so a long-running server gains little. Plugin
commands and skills only load into Claude's context when used, while MCP
tool definitions sit there in every session. And a reply on Google's
developer forum (not confirmed as official) says that wrapping `agy -p` in
an MCP server for third-party agents is not permitted, while running it
from your own scripts is ordinary CLI use. Check Antigravity's current
terms for your account.

### Can I keep using Antigravity outside this plugin?

Yes — the plugin uses your local install. Running `agy` directly in a
terminal keeps working exactly as before.

### Why a subagent instead of just a slash command?

Subagents in Claude Code can run in the background and report back when
finished. That is the workflow you want when you "hand this off to another
model and keep working" — which is the whole point of delegating to `agy`.

## Inspiration

Inspired by
[`openai/codex-plugin-cc`](https://github.com/openai/codex-plugin-cc), which
does the same thing for Codex. This plugin is intentionally smaller.

## License

[MIT](./LICENSE).
