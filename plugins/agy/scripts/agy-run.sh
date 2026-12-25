#!/usr/bin/env bash
# agy-run.sh — Claude Code wrapper around Google Antigravity CLI (`agy`).
# Subcommands: check | ask | review | image | models | usage | status | cleanup | help.
# `--model` is passed straight through to agy's own native --model flag.

set -euo pipefail

find_agy() {
  if command -v agy >/dev/null 2>&1; then
    command -v agy
    return 0
  fi
  for candidate in \
      "$HOME/.local/bin/agy" \
      "/opt/antigravity/bin/agy" \
      "/usr/local/bin/agy"; do
    if [ -x "$candidate" ]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

auth_status() {
  # agy reads GEMINI_API_KEY or GOOGLE_API_KEY (GOOGLE_API_KEY wins when
  # both are set), or Application Default Credentials with AGY_ADC_AUTH.
  # Google sign-in lives in the OS keychain (macOS Keychain, Windows
  # Credential Manager) and only falls back to a token file when the
  # keychain is unavailable, so a missing file proves nothing: ask agy
  # itself with `agy models`, which fails fast with "Please sign in" when
  # signed out (an unauthenticated `agy -p` instead waits 60s for a browser
  # login). The probe's output seeds the per-session models cache, and a
  # cached list means this session already proved the sign-in works.
  if [ -n "${GEMINI_API_KEY:-}" ] || [ -n "${GOOGLE_API_KEY:-}" ]; then
    echo "api-key"; return
  fi
  if [ -n "${AGY_ADC_AUTH:-}" ]; then
    echo "adc"; return
  fi
  if [ -s "$HOME/.gemini/antigravity-cli/antigravity-oauth-token" ] \
      || [ -s "$(models_cache_file)" ]; then
    echo "oauth"; return
  fi
  local path out rc=0
  path="${1:-$(find_agy | head -n1)}" || { echo "unknown"; return; }
  out="$("$path" models 2>&1 </dev/null)" || rc=$?
  if [ "$rc" -eq 0 ] && printf '%s\n' "$out" | grep -q $'\t'; then
    printf '%s\n' "$out" | grep $'\t' > "$(models_cache_file)" 2>/dev/null || true
    echo "oauth"
  elif printf '%s' "$out" | grep -qiE 'sign in|log in|authenticat'; then
    echo "missing"
  else
    # Network trouble or an unexpected reply: let the real call decide.
    echo "unknown"
  fi
}

j_esc() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}

cmd_check() {
  if ! path="$(find_agy | head -n1)"; then
    cat <<JSON
{ "installed": false, "path": "", "version": "", "auth": "unknown",
  "error": "agy binary not found; install with: curl -fsSL https://antigravity.google/cli/install.sh | bash" }
JSON
    return 0
  fi
  version="$("$path" --version 2>/dev/null | head -n1 || echo unknown)"
  auth="$(auth_status "$path")"
  local warning=""
  if version_lt "$version" "$MIN_AGY_VERSION"; then
    warning="agy $version is older than $MIN_AGY_VERSION, the oldest version this plugin recommends; older versions can hang when a run ends with an error, or silently delete text on a malformed file edit. Update with: agy update"
  fi
  printf '{ "installed": true, "path": "%s", "version": "%s", "auth": "%s", "warning": "%s", "error": "" }\n' \
    "$(j_esc "$path")" "$(j_esc "$version")" "$(j_esc "$auth")" "$(j_esc "$warning")"
}

# Oldest agy release without a warning: 1.6.2 stopped print mode hanging
# when a run ends with an error mid-tool, and rejects file edits that lack
# their replacement text instead of deleting the matched text.
MIN_AGY_VERSION="1.6.2"

# version_lt A B: succeeds when x.y.z version A is older than B.
version_lt() {
  local va="${1%%[!0-9.]*}" vb="${2%%[!0-9.]*}"
  [ -n "$va" ] && [ -n "$vb" ] || return 1  # unparseable: don't warn
  local IFS=.
  local -a a=($va) b=($vb)
  local i
  for i in 0 1 2; do
    local x="${a[$i]:-0}" y="${b[$i]:-0}"
    case "$x$y" in ''|*[!0-9]*) return 1 ;; esac
    [ "$((10#$x))" -lt "$((10#$y))" ] && return 0
    [ "$((10#$x))" -gt "$((10#$y))" ] && return 1
  done
  return 1
}

require_ready() {
  if ! path="$(find_agy | head -n1)"; then
    echo "error: agy is not installed." >&2
    echo "       install: curl -fsSL https://antigravity.google/cli/install.sh | bash" >&2
    exit 127
  fi
  if [ "$(auth_status "$path")" = "missing" ]; then
    echo "error: agy is not authenticated." >&2
    echo "       run \`agy login\` in a terminal (add --no-browser over SSH), or export GEMINI_API_KEY" >&2
    exit 1
  fi
  echo "$path"
}

# read_only_settings: print a JSON object for agy's per-run `--settings`
# flag that denies the file-edit tool (`write_file`), so a review or a
# question cannot change the working tree. The `write_file` rule also covers
# agy's separate `edit_file` tool. Since agy 1.5.7 headless runs
# default to Auto mode, which approves workspace edits without asking.
# The user's own `permissions` from settings.json are carried over (in
# case agy replaces the whole object rather than merging it). Reads and
# shell commands stay allowed. Prints nothing when python3 is missing.
read_only_settings() {
  command -v python3 >/dev/null 2>&1 || return 0
  python3 - "$HOME/.gemini/antigravity-cli/settings.json" <<'PY'
import json, sys
perms = {}
try:
    with open(sys.argv[1], encoding="utf-8-sig") as f:
        loaded = json.load(f).get("permissions")
    if isinstance(loaded, dict):
        perms = loaded
except (OSError, ValueError, AttributeError):
    pass
deny = [r for r in perms.get("deny", []) if isinstance(r, str)]
if "write_file(*)" not in deny:
    deny.append("write_file(*)")
perms["deny"] = deny
print(json.dumps({"permissions": perms}, separators=(",", ":")))
PY
}

# has_settings_flag <args...>: succeeds when the caller already passed
# --settings (theirs wins; the read-only guard is then not added).
has_settings_flag() {
  local a
  for a in "$@"; do
    case "$a" in --settings|--settings=*) return 0 ;; esac
  done
  return 1
}

