#!/usr/bin/env bash
# Prépare un projet pour l'équipe d'agents.
# Usage : init.sh -s <session> [-d <dossier projet>] [--brief-file <fichier> | --task "texte"]
#  - git init si besoin + hook commit-msg qui refuse toute attribution à Claude
#  - .orchestration/{bin,msgs,reports,prompts} + scripts + PROTOCOL.md + BRIEF.md
#  - .orchestration/msgs/ et prompts/ ajoutés au .gitignore
set -euo pipefail
SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SKILL_DIR/scripts/common.sh"

SESSION="" PROJECT="$PWD" BRIEF_FILE="" TASK=""
while [ $# -gt 0 ]; do
  case "$1" in
    -s|--session) SESSION="$2"; shift 2 ;;
    -d|--dir) PROJECT="$2"; shift 2 ;;
    --brief-file) BRIEF_FILE="$2"; shift 2 ;;
    --task) TASK="$2"; shift 2 ;;
    -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
    *) die "argument inconnu : $1" ;;
  esac
done
[ -n "$SESSION" ] || die "nom de session requis (-s)"
[[ "$SESSION" =~ ^[A-Za-z0-9_-]+$ ]] || die "nom de session invalide"
mkdir -p "$PROJECT"
cd "$PROJECT"
O=.orchestration

# 1. git
if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git init -q && echo "Dépôt git initialisé."
fi
HOOKS="$(git rev-parse --git-path hooks)"
mkdir -p "$HOOKS"
cp "$SKILL_DIR/templates/commit-msg" "$HOOKS/commit-msg"
chmod +x "$HOOKS/commit-msg"

# 2. .orchestration
mkdir -p "$O/bin" "$O/msgs" "$O/reports" "$O/prompts"
for f in common.sh send.sh peek.sh run.sh wait.sh launch_agents.sh; do
  cp "$SKILL_DIR/scripts/$f" "$O/bin/$f"; chmod +x "$O/bin/$f"
done
cp "$SKILL_DIR/templates/PROTOCOL.md" "$O/PROTOCOL.md"
printf '%s\n' "$SESSION" > "$O/session"

if [ -n "$BRIEF_FILE" ]; then
  [ -f "$BRIEF_FILE" ] || die "brief introuvable : $BRIEF_FILE"
  cp "$BRIEF_FILE" "$O/BRIEF.md"
  echo "BRIEF.md copié depuis $BRIEF_FILE."
elif [ ! -f "$O/BRIEF.md" ]; then
  cp "$SKILL_DIR/templates/BRIEF.md" "$O/BRIEF.md"
  if [ -n "$TASK" ]; then
    # Insère la tâche dans la section Objectif (à compléter ensuite si besoin).
    TASK="$TASK" awk '{print} /^## Objectif/{print ""; print ENVIRON["TASK"]; skip=1; next}' "$O/BRIEF.md" > "$O/BRIEF.tmp"
    mv "$O/BRIEF.tmp" "$O/BRIEF.md"
  fi
  echo "BRIEF.md créé depuis le gabarit (à compléter)."
fi

# 3. .gitignore
touch .gitignore
for line in ".orchestration/msgs/" ".orchestration/prompts/" ".orchestration/session"; do
  grep -qxF "$line" .gitignore || printf '%s\n' "$line" >> .gitignore
done
echo "Projet prêt : $(pwd)/$O (session '$SESSION')."
