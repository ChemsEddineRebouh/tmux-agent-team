#!/usr/bin/env bash
# Installe (ou met à jour) le skill au niveau utilisateur : ~/.claude/skills/tmux-agent-team
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}/tmux-agent-team"
mkdir -p "$DEST"
rm -rf "$DEST/scripts" "$DEST/templates"
cp -r "$SRC/SKILL.md" "$SRC/README.md" "$SRC/scripts" "$SRC/templates" "$DEST/"
chmod +x "$DEST"/scripts/*.sh "$DEST/templates/commit-msg"
echo "Skill installé dans $DEST"
