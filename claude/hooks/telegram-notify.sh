#!/usr/bin/env bash
# Claude Code Stop hook: sends a Telegram message when Claude finishes a turn,
# and remembers which T3 thread each message came from so that a Telegram
# reply can be routed back to it by ~/.claude/hooks/telegram-listener.py.
# Credentials live in ~/.config/telegram-notify.env (TG_TOKEN, TG_CHAT_ID).
# It sends only in Away mode (`telegram-away on`, the bar bell or Super+Alt+A).
# Delete the credentials file or remove the hook from ~/.claude/settings.json
# to turn it off for good.

env_file="$HOME/.config/telegram-notify.env"
[ -r "$env_file" ] || exit 0
# shellcheck disable=SC1090
. "$env_file"
[ -n "${TG_TOKEN:-}" ] && [ -n "${TG_CHAT_ID:-}" ] || exit 0
# Away mode off: you are at the laptop, so send nothing. See bin/telegram-away.
[ -e "$HOME/.local/state/telegram-notify/away" ] || exit 0

input=$(cat)
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
project=${cwd##*/}
raw=$(jq -r '.last_assistant_message // empty' <<<"$input" 2>/dev/null)

send() { # send <text> [parse_mode]
  curl -sS --max-time 10 \
    -K <(printf 'url = "https://api.telegram.org/bot%s/sendMessage"\n' "$TG_TOKEN") \
    --data-urlencode "chat_id=${TG_CHAT_ID}" \
    --data-urlencode "text=$1" \
    ${2:+--data-urlencode "parse_mode=$2"} \
    --data-urlencode "disable_web_page_preview=true"
}

# Claude writes Markdown; Telegram needs its own HTML subset.
esc() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' <<<"$1"; }

# Heading: the T3 thread title, with the project folder underneath.
title=""
hook_dir=$(dirname "$(readlink -f "$0")")
# Read the title straight from T3's database (~5 ms; `t3 thread show` took ~800 ms).
if [[ "${T3CODE_THREAD_ID:-}" =~ ^[0-9a-f-]+$ ]]; then
  IFS=$'\x1f' read -r title pname < <(sqlite3 -readonly -separator $'\x1f' "$HOME/.t3/userdata/statev2.sqlite" \
    "select t.title, coalesce(p.title,'') from orchestration_v2_projection_threads t
     left join projection_projects p on p.project_id=t.project_id
     where t.thread_id='$T3CODE_THREAD_ID'" 2>/dev/null)
  [ -n "${pname:-}" ] && project="$pname"
fi
# Threads outside a project have nothing useful to show here.
case "$cwd" in "$HOME/.t3/scratch/"*) project="" ;; esac
[ "$project" = "No project" ] && project=""
if [ -n "$title" ]; then
  plain_head="✅ $title${project:+ ($project)}"
  head="✅ <b>$(esc "$title")</b>${project:+$'\n'"📁 <i>$(esc "$project")</i>"}"
else
  plain_head="✅ Claude finished${project:+ in $project}"
  head="✅ <b>Claude finished</b>${project:+$'\n'"📁 <i>$(esc "$project")</i>"}"
fi

# Long replies arrive as several messages (Telegram caps one at 4096 chars).
mapfile -d $'\x1e' -t chunks < <(python3 "$hook_dir/telegram-format.py" 3500 4 <<<"$raw" 2>/dev/null)
[ "${#chunks[@]}" -gt 0 ] || chunks=("")

msg_ids=()
for i in "${!chunks[@]}"; do
  body=${chunks[$i]}
  if [ "$i" -eq 0 ]; then
    text="$head"; plain="$plain_head"
    [ -n "$body" ] && text+=$'\n\n'"$body"
  else
    text="$body"; plain=""
  fi
  resp=$(send "$text" HTML)
  # If Telegram rejects the formatting, resend this part as plain text.
  if [ "$(jq -r '.ok' <<<"$resp" 2>/dev/null)" != "true" ]; then
    stripped=$(sed -e 's/<[^>]*>//g' -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&amp;/\&/g' <<<"$body")
    resp=$(send "${plain:+$plain$'\n\n'}$stripped")
  fi
  id=$(jq -r '.result.message_id // empty' <<<"$resp" 2>/dev/null)
  [ -n "$id" ] && msg_ids+=("$id")
done

# Record message -> thread so a reply to any part reaches the right conversation.
if [ -n "${T3CODE_THREAD_ID:-}" ]; then
  state="$HOME/.local/state/telegram-notify"
  mkdir -p "$state/map"
  for id in "${msg_ids[@]}"; do printf '%s' "$T3CODE_THREAD_ID" > "$state/map/$id"; done
  printf '%s' "$T3CODE_THREAD_ID" > "$state/last-thread"
fi
exit 0
