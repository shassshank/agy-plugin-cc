# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.1] - 2026-12-25

Checked against Antigravity CLI 1.6.4. Its changes need no changes to how the
plugin calls agy; 1.6.2 stays the oldest recommended version.

### Added
- How to hide plugin runs from agy's `/resume` list and Agent View without
  deleting them: `Show Headless Sessions` in agy's `/config` (agy 1.6.4+).
- Guidance: before agy 1.6.4, a video or audio time range starting past the
  end of the file could break the rest of that conversation.

### Fixed
- `agy-run.sh ask` and `review` accept the prompt after agy-native flags
  (`ask --effort low "question"`). `ask` used to stop with "requires a
  prompt", and `review` passed the focus text to agy as a stray argument.
- The plugin description lists `/agy:usage`, `/agy:status` and
  `/agy:cleanup`, and the website gives the right number of commands.

## [1.0.0] - 2026-12-23

Brings the plugin up to date with Antigravity CLI 1.6.3 (tested on 1.6.3).

### Added
- `/agy:usage` (`agy-run.sh usage`): remaining account quota per model
  group and when each limit resets, from `agy usage --json` (agy 1.5.22+).
- `/agy:cleanup --conversations`: also permanently deletes the agy
  conversations the removed runs started, using `agy conversations clean`
  (agy 1.5.19+). Conversations a run only resumed, or that a running run
  still uses, are kept, as are those of runs recorded before this version.
- Claude sees the models available on your account in every session: a new
  SessionStart hook (`session-models.sh`) adds the live `agy models` ids to
  its context. `AGY_NO_SESSION_MODELS=1` turns it off.
- `/agy:models --refresh` refetches the list cached for the session.
- Guidance: agy reads PDFs, Office files, spreadsheets, audio and video by
  path (agy 1.6.1+); retry an exit `3` only when agy's `AGY_ERROR` line says
  `"retryable":true`; check `/agy:usage` before large delegations.

### Changed
- `/agy:help` lists every command with what it is for and an example. The
  full reference (flags, exit codes, settings) moved to `/agy:help --all`.
- Model guidance and examples use the Gemini Helium and Gemini Hydrogen
  lines. Claude, Gemini Flash and GPT-OSS models are described as available
  only on some accounts.
- `/agy:setup` and the "not authenticated" error point to `agy login`
  (`--no-browser` over SSH).
- `/agy:setup` recommends agy 1.6.2 or newer: older versions can hang when a
  run ends with an error, or silently delete text on a malformed file edit.
- `--effort none` is documented; agy rejects levels a model does not offer.

### Fixed
- `/agy:models` compares versions that sit in the middle of a model id
  (`gemini-4-hydrogen-high`), so an older generation is marked as such.
- `ask --read-only` works after agy-native flags too; agy used to reject it
  as an unknown flag.
- An unknown `--conversation` id no longer prints a "follow up with" line
  for the conversation that does not exist.

## [0.0.9] - 2026-11-25

### Added
- `/agy:cleanup` (`agy-run.sh cleanup [--stop] [--all] [<id>...]`): removes
  the run records `/agy:status` shows. By default only finished runs started
  by the current Claude session; `--stop` also ends that session's running
  agy runs; `--all` covers every session. agy's own conversation history is
  kept (agy has no headless delete), so `--conversation <id>` still works.
- The SessionStart guide and the usage-guide skill tell Claude to run
  `/agy:cleanup` itself once it is done using agy for a task.
- Run records now note the Claude session and wrapper process that started
  them.

### Changed
- `agy:usage-guide` skill: covers `/agy:status` and `/agy:cleanup` (also in
  its trigger description), a "Read-only vs. editing" section (`/agy:ask`
  and `/agy:review` read-only, delegate/research editing in Auto mode,
  `--mode plan` to approve first), and no longer mentions Pro tiers.
- `/agy:delegate` and `/agy:research` tell Claude to keep the
  `[agy] summary:` line, check background runs with `/agy:status`, and run
  `/agy:cleanup` when done.