# add_read_only_guard <args...>: set READ_ONLY_ARGS to the extra agy args
# that block file edits (empty when the caller passed its own --settings,
# or python3 is missing).
add_read_only_guard() {
  READ_ONLY_ARGS=()
  if has_settings_flag "$@"; then
    echo "[wrapper] --settings was passed; not adding the read-only edit guard." >&2
    return 0
  fi
  local settings
  settings="$(read_only_settings)"
  [ -n "$settings" ] && READ_ONLY_ARGS=(--settings "$settings")
  return 0
}

runs_dir() {
  local d="${XDG_CACHE_HOME:-$HOME/.cache}/agy-plugin-cc/runs"
  mkdir -p "$d" 2>/dev/null && chmod 700 "$d" 2>/dev/null
  printf '%s' "$d"
}

# run_agy_stream <agy-path> <agy args...>: the default path of run_agy.
# Runs agy with --output-format stream-json and pipes the events through
# agy-stream.py, which prints the conversation id as soon as the run
# starts, keeps a progress log + status file per run (read by `status`),
# and finally prints the same reply / `[agy] conversation:` line / exit
# code that the single-JSON mode does. Expects run_agy's locals
# (timeout) to be visible.
run_agy_stream() {
  local path="$1"; shift
  local script_dir dir run_id log_file status_file label="" prev="" a
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  for a in "$@"; do
    if [ "$prev" = "-p" ]; then label="$a"; break; fi
    prev="$a"
  done
  label="${label%%$'\n'*}"
  label="${label:0:120}"

  # Note whether this run continues an existing conversation: `cleanup
  # --conversations` only deletes conversations the plugin itself started.
  local resumed=0
  for a in "$@"; do
    case "$a" in
      -c|--continue|--continue=*|-r|-r=*|--resume|--resume=*|--conversation|--conversation=*) resumed=1 ;;
    esac
  done

  dir="$(runs_dir)"
  run_id="$(date +%Y%m%d-%H%M%S)-$$"
  log_file="$dir/$run_id.log"
  status_file="$dir/$run_id.json"
  [ -d "$dir" ] || { log_file=""; status_file=""; }
  # Keep two days of run history.
  find "$dir" -maxdepth 1 \( -name '*.log' -o -name '*.json' \) -mtime +2 -delete 2>/dev/null || true

  local err_file rc=0 prc=0
  err_file="$(mktemp "${TMPDIR:-/tmp}/agy_err.XXXXXX")"
  set +e
  "$path" "$@" --output-format stream-json 2>"$err_file" \
    | AGY_RUN_LABEL="$label" AGY_CLAUDE_SESSION="${CLAUDE_CODE_SESSION_ID:-}" AGY_WRAPPER_PID="$$" AGY_RUN_RESUMED="$resumed" \
      python3 "$script_dir/agy-stream.py" "$log_file" "$status_file"
  local -a st=("${PIPESTATUS[@]}")
  set -e
  rc="${st[0]}"; prc="${st[1]:-0}"
  cat "$err_file" >&2
  local timed_out=0
  grep -q 'print timeout after' "$err_file" 2>/dev/null && timed_out=1
  rm -f "$err_file"
  [ "$prc" -eq 124 ] && timed_out=1
  [ "$rc" -eq 0 ] && rc="$prc"

  if [ "$timed_out" -eq 1 ]; then
    echo "[wrapper] agy hit the print timeout${timeout:+ ($timeout)}; the reply above is partial or empty." >&2
    echo "[wrapper] continue it with --conversation <id>, or retry with a longer --print-timeout (0 = no limit)." >&2
    rc=124
  fi
  return "$rc"
}

# run_agy <agy-path> <agy args...>
# Runs agy in stream-json print mode (run_agy_stream; AGY_STREAM=0 uses a
# single JSON result instead) so the conversation id can be surfaced for
# follow-ups (`--conversation <id>`), then prints the plain response text
# (or the `structured_output` object when --json-schema was used).
# Falls back to agy's native text output when python3 is missing, when the
# caller already chose an --output-format, or when AGY_PLAIN_OUTPUT=1.
#
# Time limit: callers may set `local default_print_timeout=<dur>`; it is
# applied unless the args already carry --print-timeout. AGY_PRINT_TIMEOUT
# overrides it for every command ("0" = no limit). A timed-out turn is
# detected from `finished_reason: "print_timeout"` in the JSON result
# (agy >= 1.4.11) or the `[agy] print timeout after` stderr line, and exits
# 124 whatever agy's own exit code was (agy >= 1.5.0 exits 3, older 0).
run_agy() {
  local path="$1"; shift
  local arg has_fmt=0 has_timeout=0
  for arg in "$@"; do
    case "$arg" in
      --output-format|--output-format=*) has_fmt=1 ;;
      --print-timeout|--print-timeout=*) has_timeout=1 ;;
    esac
  done
  local timeout="${AGY_PRINT_TIMEOUT:-${default_print_timeout:-}}"
  if [ "$has_timeout" -eq 0 ] && [ -n "$timeout" ] && [ "$timeout" != "0" ]; then
    set -- "$@" --print-timeout "$timeout"
  fi

  if [ "$has_fmt" -eq 1 ] || [ "${AGY_PLAIN_OUTPUT:-}" = "1" ] \
      || ! command -v python3 >/dev/null 2>&1; then
    "$path" "$@"
    return
  fi

  if [ "${AGY_STREAM:-1}" != "0" ]; then
    run_agy_stream "$path" "$@"
    return
  fi

  local out rc=0 err_file
  err_file="$(mktemp "${TMPDIR:-/tmp}/agy_err.XXXXXX")"
  out="$("$path" "$@" --output-format json 2>"$err_file")" || rc=$?
  cat "$err_file" >&2
  local timed_out=0
  grep -q 'print timeout after' "$err_file" 2>/dev/null && timed_out=1
  rm -f "$err_file"

  printf '%s' "$out" | python3 -c '
import json, sys
raw = sys.stdin.read()
try:
    data = json.loads(raw)
except ValueError:
    data = None
if not isinstance(data, dict):
    sys.stdout.write(raw if raw.endswith("\n") or not raw else raw + "\n")
    sys.exit(0)
structured = data.get("structured_output")
if structured is not None:
    resp = json.dumps(structured, indent=2) + "\n"
else:
    resp = data.get("response") or ""
