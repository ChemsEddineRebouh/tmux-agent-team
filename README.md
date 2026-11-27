# tmux-agent-team

Skill Claude Code : une équipe d'agents Claude Code dans tmux (DEV, TEST, REVIEW par défaut) pilotée par un
orchestrateur, pour les grosses tâches (features complètes, refontes).

## Installation

- **tmux** requis. Testé sous **Windows 11 + WSL Ubuntu** (tmux dans WSL, Claude Code Windows `claude.exe`) ;
  marche aussi sous Linux avec `claude` dans le PATH.
- Copier ce dossier dans `~/.claude/skills/tmux-agent-team/` et rendre le script exécutable :
  `chmod +x ~/.claude/skills/tmux-agent-team/scripts/team.sh`.
- Régler `team.conf` si besoin : équipe, modèle et effort par rôle, mode de permission (`auto` par défaut,
  `acceptEdits` pour plus de prudence), `ORCH_REMOTE_CONTROL=1` pour piloter l'orchestrateur depuis le téléphone.
- Réglages propres à un projet : `<projet>/.agent-team/team.conf`, mêmes variables, lu après le `team.conf`
  du skill (ex. `PERMISSION_MODE_DEFAULT="acceptEdits"` ou `AGENTS="FRONT,BACK,TEST,REVIEW"`).

Tout passe par un seul script lisible, `scripts/team.sh`, appelé par Claude : rien n'est installé ailleurs.

## Usage

Dans Claude Code, depuis le dossier du projet :

```
/tmux-agent-team Ajoute l'export PDF des factures, avec tests.
```

Claude crée la session `orch` : l'orchestrateur à gauche, les agents à droite. Tu parles à l'orchestrateur ;
il découpe, envoie les tâches, attend les rapports (`.agent-team/reports/`), fait boucler DEV → TEST → REVIEW,
et te fait un résumé à la fin. Aucun commit sans ton accord.

Par défaut : orchestrateur opus avec Remote Control (pilotable depuis le téléphone), DEV et TEST sonnet, REVIEW opus.
Ses règles de travail sont dans `templates/orchestrator.md`.

Commandes (`scripts/team.sh`) : `up`, `list`, `peek`, `task` (texte ou `--file`), `send`, `wait`, `report`, `mode`,
`add`, `remove`, `open`, `down`
(voir `team.sh help`).
Après le lancement, Claude te demande s'il doit ouvrir le terminal (`team open`). Sinon : `tmux attach -t orch` (sous Windows : `wsl.exe -d Ubuntu -- tmux attach -t orch`).