- README: read-only notes, a "See progress, then clean up" section,
  updated "How it works", an environment-variable table, the local files
  the plugin writes, and a "Why not an MCP server?" FAQ. The plugin README
  layout and the landing page (now ten command tiles) list the new
  commands and scripts.

## [0.0.8] - 2026-11-25

Live progress for agy runs, built on agy's `--output-format stream-json`.

### Added
- `/agy:status` (`agy-run.sh status [--all] [<id>]`): shows running and
  recent agy runs, background delegations included, with agy's step
  checklist (`steps 2/5 — now: …`), tool calls, edited files and the latest
  activity. With a conversation or run id it prints that run's progress
  log. Run history is kept for two days in
  `~/.cache/agy-plugin-cc/runs/`.
- Every run prints `[agy] conversation: <id> (started)` on stderr as soon
  as agy starts, so a run that is killed or cut off can still be resumed
  with `--conversation <id>`.
- An `[agy] summary:` line at the end of each run: steps done, tool calls
  by name, edited files, duration and tokens.
- `AGY_PROGRESS=1` streams the progress lines to stderr live (useful with
  a backgrounded Bash call).

### Changed
- The wrapper runs agy with `--output-format stream-json` and processes the
  events in the new `scripts/agy-stream.py`. The reply, the
  `[agy] conversation:` line, `structured_output` handling and the exit
  codes (`3`, `124`) are unchanged. `AGY_STREAM=0` restores the single
  `--output-format json` result.

## [0.0.7] - 2026-11-25

Brings the plugin up to date with Antigravity CLI 1.5.16 (tested on 1.5.16).

### Fixed
- Google sign-ins were reported as "not authenticated", blocking every
  command. agy keeps the sign-in in the OS keychain and writes a token file
  only as a fallback, but the wrapper only looked for the file. It now asks
  agy itself (`agy models`, about a second, cached for the session; it also
  fills the `/agy:models` cache) and recognises `AGY_ADC_AUTH`. A signed-out
  user still gets exit `1` at once instead of agy's 60-second login wait.
- `/agy:review` and `/agy:ask` could edit files. Since agy 1.5.7, headless
  runs default to Auto mode, which approves workspace edits. Reviews now
  always run with agy's file-edit tool (`write_file`) denied through a
  per-run `--settings` override; `/agy:ask` does the same through the new
  wrapper flag `--read-only`. Your own `permissions` rules are kept. Pass
  your own `--settings` to replace the guard.
- `/agy:models` gave `xhigh` models (Gemini 4 Hydrogen XHigh) a generic
  description and called `high` the strongest tier even when `xhigh` exists.

### Added
- `/agy:setup` warns when agy is older than 1.5.13, which could report a
  successful run as an error (exit `3`) after a retried model request.
- Docs cover Auto mode, `--mode accept-edits`, `--settings`, the
  `-r`/`--resume` aliases (1.5.16) and the newer `acp`/`mic-serve`
  subcommands.

### Changed
- Model guidance names Gemini 4 Hydrogen (`gemini-4-hydrogen-high` /
  `-xhigh`) instead of the Gemini Pro ids that agy no longer offers.

## [0.0.6] - 2026-11-09

Makes Claude's use of the plugin cheaper and covers newer agy 1.5 features.

### Added
- Token-efficiency guidance in the `agy:usage-guide` skill and the
  SessionStart guide: reuse `--conversation`, reference files by path, ask
  for compact output, match model and effort to the task, use
  `--background` for long work, plan before big edits.
- `--mode plan` is documented for "plan first" work. On agy 1.5.3 headless
  runs, agy now writes a plan and stops without editing; a follow-up with
  `--conversation <id>` carries it out.
- `--disable-slash-commands` is documented for prompts that start with `/`
  but are not agy skills.
- The wrapper prints `[agy] denied actions (N)` on stderr when agy's JSON
  result lists actions it was not allowed to take.

### Changed
- The `agy:runner` subagent now runs on `haiku` instead of `sonnet`. It only
  forwards one wrapper call, so the cheaper model is enough.

