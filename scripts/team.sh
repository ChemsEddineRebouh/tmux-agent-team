#!/usr/bin/env bash
# team.sh — équipe d'agents Claude Code dans tmux.
#
#   team.sh up [--agents "DEV,TEST,REVIEW"] [--dir <projet>] [--task-file <f>] [--remote] [--open]
#   team.sh list
#   team.sh peek <LABEL> [N]
#   team.sh task <LABEL> "<texte>" | --file <f> | -   (id automatique, crée tasks/T00N-LABEL.md puis l'envoie)
#   team.sh mode <LABEL|all> <auto|acceptEdits|plan|default>   (sans relancer l'agent)
#   team.sh send <LABEL> <fichier-tâche>       (fichier nommé T003-DEV.md)
#   team.sh wait <LABEL> [--timeout N]          (défaut 3600 s)
#   team.sh report <LABEL>
#   team.sh add <LABEL> [--model m] [--effort e] [--dir <dossier> | --worktree]
#   team.sh remove <LABEL>
#   team.sh open                                (fenêtre de terminal sur la session)
#   team.sh down
#
# Option commune : --dir <projet> (défaut : dossier courant). Le dossier d'échange est
# <projet>/.agent-team/ (tasks/, reports/, prompts/, state/).
# Marche sous Linux/WSL (tmux local) et depuis Git Bash sous Windows (tmux via wsl.exe).
set -euo pipefail
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
die()  { echo "team: $*" >&2; exit 1; }
info() { echo "team: $*"; }

# ---------- arguments communs ----------
CMD="${1:-}"; [ $# -gt 0 ] && shift
PROJECT="$PWD"
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ "$CMD" = add ] && { ARGS+=("$1" "$2"); shift 2; continue; }; PROJECT="$2"; shift 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
set -- "${ARGS[@]+"${ARGS[@]}"}"
[ -d "$PROJECT" ] || die "dossier introuvable : $PROJECT"
PROJECT="$(cd "$PROJECT" && pwd)"
TD="$PROJECT/.agent-team"
ST="$TD/state"

# ---------- configuration ----------
# shellcheck source=/dev/null
source "$SKILL_DIR/team.conf"
[ -f "$TD/team.conf" ] && source "$TD/team.conf"

conf() { # conf VAR LABEL -> VAR_LABEL, VAR_<base>, VAR_DEFAULT
  local v="$1" l="$2" b; b="${2%%[0-9]*}"
  local a="${v}_${l}" c="${v}_${b}" d="${v}_DEFAULT"
  if [ -n "${!a:-}" ]; then printf '%s' "${!a}"
  elif [ -n "${!c:-}" ]; then printf '%s' "${!c}"
  else printf '%s' "${!d:-}"; fi
}

# ---------- tmux : local, ou via WSL depuis Windows ----------
if [ "$(uname -s)" = Linux ] && command -v tmux >/dev/null 2>&1; then
  NATIVE=1
else
  NATIVE=0
  command -v wsl.exe >/dev/null 2>&1 || die "tmux introuvable (ni local, ni wsl.exe)"
