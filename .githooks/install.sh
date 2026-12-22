#!/usr/bin/env bash
#
# install.sh — kopiert pre-commit und pre-push nach .git/hooks und hält die
# Kopien aktuell.
#
# Warum eine Kopie statt `core.hooksPath=.githooks`: damit führte Git JEDEN Hook
# aus dem Arbeitsbaum aus — auch einen, den ein fremder Branch mitbringt. Ein PR
# mit .githooks/post-checkout lief beim bloßen `git checkout` auf der Maschine
# des Reviewers. Aus .git/hooks laufen nur die zwei hier installierten Hooks, und
# ein Branch-Wechsel ändert sie nicht. Preis: die Kopie kann veralten —
# session-start.sh und setup.sh --update ziehen sie nach, und die Hooks melden
# selbst, wenn sie vom Arbeitsbaum abweichen.
#
# Verwendung:
#   bash .githooks/install.sh [<projekt>]           # installieren/aktualisieren
#   bash .githooks/install.sh --check [<projekt>]   # nur prüfen, nichts ändern
#
# Exit-Codes:
#   0 = Hooks aktiv und aktuell (oder kein Git-Repo: nichts zu tun)
#   1 = mindestens ein Hook ist nicht aktiv; Grund steht in der Ausgabe
#   3 = (nur --check) aktiv, aber noch über core.hooksPath=.githooks
set -uo pipefail

# Steht in beiden Hooks. Nur Dateien mit diesem Text werden überschrieben — ein
# Hook ohne ihn gehört dem Projekt.
MARKER="Verwalteter Hook des Claude-Code-Default-Setups"

CHECK=0
if [ "${1:-}" = "--check" ]; then CHECK=1; shift; fi
cd "${1:-.}" || exit 1

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "ℹ  Kein Git-Repo — die Hooks in .githooks/ bleiben inaktiv. Nach 'git init':"
  echo "   bash .githooks/install.sh"
  exit 0
fi

LEGACY=0
current="$(git config --get core.hooksPath 2>/dev/null || true)"
if [ "$current" = ".githooks" ]; then
  LEGACY=1
elif [ -n "$current" ]; then
  # Eigene Hook-Verdrahtung des Projekts nie überschreiben — nur melden.
  echo "⚠  core.hooksPath zeigt auf '$current', Git ignoriert damit .git/hooks."
  echo "   pre-commit/pre-push (gitleaks) laufen dadurch NICHT. Unangetastet"
  echo "   gelassen, weil das eine bewusste Projektentscheidung sein kann."
  exit 1
fi

if [ "$LEGACY" -eq 1 ] && [ "$CHECK" -eq 1 ]; then
  echo "⚠  core.hooksPath zeigt noch auf .githooks — die Scans laufen, aber jeder"
  echo "   ausgecheckte Branch kann eigene Git-Hooks mitbringen und ausführen."
  echo "   Umstellen mit: bash .githooks/install.sh"
  exit 3
fi

# Nicht `--git-path hooks`: das folgt core.hooksPath und zeigte beim Umstellen
# auf .githooks selbst.
HOOKS_DIR="$(git rev-parse --git-common-dir)/hooks"
rc=0
for name in pre-commit pre-push; do
  src=".githooks/$name"; dest="$HOOKS_DIR/$name"
  [ -f "$src" ] || continue
  if [ -f "$dest" ] && [ ! -L "$dest" ] && [ -x "$dest" ] && cmp -s "$src" "$dest"; then
    continue
  fi
  if { [ -e "$dest" ] || [ -L "$dest" ]; } && ! grep -qF "$MARKER" "$dest" 2>/dev/null; then
    echo "⚠  $dest existiert bereits und gehört nicht zu diesem Setup —"
    echo "   nicht überschrieben. Der gitleaks-Scan aus $src läuft dadurch"
    echo "   NICHT; von Hand zusammenführen."
    rc=1
    continue
  fi
  if [ "$CHECK" -eq 1 ]; then
    echo "⚠  $dest fehlt oder ist veraltet — der Scan aus $src ist nicht aktiv."
    echo "   Aktivieren mit: bash .githooks/install.sh"
    rc=1
    continue
  fi
  # Erst daneben schreiben, dann umbenennen: ein Abbruch hinterlässt keinen
  # halben Hook, und ein Symlink wird ersetzt statt durchschrieben.
  if mkdir -p "$HOOKS_DIR" && cp "$src" "$dest.neu" && chmod +x "$dest.neu" && mv -f "$dest.neu" "$dest"; then
    echo "✓  $dest installiert (gitleaks-Scan aktiv)"
  else
    echo "⚠  $dest konnte nicht geschrieben werden — der Scan ist NICHT aktiv."
    rc=1
  fi
done

if [ "$LEGACY" -eq 1 ]; then
  # Erst umstellen, wenn beide Kopien liegen: sonst liefe gar kein Scan mehr.
  if [ "$rc" -eq 0 ] && git config --local --unset-all core.hooksPath 2>/dev/null; then
    echo "✓  core.hooksPath=.githooks entfernt — Hooks laufen jetzt aus $HOOKS_DIR"
  else
    echo "⚠  core.hooksPath zeigt weiter auf .githooks (Umstellung unvollständig oder"
    echo "   der Wert steht in der globalen Git-Config)."
    rc=1
  fi
fi

# Weitere Hooks in .githooks/ liefen über core.hooksPath mit und tun es jetzt
# nicht mehr. Nicht automatisch kopieren: genau so käme der Hook eines fremden
# Branches doch in .git/hooks. Aber benennen, sonst fielen sie still aus.
for f in .githooks/*; do
  name="$(basename "$f")"
  case "$name" in pre-commit|pre-push|install.sh|*.md) continue ;; esac
  { [ -f "$f" ] && [ ! -e "$HOOKS_DIR/$name" ]; } || continue
  echo "⚠  $f wird von Git NICHT aufgerufen. Gehört er zu deinem Projekt:"
  echo "   Inhalt prüfen, dann nach $HOOKS_DIR/ kopieren."
done

exit "$rc"