### Fixed
- Docs no longer claim `--mode plan` is ignored in headless runs.

## [0.0.5] - 2026-11-09

Brings the plugin up to date with Antigravity CLI 1.5.x (tested on 1.5.3).

### Fixed
- Print timeouts were reported as model errors (exit `3`) instead of exit
  `124` on agy 1.5.0+, which now exits `3` when `--print-timeout` cuts a
  turn short. The wrapper now reads `finished_reason: "print_timeout"` from
  agy's JSON result (agy 1.4.11+), falls back to the stderr
  `[agy] print timeout after` line on older versions, and exits `124` with
  the follow-up hint whatever agy's own exit code was.
- `/agy:models` gave `claude-sonnet-4-6` a generic description; ids with no
  tier token now take it from the display label, e.g. `(Thinking)`.

### Changed
- Docs and examples no longer name `gemini-3.1-pro-high`, which is not
  offered to every account. They now say that `agy models` depends on how
  you sign in.

## [0.0.4] - 2026-10-08

Brings the plugin up to date with Antigravity CLI 1.3.x.

### Added
- Multi-turn follow-ups: `/agy:ask`, `/agy:delegate`, `/agy:research` and
  `/agy:review` now end with `[agy] conversation: <id>`; pass
  `--conversation <id>` on the next call to resume that agy conversation with
  its full history. The wrapper runs agy with `--output-format json` to get
  the id (requires `python3`; `AGY_PLAIN_OUTPUT=1` restores raw text output).
- `/agy:review --base <ref>` reviews everything since the merge base with
  `<ref>` (committed branch work plus uncommitted edits).
- `--effort <low|medium|high|xhigh|max>` documented and forwarded on all
  agy-backed commands.
- `/agy:help` now lists useful agy-native flags, follow-up usage, and exit
  codes, plus agy's newer subcommands (`agents`, `mcp`, `remote-control`).
- Session guide: a `SessionStart` hook (startup, resume, `/clear`,
  compaction) injects a compact guide telling Claude which `/agy:*` command
  and flags to use when (`--conversation` for follow-ups, never `-c`;
  `--effort` levels; `--base`; `--json-schema`; `--print-timeout`; exit-code
  handling). Disable with `AGY_NO_SESSION_GUIDE=1`. The `agy:usage-guide`
  skill gains a matching flag-selection table.
- Default print timeouts: `/agy:review` 15m, `/agy:image` 10m (ask,
  delegate and research stay unlimited). `AGY_PRINT_TIMEOUT` overrides all
  of them (`0` = no limit). agy reports a timeout only on stderr, so the
  wrapper detects it and exits `124`.

### Fixed
- Auth detection checked `ANTIGRAVITY_API_KEY`, which `agy` never reads, so
  users signed in only via `GEMINI_API_KEY` were reported as unauthenticated.
  The wrapper and `/agy:setup` now use `GEMINI_API_KEY` (and
  `GOOGLE_API_KEY`).
- agy can exit 0 even when a run ends on a model error (e.g. `No capacity
  available for model …`). The wrapper now reads the JSON status, prints the
  error, and exits `3`, while still printing any partial response.
- `/agy:review` ignored untracked (newly created) files; they are now
  included as new-file diffs.
- `/agy:review` on very large diffs could fail with "Argument list too long";
  diffs over ~200 KB (`AGY_REVIEW_MAX_INLINE_BYTES`) are now handed to agy as
  a temporary file.
- `/agy:review` with no focus text now invokes the wrapper with
  `</dev/null`, so it can never block waiting on an open stdin.
- `/agy:image --output out.png` copied agy's JPEG bytes into a `.png` file;
  the wrapper now converts formats with `sips` or ImageMagick, or warns when
  it cannot.
- `--json-schema` replies printed agy's raw `response` (with extra
  `toolAction`/`toolSummary` keys); the wrapper now prints the clean
  `structured_output` object.
