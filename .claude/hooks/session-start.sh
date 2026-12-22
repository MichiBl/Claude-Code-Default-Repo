#!/usr/bin/env bash
#
# session-start.sh — SessionStart-Hook (matcher "startup").
#
# Installiert fehlende Dependencies, damit die verify.sh-Gates (Lint,
# Typecheck, Tests) auch in frisch geklonten Sessions greifen — v. a. in
# Claude Code on the Web, wo der Container ohne node_modules/.venv startet.
# Lokal ist der Hook ein No-op, sobald die Deps einmal installiert sind.
#
# Verhalten:
#   * package.json + fehlende node_modules  -> npm ci (ohne Lockfile: npm install
#     --ignore-scripts)
#   * uv.lock + nicht-synctes Env           -> uv sync --locked
#     (mit `--extra dev`, wenn pyproject.toml ein Dev-Extra definiert)
#   * .githooks/ vorhanden -> Hooks nach .git/hooks installieren/aktualisieren
#
# Blockiert NIE die Session: immer exit 0, Meldungen auf stderr.

set -uo pipefail

ROOT="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "$ROOT" || exit 0

# Install-Output landet in einer Logdatei statt in /dev/null: schlägt der
# Install fehl, wäre der Grund sonst weg und die Fehlersuche beginnt bei null.
# Erst bei Bedarf und in einem frischen mktemp-Verzeichnis: ein fester Name
# direkt in /tmp ließe sich auf einem Mehrbenutzer-System von einem anderen
# Nutzer als Symlink vorbelegen, den der Install dann überschreibt.
INSTALL_LOG=""
new_install_log() {
  local dir
  if dir="$(mktemp -d "${TMPDIR:-/tmp}/claude-session-start.XXXXXX" 2>/dev/null)"; then
    INSTALL_LOG="$dir/session-start-install.log"
  else
    INSTALL_LOG="/dev/null"
  fi
}

# --- Node ----------------------------------------------------------------------
if [ -f package.json ] && [ ! -d node_modules ] && command -v npm >/dev/null 2>&1; then
  echo "session-start: node_modules fehlt — installiere Dependencies …" >&2
  new_install_log
  if [ -f package-lock.json ]; then
    npm ci --no-audit --no-fund >"$INSTALL_LOG" 2>&1 \
      || echo "session-start: 'npm ci' fehlgeschlagen — Details: $INSTALL_LOG (Gates laufen ggf. nicht; manuell 'npm install' ausführen)." >&2
  else
    # Ohne Lockfile löst npm die NEUESTEN Versionen auf — auch ein heute
    # veröffentlichtes, kompromittiertes Release — und führte dessen
    # Install-Skripte ungefragt auf einer Maschine mit .env aus. Mit Lockfile
    # (oben) sind die Versionen festgeschrieben und geprüft, dort bleiben die
    # Skripte an.
    echo "session-start: kein package-lock.json — 'npm install' läuft ohne Install-Skripte (--ignore-scripts). Braucht ein Paket seinen Build-Schritt: Lockfile committen oder 'npm rebuild' von Hand." >&2
    npm install --ignore-scripts --no-audit --no-fund >"$INSTALL_LOG" 2>&1 \
      || echo "session-start: 'npm install' fehlgeschlagen — Details: $INSTALL_LOG (Gates laufen ggf. nicht)." >&2
  fi
fi

# --- Python (uv) ----------------------------------------------------------------
if [ -f uv.lock ] && command -v uv >/dev/null 2>&1; then
  # Liegen ruff/pytest in [project.optional-dependencies] dev, installiert
  # `uv sync` sie nur mit --extra dev — ohne den Schalter fehlen die Gate-Tools
  # nach dem Sync, und verify.sh überspringt still alle Gates. Die
  # dependency-groups "dev" nimmt uv dagegen per Default mit; dort wäre
  # --extra dev ein Fehler (uv bricht bei unbekanntem Extra ab).
  UV_SYNC_ARGS="--locked"
  if awk '/^\[/ { s = /^\[project\.optional-dependencies\]/ }
          s && /^[[:space:]]*dev[[:space:]]*=/ { f = 1 }
          END { exit !f }' pyproject.toml 2>/dev/null; then
    UV_SYNC_ARGS="--locked --extra dev"
  fi
  # Nur syncen, wenn das Env die Gates noch nicht bedienen kann. `python -m`
  # statt des nackten Binaries: `uv run --no-sync ruff` fand auch ein global
  # installiertes ruff, hielt das Projekt-Env für vollständig, und der Sync
  # unterblieb. pytest nur prüfen, wenn es Tests gibt — wie in verify.sh;
  # sonst syncte jeder Session-Start ein Projekt ohne pytest erneut.
  uv_gates_ready() {
    uv run --no-sync python -m ruff --version >/dev/null 2>&1 || return 1
    [ -d tests ] || return 0
    uv run --no-sync python -m pytest --version >/dev/null 2>&1
  }
  if ! uv_gates_ready; then
    echo "session-start: uv-Env fehlt/unvollständig — 'uv sync $UV_SYNC_ARGS' …" >&2
    [ -n "$INSTALL_LOG" ] || new_install_log
    # shellcheck disable=SC2086  # bewusst wortgetrennt: "--locked [--extra dev]"
    uv sync $UV_SYNC_ARGS >"$INSTALL_LOG" 2>&1 \
      || echo "session-start: 'uv sync $UV_SYNC_ARGS' fehlgeschlagen — Details: $INSTALL_LOG (Gates laufen ggf. nicht)." >&2
  fi
fi

# --- gitleaks-Hinweis -------------------------------------------------------------
# Die lokalen Secret-Schichten (pre-commit, pre-push, secret-scan.sh) tragen nur
# mit installiertem gitleaks. Fehlt es, soll das beim Session-Start sichtbar
# sein — nicht erst beim ersten Commit. Nur Warnung, nie blockierend.
if ! command -v gitleaks >/dev/null 2>&1; then
  echo "session-start: gitleaks nicht installiert — lokale Secret-Scans (pre-commit/pre-push/secret-scan.sh) laufen NICHT; CI bleibt der Backstop (brew install gitleaks)." >&2
fi

# --- Git-Hooks verdrahten ---------------------------------------------------------
# .git/hooks wird NICHT mitversioniert: nach jedem frischen Klon liegt
# .githooks/pre-commit (gitleaks) im Repo, ohne dass Git ihn je aufruft —
# Schicht 2 der Defense-in-Depth fehlt still, das Repo sieht aber geschützt aus.
# Derselbe Fall wie fehlende node_modules: Zustand pro Klon, den niemand von
# Hand nachziehen sollte. Eine eigene Hook-Wahl des Projekts bleibt unangetastet
# und wird nur gemeldet; ist alles aktuell, schweigt install.sh.
if [ -f .githooks/pre-commit ] && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if [ -f .githooks/install.sh ]; then
    bash .githooks/install.sh >&2 || true
  else
    echo "session-start: .githooks/install.sh fehlt — Git-Hooks NICHT aktiviert; es tragen secret-scan.sh und die CI (setup.sh --update ergänzt die Datei)." >&2
  fi
fi

exit 0
