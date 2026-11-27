#!/usr/bin/env bash
# Lance Claude Code dans les fenêtres agents.
# Usage : launch_agents.sh [all|workers|orchestrator|check-trust] [--timeout 90]
#   workers      : dev, tester, reviewer (prompt : lire PROTOCOL + BRIEF, attendre, répondre prêt)
#   orchestrator : l'orchestrateur (prompt : exécuter le BRIEF selon PROTOCOL)
#   all          : workers puis orchestrateur, sauf si un écran « trust this folder » bloque
#   check-trust  : liste les fenêtres bloquées sur « Do you trust this folder? »
# Codes retour : 0 ok, 3 écran de confiance à valider par l'humain, 1 erreur.
# Le dossier n'est JAMAIS approuvé automatiquement : c'est à l'humain de choisir
# « Yes, I trust this folder » dans chaque fenêtre signalée.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

PHASE="${1:-all}"; [ $# -gt 0 ] && shift
TIMEOUT=90
while [ $# -gt 0 ]; do
  case "$1" in
    --timeout) TIMEOUT="$2"; shift 2 ;;
    *) die "argument inconnu : $1" ;;
  esac
done
SESSION="$(team_session)"
WORKERS=(dev tester reviewer)
CLAUDE_BIN="${TEAM_CLAUDE_BIN:-claude.exe}"
PERM_MODE="${TEAM_PERMISSION_MODE:-auto}"

tag() { case "$1" in orchestrator) echo ORCH ;; dev) echo DEV ;; tester) echo TEST ;; reviewer) echo REVIEW ;; *) echo "$1" | tr a-z A-Z ;; esac; }

write_prompt() { # role -> .orchestration/prompts/<role>.txt
  local role="$1" tg; tg="$(tag "$1")"
  mkdir -p "$ORCH_DIR/prompts"
  if [ "$role" = orchestrator ]; then
    cat > "$ORCH_DIR/prompts/$role.txt" <<EOF
Tu es l'agent orchestrator (préfixe [ORCH]) d'une équipe d'agents Claude Code dans la session tmux '$SESSION'. Lis .orchestration/PROTOCOL.md puis .orchestration/BRIEF.md. Vérifie avec .orchestration/bin/peek.sh que dev, tester et reviewer ont répondu « prêt ». Puis exécute le BRIEF selon le PROTOCOL, jusqu'au bout et en autonomie : découpe, assigne, suis, commite, et termine par .orchestration/reports/FINAL.md. Tu ne codes pas toi-même.
EOF
  else
    cat > "$ORCH_DIR/prompts/$role.txt" <<EOF
Tu es l'agent $role (préfixe [$tg]) d'une équipe d'agents Claude Code dans la session tmux '$SESSION'. Lis .orchestration/PROTOCOL.md puis .orchestration/BRIEF.md. Ne commence aucun travail : attends qu'une tâche te soit envoyée par l'orchestrateur ([ORCH]). Pour l'instant, réponds seulement « [$tg] prêt » ici (n'envoie rien à personne) puis termine ton tour.
EOF
  fi
}

launch() { # role
  local role="$1" cur
  cur="$(t display-message -p -t "$SESSION:$role" '#{pane_current_command}')" || die "fenêtre '$role' introuvable"
  case "$cur" in bash|zsh|sh|fish) ;; *) echo "  $role : déjà occupé ('$cur'), ignoré."; return ;; esac
  write_prompt "$role"
  # Commande ASCII uniquement ; le prompt (accents compris) est lu depuis le fichier.
  # CLAUDE_CODE_FORCE_SESSION_PERSISTENCE (passée à Windows via WSLENV) garde les transcripts
  # même si l'agent hérite d'un marqueur de session enfant.
  t send-keys -t "$SESSION:$role" -l \
    "CLAUDE_CODE_FORCE_SESSION_PERSISTENCE=1 WSLENV=\"\${WSLENV:+\$WSLENV:}CLAUDE_CODE_FORCE_SESSION_PERSISTENCE\" $CLAUDE_BIN --permission-mode $PERM_MODE --name $role \"\$(cat .orchestration/prompts/$role.txt)\""
  t send-keys -t "$SESSION:$role" Enter
  echo "  $role : lancé."
}

pane_text() { t capture-pane -p -J -t "$SESSION:$1" -S -200 2>/dev/null | tr -d '\r'; }
is_trust() { pane_text "$1" | grep -qiE 'trust this folder|trust the files in this folder'; }
# Réponse de l'agent (ligne « ● [DEV] prêt »), pas le prompt affiché qui contient aussi le texte.
is_ready() { pane_text "$1" | grep -qE "^[^[:alnum:]]*● *\[$(tag "$1")\] pr"; }

# Attend que chaque rôle soit prêt OU bloqué sur l'écran de confiance. Retourne 3 si blocage.
wait_roles() {
  local start; start=$(date +%s)
  local pending=("$@") blocked=()
  while [ ${#pending[@]} -gt 0 ] && [ $(( $(date +%s) - start )) -lt "$TIMEOUT" ]; do
    sleep 3
    local next=()
    for r in "${pending[@]}"; do
      if is_trust "$r"; then blocked+=("$r")
      elif [ "$r" != orchestrator ] && is_ready "$r"; then echo "  $r : prêt."
      elif [ "$r" = orchestrator ] && [ $(( $(date +%s) - start )) -ge 15 ]; then echo "  orchestrator : démarré."
      else next+=("$r"); fi
    done
    pending=("${next[@]+"${next[@]}"}")
  done
  for r in "${pending[@]+"${pending[@]}"}"; do echo "  $r : pas encore prêt après ${TIMEOUT}s (vérifier avec peek.sh $r)."; done
  if [ ${#blocked[@]} -gt 0 ]; then
    echo "TRUST_REQUIRED: ${blocked[*]}"
    echo "Action humaine : dans chacune de ces fenêtres, choisir « Yes, I trust this folder »."
    return 3
  fi
}

check_trust() {
  local blocked=()
  for r in "${WORKERS[@]}" orchestrator; do is_trust "$r" && blocked+=("$r"); done
  if [ ${#blocked[@]} -gt 0 ]; then echo "TRUST_REQUIRED: ${blocked[*]}"; return 3; fi
  echo "Aucun écran de confiance en attente."
}

case "$PHASE" in
  workers)
    echo "Lancement des agents de travail :"
    for r in "${WORKERS[@]}"; do launch "$r"; done
    wait_roles "${WORKERS[@]}" ;;
  orchestrator)
    check_trust >/dev/null || die "des agents attendent encore la validation du dossier : $(check_trust | sed 's/TRUST_REQUIRED: //')"
    echo "Lancement de l'orchestrateur :"
    launch orchestrator
    wait_roles orchestrator ;;
  all)
    "$0" workers --timeout "$TIMEOUT" || exit $?
    "$0" orchestrator --timeout "$TIMEOUT" ;;
  check-trust) check_trust ;;
  *) die "phase inconnue : $PHASE" ;;
esac