sys.stdout.write(resp if resp.endswith("\n") or not resp else resp + "\n")
cid = data.get("conversation_id")
if cid and not (data.get("status") == "ERROR" and data.get("num_turns") == 0):
    sys.stdout.write("\n[agy] conversation: %s (follow up with --conversation %s)\n" % (cid, cid))
denied = data.get("denied_actions")
if denied:
    sys.stderr.write("[agy] denied actions (%d) — agy was not allowed to do these:\n" % len(denied))
    for item in denied:
        sys.stderr.write("  - %s\n" % (item if isinstance(item, str) else json.dumps(item)))
if data.get("finished_reason") == "print_timeout":
    sys.exit(124)
status = data.get("status")
if status and status != "SUCCESS":
    sys.stderr.write("[agy] status: %s\n" % status)
    if data.get("error"):
        sys.stderr.write("[agy] error: %s\n" % data["error"])
    sys.exit(3)
' || { local prc=$?; [ "$prc" -eq 124 ] && timed_out=1; [ "$rc" -eq 0 ] && rc="$prc"; }

  if [ "$timed_out" -eq 1 ]; then
    echo "[wrapper] agy hit the print timeout${timeout:+ ($timeout)}; the reply above is partial or empty." >&2
    echo "[wrapper] continue it with --conversation <id>, or retry with a longer --print-timeout (0 = no limit)." >&2
    rc=124
  fi
  return "$rc"
}

models_cache_file() {
  local cache_dir session_id
  cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/agy-plugin-cc"
  mkdir -p "$cache_dir" 2>/dev/null || true
  # Scoped to the Claude Code session so the list is fetched once per
  # session and reused for the rest of it; a new session gets a fresh
  # fetch. Falls back to a single shared cache outside Claude Code.
  session_id="${CLAUDE_CODE_SESSION_ID:-nosession}"
  echo "$cache_dir/models-$session_id.tsv"
}

fetch_models_raw() {
  local path="$1"
  local cache_file
  cache_file="$(models_cache_file)"

  if [ -s "$cache_file" ]; then
    cat "$cache_file"
    return 0
  fi

  local err_file
  err_file="$(mktemp "${TMPDIR:-/tmp}/agy_models_err.XXXXXX")"
  local raw_output rc=0
  raw_output="$("$path" models 2>"$err_file")" || rc=$?
  # Keep only model rows, and never cache a reply without any.
  local rows
  rows="$(printf '%s\n' "$raw_output" | grep $'\t' || true)"
  if [ "$rc" -ne 0 ] || [ -z "$rows" ]; then
    cat "$err_file" >&2
    [ -s "$err_file" ] || printf '%s\n' "${raw_output:-error: agy returned no models}" >&2
    rm -f "$err_file"
    [ "$rc" -ne 0 ] || rc=1
    exit "$rc"
  fi
  rm -f "$err_file"
  raw_output="$rows"

  printf '%s\n' "$raw_output" > "$cache_file"

  # Best-effort cleanup of stale sessions' caches so this directory
  # doesn't grow unbounded across many past sessions.
  find "$(dirname "$cache_file")" -maxdepth 1 -name 'models-*.tsv' -mtime +2 -delete 2>/dev/null || true

  printf '%s\n' "$raw_output"
}

# models [--refresh] [--raw]: --refresh drops the session's cached list
# first; --raw prints agy's own "<id>\t<label>" rows (for session-models.sh).
cmd_models() {
  local refresh=0 raw=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --refresh) refresh=1 ;;
      --raw) raw=1 ;;
      *) echo "error: unknown models flag '$1'" >&2; exit 64 ;;
    esac
    shift
  done
  [ "$refresh" -eq 1 ] && rm -f "$(models_cache_file)"
  local path
  path="$(require_ready)"
  local raw_output
  raw_output="$(fetch_models_raw "$path")"
  if [ "$raw" -eq 1 ]; then
    printf '%s\n' "$raw_output"
    return 0
  fi

  # Recommendations are derived from whatever `agy models` returned
  # (family/tier/version parsed from each id) -- there is no hardcoded
  # per-model-id table to fall out of date as models ship.
  if command -v python3 >/dev/null 2>&1; then
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    printf '%s\n' "$raw_output" | python3 "$script_dir/agy-model-blurbs.py"
  else
    printf '%-26s %-30s\n' "MODEL ID" "DISPLAY LABEL"
    printf '%-26s %-30s\n' "--------" "-------------"
    local tab
    tab="$(printf '\t')"
    while IFS="$tab" read -r mid label || [ -n "$mid" ]; do
      [ -z "$mid" ] && continue
      printf '%-26s %-30s\n' "$mid" "$label"
    done <<< "$raw_output"
  fi
}