fi
# Marqueurs posés par une session Claude parente. Hérités par les agents, ils leur font croire
# qu'ils sont des sous-sessions : « Transcript saving is off », et /resume devient impossible.
# Sous Windows, claude.exe lancé depuis WSL reçoit l'environnement Windows du wsl.exe qui a
# démarré le serveur tmux : on les retire donc aussi de chaque appel à wsl.exe.
CHILD_VARS=(-u CLAUDE_CODE_CHILD_SESSION -u CLAUDE_CODE_CHILD_NOTES_DIR)
wsl() { env "${CHILD_VARS[@]}" wsl.exe "$@"; }
tm() {
  if [ "$NATIVE" = 1 ]; then env "${CHILD_VARS[@]}" tmux "$@"
  else wsl -d "$WSL_DISTRO" --exec tmux "$@" | tr -d '\r'; return "${PIPESTATUS[0]}"; fi
}
pane_shell() { # exécute une commande dans le shell des panneaux
  if [ "$NATIVE" = 1 ]; then bash -c "$1"; else wsl -d "$WSL_DISTRO" --exec bash -c "$1" | tr -d '\r'; fi
}
# Préfixe des commandes claude lancées dans les panneaux.
launch_prefix() {
  local p="env -u CLAUDE_CODE_CHILD_SESSION -u CLAUDE_CODE_CHILD_NOTES_DIR"
  if [ "${FORCE_SESSION_PERSISTENCE:-1}" = 1 ]; then
    # Filet de sécurité : force l'enregistrement du transcript même si un marqueur subsiste.
    # WSLENV transmet la variable à claude.exe (Windows) ; sans effet sous Linux.
    p="$p CLAUDE_CODE_FORCE_SESSION_PERSISTENCE=1 WSLENV=\${WSLENV:+\$WSLENV:}CLAUDE_CODE_FORCE_SESSION_PERSISTENCE"
  fi
  printf '%s' "$p"
}
pane_path() { # chemin vu par ce script -> chemin vu par les panneaux
  if [ "$NATIVE" = 1 ]; then printf '%s\n' "$1"; return; fi
  local p; p="$(cygpath -m "$1" 2>/dev/null || printf '%s' "$1")"
  case "$p" in
    [A-Za-z]:/*) printf '/mnt/%s%s\n' "$(printf '%s' "${p:0:1}" | tr A-Z a-z)" "${p:2}" ;;
    *) printf '%s\n' "$p" ;;
  esac
}
gp() { # chemin pour les programmes Windows (git.exe) depuis Git Bash
  if [ "$NATIVE" = 0 ] && command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s\n' "$1"; fi
}
claude_bin() {
  [ -n "$CLAUDE_BIN" ] && { printf '%s' "$CLAUDE_BIN"; return; }
  if pane_shell 'command -v claude' >/dev/null 2>&1; then echo claude; else echo claude.exe; fi
}

# ---------- état ----------
session() { [ -f "$ST/session" ] && cat "$ST/session" || echo orch; }
need_up() { [ -f "$ST/session" ] && tm has-session -t "=$(session)" 2>/dev/null || die "pas d'équipe active (team up)"; }
valid_label() { [[ "$1" =~ ^[A-Z][A-Z0-9_]*$ ]] || die "label invalide : $1 (majuscules, ex. DEV, DEV2)"; }
pane_of() { # label -> pane_id (retrouvé par @label, jamais par index)
  tm list-panes -s -t "=$(session)" -F '#{pane_id} #{@label}' 2>/dev/null | awk -v l="$1" '$2==l {print $1; exit}'
}
agent_dir() { [ -f "$ST/$1.dir" ] && cat "$ST/$1.dir" || printf '%s\n' "$PROJECT"; }
agent_model()  { [ -f "$ST/$1.model" ]  && cat "$ST/$1.model"  || conf MODEL "$1"; }
agent_effort() { [ -f "$ST/$1.effort" ] && cat "$ST/$1.effort" || conf EFFORT "$1"; }
agent_perm()   { [ -f "$ST/$1.perm" ]   && cat "$ST/$1.perm"   || conf PERMISSION_MODE "$1"; }
orch_pane() { cat "$ST/orch.pane"; }

style_pane() { # pane label color
  tm set-option -p -t "$1" @label "$2" >/dev/null
  tm set-option -p -t "$1" @color "$3" >/dev/null
}

update_status() {
  local s line="" l
  s="$(session)"
  [ -f "$ST/order" ] || return 0
  for l in $(cat "$ST/order"); do
    line="$line #[fg=$(conf COLOR "$l"),bold]$l#[default] $(agent_model "$l") "
  done
  tm set-option -t "$s" status-left "#[bold][$s]#[default] " >/dev/null
  tm set-option -t "$s" status-left-length 30 >/dev/null
  tm set-option -t "$s" status-right "$line" >/dev/null
  tm set-option -t "$s" status-right-length 200 >/dev/null
}

relayout() {
  local w; w="$(tm display-message -p -t "$(orch_pane)" '#{window_id}')"
  tm set-option -w -t "$w" main-pane-width 50% >/dev/null
  tm select-layout -t "$w" main-vertical >/dev/null
}

# Prompt de rôle : templates/<x>.md, avec {{LABEL}} remplacé.
write_role_prompt() { # label dir
  local tpl; tpl="$SKILL_DIR/templates/$(conf TEMPLATE "$1")"
  [ -f "$tpl" ] || die "template introuvable : $tpl"
  mkdir -p "$2/.agent-team/prompts"
  sed "s/{{LABEL}}/$1/g" "$tpl" > "$2/.agent-team/prompts/$1.md"
}

# Crée le panneau d'un agent dans la colonne de droite et y lance Claude Code.
spawn_agent() { # label dir [model] [effort]
  local l="$1" d="$2" n last p model="${3:-}" effort="${4:-}" perm cmd
  valid_label "$l"
  [ -z "$(pane_of "$l")" ] || die "l'agent $l existe déjà"
  n=$(( $(tm list-panes -t "$(orch_pane)" -F x | wc -l) - 1 ))
  [ "$n" -lt "$MAX_AGENTS" ] || die "limite de $MAX_AGENTS agents atteinte (MAX_AGENTS)"
  if [ "$n" -eq 0 ]; then
    p="$(tm split-window -h -d -P -F '#{pane_id}' -t "$(orch_pane)" -c "$(pane_path "$d")")"
  else
    last="$(tm list-panes -t "$(orch_pane)" -F '#{pane_id}' | tail -n 1)"
    p="$(tm split-window -v -d -P -F '#{pane_id}' -t "$last" -c "$(pane_path "$d")")"
  fi
  style_pane "$p" "$l" "$(conf COLOR "$l")"
  printf '%s\n' "$d" > "$ST/$l.dir"
  printf '%s\n' "$l" >> "$ST/order"
  mkdir -p "$d/.agent-team/tasks" "$d/.agent-team/reports"
  write_role_prompt "$l" "$d"
  [ -n "$model" ]  && printf '%s\n' "$model" > "$ST/$l.model"
  [ -n "$effort" ] && printf '%s\n' "$effort" > "$ST/$l.effort"
  model="$(agent_model "$l")"; effort="$(agent_effort "$l")"; perm="$(conf PERMISSION_MODE "$l")"
  printf '%s\n' "$perm" > "$ST/$l.perm"
  [[ "$model$effort" =~ ^[A-Za-z0-9._-]*$ ]] || die "modèle ou effort invalide"
  cmd="$(launch_prefix) $(claude_bin) --name $l"
  [ -n "$model" ]  && cmd="$cmd --model $model"
  [ -n "$effort" ] && cmd="$cmd --effort $effort"
  [ -n "$perm" ]   && cmd="$cmd --permission-mode $perm"
  # Commande courte et ASCII ; le prompt (accents, lignes) est lu depuis le fichier.
  tm send-keys -t "$p" -l "$cmd \"\$(cat .agent-team/prompts/$l.md)\""
  tm send-keys -t "$p" Enter
  relayout
  update_status
  info "$l lancé ($model/$effort, permissions $perm) dans $d"
}

# Attend « <LABEL> prêt » à l'écran (seul usage de la capture d'écran : le démarrage).
wait_ready() { # labels...
  local start pending next l p txt
  start=$(date +%s); pending=("$@")
  while [ ${#pending[@]} -gt 0 ] && [ $(( $(date +%s) - start )) -lt 150 ]; do
    sleep 4; next=()
    for l in "${pending[@]}"; do
      p="$(pane_of "$l")"; txt="$(tm capture-pane -p -J -t "$p" -S -60 2>/dev/null || true)"
      if grep -qiE 'trust this folder|trust the files' <<<"$txt"; then
        info "$l : écran « Do you trust this folder? » — l'utilisateur doit choisir « Yes » dans ce panneau."
      elif grep -qE "^[^[:alnum:]]*● *\*{0,2}$l prêt" <<<"$txt"; then
        info "$l : prêt."
      else next+=("$l"); fi
    done
    pending=("${next[@]+"${next[@]}"}")
  done
  for l in "${pending[@]+"${pending[@]}"}"; do info "$l : pas encore prêt (regarder son panneau)."; done
}

# Instructions de l'orchestrateur : templates/orchestrator.md avec les chemins réels.
write_orch_prompt() { # fichier
  local team="$SKILL_DIR/scripts/team.sh"
  sed -e "s#{{TEAM}}#${team//#/\\#}#g" -e "s#{{PROJECT}}#${PROJECT//#/\\#}#g" \
    "$SKILL_DIR/templates/orchestrator.md" > "$1"
}

ensure_gitignore() {
  touch "$PROJECT/.gitignore"
  grep -qxF ".agent-team/" "$PROJECT/.gitignore" || printf '%s\n' ".agent-team/" >> "$PROJECT/.gitignore"
  # Aussi dans .git/info/exclude (commun à tous les worktrees).
  local ex; ex="$(git -C "$(gp "$PROJECT")" rev-parse --git-common-dir 2>/dev/null | tr -d '\r' || true)"
  if [ -n "$ex" ]; then
    case "$ex" in /*|[A-Za-z]:*) ;; *) ex="$PROJECT/$ex" ;; esac
    mkdir -p "$ex/info"; touch "$ex/info/exclude"
    grep -qxF ".agent-team/" "$ex/info/exclude" || printf '%s\n' ".agent-team/" >> "$ex/info/exclude"
  fi
}

# ---------- sous-commandes ----------
cmd_up() {
  local agents="$AGENTS" task_file="" remote="$ORCH_REMOTE_CONTROL" open=0 s=orch embed=0 orch w
  while [ $# -gt 0 ]; do
    case "$1" in
      --agents) agents="$2"; shift 2 ;;
      --task-file) task_file="$2"; shift 2 ;;
      --remote) remote=1; shift ;;
      --open) open=1; shift ;;
      --no-open) open=0; shift ;;
      *) die "up : option inconnue $1" ;;
    esac
  done
  [ -f "$ST/session" ] && tm has-session -t "=$(session)" 2>/dev/null && die "une équipe tourne déjà ($(session)) : team down d'abord"
  rm -rf "$ST"; mkdir -p "$ST" "$TD/tasks" "$TD/reports" "$TD/prompts"
  ensure_gitignore

  if [ "$NATIVE" = 1 ] && [ -n "${TMUX_PANE:-}" ]; then
    # Déjà dans tmux : le panneau courant (cette session Claude) devient l'orchestrateur.
    embed=1; orch="$TMUX_PANE"; s="$(tmux display-message -p -t "$orch" '#S')"
    tm rename-window -t "$orch" orchestrator
  else
    tm has-session -t "=orch" 2>/dev/null && die "la session tmux « orch » existe déjà"
    tm new-session -d -s orch -n orchestrator -x 220 -y 50 -c "$(pane_path "$PROJECT")"
    orch="$(tm display-message -p -t "orch:orchestrator" '#{pane_id}')"
  fi
  # Pas de marqueur de sous-session dans l'environnement tmux des nouveaux panneaux.
  for v in CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_CHILD_NOTES_DIR; do
    tm set-environment -g -u "$v" 2>/dev/null || true
    tm set-environment -t "$s" -u "$v" 2>/dev/null || true
  done
  printf '%s\n' "$s" > "$ST/session"; printf '%s\n' "$orch" > "$ST/orch.pane"; printf '%s\n' "$embed" > "$ST/embed"
  w="$(tm display-message -p -t "$orch" '#{window_id}')"
  tm set-option -t "$s" mouse on >/dev/null
  tm set-option -w -t "$w" pane-border-status top >/dev/null
  tm set-option -w -t "$w" pane-border-lines heavy >/dev/null
  tm set-option -w -t "$w" pane-border-format \
    ' #[fg=colour16,bg=#{?#{@color},#{@color},colour244},bold] #{?#{@label},#{@label},shell} #[default] ' >/dev/null
  style_pane "$orch" ORCH "$COLOR_ORCH"

  IFS=',' read -r -a list <<< "$agents"
  for l in "${list[@]}"; do spawn_agent "$(echo "$l" | tr -d ' ')" "$PROJECT"; done

  if [ "$embed" = 0 ]; then
    # Nouvel orchestrateur dans le panneau de gauche.
    local sys="$TD/prompts/ORCH.system.md" first="$TD/prompts/ORCH.task.md" cmd
    write_orch_prompt "$sys"
    printf '\nL'"'"'équipe est déjà lancée dans la session tmux « %s » (team up est fait : ne le relance pas).\n' "$s" >> "$sys"
    if [ -n "$task_file" ]; then cp "$task_file" "$first"
    else printf '%s\n' "Lis tes instructions, vérifie l'équipe (team list), puis demande-moi la tâche à réaliser." > "$first"; fi
    cmd="$(launch_prefix) $(claude_bin) --name orchestrator"
    [ -n "$ORCH_MODEL" ] && cmd="$cmd --model $ORCH_MODEL"
    [ -n "$ORCH_EFFORT" ] && cmd="$cmd --effort $ORCH_EFFORT"
    [ -n "$ORCH_PERMISSION_MODE" ] && cmd="$cmd --permission-mode $ORCH_PERMISSION_MODE"
    [ "$remote" = 1 ] && cmd="$cmd --remote-control orchestrateur"
    tm send-keys -t "$orch" -l "$cmd --append-system-prompt \"\$(cat .agent-team/prompts/ORCH.system.md)\" \"\$(cat .agent-team/prompts/ORCH.task.md)\""
    tm send-keys -t "$orch" Enter
    info "orchestrateur lancé dans le panneau de gauche${remote:+$( [ "$remote" = 1 ] && echo ' (contrôle à distance activé)')}."
  fi
  tm select-pane -t "$orch" >/dev/null

  [ "$embed" = 0 ] && [ "$open" = 1 ] && cmd_open
  wait_ready "${list[@]// /}"
}

# Ouvre une fenêtre de terminal attachée à la session (Windows Terminal sous Windows).
cmd_open() {
  need_up
  local s; s="$(session)"
  if [ "$(cat "$ST/embed" 2>/dev/null)" = 1 ]; then info "l'équipe est dans ta session tmux actuelle ($s)."; return 0; fi
  if [ "$NATIVE" = 0 ] && command -v wt.exe >/dev/null 2>&1; then
    if env "${CHILD_VARS[@]}" wt.exe -w new wsl.exe -d "$WSL_DISTRO" -- tmux attach -t "$s" </dev/null >/dev/null 2>&1; then
      info "Windows Terminal ouvert sur la session $s."
    else
      info "ouvrir à la main : wsl.exe -d $WSL_DISTRO -- tmux attach -t $s"
    fi
  else
    info "pour voir l'équipe, dans un terminal : tmux attach -t $s"
  fi
}

cmd_list() {
  need_up
  local l t st
  printf '%-6s %-8s %-9s %-24s %-12s %s\n' PANE LABEL TAILLE MODELE PERMISSIONS ETAT
  tm list-panes -s -t "=$(session)" -F '#{pane_id} #{@label} #{pane_width}x#{pane_height} #{pane_current_command}' |
  while read -r id l size cmdname; do
    [ -n "$l" ] || continue
    if [ "$l" = ORCH ]; then printf '%-6s %-8s %-9s %-24s %-12s %s\n' "$id" ORCH "$size" "-" "-" "orchestrateur"; continue; fi
    st="en attente"
    case "$cmdname" in bash|zsh|sh|fish) st="arrêté (shell)" ;; esac
    if [ -f "$ST/$l.last" ]; then
      t="$(cat "$ST/$l.last")"
      if report_done "$l" "$t"; then st="libre ($t terminé)"; else st="travaille sur $t"; fi
    fi
    printf '%-6s %-8s %-9s %-24s %-12s %s\n' "$id" "$l" "$size" "$(agent_model "$l")/$(agent_effort "$l")" "$(agent_perm "$l")" "$st"
  done
}

report_file() { printf '%s/.agent-team/reports/%s-%s.md\n' "$(agent_dir "$1")" "$2" "$1"; }
report_done() { # label task_id : la dernière ligne non vide est exactement « ## FIN <id> »
  local f; f="$(report_file "$1" "$2")"
  [ -f "$f" ] && [ "$(tr -d '\r' < "$f" | awk 'NF{last=$0} END{print last}')" = "## FIN $2" ]
}

cmd_send() {
  need_up
  [ $# -eq 2 ] || die "usage : team send <LABEL> <fichier-tâche>"
  local l="$1" f="$2" id p d dst
  valid_label "$l"; [ -f "$f" ] || die "fichier introuvable : $f"
  id="$(basename "$f" | grep -oE '^T[0-9]+' || true)"
  [ -n "$id" ] || die "le nom du fichier doit commencer par l'id de tâche (ex. T003-$l.md)"
  p="$(pane_of "$l")"; [ -n "$p" ] || die "agent $l introuvable (team list)"
  d="$(agent_dir "$l")"
  # Consigne de fin, ajoutée si le fichier ne l'a pas déjà.
  if ! grep -qF "## FIN $id" "$f"; then
    printf '\n\nÉcris ton rapport dans .agent-team/reports/%s-%s.md (statut: OK/ÉCHEC/BLOQUÉ, fichiers modifiés, résumé, problèmes), puis une dernière ligne exactement `## FIN %s`.\n' "$id" "$l" "$id" >> "$f"
  fi
  dst="$d/.agent-team/tasks/$(basename "$f")"
  [ "$(cd "$(dirname "$f")" && pwd)/$(basename "$f")" = "$dst" ] || { mkdir -p "$(dirname "$dst")"; cp "$f" "$dst"; }
  # Un ancien rapport du même id ne doit pas faire croire que c'est fini.
  [ -f "$(report_file "$l" "$id")" ] && mv "$(report_file "$l" "$id")" "$(report_file "$l" "$id").old"
  printf '%s\n' "$id" > "$ST/$l.last"
  # Envoi en bloc : load-buffer (depuis stdin) + paste-buffer en mode « bracketed », puis Enter.
  local buf="team-$$-$RANDOM"
  tr -d '\r' < "$f" | tm load-buffer -b "$buf" -
  tm paste-buffer -p -d -b "$buf" -t "$p"
  sleep 1
  tm send-keys -t "$p" Enter
  info "$id envoyée à $l (rapport attendu : .agent-team/reports/$id-$l.md)"
}

cmd_task() { # label "texte" | - | --file chemin : id automatique, fichier de tâche, envoi
  need_up
  local usage="usage : team task <LABEL> \"<texte>\" | --file <chemin> | - (entrée standard)"
  [ $# -ge 2 ] || die "$usage"
  local l="$1" n f src=""
  if [ "$2" = --file ]; then
    [ $# -eq 3 ] || die "$usage"; src="$3"; [ -f "$src" ] || die "fichier introuvable : $src"
  else
    [ $# -eq 2 ] || die "$usage (texte avec guillemets ou apostrophes : utiliser --file)"
  fi
  valid_label "$l"; [ -n "$(pane_of "$l")" ] || die "agent $l introuvable (team list)"
  mkdir -p "$TD/tasks"
  n="$(ls "$TD/tasks" 2>/dev/null | sed -n 's/^T\([0-9][0-9]*\)-.*/\1/p' | sed 's/^0*//' | sort -n | tail -n 1)"
  f="$TD/tasks/$(printf 'T%03d' $(( ${n:-0} + 1 )))-$l.md"
  if [ -n "$src" ]; then tr -d '\r' < "$src" > "$f"
  elif [ "$2" = - ]; then cat > "$f"
  else printf '%s\n' "$2" > "$f"; fi
  [ -s "$f" ] || { rm -f "$f"; die "tâche vide"; }
  cmd_send "$l" "$f"
}

