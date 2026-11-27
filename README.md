# tmux-agent-team

Skill [Claude Code](https://docs.claude.com/en/docs/claude-code) qui lance une **équipe de 4 agents Claude Code**
(orchestrateur, dev, testeur, reviewer) dans une session **tmux**. Elle réalise une tâche en autonomie pendant que
tu suis l'avancement dans une fenêtre Windows Terminal.

```
 Toi ──► session Claude « superviseur » (ce skill) ──► prépare, lance, surveille
                                │
          tmux (WSL) ───────────┼─────────────────────────────────────────────
          │ main │ run │ server │ logs │ orchestrator │ dev │ tester │ reviewer │
          └─ fenêtres de travail ─────┘ └──────── agents Claude Code ────────┘
                                         [ORCH] ⇄ [DEV] / [TEST] / [REVIEW]
```

- **orchestrator** : découpe le brief en tâches, assigne, suit, **fait seul les commits**, ne code pas.
- **dev** : écrit le code.
- **tester** : installe, exécute, vérifie dans les fenêtres de travail.
- **reviewer** : relit le travail par rapport au brief.

Boucle : DEV livre → TEST exécute → REVIEW relit → ORCH commite ou renvoie les corrections → … → `FINAL.md`.

## Prérequis

Le skill vise **Windows 11 + WSL**. Il marche aussi sous Linux ou WSL natif avec tmux, mais il utilise
`claude.exe` par défaut (voir les variables plus bas).

| Élément | Détail |
|---|---|
| Claude Code (Windows) | `claude.exe` dans le PATH ; son outil Bash est Git Bash |
| WSL + tmux | distro `Ubuntu` par défaut (`WSL_DISTRO=...` pour changer). Attention : si la distro par défaut est `docker-desktop`, le skill précise toujours `-d Ubuntu` |
| Windows Terminal | `wt.exe`, pour la vue humaine |
| Outils du projet | binaires **Windows** appelés depuis WSL par l'interop : `py.exe`, `node.exe`, `cmd.exe /c npm ...`, `git.exe` (WSL n'a pas besoin de node/python) |

## Installation

```bash
git clone https://github.com/ChemsEddineRebouh/tmux-agent-team.git
cd tmux-agent-team
bash install.sh          # copie dans ~/.claude/skills/tmux-agent-team
```