# usage: remaining account quota per model group, from `agy usage --json`
# (agy >= 1.5.22). Costs no quota and starts no conversation.
cmd_usage() {
  local path version
  path="$(require_ready)"
  version="$("$path" --version 2>/dev/null | head -n1 || true)"
  if version_lt "$version" "1.5.22"; then
    echo "error: agy $version has no \`usage\` command (needs 1.5.22+). Update with: agy update" >&2
    exit 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    "$path" usage </dev/null
    return
  fi
  local out rc=0
  out="$("$path" usage --json </dev/null)" || rc=$?
  printf '%s' "$out" | python3 -c '
import datetime, json, sys
raw = sys.stdin.read()
try:
    result = json.loads(raw)
    groups = result["command"]["data"]["groups"]
    assert isinstance(groups, list)
except (ValueError, KeyError, TypeError, AssertionError):
    # Error, or a shape this script does not know: show what agy said.
    result = result if "result" in globals() and isinstance(result, dict) else {}
    text = result.get("response") or result.get("error") or raw
    print(text.rstrip() or "agy returned no quota information.")
    sys.exit(0 if result.get("status") == "SUCCESS" or (raw.strip() and not result) else 3)

def resets(stamp):
    try:
        t = datetime.datetime.strptime(stamp, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc)
    except (TypeError, ValueError):
        return ""
    mins = int((t - datetime.datetime.now(datetime.timezone.utc)).total_seconds() // 60)
    if mins <= 0:
        return "resets now"
    d, h, m = mins // 1440, mins % 1440 // 60, mins % 60
    return "resets in " + ("%dd %dh" % (d, h) if d else "%dh %02dm" % (h, m) if h else "%dm" % m)

for g in groups:
    print(g.get("name") or "Quota")
    if g.get("description"):
        print("  " + g["description"])
    for b in g.get("buckets") or []:
        frac = b.get("remaining_fraction")
        left = "%3d%% left" % int(frac * 100) if isinstance(frac, (int, float)) else "quota info unavailable"
        name = (b.get("name") or b.get("id") or "limit").replace(" Remaining", "")
        when = resets(b.get("reset_time"))
        print("  %-18s %s%s" % (name, left, " · " + when if when else ""))
if not groups:
    print((result.get("response") or "").rstrip() or "agy reported no quota limits for this account.")
' || { local prc=$?; [ "$rc" -eq 0 ] && rc="$prc"; }
  return "$rc"
}

# take_trailing_prompt <args...>: for `ask --effort low "the prompt"`, where
# the prompt follows agy-native flags and stdin is empty. Sets
# TRAILING_PROMPT to the last argument and REST_ARGS to the others; fails
# when the last argument is a flag or a flag's value.
take_trailing_prompt() {
  TRAILING_PROMPT=""
  REST_ARGS=()
  [ $# -ge 2 ] || return 1
  local last="${!#}" n=$(($# - 1))
  local before="${!n}"
  if [ "$before" = "--" ]; then
    n=$((n - 1))
  else
    case "$last" in ''|-*) return 1 ;; esac
    case "$before" in
      --add-dir|--agent|--conversation|-r|--resume|--effort|--hub-port|\
      --input-format|--json-schema|--log-file|--mode|--model|\
      --output-format|--print-timeout|--project|--settings) return 1 ;;
    esac
  fi
  TRAILING_PROMPT="$last"
  REST_ARGS=("${@:1:$n}")
}

cmd_ask() {
  local model=""
  local model_flag_seen=0
  local read_only=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --read-only) read_only=1; shift ;;
      --model)
        model_flag_seen=1
        if [ $# -ge 2 ]; then
          model="$2"; shift 2
        else
          shift
        fi ;;
      --model=*)
        model_flag_seen=1
        model="${1#--model=}"
        shift ;;
      --)        shift; break ;;
      *)         break ;;
    esac
  done
  if [ "$model_flag_seen" -eq 1 ] && [ -z "$model" ]; then
    echo "error: --model requires a non-empty value (run /agy:models to see available models)" >&2
    exit 64
  fi

  # A remaining arg starting with '-' is an agy-native passthrough flag
  # (e.g. --sandbox), not a positional prompt — read the prompt from
  # stdin in that case so `ask --sandbox <<'EOF' ...` doesn't swallow
  # the flag as the prompt text and silently drop the heredoc body.
  local prompt=""
  if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then
    prompt="$1"
    shift
  elif [ ! -t 0 ]; then
    prompt="$(cat)"
    prompt="${prompt%$'\n'}"
  fi
  if [ -z "$prompt" ] && take_trailing_prompt "$@"; then
    prompt="$TRAILING_PROMPT"
    set -- "${REST_ARGS[@]+"${REST_ARGS[@]}"}"
  fi

  if [ -z "$prompt" ]; then
    echo "error: ask requires a prompt argument (or via stdin)" >&2
    exit 64
  fi

  local path
  path="$(require_ready)"
  # --read-only is ours, not agy's: accept it after agy-native flags too,
  # rather than letting agy reject it as an unknown flag.
  local rest=() a
  for a in "$@"; do
    if [ "$a" = "--read-only" ]; then read_only=1; else rest+=("$a"); fi
  done
  set -- "${rest[@]+"${rest[@]}"}"
  if [ "$read_only" -eq 1 ]; then
    add_read_only_guard "$@"
    set -- "$@" "${READ_ONLY_ARGS[@]+"${READ_ONLY_ARGS[@]}"}"
  fi
  if [ -n "$model" ]; then
    run_agy "$path" -p "$prompt" --model "$model" "$@"
  else
    run_agy "$path" -p "$prompt" "$@"
  fi
}