# Mode de permission affiché par le TUI de Claude Code (bas de l'écran).
screen_mode() { # pane -> auto|acceptEdits|plan|bypassPermissions|default
  local txt; txt="$(tm capture-pane -p -J -t "$1" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -n 4)"
  if   grep -qi 'auto mode on' <<<"$txt"; then echo auto
  elif grep -qi 'accept edits on' <<<"$txt"; then echo acceptEdits
  elif grep -qi 'plan mode on' <<<"$txt"; then echo plan
  elif grep -qi 'bypass permissions on' <<<"$txt"; then echo bypassPermissions
  else echo default; fi
}

# Change le mode de permission d'agents en marche, sans les relancer : Shift+Tab fait défiler
# les modes dans Claude Code ; on appuie jusqu'à voir le mode voulu à l'écran.
cmd_mode() {
  need_up
  [ $# -eq 2 ] || die "usage : team mode <LABEL|all> <auto|acceptEdits|plan|default>"
  local target="$1" want="$2" labels=() l p i cur ok
  case "$want" in auto|acceptEdits|plan|default|bypassPermissions) ;; manual) want=default ;;
    *) die "mode non accessible par Shift+Tab : $want (auto, acceptEdits, plan, default)" ;; esac
  if [ "$target" = all ]; then read -r -a labels <<< "$(cat "$ST/order" 2>/dev/null)"
  else valid_label "$target"; labels=("$target"); fi
  for l in "${labels[@]}"; do
    p="$(pane_of "$l")"; [ -n "$p" ] || { info "$l : introuvable."; continue; }
    ok=0
    for i in 1 2 3 4 5 6 7; do
      cur="$(screen_mode "$p")"
      [ "$cur" = "$want" ] && { ok=1; break; }
      tm send-keys -t "$p" BTab; sleep 1
    done
    if [ "$ok" = 1 ]; then printf '%s\n' "$want" > "$ST/$l.perm"; info "$l : mode $want."
    else info "$l : mode $want introuvable par Shift+Tab (resté sur $(screen_mode "$p")). Pour un mode hors cycle, mettre PERMISSION_MODE_$l dans .agent-team/team.conf puis remove/add."; fi
  done
}

