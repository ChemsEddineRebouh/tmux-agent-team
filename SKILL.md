---
name: tmux-agent-team
description: Lance une équipe d'agents Claude Code dans tmux (DEV, TEST, REVIEW par défaut) pilotée par un orchestrateur qui découpe, délègue, suit et vérifie le travail. À utiliser pour les grosses tâches multi-étapes : features complètes, refontes, migrations, gros correctifs touchant backend et interface. Pas pour une petite modification ou une question.
---

# tmux-agent-team

Une instance Claude orchestratrice (opus) pilote des workers : de vraies sessions Claude séparées, chacune dans un
panneau tmux coloré. L'utilisateur parle surtout à l'orchestrateur (aussi depuis son téléphone via Remote Control)
et peut cliquer dans le panneau d'un worker pour lui parler directement.

```
session « orch », fenêtre « orchestrator », layout main-vertical
┌──────────────────────┬──────────────────────┐
│ ORCHESTRATEUR (opus) │ DEV    (sonnet, bleu) │
│ planifie, répartit,  ├──────────────────────┤
│ vérifie, fait le     │ TEST   (sonnet, jaune)│
│ bilan                ├──────────────────────┤
│                      │ REVIEW (opus, rose)   │
└──────────────────────┴──────────────────────┘
orchestrateur → worker : tâche collée dans le panneau (team task)
worker → orchestrateur : .agent-team/reports/T00N-LABEL.md, terminé par « ## FIN T00N »
```

Outil unique : `bash "<dossier de ce skill>/scripts/team.sh" <commande>` (`team` ci-dessous), lancé depuis le
dossier du projet. Configuration : `team.conf` à côté de ce fichier (équipe, modèle et effort par rôle, mode de
permission, Remote Control), surchargeable par `<projet>/.agent-team/team.conf`.

| Commande | Effet |
|---|---|
| `team up [--agents "DEV,TEST,REVIEW"] [--task-file f] [--remote]` | crée la session `orch` et lance les workers |
| `team list` / `team peek <LABEL> [N]` | état des workers / dernières lignes d'un panneau |
| `team task <LABEL> "<texte>"` | tâche avec id automatique, collée dans le panneau |
| `team send <LABEL> <tasks/T003-DEV.md>` | envoie une tâche déjà écrite |
| `team wait <LABEL> [--timeout N]` | attend la fin du rapport, puis l'affiche (à lancer en arrière-plan) |
| `team report <LABEL>` | dernier rapport |
| `team add <LABEL> [--model m] [--worktree]` / `team remove <LABEL>` | worker ponctuel / le retirer |
| `team down` | ferme l'équipe |

## Démarrage (le Claude qui reçoit /tmux-agent-team)

- **Si cette session tourne déjà dans tmux** (variable `TMUX` définie) : tu es l'orchestrateur. Lance `team up`
  (ce panneau devient le panneau de gauche), lis `templates/orchestrator.md` (à côté de ce fichier) et suis-le.
- **Sinon** (terminal ordinaire, application de bureau, Windows) : écris la demande de l'utilisateur, telle
  quelle, dans un fichier de ton dossier temporaire, puis `team up --task-file <ce fichier>`. Un orchestrateur opus
  démarre dans le panneau de gauche avec cette demande, ses instructions (`templates/orchestrator.md`) en prompt
  système et Remote Control activé (réglable dans `team.conf`). Une fenêtre de terminal s'ouvre sur la session
  (sinon : `tmux attach -t orch`). Dis à l'utilisateur de continuer avec l'orchestrateur, dans cette fenêtre ou
  depuis l'app Claude sur son téléphone. Tu t'arrêtes là.
- Si un panneau affiche « Do you trust this folder? », demande à l'utilisateur de choisir « Yes » dans ce panneau
  (en le désignant par son label et sa couleur). Ne valide jamais cet écran toi-même.