cmd_review() {
  local model=""
  local model_flag_seen=0
  local base=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --model)
        model_flag_seen=1
        if [ $# -ge 2 ]; then
          model="$2"; shift 2
        else
          shift
        fi ;;
      --model=*)
        model_flag_seen=1
        model="${1#--model=}"
        shift ;;
      --base)
        if [ $# -ge 2 ] && [ -n "$2" ]; then
          base="$2"; shift 2
        else
          echo "error: --base requires a git ref (e.g. --base main)" >&2
          exit 64
        fi ;;
      --base=*)
        base="${1#--base=}"
        if [ -z "$base" ]; then
          echo "error: --base= requires a non-empty git ref" >&2
          exit 64
        fi
        shift ;;
      --)        shift; break ;;
      *)         break ;;
    esac
  done
  if [ "$model_flag_seen" -eq 1 ] && [ -z "$model" ]; then
    echo "error: --model requires a non-empty value (run /agy:models to see available models)" >&2
    exit 64
  fi

  # See cmd_ask() for why a leading '-' routes to stdin instead of
  # being consumed as the positional focus text.
  local focus=""
  if [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; then
    focus="$1"
    shift
  elif [ ! -t 0 ]; then
    focus="$(cat)"
    focus="${focus%$'\n'}"
  fi
  if [ -z "$focus" ] && take_trailing_prompt "$@"; then
    focus="$TRAILING_PROMPT"
    set -- "${REST_ARGS[@]+"${REST_ARGS[@]}"}"
  fi
  focus="${focus:-Please review the following diff for correctness, edge cases, security issues, and style.}"

  local path
  path="$(require_ready)"
  local repo_dir="${CLAUDE_PROJECT_DIR:-$PWD}"
  # Run from the repo root so tracked and untracked files cover the same scope.
  repo_dir="$(git -C "$repo_dir" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$repo_dir")"
  local diff
  if [ -n "$base" ]; then
    # Everything since the branch point: committed work plus uncommitted edits.
    local merge_base
    if ! merge_base="$(git -C "$repo_dir" merge-base "$base" HEAD 2>/dev/null)"; then
      echo "error: cannot find a merge base between '$base' and HEAD in $repo_dir." >&2
      exit 1
    fi
    diff="$(git -C "$repo_dir" diff "$merge_base" 2>/dev/null || true)"
  else
    diff="$(git -C "$repo_dir" diff HEAD 2>/dev/null || true)"
    if [ -z "$diff" ]; then
      diff="$(git -C "$repo_dir" diff 2>/dev/null || true)"
    fi
  fi

  # `git diff` never shows untracked files; append them as new-file diffs.
  local untracked_diff="" f
  while IFS= read -r -d '' f; do
    untracked_diff+="$(git -C "$repo_dir" diff --no-index -- /dev/null "$f" 2>/dev/null || true)"$'\n'
  done < <(git -C "$repo_dir" ls-files --others --exclude-standard -z 2>/dev/null)
  if [ -n "$untracked_diff" ]; then
    diff="${diff:+$diff$'\n'}$untracked_diff"
  fi

  if [ -z "$diff" ]; then
    echo "error: no git diff found in $repo_dir. Stage or make changes first." >&2
    exit 1
  fi

  # agy only takes the prompt as an argument, so a huge diff would hit the
  # OS argument-size limit. Above the threshold, hand agy a file instead.
  local full
  local max_inline="${AGY_REVIEW_MAX_INLINE_BYTES:-200000}"
  local diff_bytes
  diff_bytes="$(printf '%s' "$diff" | LC_ALL=C wc -c | tr -d '[:space:]')"
  if [ "$diff_bytes" -gt "$max_inline" ]; then
    AGY_REVIEW_TMP="$(mktemp -d "${TMPDIR:-/tmp}/agy_review.XXXXXX")"
    # Global (not local) so the EXIT trap can still see it after return.
    trap 'rm -rf "${AGY_REVIEW_TMP:-}"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    printf '%s\n' "$diff" > "$AGY_REVIEW_TMP/review.diff"
    full="$(printf '%s\n\nThe diff to review is too large to inline. Read it from this file (unified diff format): %s' \
      "$focus" "$AGY_REVIEW_TMP/review.diff")"
    set -- --add-dir "$AGY_REVIEW_TMP" "$@"
  else
    full=$(printf '%s\n\nDiff:\n```diff\n%s\n```\n' "$focus" "$diff")
  fi

  # A reviewer must not edit the tree it reviews.
  add_read_only_guard "$@"
  set -- "$@" "${READ_ONLY_ARGS[@]+"${READ_ONLY_ARGS[@]}"}"

  local rc=0
  local default_print_timeout="15m"
  if [ -n "$model" ]; then
    run_agy "$path" -p "$full" --model "$model" "$@" || rc=$?
  else
    run_agy "$path" -p "$full" "$@" || rc=$?
  fi
  if [ -n "${AGY_REVIEW_TMP:-}" ]; then
    rm -rf "$AGY_REVIEW_TMP"
    AGY_REVIEW_TMP=""
  fi
  return "$rc"
}

lower_ext() {
  local base="${1##*/}"
  local ext="${base##*.}"
  [ "$ext" = "$base" ] && ext=""
  printf '%s' "$ext" | tr '[:upper:]' '[:lower:]'
}

# copy_image <src> <dest>: copy, converting format when the extensions
# disagree (agy usually saves JPEG; asking for out.png should give a PNG).
copy_image() {
  local src="$1" dest="$2"
  local src_ext dest_ext
  src_ext="$(lower_ext "$src")"
  dest_ext="$(lower_ext "$dest")"
  [ "$src_ext" = "jpg" ] && src_ext="jpeg"
  [ "$dest_ext" = "jpg" ] && dest_ext="jpeg"

  if [ -z "$dest_ext" ] || [ "$src_ext" = "$dest_ext" ]; then
    cp "$src" "$dest"
    echo "[wrapper] copied to: $dest"
    return 0
  fi
  if command -v sips >/dev/null 2>&1 \
      && sips -s format "$dest_ext" "$src" --out "$dest" >/dev/null 2>&1; then
    echo "[wrapper] converted $src_ext -> $dest_ext: $dest"
    return 0
  fi
  if command -v magick >/dev/null 2>&1 && magick "$src" "$dest" >/dev/null 2>&1; then
    echo "[wrapper] converted $src_ext -> $dest_ext: $dest"
    return 0
  fi
  cp "$src" "$dest"
  echo "[wrapper] copied to: $dest"
  echo "[wrapper] warning: source is .$src_ext but $dest was requested and no converter (sips/magick) was available; the file contents are still $src_ext." >&2
}

cmd_image() {
  local description=""
  local name=""
  local output=""
  local model=""
  local model_flag_seen=0
  local positional=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --model)
        model_flag_seen=1
        if [ $# -ge 2 ]; then
          model="$2"; shift 2
        else
          shift
        fi ;;
      --model=*)
        model_flag_seen=1
        model="${1#--model=}"
        shift ;;
      --name)
        if [ $# -ge 2 ]; then
          name="$2"; shift 2
        else
          echo "error: --name requires a value (e.g. --name coffee_cup)" >&2
          exit 64
        fi ;;
      --name=*)
        name="${1#--name=}"
        if [ -z "$name" ]; then
          echo "error: --name= requires a non-empty value" >&2
          exit 64
        fi
        shift ;;
      --output)
        if [ $# -ge 2 ]; then
          output="$2"; shift 2
        else
          echo "error: --output requires a path (e.g. --output /tmp/out.png)" >&2
          exit 64
        fi ;;
      --output=*)
        output="${1#--output=}"
        if [ -z "$output" ]; then
          echo "error: --output= requires a non-empty path" >&2
          exit 64
        fi
        shift ;;
      --)        shift; positional+=("$@"); break ;;
      *)         positional+=("$1"); shift ;;
    esac
  done
  if [ "$model_flag_seen" -eq 1 ] && [ -z "$model" ]; then
    echo "error: --model requires a non-empty value (run /agy:models to see available models)" >&2
    exit 64
  fi
  description="${positional[*]:-}"
  if [ -z "$description" ] && [ ! -t 0 ]; then
    description="$(cat)"
    description="${description%$'\n'}"
  fi
  if [ -z "$description" ]; then
    echo "error: image requires a description" >&2
    exit 64
  fi
  local agy_path
  agy_path="$(require_ready)"

  local name_clause=""
  if [ -n "$name" ]; then
    name_clause=" Save the image with name \"${name}\"."
  fi
  local prompt
  prompt="Use your built-in image generation (the image-generator subagent / generate_image tool) to create the following image. Description: ${description}.${name_clause}

