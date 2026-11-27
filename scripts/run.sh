#!/usr/bin/env bash
# Lance une commande dans une fenêtre de travail (shell bash de WSL).
# Usage : run.sh [--force] <fenetre> "<commande>; echo DONE-<etape>"
# Refuse si la fenêtre exécute déjà quelque chose (sauf --force).
# Rappel : le shell des fenêtres est WSL -> utiliser py.exe, node.exe,
#          cmd.exe /c npm ..., git.exe (binaires Windows via l'interop).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

FORCE=0
[ "${1:-}" = "--force" ] && { FORCE=1; shift; }
[ $# -ge 2 ] || die "usage : run.sh [--force] <fenetre> \"commande\""
WIN="$1"; shift
CMD="$*"
SESSION="$(team_session)"

CUR="$(t display-message -p -t "$SESSION:$WIN" '#{pane_current_command}')"
case "$CUR" in
  bash|zsh|sh|fish) ;;
  *)
    if [ "$FORCE" = 0 ]; then
      die "la fenêtre '$WIN' exécute encore '$CUR'. Attends la fin (peek.sh / wait.sh) ou utilise une autre fenêtre."
    fi ;;
esac
t send-keys -t "$SESSION:$WIN" -l "$CMD"
t send-keys -t "$SESSION:$WIN" Enter
echo "Lancé dans '$WIN' : $CMD"
