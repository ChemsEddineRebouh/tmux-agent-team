# PROTOCOL — équipe d'agents tmux

Ce fichier fait foi pour tous les agents. Le travail à réaliser est dans `.orchestration/BRIEF.md`.

## 1. Rôles

| Fenêtre tmux   | Préfixe    | Rôle |
|----------------|------------|------|
| `orchestrator` | `[ORCH]`   | Découpe le brief en tâches, les assigne, suit l'avancement, décide, **fait seul les commits git**. **Ne code pas** et ne modifie pas le code source lui-même. |
| `dev`          | `[DEV]`    | Écrit le code et les tests demandés. Ne commite pas. |
| `tester`       | `[TEST]`   | Installe, exécute et vérifie dans les fenêtres de travail. Ne corrige pas le code : il signale. |
| `reviewer`     | `[REVIEW]` | Relit le travail par rapport au BRIEF (exigences, qualité, cas limites, sécurité). Ne corrige pas : il signale. |

Fenêtres de travail (par défaut) : `main`, `run`, `server`, `logs`. Le serveur long tourne dans `server`, les logs dans `logs`, les commandes ponctuelles dans `run` ou `main`.

## 2. Outils (depuis ton outil Bash, à la racine du projet)

```bash
.orchestration/bin/send.sh <fenetre> "message"        # message à un agent (validé avec Enter)
.orchestration/bin/send.sh <fenetre> - <<'EOF'        # message multi-ligne / avec guillemets
[DEV] ...
EOF
.orchestration/bin/peek.sh <fenetre> [N]              # N dernières lignes d'une fenêtre
.orchestration/bin/run.sh  <fenetre> "cmd; echo DONE-<etape>"   # commande dans une fenêtre de travail
.orchestration/bin/wait.sh <fenetre> DONE-<etape> [timeout_s]   # attend la fin d'une commande
```

Les fenêtres de travail sont des shells **bash WSL** (dossier `/mnt/c/...`). Il n'y a ni node ni python Linux : utiliser les binaires Windows par l'interop : `py.exe`, `node.exe`, `cmd.exe /c npm ...`, `git.exe`. Ton propre outil Bash, lui, est Git Bash sous Windows.

## 3. Communication

- Chaque message commence par le préfixe de l'émetteur : `[ORCH]`, `[DEV]`, `[TEST]`, `[REVIEW]`.
- Messages **courts** (quelques lignes). Le détail va dans un rapport :
  `.orchestration/reports/<role>-<NN>-<sujet>.md` (ex. `dev-03-api-login.md`, `NN` = numéro de tâche),
  puis un message court à l'orchestrateur : `[DEV] T03 livrée, rapport : .orchestration/reports/dev-03-api-login.md`.
- Les tâches de l'orchestrateur sont numérotées `T01`, `T02`… et contiennent : objectif, fichiers concernés, critère de fin.
- Les agents de travail ne parlent qu'à l'orchestrateur (sauf demande explicite de l'orchestrateur).
- Un message reçu pendant que tu travailles est mis en file : traite-le à la fin de ton tour.

## 4. Commandes longues

- Toute commande longue (install, build, tests, serveur) tourne dans une **fenêtre de travail** via `run.sh`, jamais dans ton outil Bash.
- Toujours terminer par `; echo DONE-<etape>` avec un nom d'étape **unique** (ex. `DONE-test-T03-1`).
- Attendre la fin (`wait.sh` ou `peek.sh`) avant l'étape suivante. **Ne jamais relancer une commande qui tourne encore** (run.sh refuse si la fenêtre est occupée).
- Un serveur reste dans `server` sans `DONE` ; vérifier qu'il écoute via `peek.sh server`.

## 5. Attente

- **Pas de polling serré.** Un agent qui attend une réponse ou une tâche **termine son tour** ; le prochain message le réveillera.
- `wait.sh` est réservé aux commandes lancées par toi-même dans une fenêtre de travail.
- L'orchestrateur peut jeter un œil (`peek.sh`) à un agent silencieux depuis longtemps, sans plus d'une vérification toutes les quelques minutes.

## 6. Boucle de travail

1. `[ORCH]` envoie une tâche `Txx` au dev.
2. `[DEV]` code, puis écrit son rapport et prévient `[ORCH]`.
3. `[ORCH]` demande à `[TEST]` d'installer/exécuter/vérifier → rapport `test-xx-...`.
4. `[ORCH]` demande à `[REVIEW]` de relire par rapport au BRIEF → rapport `review-xx-...` avec verdict `OK` ou `À CORRIGER` (liste précise).
   (TEST et REVIEW peuvent travailler en parallèle.)
5. Tout est OK → `[ORCH]` commite. Sinon → `[ORCH]` renvoie la liste des corrections au dev (retour à 2).

## 7. Git (orchestrateur uniquement)

- Petits commits, un par tâche validée, **en français**, style conventionnel :
  `feat: ajoute le script hello`, `test: couvre le cas vide`, `fix: …`, `docs: …`, `chore: …`.
- **AUCUNE attribution à Claude** : pas de `Co-Authored-By`, pas de « Generated with Claude Code », pas de `Claude-Session`. Un hook `commit-msg` refuse ces lignes.
- Ne pas commiter `.orchestration/msgs/` ni `.orchestration/prompts/` (déjà ignorés).
- **Pas de `git push`** sans l'accord explicite de l'humain.

## 8. Fin

Quand toutes les exigences du BRIEF sont livrées, testées, relues et commitées, l'orchestrateur :
1. écrit `.orchestration/reports/FINAL.md` : ce qui a été fait, commits (`git log --oneline`), comment lancer/tester, limites connues, URL des serveurs encore actifs ;
2. commite ce rapport (`docs: rapport final`) ;
3. envoie `[ORCH] FIN` à chaque agent ;
4. **laisse tourner les serveurs** (ne tue rien dans les fenêtres de travail).

## 9. Règles générales

- Rester dans le périmètre du BRIEF ; en cas d'ambiguïté bloquante, l'orchestrateur tranche (choix raisonnable, noté dans FINAL.md).
- Ne jamais supprimer de fichiers hors du projet, ne jamais toucher aux autres sessions tmux.
- Ne pas interagir avec les fenêtres d'un autre agent autrement que par `send.sh` / `peek.sh`.