After the tool returns, you MUST end your reply with a single line in this exact format (no quotes, no markdown, nothing after it):
IMAGE_PATH: <absolute filesystem path to the saved image>

The IMAGE_PATH line is required — the calling wrapper parses it to locate the file."

  local response rc=0
  local default_print_timeout="10m"
  if [ -n "$model" ]; then
    response="$(run_agy "$agy_path" -p "$prompt" --model "$model" 2>&1)" || rc=$?
  else
    response="$(run_agy "$agy_path" -p "$prompt" 2>&1)" || rc=$?
  fi
  printf '%s\n' "$response"

  local src
  src="$(printf '%s' "$response" \
    | sed -n 's/^[[:space:]]*IMAGE_PATH:[[:space:]]*//p' \
    | tail -n1)"

  # Fallback when the model skips the marker line.
  if [ -z "$src" ] || [ ! -f "$src" ]; then
    src="$(printf '%s' "$response" \
      | grep -oE '/[^[:space:]]+\.(png|jpg|jpeg|webp)' \
      | head -n1 || true)"
  fi

  if [ -n "$src" ] && [ -f "$src" ]; then
    echo
    echo "[wrapper] generated: $src"
    if [ -n "$output" ]; then
      copy_image "$src" "$output"
    fi
  else
    echo
    echo "[wrapper] warning: agy did not include an IMAGE_PATH line and no image path was found in its reply." >&2
    echo "[wrapper]          if --output was requested, the copy was skipped." >&2
  fi
  return "$rc"
}

# status [--all] [<conversation-id|run-id>]: show agy runs started through
# this wrapper (newest first) from the per-run status files that
# agy-stream.py writes. Without --all, finished runs older than an hour
# are left out. With an id, print that run's progress log.
cmd_status() {
  local all=0 want=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --all) all=1 ;;
      -*) echo "error: unknown status flag '$1'" >&2; exit 64 ;;
      *) want="$1" ;;
    esac
    shift
  done
  if ! command -v python3 >/dev/null 2>&1; then
    echo "error: status needs python3." >&2
    exit 1
  fi
  python3 - "$(runs_dir)" "$all" "$want" <<'PY'
import glob, json, os, sys, time
d, show_all, want = sys.argv[1], sys.argv[2] == "1", sys.argv[3]
now = time.time()

def alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError, TypeError):
        return False

def ago(t):
    s = max(0, int(now - t))
    if s < 90: return "%ds" % s
    if s < 5400: return "%dm" % (s // 60)
    return "%dh%02dm" % (s // 3600, s % 3600 // 60)

runs = []
for path in glob.glob(os.path.join(d, "*.json")):
    try:
        with open(path, encoding="utf-8") as f:
            st = json.load(f)
    except (OSError, ValueError):
        continue
    st["run_id"] = os.path.basename(path)[:-5]
    st["log"] = path[:-5] + ".log"
    if st.get("status") == "running" and not alive(st.get("pid")):
        st["status"] = "ended without a result (killed?)"
    runs.append(st)
runs.sort(key=lambda r: r.get("started", 0), reverse=True)

if want:
    match = [r for r in runs if want in (r.get("conversation_id"), r["run_id"])]
    if not match:
        print("no agy run with id %s in %s" % (want, d)); sys.exit(1)
    r = match[0]
    print("run %s · %s · conversation %s" % (r["run_id"], r.get("status"), r.get("conversation_id") or "?"))
    try:
        with open(r["log"], encoding="utf-8") as f:
            lines = f.read().splitlines()
    except OSError:
        lines = []
    tail = lines[-40:]
    if len(lines) > len(tail):
        print("… %d earlier lines in %s" % (len(lines) - len(tail), r["log"]))
    print("\n".join(tail))
    sys.exit(0)

if not show_all:
    runs = [r for r in runs if r.get("status") == "running" or now - r.get("updated", 0) < 3600]
if not runs:
    print("no agy runs recorded" if show_all else "no agy runs in the last hour (use --all for older ones)")
    sys.exit(0)
for r in runs:
    steps = r.get("steps") or []
    done = sum(1 for s in steps if s.get("status") in ("done", "completed", "skipped"))
    current = next((s.get("title") for s in steps if s.get("status") == "in_progress"), "")
    head = "%-9s %s · started %s ago · updated %s ago" % (
        r.get("status", "?"), r.get("conversation_id") or "(no conversation yet)",
        ago(r.get("started", now)), ago(r.get("updated", now)))
    print(head)
    if r.get("label"): print("  task:  %s" % r["label"][:100])
    bits = []
    if steps: bits.append("steps %d/%d%s" % (done, len(steps), (" — now: " + current[:70]) if current else ""))
    if r.get("tools"): bits.append("%d tool call%s" % (r["tools"], "" if r["tools"] == 1 else "s"))
    if r.get("edited"): bits.append("edited: " + ", ".join(r["edited"][:5]))
    if bits: print("  " + " · ".join(bits))
    if r.get("last"): print("  last:  %s" % r["last"][:140])
    print("  run:   %s  (/agy:status %s shows its log)" % (r["run_id"], r["run_id"]))
PY
}

# cleanup [--stop] [--all] [--conversations] [<conversation-id|run-id>...]: delete run
# records (progress log + status file) once Claude is done with them.
# Default scope: finished runs started by this Claude session
# (CLAUDE_CODE_SESSION_ID). --all widens it to every session's finished
# runs. --stop also ends this session's still-running agy runs (SIGTERM to
# agy, the wrapper's child) and removes their records. Ids select runs
# explicitly (finished ones, or running ones with --stop). agy's own
# conversation history is kept, so `--conversation <id>` keeps working,
# unless --conversations is given: that also deletes, for good, the agy
# conversations the removed runs started (`agy conversations clean`).
# Conversations a run merely resumed may be the user's own and are kept.
cmd_cleanup() {
  local stop=0 all=0 convs=0 ids=() agy_bin=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --stop) stop=1 ;;
      --all) all=1 ;;
      --conversations) convs=1 ;;
      -*) echo "error: unknown cleanup flag '$1'" >&2; exit 64 ;;
      *) ids+=("$1") ;;
    esac
    shift
  done
  if ! command -v python3 >/dev/null 2>&1; then
    echo "error: cleanup needs python3." >&2
    exit 1
  fi
  if [ "$convs" -eq 1 ]; then
    local version
    agy_bin="$(find_agy | head -n1)" || { echo "error: --conversations needs agy, which is not installed." >&2; exit 127; }
    version="$("$agy_bin" --version 2>/dev/null | head -n1 || true)"
    if version_lt "$version" "1.5.19"; then
      echo "error: agy $version cannot delete conversations (needs 1.5.19+). Update with: agy update" >&2
      exit 1
    fi
  fi
  AGY_CLEAN_BIN="$agy_bin" python3 - "$(runs_dir)" "$stop" "$all" "${CLAUDE_CODE_SESSION_ID:-}" "${ids[@]+"${ids[@]}"}" <<'PY'