Le skill est ensuite disponible dans **toutes** les conversations Claude Code (`/tmux-agent-team` ou en
langage naturel : « lance une équipe d'agents tmux pour … »). Relancer `install.sh` après un `git pull`.

## Utilisation

Dans Claude Code, depuis le dossier du projet :

> Lance l'équipe tmux (session `team-hello`) : crée un script hello.py et son test.

ou avec un brief existant :

> Utilise tmux-agent-team avec le brief docs/BRIEF.md, session `refonte-api`.

Le Claude qui exécute le skill (le « superviseur ») :
1. `init.sh` : `git init` si besoin, `.orchestration/`, copie des scripts et du protocole, rédige le `BRIEF.md` ;
2. `setup.sh` : session tmux, keep-alive WSL, ouvre Windows Terminal attaché ;
3. `launch_agents.sh` : lance dev/tester/reviewer, attend « prêt », puis l'orchestrateur ;
4. **écran « Do you trust this folder? »** : le superviseur ne valide **jamais** à ta place. Il te demande
   de choisir *Yes, I trust this folder* dans chaque fenêtre signalée (flèche bas + Entrée, car *No, exit* est
   sélectionné par défaut). Navigation tmux : `Ctrl-b <n°>` ou `Ctrl-b w`. Cet écran n'apparaît qu'une
   fois par dossier ;
5. surveille avec `peek.sh` et te résume l'avancement, sans faire le travail lui-même.

À la fin : `.orchestration/reports/FINAL.md`, commits en français (style conventionnel, sans attribution à
Claude), serveurs laissés en marche, **aucun push** sans ton accord.

## Contenu

```
SKILL.md              instructions pour le Claude superviseur (workflow complet)
install.sh            installation au niveau utilisateur
scripts/
  common.sh           détection Git Bash / WSL, wrapper tmux, conversion de chemins
  init.sh             prépare le projet (.orchestration, git, hook, brief)
  setup.sh            session tmux + fenêtres + keep-alive WSL + Windows Terminal
  launch_agents.sh    lance les agents, détecte l'écran de confiance (code retour 3)
  send.sh             message à un agent : fichier → load-buffer → paste-buffer -p → sleep 1 → Enter
  peek.sh             capture-pane des N dernières lignes
  run.sh              commande dans une fenêtre de travail (refuse si occupée)
  wait.sh             attend la ligne exacte DONE-<etape>
templates/
  PROTOCOL.md         règles des agents (rôles, messages, rapports, git, fin)
  BRIEF.md            gabarit de brief
  commit-msg          hook git qui refuse les attributions à Claude
```

Dans un projet initialisé :

```
.orchestration/
  BRIEF.md  PROTOCOL.md  session
  bin/        copies des scripts (utilisés par les agents)
  reports/    <role>-<NN>-<sujet>.md, FINAL.md   (versionné)
  msgs/       messages envoyés                   (ignoré par git)
  prompts/    prompts de lancement des agents    (ignoré par git)
```

## Référence des scripts

```bash
bash scripts/init.sh   -s <session> [-d <projet>] [--task "texte" | --brief-file <f>]
bash scripts/setup.sh  -s <session> [-d <projet>] [-w main,run,server,logs] [-a orchestrator,dev,tester,reviewer] [--no-attach] [--reuse]
.orchestration/bin/launch_agents.sh [all|workers|orchestrator|check-trust] [--timeout 90]
.orchestration/bin/send.sh <fenetre> "message"   |  send.sh <fenetre> - <<'EOF' ... EOF  |  send.sh <fenetre> -f <fichier>
.orchestration/bin/peek.sh <fenetre> [N]
.orchestration/bin/run.sh  [--force] <fenetre> "commande; echo DONE-<etape>"
.orchestration/bin/wait.sh <fenetre> DONE-<etape> [timeout_s]
```

Variables : `TEAM_SESSION` (sinon `.orchestration/session`), `WSL_DISTRO` (défaut `Ubuntu`),
`TEAM_PERMISSION_MODE` (défaut `auto`), `TEAM_CLAUDE_BIN` (défaut `claude.exe`), `TEAM_ORCH_DIR`.

## Pièges sous Windows et WSL (déjà gérés par les scripts)

- **`wsl.exe -- cmd args` recolle les arguments et les repasse à un shell** : les guillemets sautent. Les scripts
  utilisent `wsl.exe -d Ubuntu --exec tmux ...`, qui transmet chaque argument tel quel.
- **Git Bash réécrit les chemins** `/mnt/c/...` en `C:/Program Files/Git/mnt/...` : `MSYS_NO_PATHCONV=1`.
- **WSL s'éteint** quand plus aucun `wsl.exe` ne tourne, tmux compris. Un keep-alive caché
  (`wsl.exe --exec sleep 987654321`) est lancé une fois.
- **`wt.exe` lancé en arrière-plan (`&`) depuis un script est tué** à la sortie : il est lancé au premier plan
  (il rend la main tout de suite).
- **Valider un message dans le TUI de Claude Code** : coller en bracketed paste (`paste-buffer -p`), attendre
  1 s, puis envoyer `Enter` **séparément**. Sinon le message reste dans la zone de saisie ou les retours à la ligne
  l'envoient en morceaux.
- **Accents et guillemets** : les prompts de lancement sont écrits dans des fichiers et passés par
  `"$(cat ...)"`. Les touches envoyées restent en ASCII.
- **Session Claude parente** : `CLAUDE_CODE_CHILD_SESSION` hérité désactive la sauvegarde des transcripts des
  agents. Les scripts le retirent et passent `CLAUDE_CODE_FORCE_SESSION_PERSISTENCE=1` via `WSLENV`.
- Les fenêtres de travail sont des shells **bash WSL** : y lancer `py.exe`, `node.exe`, `cmd.exe /c npm`, `git.exe`.

## Arrêt

```bash
wsl.exe -d Ubuntu --exec tmux kill-session -t <session>
wsl.exe -d Ubuntu --exec pkill -f "sleep 987654321"     # keep-alive, si plus aucune session
```

## Licence

MIT
