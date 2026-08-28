#!/bin/bash
# Install 8 Claude Code agents from claude-agent-team-starter into ~/.claude/agents/
# and link Israela project memory.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STARTER="${1:-$HOME/Downloads/claude-agent-team-starter}"
AGENTS_DEST="${CLAUDE_AGENTS_DIR:-$HOME/.claude/agents}"
MEMORY_SRC="$ROOT/claude-team/memory"

echo "=== Israela — Claude Team Install ==="
echo "Starter:  $STARTER"
echo "Agents →: $AGENTS_DEST"
echo "Memory:   $MEMORY_SRC"
echo ""

if [[ ! -d "$STARTER/agents" ]]; then
  echo "❌ לא נמצא: $STARTER/agents"
  echo "   הורד/שמור את claude-agent-team-starter ב-Downloads"
  exit 1
fi

mkdir -p "$AGENTS_DEST"
count=0
for f in "$STARTER"/agents/*.md; do
  [[ -f "$f" ]] || continue
  cp "$f" "$AGENTS_DEST/"
  echo "  ✅ $(basename "$f")"
  count=$((count + 1))
done

if [[ "$count" -lt 1 ]]; then
  echo "❌ לא נמצאו קבצי agents/*.md"
  exit 1
fi

echo ""
echo "→ $count agent(s) installed to $AGENTS_DEST"

# Project memory — copy Israela overlay into starter memory if user wants merged copy
if [[ -d "$MEMORY_SRC" ]]; then
  MERGE_DEST="$ROOT/.claude/memory"
  mkdir -p "$MERGE_DEST"
  cp -R "$MEMORY_SRC/." "$MERGE_DEST/"
  echo "→ Project memory copied to $MERGE_DEST"
fi

# Optional: append Israela context to gonibot if overlay exists
OVERLAY="$ROOT/claude-team/overlays/gonibot-israela-append.md"
if [[ -f "$OVERLAY" ]] && [[ -f "$AGENTS_DEST/gonibot.md" ]]; then
  if ! grep -q "ISRAELA PROJECT OVERLAY" "$AGENTS_DEST/gonibot.md" 2>/dev/null; then
    {
      echo ""
      echo "<!-- ISRAELA PROJECT OVERLAY -->"
      cat "$OVERLAY"
    } >> "$AGENTS_DEST/gonibot.md"
    echo "→ gonibot.md patched with Israela overlay"
  fi
fi

echo ""
echo "✅ Done. Open Claude Code in:"
echo "   $ROOT"
echo ""
echo "Test: type «גוניבוט»"
echo "Read: CLAUDE.md + AGENTS.md"