cmd_peek() {
  need_up
  local l="${1:-}" n="${2:-40}" p
  [ -n "$l" ] || die "usage : team peek <LABEL> [N]"
  [[ "$n" =~ ^[0-9]+$ ]] || die "N doit être un nombre"
  p="$(pane_of "$l")"; [ -n "$p" ] || die "agent $l introuvable"
  tm capture-pane -p -J -t "$p" -S -200 | grep -v '^[[:space:]]*$' | tail -n "$n"
}

cmd_wait() {
  need_up
  local l="${1:-}" timeout=3600 id start
  [ -n "$l" ] || die "usage : team wait <LABEL> [--timeout N]"
  shift; [ "${1:-}" = --timeout ] && timeout="$2"
  [ -f "$ST/$l.last" ] || die "aucune tâche envoyée à $l"
  id="$(cat "$ST/$l.last")"; start=$(date +%s)
  until report_done "$l" "$id"; do
    [ $(( $(date +%s) - start )) -lt "$timeout" ] || { echo "team: timeout (${timeout}s) : pas de « ## FIN $id » pour $l" >&2; exit 124; }
    sleep 5
  done
  cat "$(report_file "$l" "$id")"
}

cmd_report() {
  local l="${1:-}" f
  [ -n "$l" ] || die "usage : team report <LABEL>"
  if [ -f "$ST/$l.last" ]; then f="$(report_file "$l" "$(cat "$ST/$l.last")")"
  else f="$(ls -t "$(agent_dir "$l")/.agent-team/reports/"*-"$l".md 2>/dev/null | head -n 1 || true)"; fi
  [ -n "$f" ] && [ -f "$f" ] || die "pas de rapport pour $l"
  cat "$f"
}

