---
name: tmux-agent-team
description: Lance une équipe de 4 agents Claude Code (orchestrateur, dev, testeur, reviewer) dans une session tmux (WSL) pour réaliser une tâche en autonomie, à partir d'un texte ou d'un fichier brief. À utiliser quand l'utilisateur veut lancer une équipe d'agents (orchestrateur/dev/testeur/reviewer) dans tmux pour réaliser une tâche, « lancer l'équipe tmux », « faire faire ça par des agents », etc.
---

# tmux-agent-team

Tu prépares et lances une équipe d'agents Claude Code dans tmux, puis tu **surveilles** :
tu ne fais pas le travail toi-même. L'orchestrateur pilote tout jusqu'au bout.

`SKILL_DIR` = le dossier de ce fichier (ex. `~/.claude/skills/tmux-agent-team`).
Tous les scripts marchent depuis Git Bash (via `wsl.exe -d Ubuntu --exec tmux`) et depuis WSL (tmux direct).

## Prérequis (vérifier vite, ne pas réinstaller)

- WSL avec tmux dans la distro `Ubuntu` (`WSL_DISTRO` pour en changer) : `wsl.exe -d Ubuntu --exec tmux -V`.
- `claude.exe`, `wt.exe` accessibles. Depuis Git Bash : `export MSYS_NO_PATHCONV=1` (déjà fait par `common.sh`).

## Workflow

### 1. Recevoir la tâche
- Une tâche en texte **ou** un chemin de fichier brief, et un **nom de session** (`[A-Za-z0-9_-]`).
- Dossier projet : le répertoire courant, sauf indication contraire.
- S'il manque le nom de session, en proposer un court dérivé du projet (ex. `team-hello`) sans bloquer.

### 2. Préparer le projet
```bash
bash "$SKILL_DIR/scripts/init.sh" -s <session> -d <projet> --task "<texte>"      # ou --brief-file <chemin>
```
Effets : `git init` si besoin, hook `commit-msg` anti-attribution, `.orchestration/{bin,msgs,reports,prompts}`,
copie des scripts et de `PROTOCOL.md`, `BRIEF.md` créé depuis le gabarit, `.gitignore` mis à jour.

Avec une tâche en texte : **compléter toi-même `.orchestration/BRIEF.md`** (Objectif, Environnement,
Livrables avec critères d'acceptation, Règles, Git) à partir de la demande. Rester fidèle à la demande,
ne pas inventer de périmètre. Avec un fichier brief : il est copié tel quel.

### 3. Créer la session tmux
```bash
bash "$SKILL_DIR/scripts/setup.sh" -s <session> -d <projet>    # options : -w main,run,server,logs  --no-attach
```
Crée les fenêtres de travail + les fenêtres agents (`orchestrator dev tester reviewer`), lance le keep-alive WSL
et ouvre Windows Terminal attaché à la session. Si la session existe déjà : choisir un autre nom (ne jamais tuer
une session existante sans accord).

### 4. Lancer les agents
```bash
cd <projet> && bash .orchestration/bin/launch_agents.sh all
```
- Lance `dev`, `tester`, `reviewer` (prompt : lire PROTOCOL + BRIEF, attendre, répondre « [ROLE] prêt »),
  attend qu'ils soient prêts, puis lance `orchestrator` (prompt : exécuter le BRIEF selon PROTOCOL).
- Commande lancée : `claude.exe --permission-mode auto --name <role> "<prompt>"`.

### 5. Écran « Do you trust this folder? » (code retour 3, ligne `TRUST_REQUIRED: ...`)
Au premier lancement dans un dossier, Claude Code demande la confiance. **Tu ne dois JAMAIS l'approuver
toi-même** (pas de send-keys sur cet écran, pas d'édition de `~/.claude.json`).
1. Montrer à l'utilisateur les fenêtres listées et lui demander de choisir **« Yes, I trust this folder »**
   dans chacune (dans Windows Terminal : `Ctrl-b w` ou `Ctrl-b <n°>` pour changer de fenêtre).
2. Attendre sa confirmation, vérifier avec `bash .orchestration/bin/launch_agents.sh check-trust`.
3. Reprendre : `launch_agents.sh workers` n'est pas à relancer (les agents déjà lancés reprennent seuls après
   validation) ; vérifier qu'ils sont prêts avec `peek.sh`, puis `bash .orchestration/bin/launch_agents.sh orchestrator`
   (qui peut lui aussi retourner 3 → même procédure).

### 6. Surveiller (sans faire le travail)
- `bash .orchestration/bin/peek.sh orchestrator 40` (et les autres fenêtres), `ls .orchestration/reports/`,
  `git log --oneline`.
- Surveillance espacée (toutes les 1 à 3 min, avec `sleep` en arrière-plan ou Monitor si dispo), pas de polling serré.
- Résumer à l'utilisateur : tâches en cours, rapports produits, commits, blocages.
- N'intervenir (via `send.sh orchestrator "[HUMAIN] ..."`) que si l'utilisateur le demande ou si un agent est
  clairement bloqué (dans ce cas, le signaler d'abord à l'utilisateur).
- Fin : quand `.orchestration/reports/FINAL.md` existe et que l'orchestrateur a envoyé `[ORCH] FIN`,
  présenter FINAL.md, `git log --oneline` et l'état des serveurs. Ne pas tuer la session ni les serveurs.

## Scripts (dans `.orchestration/bin/` une fois le projet initialisé)

| Script | Rôle |
|---|---|
| `send.sh <fen> "msg"` / `send.sh <fen> - <<EOF` | écrit le message dans `msgs/`, `load-buffer` + `paste-buffer -p`, `sleep 1`, puis `Enter` séparé |
| `peek.sh <fen> [N]` | `capture-pane -p -S -N` |
| `run.sh [--force] <fen> "cmd; echo DONE-x"` | `send-keys -l` + `Enter`, refuse si la fenêtre est occupée |
| `wait.sh <fen> DONE-x [timeout]` | attend la ligne exacte `DONE-x` |
| `launch_agents.sh [all\|workers\|orchestrator\|check-trust]` | lance les agents, détecte l'écran de confiance |

Session ciblée : `$TEAM_SESSION` ou `.orchestration/session`. Variables : `WSL_DISTRO` (défaut `Ubuntu`),
`TEAM_PERMISSION_MODE` (défaut `auto`), `TEAM_CLAUDE_BIN` (défaut `claude.exe`).

## Arrêt (seulement sur demande)
`wsl.exe -d Ubuntu --exec tmux kill-session -t <session>` ; keep-alive : `wsl.exe -d Ubuntu --exec pkill -f "sleep 987654321"`.
