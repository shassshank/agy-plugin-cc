---
name: usage-guide
description: Use when deciding whether to delegate a task to the agy plugin (Google Antigravity CLI) instead of handling it directly, when picking which agy command, model, or flag (--effort, --conversation, --print-timeout, --base, --json-schema, --mode) to use, when checking on a running or background agy task (/agy:status) or the remaining agy quota (/agy:usage), or when finishing agy work and cleaning up (/agy:cleanup).
---

# agy Usage Guide

Decision aid for delegating tasks from Claude Code to Google Antigravity CLI (`agy`).

## When to reach for agy
- **Independent code review**: Run `/agy:review` to get an un-anchored, second-opinion code review on your local diff from a different model family before committing.
- **Image generation**: Use `/agy:image` to create assets, diagrams, or UI mockups via Google Imagen (this plugin's only image-generation path).
- **Model diversity & sanity checks**: Delegate difficult debugging problems, math/logic proofs, or architecture validation to Gemini models via `/agy:ask` or `/agy:delegate`.
- **Background research**: Offload deep investigations and exploration with `/agy:research --background` to continue local development without blocking this session.
- **Multimodal reasoning**: Analyze screenshots, UI layouts, or visual artifacts by passing image paths to Gemini's native multimodal context.
- **Documents and media**: agy reads PDFs, Office/OpenDocument files, spreadsheets, audio and video from a path (agy 1.6.1+, within the model's supported formats). Name the pages, sheet or time range that matters. Before agy 1.6.4, a time range starting past the end of a clip could break the rest of that conversation; if it did, start a new one.

## When NOT to delegate
- **Trivial edits & quick lookups**: Simple file reads, regex searches, small typos, or single-line fixes are faster to execute directly in-session without CLI handoff latency.
- **Tasks requiring Claude's conversation history**: agy cannot see this Claude Code conversation; keep tasks that rely on recent conversational context here, or spell that context out in the prompt.
- **Tight iterative workflows**: Tasks requiring step-by-step clarification or frequent back-and-forth steering should remain in the primary session.

## Follow-ups
Every `/agy:ask`, `/agy:delegate`, `/agy:research` and `/agy:review` run ends with `[agy] conversation: <id>`. Pass `--conversation <id>` on the next call to continue that agy conversation with its full history ("now also fix the tests", "expand section 2") instead of re-sending context.

## Read-only vs. editing
- `/agy:ask` and `/agy:review` run read-only: the wrapper denies agy's file-edit tools (`write_file`, `edit_file`) for the run. Reads and shell commands still work, so this guards against edits but is not a sandbox.
- `/agy:delegate` and `/agy:research` can edit. Headless agy runs in Auto mode (agy 1.5.7+): workspace edits are approved and commands run in agy's terminal sandbox.
- User wants to approve before agy edits: `--mode plan` first, then `--conversation <id>` "proceed".
- User wants agy to fix what a review found: `/agy:delegate --conversation <review id> fix what you found`.

## Command-to-task mapping
| Command | Task Shape |
| :--- | :--- |
| `/agy:ask` | One-shot Q&A, conceptual questions, and quick second opinions. Read-only: agy's file-edit tool is denied. |
| `/agy:delegate` | Discrete, self-contained coding, refactoring, or debugging tasks. agy edits files without asking (Auto mode). |
| `/agy:research` | Structured codebase and topic investigations, with optional background support. |
| `/agy:review` | Independent, read-only review of uncommitted changes (incl. untracked files), or a whole branch with `--base main`. |
| `/agy:image` | Prompt-based image and visual asset generation via Imagen. |
| `/agy:models` | Inspect live available models with curated use-case blurbs. |
| `/agy:usage` | Remaining account quota per model group, with reset times. Costs no quota. |
| `/agy:status` | Progress of running and recent agy runs, background delegations included; `/agy:status <id>` for one run's log. |
| `/agy:cleanup` | Remove this session's finished run records once the agy work is done (`--stop` ends a run of yours you no longer need). |
| `/agy:help` | Every command and what it is for; `--all` adds flags, exit codes and settings. |

## Model-selection strategy
A SessionStart hook puts the live model ids in your context ("agy models available in this session"): pass only those to `--model`. `/agy:models` shows them with recommended uses, and `--refresh` refetches them; the list depends on how the user signs in (Google account, API key or Vertex AI), so don't assume a model id exists without checking. Use `--effort none|low|medium|high|xhigh|max` to tune reasoning depth on any call; agy rejects a level the model does not offer. Rule of thumb:
- **Fast lookups & simple edits**: a low tier (`gemini-helium-low`, `gemini-4-hydrogen-low`).
- **Strong general default**: `gemini-4-hydrogen-high` or `gemini-helium-high`.
- **Hard multi-step & architecture**: the top tier `agy models` lists (e.g. `gemini-4-hydrogen-xhigh`).
- **Other families**: Gemini Flash (`gemini-*-flash-*`), Claude (`claude-*`) and GPT-OSS (`gpt-oss-*`) are listed only for some accounts and sign-in methods. Use them for a second opinion when `/agy:models` shows them.
- **Quota**: models in one group share a weekly and a 5-hour limit, and pricier tiers use it faster. Check `/agy:usage` before large or repeated delegations.

## Flag-selection rules
Flags go before the prompt text; the wrapper forwards them to `agy`. A compact version of these rules is also injected into every session by the plugin's SessionStart hook (`AGY_NO_SESSION_GUIDE=1` turns it off).

| Situation | Use | Avoid |
| :--- | :--- | :--- |
| Follow-up on earlier agy work ("now also…", "fix what you found") | `--conversation <id>` from the previous `[agy] conversation:` line | `-c` / `--continue` (resumes the user's latest agy conversation, possibly their own terminal session); re-sending all context |
| Lookup, trivial edit, quick sanity check | `--effort low`, a low model tier | `--effort max` |
| Hard debugging, architecture, research, review of risky code | `--effort high` (or `xhigh`) | — |
| Ordinary task | omit `--effort` and `--model` | guessing model ids — check `/agy:models` |
| Delegation that must not run unbounded | `--print-timeout 20m` (review defaults to 15m, image to 10m, others unlimited) | — |
| Review a whole branch, not just uncommitted edits | `/agy:review --base main` | — |
| Need machine-readable output | `--json-schema '<object schema>'` (wrapper prints the structured object) | parsing free text |
| Task needs files outside the repo | `--add-dir <path>` | — |
| "Plan first, don't edit yet" | `--mode plan`; agy writes a plan and stops. Carry it out with `--conversation <id>` "proceed" (no `--mode plan`) | relying on prompt wording alone |
| Prompt text starts with `/` but isn't an agy skill (e.g. a path) | `--disable-slash-commands` | letting agy expand it as one of its own slash commands |
| User asked for restricted / unattended execution | `--sandbox` / `--dangerously-skip-permissions` | either one unprompted |
| Long task, user wants to keep working | `--background` on `/agy:delegate` or `/agy:research` | — |
| Done using agy for the current task (results relayed, nothing pending) | `/agy:cleanup` — removes this session's finished run records; `--conversation <id>` still works afterwards | leaving records behind; `--all` or `--stop` unless the user asked or you abandoned a run of yours |
| Large or repeated delegations, or a quota error | `/agy:usage` for what is left and when it resets | retrying into an exhausted limit |
| User wants agy's conversations gone too | `/agy:cleanup --conversations` (permanent; only those the plugin started) | using it unprompted |
| User finds plugin runs cluttering agy's `/resume` list or Agent View | agy's `/config` → `Show Headless Sessions` off (agy 1.6.4+); follow-ups by id still work | deleting conversations just to hide them |
| "How is the agy task going?" / checking a background delegation | `/agy:status` (step progress, tool calls, edited files, last activity); `/agy:status <id>` for its log | waiting blindly, or starting a second copy |

## Token efficiency
Each handoff costs the prompt you write plus agy's full reply, which is relayed verbatim into this conversation. Keep both small:
- **Reuse conversations**: follow-ups go through `--conversation <id>`; never re-send context agy already has.
- **Reference, don't paste**: give file paths and let agy read the repo (`--add-dir` for outside paths). Don't paste file contents or diffs; `/agy:review` collects the diff itself.
- **Ask for compact output**: request a short summary or a list of changed files, or use `--json-schema` for exactly the fields you need.
- **Match model and effort to the task**: a low tier or `--effort low` for lookups and trivial edits. Reserve `high`/`xhigh`/`max` and the top model tiers (`*-xhigh`) for genuinely hard problems.
- **Don't block on long work**: `--background` on `/agy:delegate` and `/agy:research`, with `--print-timeout` to bound runaway runs.
- **Plan before big edits**: `--mode plan` lets you check agy's approach cheaply before it touches files.
- The `agy:runner` subagent runs on `haiku` because it only forwards one wrapper call. Don't give it reasoning work.
- Skip agy for tasks that need this conversation's context unless you can state that context in a few lines.

## Cleaning up
When the agy work for a task is finished and its results are relayed, run `/agy:cleanup` (or `bash "${CLAUDE_PLUGIN_ROOT}/scripts/agy-run.sh" cleanup`). It deletes only finished runs started by this Claude session and keeps running ones. If you started a background run you no longer need, end it with `/agy:cleanup --stop <id>`. Don't wait for the user to ask. agy's own conversation history stays, so later follow-ups with `--conversation <id>` still work.

## Handling results
- Relay agy's output verbatim, including the `[agy] conversation:` line.
- Exit `3`: model/agent error (e.g. no capacity). Relay the `[agy] error:` line. Retry once only if the `AGY_ERROR` line says `"retryable":true`; otherwise suggest another `--model`, or check `/agy:usage` for a quota error.
- Exit `124`: print timeout hit; the reply is partial. Continue with `--conversation <id>` or retry with a longer `--print-timeout`.
- Exit `1` "not authenticated" or `127`: tell the user to run `/agy:setup`.
- Every run prints `[agy] conversation: <id> (started)` on stderr as soon as agy starts, so even a killed run can be resumed with `--conversation <id>`; it ends with an `[agy] summary:` line (steps, tool calls, edited files, time, tokens). Use the summary's "edited:" list instead of asking agy which files it changed.
- `[agy] denied actions` on stderr: agy was blocked from some actions (permissions or policy). Tell the user what was skipped; don't silently retry with `--dangerously-skip-permissions`.

See `/agy:help --all` for full flag syntax and `/agy:models` for the live model list.
