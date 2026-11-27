#!/usr/bin/env bash
# Envoie un message à un agent (fenêtre tmux) et le valide.
# Usage : send.sh <fenetre> "message"
#         send.sh <fenetre> -            (message lu sur l'entrée standard)
#         send.sh <fenetre> -f fichier   (message lu dans un fichier)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[ $# -ge 2 ] || die "usage : send.sh <fenetre> \"message\" | - | -f fichier"
WIN="$1"; shift
SESSION="$(team_session)"

mkdir -p "$ORCH_DIR/msgs"
MSG_FILE="$ORCH_DIR/msgs/$(date +%Y%m%d-%H%M%S)-$$-to-$WIN.txt"
case "$1" in
  -)  cat > "$MSG_FILE" ;;
  -f) cat "$2" > "$MSG_FILE" ;;
  *)  printf '%s' "$*" > "$MSG_FILE" ;;
esac
# Retire le saut de ligne final pour que seul notre Enter valide le message.
printf '%s' "$(cat "$MSG_FILE")" > "$MSG_FILE"
[ -s "$MSG_FILE" ] || die "message vide"

t has-session -t "=$SESSION" 2>/dev/null || die "session tmux '$SESSION' introuvable"
BUF="msg-$$-$RANDOM"
t load-buffer -b "$BUF" "$(to_wsl_path "$(cd "$(dirname "$MSG_FILE")" && pwd)/$(basename "$MSG_FILE")")"
# -p : collage "bracketed" (les sauts de ligne ne valident pas), -d : supprime le buffer.
t paste-buffer -p -d -b "$BUF" -t "$SESSION:$WIN"
sleep 1
# Enter séparé : indispensable pour que le TUI de Claude Code valide le message.
t send-keys -t "$SESSION:$WIN" Enter
echo "Message envoyé à '$WIN' ($(wc -c < "$MSG_FILE") octets)."
