#!/usr/bin/env bash
# Claude Code status line. Reads the session JSON on stdin, prints one line.
# Use in settings.json:
#   "statusLine": { "type": "command", "command": "~/.dotfiles/ai/claude/statusline.sh" }

input=$(cat)

E=$(printf '\033')
R="$E[0m"
D=" $E[90m|$R "

j() { jq -r "$1" <<<"$input"; }

# Pick a color for a percentage: red >= 90, yellow >= 70, else none.
col() {
	local v=${1%.*}
	[ -z "$v" ] && v=0
	if [ "$v" -ge 90 ]; then
		printf '%s' "$E[31m"
	elif [ "$v" -ge 70 ]; then
		printf '%s' "$E[33m"
	fi
}

cwd=$(j '.workspace.current_dir // empty')
model=$(j '.model.display_name // empty')
cost=$(j '.cost.total_cost_usd // 0')
ctx=$(j '.context_window.used_percentage // 0')
used=$(j '(((.context_window.current_usage.input_tokens // 0) + (.context_window.current_usage.cache_creation_input_tokens // 0) + (.context_window.current_usage.cache_read_input_tokens // 0)) / 1000) | round')
size=$(j '(.context_window.context_window_size // 0) / 1000 | floor')
five=$(j '.rate_limits.five_hour.used_percentage // empty')
week=$(j '.rate_limits.seven_day.used_percentage // empty')
reset=$(j '.rate_limits.five_hour.resets_at // empty')

# Guess the real window size from usage, rounded to 50k.
if [ "${ctx%.*}" -ge 5 ] 2>/dev/null && [ "$used" -gt 0 ]; then
	size=$(awk -v u="$used" -v c="$ctx" 'BEGIN{printf "%d", int(u*100/c/50+0.5)*50}')
fi

# Reset time of the 5h window (ISO string or epoch seconds).
rt=""
if [ -n "$reset" ]; then
	case "$reset" in
	*[!0-9.]*) rt=$(date -d "$reset" +%H:%M 2>/dev/null) ;;
	*) rt=$(date -d "@${reset%.*}" +%H:%M 2>/dev/null) ;;
	esac
fi

# Project name: use the main repo name, also inside worktrees.
short=$(basename "$cwd")
gc=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
[ -n "$gc" ] && short=$(basename "$(dirname "$gc")")

# Profile and account.
cfg_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
prof=$(basename "$cfg_dir")
prof=${prof#.claude-}
[ "$prof" = ".claude" ] && prof=default
if [ -n "$CLAUDE_CONFIG_DIR" ]; then
	acc="$CLAUDE_CONFIG_DIR/.claude.json"
else
	acc="$HOME/.claude.json"
fi
who=$(jq -r '.oauthAccount.displayName // .oauthAccount.emailAddress // empty' "$acc" 2>/dev/null)
pu="$prof"
[ -n "$who" ] && pu="$prof:$who"

out="$E[36m$pu$R$D$E[01;34m$short$R"

# Git branch, with * when the tree is dirty.
br=""
if [ -n "$cwd" ] && git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
	br=$(git -C "$cwd" --no-optional-locks branch --show-current 2>/dev/null)
	[ -z "$br" ] && br=$(git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
	[ ${#br} -gt 20 ] && br="${br:0:19}…"
	if [ -n "$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null | head -1)" ]; then
		br="$br*"
	fi
fi
[ -n "$br" ] && out="$out$D$E[35m$br$R"

[ -n "$model" ] && out="$out$D$model"
out="$out$D$(printf '$%.2f' "$cost")"
out="$out$D$(col "$ctx")ctx:$(printf '%.0f' "$ctx")% (${used}k/${size}k)$R"

if [ -n "$five" ]; then
	f="$(col "$five")5h:$(printf '%.0f' "$five")%"
	[ -n "$rt" ] && f="$f (resets $rt)"
	out="$out$D$f$R"
fi
[ -n "$week" ] && out="$out$D$(col "$week")7d:$(printf '%.0f' "$week")%$R"

printf '%s' "$out"
