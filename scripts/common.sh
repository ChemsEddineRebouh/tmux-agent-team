#!/usr/bin/env bash
# Fonctions communes aux scripts tmux-agent-team.
# Fonctionne depuis Git Bash (Windows) et depuis WSL directement.

export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

WSL_DISTRO="${WSL_DISTRO:-Ubuntu}"

# Détection de l'environnement : "wsl" (tmux local) ou "gitbash" (via wsl.exe).
if [ "$(uname -s)" = "Linux" ] && command -v tmux >/dev/null 2>&1; then
  TEAM_ENV=wsl
else
  TEAM_ENV=gitbash
fi

# tmux : direct dans WSL, sinon via wsl.exe --exec (les arguments sont transmis tels quels,
# contrairement à "wsl.exe -- ..." qui les recolle et les repasse à un shell).
t() {
  if [ "$TEAM_ENV" = wsl ]; then
    tmux "$@"
  else
    # Ne pas propager les marqueurs de session Claude parente aux agents (via l'interop).
    env -u CLAUDE_CODE_CHILD_SESSION -u CLAUDE_CODE_CHILD_NOTES_DIR \
      wsl.exe -d "$WSL_DISTRO" --exec tmux "$@"
  fi
}

# Exécute une commande dans WSL (bash -c).
in_wsl() {
  if [ "$TEAM_ENV" = wsl ]; then
    bash -c "$1"
  else
    wsl.exe -d "$WSL_DISTRO" --exec bash -c "$1"
  fi
}

# Convertit un chemin (Windows, Git Bash ou WSL) en chemin WSL /mnt/x/...
to_wsl_path() {
  local p="$1"
  case "$p" in
    /mnt/*) printf '%s\n' "$p"; return ;;
  esac
  if [ "$TEAM_ENV" = gitbash ]; then
    p="$(cygpath -m "$p" 2>/dev/null || printf '%s' "$p")"   # -> C:/x/y
  fi
  case "$p" in
    [A-Za-z]:[/\\]*|[A-Za-z]:)
      local drive rest
      drive="$(printf '%s' "${p:0:1}" | tr 'A-Z' 'a-z')"
      rest="${p:2}"
      rest="${rest//\\//}"
      printf '/mnt/%s%s\n' "$drive" "$rest" ;;
    *) printf '%s\n' "$p" ;;
  esac
}

# Répertoire .orchestration : celui qui contient bin/ si le script y est copié,
# sinon $PWD/.orchestration (ou $TEAM_ORCH_DIR).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -n "${TEAM_ORCH_DIR:-}" ]; then
  ORCH_DIR="$TEAM_ORCH_DIR"
elif [ "$(basename "$SCRIPT_DIR")" = bin ] && [ "$(basename "$(dirname "$SCRIPT_DIR")")" = .orchestration ]; then
  ORCH_DIR="$(dirname "$SCRIPT_DIR")"
else
  ORCH_DIR="$PWD/.orchestration"
fi

# Nom de session : $TEAM_SESSION, sinon .orchestration/session.
team_session() {
  if [ -n "${TEAM_SESSION:-}" ]; then
    printf '%s\n' "$TEAM_SESSION"
  elif [ -f "$ORCH_DIR/session" ]; then
    tr -d '\r\n ' < "$ORCH_DIR/session"
  else
    echo "Erreur : session inconnue (ni \$TEAM_SESSION ni $ORCH_DIR/session)" >&2
    return 1
  fi
}

die() { echo "Erreur : $*" >&2; exit 1; }
