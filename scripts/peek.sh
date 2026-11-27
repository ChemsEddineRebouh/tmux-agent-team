#!/usr/bin/env bash
# Affiche les N dernières lignes d'une fenêtre tmux.
# Usage : peek.sh <fenetre> [N=40]
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[ $# -ge 1 ] || die "usage : peek.sh <fenetre> [N]"
WIN="$1"; N="${2:-40}"
SESSION="$(team_session)"
# capture-pane renvoie l'écran visible + N lignes d'historique : on retire les lignes
# vides du bas de l'écran puis on garde les N dernières.
t capture-pane -p -J -t "$SESSION:$WIN" -S "-$N" | tr -d '\r' \
  | awk '{a[NR]=$0} END{n=NR; while(n>0 && a[n] ~ /^[[:space:]]*$/) n--; s=n-'"$N"'+1; if(s<1)s=1; for(i=s;i<=n;i++) print a[i]}'
