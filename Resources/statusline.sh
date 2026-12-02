#!/bin/bash
# Agent Meter's statusline for Claude Code:
#
#   folder  branch  model  ● Account  ctx ━━━───── 37%  5h ━━━━──── 42% → 3:45 PM  7d ━─────── 15% → Thu 6:59 AM
#
# Claude Code passes its rate limit figures to a statusline command. This
# script shows them, and writes them to a file for the Agent Meter menu bar
# app to read. That file is the app's only source of data: nothing here or in
# the app reads a login or a token, and nothing is sent anywhere.
#
# To use it, set in ~/.claude/settings.json:
#
#   "statusLine": {"type": "command",
#     "command": "bash '/Applications/Agent Meter.app/Contents/Resources/statusline.sh'"}
#
# Already have a statusline you like? Keep it, and feed the menu bar app by
# passing the same input to this script with --record-only, which prints nothing:
#
#   input=$(cat); printf '%s' "$input" | bash '/Applications/Agent Meter.app/Contents/Resources/statusline.sh' --record-only

input=$(cat)
text() { printf '%s' "$input" | grep -o "\"$1\": *\"[^\"]*\"" | head -1 | sed 's/^[^:]*: *"//;s/"$//'; }
count() { printf '%s' "$input" | grep -o "\"$1\": *[0-9]*" | head -1 | sed 's/.*: *//'; }
# limit <window> <field>: one number from Claude Code's rate limit block.
limit() { printf '%s' "$input" | grep -o "\"$1\": *{[^}]*}" | head -1 | grep -o "\"$2\": *[0-9.]*" | sed 's/.*: *//'; }

folder="${AGENT_METER_DIR:-$HOME/Library/Application Support/Agent Meter}"
session=$(limit five_hour used_percentage) session_reset=$(limit five_hour resets_at)
weekly=$(limit seven_day used_percentage) weekly_reset=$(limit seven_day resets_at)

# Claude Code only sends limits for Pro, Max and Ultra plans, and only after
# the first reply in a session. With none, the last reading is left as it is.
if [ -n "$session$weekly" ]; then
  # Which account these figures belong to: the account details Claude Code
  # keeps in its own config. Names and ids only; the login is not in this file.
  block=$(/usr/bin/plutil -extract oauthAccount json -o - "${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json" 2>/dev/null)
  detail() { printf '%s' "$block" | grep -o "\"$1\" *: *\"[^\"]*\"" | head -1 | sed 's/^[^:]*: *"//;s/"$//'; }
  if mkdir -p "$folder" 2>/dev/null; then
    {
      printf 'updated=%s\n' "$(date +%s)"
      printf 'session=%s\nsession_reset=%s\n' "$session" "$session_reset"
      printf 'weekly=%s\nweekly_reset=%s\n' "$weekly" "$weekly_reset"
      printf 'email=%s\naccount_uuid=%s\norg_uuid=%s\n' "$(detail emailAddress)" "$(detail accountUuid)" "$(detail organizationUuid)"
      printf 'org_name=%s\nplan=%s\n' "$(detail organizationName)" "$(detail planDisplayName)"
    } > "$folder/.reading.$$" 2>/dev/null && mv -f "$folder/.reading.$$" "$folder/reading"
  fi
fi
[ "$1" = "--record-only" ] && exit 0

# The name and colour the menu bar app shows for this account.
label="" color=""
if [ -r "$folder/account" ]; then
  while IFS='=' read -r key value; do
    case "$key" in
      label) label=$value ;;
      color) color=$value ;;
    esac
  done < "$folder/account"
fi

dim=$'\033[2m' reset=$'\033[0m'
# The same order as the menu bar app's account colours.
dots=(32 34 33 35 95 36 93 94)
cells=8
# figure <name> <percent> [reset, seconds since 1970] [amber from] [red from] [colour below amber]
#   "7d ━━────── 19% → Thu 6:59 AM"
figure() {
  local whole=${2%.*} tone="${6:-}" bar="" rest="" i filled left
  case "$whole" in ''|*[!0-9]*) return ;; esac
  [ "$whole" -ge "${4:-80}" ] && tone=$'\033[33m'
  [ "$whole" -ge "${5:-95}" ] && tone=$'\033[31m'
  filled=$(( (whole * cells + 50) / 100 ))
  [ "$whole" -gt 0 ] && [ "$filled" -eq 0 ] && filled=1
  [ "$filled" -gt "$cells" ] && filled=$cells
  for ((i = 0; i < cells; i++)); do
    if [ "$i" -lt "$filled" ]; then bar+="${tone}━${reset}"; else bar+="${dim}─${reset}"; fi
  done
  case "$3" in ''|*[!0-9]*) ;; *)
    # The clock time it resets: "3:45 PM", or "Thu 6:59 AM" when that is more than a day away.
    left=$(( $3 - $(date +%s) ))
    if [ "$left" -ge 86400 ]; then rest="→ $(date -r "$3" '+%a %-I:%M %p' 2>/dev/null)"
    elif [ "$left" -gt 0 ]; then rest="→ $(date -r "$3" '+%-I:%M %p' 2>/dev/null)"
    fi ;;
  esac
  printf '%s' "${dim}$1${reset} ${bar} ${tone}${whole}%${reset}${rest:+ ${dim}${rest}${reset}}"
}

parts=()
path=$(text current_dir)
[ -n "$path" ] && parts+=("$(basename "$path")")
if [ -n "$path" ]; then
  branch=$(git -C "$path" branch --show-current 2>/dev/null)
  [ -n "$branch" ] && parts+=("${dim}${branch}${reset}")
fi
model=$(text display_name)
[ -n "$model" ] && parts+=("${dim}${model}${reset}")
if [ -n "$label" ]; then
  case "$color" in ''|*[!0-9]*) color=0 ;; esac
  parts+=($'\033['"${dots[$((color % ${#dots[@]}))]}m●${reset} ${label}")
fi
size=$(count context_window_size)
if [ -n "$size" ] && [ "$size" -gt 0 ]; then
  input_tokens=$(count input_tokens) created=$(count cache_creation_input_tokens) read_back=$(count cache_read_input_tokens)
  used=$(( ${input_tokens:-0} + ${created:-0} + ${read_back:-0} ))
  # Context has its own levels: green while there is plenty of room, amber
  # from 50% (compact at the next natural break), red from 75% (compact now,
  # before Claude Code does it for you in the middle of a task).
  context=$(( used * 100 / size ))
  shown=$(figure ctx "$context" "" 50 75 $'\033[32m')
  [ "$context" -ge 75 ] && shown+=" "$'\033[31m'"/compact${reset}"
  parts+=("$shown")
fi
[ -n "$session" ] && parts+=("$(figure 5h "$session" "$session_reset")")
[ -n "$weekly" ] && parts+=("$(figure 7d "$weekly" "$weekly_reset")")

out=""
for part in "${parts[@]}"; do out+="${out:+   }${part}"; done
printf '%s' "$out"