cmd_add() {
  need_up
  local l="${1:-}" d="$PROJECT" wt=0 model="" effort=""
  [ -n "$l" ] || die "usage : team add <LABEL> [--model m] [--effort e] [--dir <dossier> | --worktree]"
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --dir) d="$2"; shift 2 ;; --worktree) wt=1; shift ;;
      --model) model="$2"; shift 2 ;; --effort) effort="$2"; shift 2 ;;
      *) die "add : option inconnue $1" ;;
    esac
  done
  valid_label "$l"
  if [ "$wt" = 1 ]; then
    local lower; lower="$(echo "$l" | tr A-Z a-z)"
    d="$(dirname "$PROJECT")/$(basename "$PROJECT")-$lower"
    git -C "$(gp "$PROJECT")" worktree add -q -b "team/$lower" "$(gp "$d")" || die "git worktree add a échoué"
    info "worktree $d (branche team/$lower)"
  fi
  [ -d "$d" ] || die "dossier introuvable : $d"
  spawn_agent "$l" "$(cd "$d" && pwd)" "$model" "$effort"
  wait_ready "$l"
}

cmd_remove() {
  need_up
  local l="${1:-}" p
  [ -n "$l" ] && [ "$l" != ORCH ] || die "usage : team remove <LABEL> (pas ORCH)"
  p="$(pane_of "$l")"; [ -n "$p" ] || die "agent $l introuvable"
  tm kill-pane -t "$p"; rm -f "$ST/$l.dir" "$ST/$l.last" "$ST/$l.model" "$ST/$l.effort" "$ST/$l.perm"
  grep -vxF "$l" "$ST/order" > "$ST/order.tmp" || true; mv "$ST/order.tmp" "$ST/order"
  relayout; update_status
  info "$l retiré (son worktree éventuel est conservé)."
}

