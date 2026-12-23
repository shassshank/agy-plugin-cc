#!/usr/bin/env bash
# session-models.sh — SessionStart hook: put the models `agy models` lists
# right now into Claude's context, so --model is picked from ids that exist
# on this account. Fetched on startup, resume and /clear; compaction reuses
# the session's cached list. If agy is slow, offline or signed out, falls
# back to the newest earlier list, marked with its date. Separate from
# session-guide.sh so a slow fetch cannot cost the session its guide.
# Never fails the session. Opt out with AGY_NO_SESSION_MODELS=1.

set -u

[ "${AGY_NO_SESSION_MODELS:-}" = "1" ] && exit 0
command -v agy >/dev/null 2>&1 || [ -x "$HOME/.local/bin/agy" ] \
  || [ -x "/opt/antigravity/bin/agy" ] || [ -x "/usr/local/bin/agy" ] || exit 0

FETCH_SECONDS=8  # hooks.json allows 12

input=""
[ -t 0 ] || input="$(cat)"
field() {
  printf '%s' "$input" | tr -d '\n' \
    | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*\"\([A-Za-z0-9_-]*\)\".*/\1/p"
}
# Same cache file as /agy:models uses in this session.
sid="$(field session_id)"
[ -n "$sid" ] && export CLAUDE_CODE_SESSION_ID="$sid"
refresh="--refresh"
[ "$(field source)" = "compact" ] && refresh=""

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/agy-plugin-cc"
out="$(mktemp "${TMPDIR:-/tmp}/agy_models.XXXXXX")" || exit 0
trap 'rm -f "$out"' EXIT

# Own process group (set -m), so a timeout also ends the agy child.
set -m
bash "$here/agy-run.sh" models --raw $refresh >"$out" 2>/dev/null </dev/null &
pid=$!
set +m
ticks=$((FETCH_SECONDS * 10))
while kill -0 "$pid" 2>/dev/null && [ "$ticks" -gt 0 ]; do
  sleep 0.1
  ticks=$((ticks - 1))
done
kill -0 "$pid" 2>/dev/null && kill -TERM -- "-$pid" 2>/dev/null
ok=0
wait "$pid" 2>/dev/null && [ -s "$out" ] && ok=1

ids() { awk -F '\t' 'NF >= 2 && $1 ~ /^[A-Za-z0-9._:\/@-]+$/ { printf "%s%s", s, $1; s = ", " }' "$1"; }

if [ "$ok" -eq 1 ]; then
  list="$(ids "$out")"
  msg="agy models available in this session (live from \`agy models\`): $list. Pass one of these ids to --model; no other model is available. If the list may have changed (e.g. the user switched accounts), run /agy:models --refresh."
else
  list=""
  old="$(ls -t "$cache_dir"/models-*.tsv 2>/dev/null | head -n1)"
  [ -n "$old" ] && list="$(ids "$old")"
  if [ -n "$list" ]; then
    when="$(date -r "$old" '+%Y-%m-%d %H:%M' 2>/dev/null || echo earlier)"
    msg="agy's live model list could not be fetched at session start. Last known list ($when): $list. Run /agy:models --refresh before passing --model."
  else
    msg="agy's model list could not be fetched at session start (offline or signed out?). Run /agy:models --refresh before passing --model."
  fi
fi
[ "$ok" -eq 1 ] && [ -z "$list" ] && exit 0

# Ids are limited to JSON-safe characters above, and the text has no quotes.
printf '{"hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"%s"}}\n' "$msg"
exit 0