import glob, json, os, signal, subprocess, sys, time
d, stop, all_sessions, session = sys.argv[1], sys.argv[2] == "1", sys.argv[3] == "1", sys.argv[4]
ids = set(sys.argv[5:])
agy_bin = os.environ.get("AGY_CLEAN_BIN", "")  # set only with --conversations

def alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError, TypeError):
        return False

def stop_run(st):
    """SIGTERM the agy process(es) under the run's wrapper."""
    wpid = st.get("wrapper_pid")
    if not wpid or not alive(wpid):
        return False
    try:
        kids = subprocess.run(["pgrep", "-P", str(wpid)], capture_output=True, text=True).stdout.split()
    except OSError:
        kids = []
    hit = False
    for k in kids:
        try:
            cmd = subprocess.run(["ps", "-o", "command=", "-p", k], capture_output=True, text=True).stdout
        except OSError:
            cmd = ""
        if "agy" in cmd and "agy-stream.py" not in cmd:
            try:
                os.kill(int(k), signal.SIGTERM)
                hit = True
            except OSError:
                pass
    return hit

removed, stopped, kept_running, skipped_other = [], [], 0, 0
started_convs, resumed_convs, live_convs = set(), set(), set()
for path in sorted(glob.glob(os.path.join(d, "*.json"))):
    try:
        with open(path, encoding="utf-8") as f:
            st = json.load(f)
    except (OSError, ValueError):
        st = {}
    run_id = os.path.basename(path)[:-5]
    running = st.get("status") == "running" and alive(st.get("pid"))
    named = bool(ids) and (run_id in ids or st.get("conversation_id") in ids)
    mine = bool(session) and st.get("claude_session") == session
    conv = st.get("conversation_id")
    if running and conv:
        live_convs.add(conv)
    if ids and not named:
        continue
    if not ids and not (mine or all_sessions):
        skipped_other += 1
        continue
    if running:
        if not (stop and (mine or named)):
            kept_running += 1
            continue
        if stop_run(st):
            stopped.append(st.get("conversation_id") or run_id)
            # Let agy-stream.py see EOF and write its last status first,
            # or it would recreate the record after we delete it.
            for _ in range(50):
                if not alive(st.get("pid")):
                    break
                time.sleep(0.1)
            if not alive(st.get("pid")):
                live_convs.discard(conv)
    for p in (path, path[:-5] + ".log"):
        try:
            os.remove(p)
        except OSError:
            pass
    removed.append(run_id)
    if conv:
        # Records from before 1.0.0 lack "resumed": treat as not ours.
        (started_convs if st.get("resumed") is False else resumed_convs).add(conv)

for log in glob.glob(os.path.join(d, "*.log")):
    if not os.path.exists(log[:-4] + ".json") and (all_sessions or log[:-4].rsplit("/", 1)[-1] in ids):
        try:
            os.remove(log)
        except OSError:
            pass

msg = "removed %d agy run record%s" % (len(removed), "" if len(removed) == 1 else "s")
if stopped:
    msg += "; stopped %d running agy run%s (%s)" % (len(stopped), "" if len(stopped) == 1 else "s", ", ".join(stopped))
print(msg + ".")
if kept_running:
    print("kept %d running run%s (pass --stop to end %s)." % (
        kept_running, "" if kept_running == 1 else "s", "it" if kept_running == 1 else "them"))
if skipped_other and not removed:
    print("%d record%s from other or earlier Claude sessions left alone (use --all)." % (
        skipped_other, "" if skipped_other == 1 else "s"))
if not agy_bin:
    print("agy's own conversation history is unchanged; --conversation <id> still works.")
    sys.exit(0)

deleted, failed = [], []
for conv in sorted(started_convs - live_convs):
    # One at a time: agy rejects the whole list when any id is unknown.
    try:
        r = subprocess.run([agy_bin, "conversations", "clean", "--yes", conv],
                           stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
        err = "" if r.returncode == 0 else (r.stderr or r.stdout).strip()[:200] or "exit %d" % r.returncode
    except (OSError, subprocess.TimeoutExpired) as e:
        err = str(e)
    if err:
        failed.append("%s: %s" % (conv, err))
    else:
        deleted.append(conv)
print("deleted %d agy conversation%s%s" % (
    len(deleted), "" if len(deleted) == 1 else "s", " (" + ", ".join(deleted) + ")." if deleted else "."))
kept = sorted((resumed_convs - started_convs) | (started_convs & live_convs))
if kept:
    print("kept %d conversation%s these runs only resumed, or that are still in use (%s); delete with: agy conversations clean <id>" % (
        len(kept), "" if len(kept) == 1 else "s", ", ".join(kept)))
if failed:
    print("could not delete:\n  " + "\n  ".join(failed))
    sys.exit(1)
PY
}

# help: every command, what it is for and an example. help --all: reference.
cmd_help() {
  cat <<'HELP'
agy plugin: use Google's Antigravity CLI (agy) from Claude Code

Ask and delegate
  /agy:ask <prompt>         Quick question or second opinion. Can't edit files.
                              /agy:ask is this lock-free queue linearizable?
  /agy:delegate <task>      Hand over a coding, refactor or debugging task.
                            agy edits your files. Add --background if it's long.
                              /agy:delegate --background fix the flaky CI tests
  /agy:research <topic>     In-depth investigation with sources.
                              /agy:research --background compare CRDT libraries
  /agy:review [focus]       Review your uncommitted changes, or a whole branch
                            with --base. Reports problems, doesn't edit.
                              /agy:review --base main focus on error handling
  /agy:image <description>  Generate an image; --output saves it in your project.
                              /agy:image --output hero.png isometric desk

Check
  /agy:status [id]          See what running and recent agy runs are doing.
  /agy:usage                See how much quota is left and when it resets.
  /agy:models               See which models you can use, and for what.

Set up and tidy
  /agy:setup                Check that agy is installed and signed in.
  /agy:cleanup              Remove this session's finished run records.
  /agy:help                 Show this list. --all adds every flag, exit code
                            and setting.

Common options (put them before the text)
  --model <id>              Choose a model from /agy:models.
  --effort low|medium|high  How hard the model thinks.
  --conversation <id>       Follow up on an earlier run; every reply ends with
                            its id.

You can also just ask Claude, e.g. "ask agy to review this file".
HELP
}