cmd_down() {
  [ -f "$ST/session" ] || { info "pas d'équipe active."; return 0; }
  local s; s="$(session)"
  if [ "$(cat "$ST/embed" 2>/dev/null)" = 1 ]; then
    # Session de l'utilisateur : on ne ferme que les panneaux des agents.
    tm list-panes -s -t "=$s" -F '#{pane_id} #{@label}' | while read -r id l; do
      [ -n "$l" ] && [ "$l" != ORCH ] && tm kill-pane -t "$id"
    done
    info "agents fermés (session $s conservée)."
  else
    tm kill-session -t "=$s" 2>/dev/null && info "session $s fermée." || info "session $s déjà fermée."
  fi
  rm -rf "$ST"
}

case "$CMD" in
  up) cmd_up "$@" ;; list) cmd_list ;; send) cmd_send "$@" ;; wait) cmd_wait "$@" ;;
  task) cmd_task "$@" ;; peek) cmd_peek "$@" ;; mode) cmd_mode "$@" ;; open) cmd_open ;;
  report) cmd_report "$@" ;; add) cmd_add "$@" ;; remove) cmd_remove "$@" ;; down) cmd_down ;;
  ""|-h|--help|help) sed -n '2,16p' "$0" ;;
  *) die "commande inconnue : $CMD (team.sh help)" ;;
esac
