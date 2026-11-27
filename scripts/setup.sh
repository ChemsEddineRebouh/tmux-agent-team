#!/usr/bin/env bash
# Crée la session tmux de l'équipe d'agents.
# Usage : setup.sh -s <session> [-d <dossier projet>] [-w main,run,server,logs]
#                  [-a orchestrator,dev,tester,reviewer] [--no-attach] [--reuse]
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

SESSION="" PROJECT="$PWD" WORK="main,run,server,logs" AGENTS="orchestrator,dev,tester,reviewer"
ATTACH=1 REUSE=0
while [ $# -gt 0 ]; do
  case "$1" in
    -s|--session) SESSION="$2"; shift 2 ;;
    -d|--dir) PROJECT="$2"; shift 2 ;;
    -w|--work) WORK="$2"; shift 2 ;;
    -a|--agents) AGENTS="$2"; shift 2 ;;
    --no-attach) ATTACH=0; shift ;;
    --reuse) REUSE=1; shift ;;
    -h|--help) sed -n '2,4p' "$0"; exit 0 ;;
    *) die "argument inconnu : $1" ;;
  esac
done
[ -n "$SESSION" ] || die "nom de session requis (-s)"
[[ "$SESSION" =~ ^[A-Za-z0-9_-]+$ ]] || die "nom de session invalide (lettres, chiffres, _ et - seulement)"
[ -d "$PROJECT" ] || die "dossier introuvable : $PROJECT"

PROJECT_ABS="$(cd "$PROJECT" && pwd)"
WDIR="$(to_wsl_path "$PROJECT_ABS")"
echo "Projet : $PROJECT_ABS  (WSL : $WDIR)"

# 1. Keep-alive WSL : un wsl.exe caché qui dort, pour que la VM ne s'éteigne pas.
KEEPALIVE_MARK=987654321
if in_wsl "pgrep -f 'sleep $KEEPALIVE_MARK' >/dev/null"; then
  echo "Keep-alive WSL déjà actif."
else
  powershell.exe -NoProfile -Command "Start-Process -WindowStyle Hidden wsl.exe -ArgumentList '-d','$WSL_DISTRO','--exec','sleep','$KEEPALIVE_MARK'" \
    && echo "Keep-alive WSL lancé."
fi

# 2. Session tmux
if t has-session -t "=$SESSION" 2>/dev/null; then
  if [ "$REUSE" = 1 ]; then
    echo "Session '$SESSION' existante réutilisée."
  else
    die "la session tmux '$SESSION' existe déjà (utilise --reuse ou un autre nom)"
  fi
else
  IFS=',' read -r -a WORK_W <<< "$WORK"
  IFS=',' read -r -a AGENT_W <<< "$AGENTS"
  ALL=("${WORK_W[@]}" "${AGENT_W[@]}")
  t new-session -d -s "$SESSION" -n "${ALL[0]}" -c "$WDIR" -x 220 -y 50
  t set-option -t "$SESSION" history-limit 50000 >/dev/null
  t set-option -t "$SESSION" mouse on >/dev/null
  for w in "${ALL[@]:1}"; do
    t new-window -d -t "$SESSION:" -n "$w" -c "$WDIR"
  done
  # Empêche le renommage automatique des fenêtres (les scripts ciblent par nom).
  for w in "${ALL[@]}"; do
    t set-option -w -t "$SESSION:$w" automatic-rename off >/dev/null
    t set-option -w -t "$SESSION:$w" allow-rename off >/dev/null
  done
  echo "Session '$SESSION' créée : ${ALL[*]}"
fi

# 3. Mémorise le nom de session pour les autres scripts.
if [ -d "$PROJECT_ABS/.orchestration" ]; then
  printf '%s\n' "$SESSION" > "$PROJECT_ABS/.orchestration/session"
fi

# 4. Vue pour l'humain : Windows Terminal attaché à la session.
if [ "$ATTACH" = 1 ]; then
  first_agent="${AGENTS%%,*}"
  t select-window -t "$SESSION:$first_agent" 2>/dev/null || true
  # Au premier plan : wt.exe rend la main tout de suite. (En arrière-plan avec &, il est tué
  # à la sortie du script et aucune fenêtre ne s'ouvre.)
  wt.exe -w new wsl.exe -d "$WSL_DISTRO" -- tmux attach -t "$SESSION" </dev/null >/dev/null 2>&1 \
    || echo "Attention : wt.exe a échoué. Ouvrir à la main : wt.exe wsl.exe -d $WSL_DISTRO -- tmux attach -t $SESSION"
  sleep 3
  if [ -n "$(t list-clients -t "$SESSION" 2>/dev/null)" ]; then
    echo "Windows Terminal ouvert et attaché à la session '$SESSION'."
  else
    echo "Attention : aucun terminal attaché à '$SESSION'. Ouvrir à la main : wt.exe wsl.exe -d $WSL_DISTRO -- tmux attach -t $SESSION"
  fi
fi
t list-windows -t "$SESSION" -F '  #{window_index}: #{window_name}'