cmd_help_all() {
  cat <<'HELP'
/agy:* commands (Claude Code plugin for the Antigravity CLI)

Slash commands
  /agy:setup                            Verify agy install + auth. Offers install if missing.
  /agy:ask [--model M] [--read-only] <prompt>
                                        One-shot prompt; returns agy's response verbatim.
                                        /agy:ask passes --read-only (file edits blocked).
  /agy:delegate [--background] [--model M] <task>
                                        Hand a task to the agy:runner subagent.
  /agy:research [--background] [--model M] <topic>
                                        Deep-research investigation via agy:runner.
  /agy:review [--model M] [--base REF] [focus]
                                        Review uncommitted changes (incl. untracked
                                        files), or everything since REF with --base.
                                        Always read-only: agy's file-edit tool is denied.
  /agy:image [--model M] [--name S] [--output P] <description>
                                        Generate an image via agy's built-in tool.
  /agy:models [--refresh]               List available models with recommended use cases
                                        (--refresh: refetch the session's cached list).
  /agy:usage                            Remaining account quota and reset times.
  /agy:status [--all] [ID]              Progress of agy runs (background delegations
                                        included); ID shows one run's progress log.
  /agy:cleanup [--stop] [--all] [--conversations] [ID...]
                                        Remove this session's finished run records
                                        (--stop also ends its running agy runs;
                                        --all: every session's finished runs;
                                        --conversations: also permanently delete
                                        the agy conversations those runs started).
  /agy:help [--all]                     Commands and their uses; --all: this reference.

Model selection (--model)
  Pass the model's exact identifier or display label from `agy models`
  (or run /agy:models for a curated list with recommended use cases).
  The list depends on how you sign in (Google account, API key, Vertex AI).

  Examples:
    --model gemini-4-hydrogen-xhigh
    --model "Gemini Hydrogen (XHigh)"
    --model gemini-helium-low

How --model works
  The plugin forwards the model value directly to agy's own native
  `--model` flag for that call. agy accepts either the model id or
  canonical display label verbatim. No settings.json is touched, so a
  TUI session running in parallel is unaffected.

  If an invalid model is provided, agy rejects it and prints its list
  of available models. Run /agy:models or `agy models` for the live list.

Follow-ups (multi-turn)
  /agy:ask, /agy:delegate, /agy:research and /agy:review end with a line
    [agy] conversation: <id>
  Pass `--conversation <id>` on the next call to continue that same agy
  conversation with its full history (agy keeps it server-side).
  Set AGY_PLAIN_OUTPUT=1 to get agy's raw text output without this line.

Progress (stream-json)
  The wrapper runs agy with --output-format stream-json. It prints
    [agy] conversation: <id> (started) — progress: <log file>
  on stderr as soon as agy starts (so even a killed run can be resumed),
  logs agy's step checklist and tool calls per run, and ends with
    [agy] summary: 3/3 steps · 5 tool calls (...) · edited: a.py · 42s · 18.2k tokens
  /agy:status shows running and recent runs. AGY_PROGRESS=1 also streams
  the progress lines to stderr live; AGY_STREAM=0 falls back to a single
  --output-format json result.

Useful agy-native flags (passed straight through)
  --effort none|low|medium|high|xhigh|max
                                       Reasoning effort for this call (agy
                                       rejects levels the model lacks).
  --conversation <id>                  Continue a previous conversation
                                       (agy 1.5.16 aliases: -r, --resume).
  --add-dir <path>                     Add a directory to agy's workspace.
  --sandbox                            Run with terminal restrictions.
  --print-timeout 10m                  Cap the run. Defaults: review 15m,
                                       image 10m, ask/delegate/research none.
                                       AGY_PRINT_TIMEOUT overrides (0 = none).
  --json-schema <json|file>            Enforce a structured (object) reply.
  --mode plan                          Plan only: agy writes a plan and stops
                                       without editing. Carry it out with
                                       --conversation <id> "proceed".
  --disable-slash-commands             Send a prompt that starts with "/"
                                       literally instead of as an agy skill.
  --mode accept-edits|auto             Headless runs default to auto (agy
                                       1.5.7+): workspace edits approved,
                                       commands sandboxed.
  --settings '<json>'                  Per-run settings.json override, never
                                       saved (replaces the read-only guard).

Exit codes
  0 ok · 1 not authenticated / no diff / bad model · 3 agy model or agent
  error, e.g. no model capacity (see the `[agy] error:` / AGY_ERROR line on
  stderr, whose "retryable" field says whether to try again; any partial
  response is still printed) · 64 bad wrapper usage ·
  124 print timeout hit (partial reply; follow up with --conversation) ·
  127 agy not installed.

Underlying CLI
  Run `agy --help` for agy's own flags. Subcommands:
  acp, agents, agentview, changelog, conversations, help, install, login,
  logout, mcp, mic-serve, models, plugin/plugins, remote-control, server,
  update, usage.
HELP
}

main() {
  case "${1:-}" in
    check)              cmd_check ;;
    ask)     shift;     cmd_ask "$@" ;;
    review)  shift;     cmd_review "$@" ;;
    image)   shift;     cmd_image "$@" ;;
    models)  shift;     cmd_models "$@" ;;
    usage)              cmd_usage ;;
    status)  shift;     cmd_status "$@" ;;
    cleanup) shift;     cmd_cleanup "$@" ;;
    help|-h|--help|"")
      case "${2:-}" in
        --all) cmd_help_all ;;
        *)     cmd_help ;;
      esac ;;
    *)                  echo "error: unknown subcommand '$1'" >&2; cmd_help >&2; exit 64 ;;
  esac
}

# Skip dispatch when sourced (lets unit tests call functions directly).
if [ "${BASH_SOURCE[0]:-}" = "${0:-}" ]; then
  main "$@"
fi