- `/agy:image` ignored agy model errors (exit 0); it now goes through the
  same error handling and exits `3`. It also died silently under
  `set -o pipefail` whenever agy's reply had no image path, so the
  "no IMAGE_PATH" warning never appeared; fixed.
- OAuth detection now requires agy's token file instead of only its data
  directory, so a signed-out machine is no longer reported as ready.
- `/agy:review` from a subdirectory now scopes tracked and untracked files
  to the same repo root; the inline-size limit is measured in bytes rather
  than characters; the large-diff temp directory is removed on Ctrl-C or
  kill as well.
- Stale docs: headless runs no longer have a 5-minute default timeout (agy
  removed it), image generation now goes through agy's `image-generator`
  subagent, and exit code `3` is documented.

## [0.0.3] - 2026-09-23

### Added
- Session-start update check: a `SessionStart` hook compares the installed
  plugin version with the latest `plugin.json` on GitHub (cached for 24h,
  3-second timeout) and shows a notice with the update commands when a newer
  version is available. Disable with `AGY_NO_UPDATE_CHECK=1`.

## [0.0.2] - 2026-09-08

### Added
- New `/agy:models` slash command and wrapper `models` subcommand to query
  `agy models` and display a clean table of available models alongside curated
  recommendations and use-case blurbs.
- Uniform `--model <value>` flag support on `/agy:review` and `/agy:image`,
  forwarded straight through to `agy`'s native `--model` flag.

### Fixed
- Fixed crash in `agy-run.sh`'s `cmd_image` where `positional` empty array expansion
  under `set -u` failed with "unbound variable" on macOS bash 3.2.
- Fixed issue where `--model` was silently dropped by `/agy:delegate` and
  `/agy:research` commands; prompt text now preserves `--model <name>` at the
  front when handed to the `agy:runner` subagent.
- Fixed shell-injection and fragile-quoting risks across `/agy:ask`,
  `/agy:review`, `/agy:image`, `agy:runner`, and `antigravity-cli` runtime skill
  by passing prompt, focus, and description bodies via stdin using single-quoted
  heredocs (`<<'PROMPT_EOF2'`).
- Fixed `cmd_ask`/`cmd_review` swallowing an agy-native passthrough flag
  (e.g. `--sandbox`) as the literal prompt/focus text and silently dropping
  the real stdin/heredoc body. A leading `-` on the first remaining arg now
  routes to stdin instead of being consumed as positional text.

## [0.0.1] - 2026-09-08

### Added
- Initial release of `agy-plugin-cc`, a Claude Code plugin marketplace for
  the `agy` plugin — a wrapper around Google's Antigravity CLI (`agy`).
- `/agy:setup` — verify `agy` install and authentication; offer to install
  if missing.
- `/agy:ask [--model <alias>] <prompt>` — one-shot `agy -p` prompt,
  returned verbatim.
- `/agy:delegate [--background] [--model <alias>] <task>` — hand a task to
  the `agy:runner` subagent.
- `/agy:research [--background] [--model <alias>] <topic>` — deep-research
  investigation via `agy:runner`.
- `/agy:review [focus]` — pipe the current `git diff` into `agy` for review.
- `/agy:image [--name <slug>] [--output <path>] <description>` — generate
  an image via `agy`'s built-in `generate_image` tool.
- `/agy:help` — index of every `/agy:*` command, supported `--model`
  aliases, and canonical model names.
- `agy:runner` subagent — thin forwarding wrapper around the Antigravity
  CLI, plus the internal `antigravity-cli` runtime skill.
- `agy-run.sh` — bash wrapper handling binary discovery, auth detection,
  and exit codes.
- `--model <alias>` support on `/agy:ask`, `/agy:delegate`, and
  `/agy:research`, forwarded straight through to `agy`'s own native
  `--model` flag. Alias table: `flash-low`, `flash-medium` (`flash-med`),
  `flash` (`flash-high`), `pro-low`, `pro` (`pro-high`), `sonnet`
  (`claude-sonnet`), `opus` (`claude-opus`), `gpt-oss` (`gpt-oss-120b`).
  Canonical model ids/labels are also accepted verbatim.
