#!/usr/bin/env bash
# Attend qu'une ligne exacte (ex. DONE-tests-01) apparaisse dans une fenêtre.
# Usage : wait.sh <fenetre> <marqueur> [timeout_s=600]
# Code retour : 0 trouvé, 124 timeout. Affiche les 30 dernières lignes à la fin.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[ $# -ge 2 ] || die "usage : wait.sh <fenetre> <marqueur> [timeout_s]"
WIN="$1"; MARK="$2"; TIMEOUT="${3:-600}"
SESSION="$(team_session)"
start=$(date +%s)
while :; do
  # La ligne de commande tapée contient "echo MARK" : on ne retient que la ligne exacte.
  if t capture-pane -p -J -t "$SESSION:$WIN" -S -2000 | tr -d '\r' | grep -qx -- "$MARK"; then
    "$(dirname "${BASH_SOURCE[0]}")/peek.sh" "$WIN" 30
    exit 0
  fi
  if [ $(( $(date +%s) - start )) -ge "$TIMEOUT" ]; then
    echo "Timeout ($TIMEOUT s) : '$MARK' pas vu dans '$WIN'." >&2
    "$(dirname "${BASH_SOURCE[0]}")/peek.sh" "$WIN" 30
    exit 124
  fi
  sleep 5
done
