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
| `team task <LABEL> "<texte>"` / `team task <LABEL> --file f` | tâche avec id automatique, collée dans le panneau (`--file` si le texte contient guillemets ou apostrophes) |
| `team mode <LABEL\|all> <auto\|acceptEdits\|plan\|default>` | change le mode de permission sans relancer l'agent |
| `team open` | ouvre une fenêtre de terminal sur la session |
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
  système et Remote Control activé (réglable dans `team.conf`).
  Ensuite, **demande à l'utilisateur : « Tu veux que j'ouvre le terminal ? »** (avec l'outil de question si tu en
  as un). Oui → `team open` (Windows Terminal sur la session ; ailleurs, donne `tmux attach -t orch`). Non → donne-lui
  la commande pour l'ouvrir plus tard. Dis-lui de continuer avec l'orchestrateur, dans ce terminal ou depuis l'app
  Claude sur son téléphone. Tu t'arrêtes là.
- Permissions : les agents démarrent en mode `auto` (réglable par rôle dans `team.conf`, ou pour un projet dans
  `<projet>/.agent-team/team.conf`). Pour changer en cours de route : `team mode <LABEL|all> <mode>`.
- Les agents sont lancés sans les marqueurs de sous-session hérités de ta session (`CLAUDE_CODE_CHILD_SESSION`) et
  avec `CLAUDE_CODE_FORCE_SESSION_PERSISTENCE=1` : leurs transcripts sont enregistrés et `/resume` marche.
- Si un panneau affiche « Do you trust this folder? », demande à l'utilisateur de choisir « Yes » dans ce panneau
  (en le désignant par son label et sa couleur). Ne valide jamais cet écran toi-même.
