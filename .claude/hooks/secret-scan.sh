#!/usr/bin/env bash
#
# secret-scan.sh — generischer PreToolUse-Hook (matcher "Bash"), der Secrets
# blockt, BEVOR sie via `git commit` / `git push` in die Historie gelangen.
#
# Mechanik: erkennt selbst, ob der auszuführende Befehl ein commit/push ist
# (alles andere wird sofort durchgewunken), und scannt dann mit gitleaks:
#   * commit -> gestagte UND nicht gestagte Änderungen an getrackten Dateien
#               (gitleaks git --staged / --pre-commit; wegen `commit -a`);
#               steht im selben Befehl ein `git add`, zusätzlich alle
#               ungetrackten, nicht ignorierten Dateien
#   * push   -> die Commits, die der Remote noch nicht hat
#
# Exit-Code-Vertrag (PreToolUse):
#   0 -> Tool-Call erlauben
#   2 -> Tool-Call blockieren; stderr geht als Begründung an Claude zurück
#
# Schutzmechanismen:
#   (a) kein git commit/push im Befehl -> exit 0
#   (b) gitleaks nicht installiert    -> exit 0 mit Hinweis (CI ist Backstop)
#
# Bekannte Lücken DIESER Claude-Schicht (Best-Effort): git-Aliasse (`git ci`),
# Commits aus Skripten/eval heraus, per Variable zusammengesetzte Befehle
# (`$G commit`), Commits in einem anderen Repo (`git -C <pfad>`, `cd <pfad>`
# — gescannt wird immer das Projektverzeichnis), und der Push-Zweig scannt upstream..HEAD —
# `git push origin <anderer-branch>` trifft also den falschen Bereich. Alle
# drei fängt inzwischen die Git-Schicht (.githooks/pre-commit + pre-push):
# Git ruft die selbst auf, egal wie der commit/push ausgelöst wurde, und
# pre-push scannt die exakten Ranges aus dem Push-Protokoll.
#
# Ein Secret, das im Remote landet, gilt als kompromittiert — rotieren,
# nicht nur den Commit entfernen.

set -uo pipefail

ROOT="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "$ROOT" || exit 0

# --- PreToolUse-Payload lesen; Bash-Befehl extrahieren ------------------------
STDIN_JSON="$(cat 2>/dev/null || true)"

# Interpreter suchen statt python3 vorauszusetzen: fehlte er, blieb CMD leer,
# die commit/push-Erkennung unten matchte nie und der Scan wurde still
# übersprungen — der Hook lag da und tat nichts, ohne es zu sagen.
PY=""
for c in python3 python; do
  if command -v "$c" >/dev/null 2>&1; then PY="$c"; break; fi
done

if [ -n "$PY" ]; then
  CMD="$(printf '%s' "$STDIN_JSON" | "$PY" -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    print(""); sys.exit(0)
ti = d.get("tool_input") or {}
print(ti.get("command", "") if isinstance(ti, dict) else "")
' 2>/dev/null || true)"
else
  # Fallback ohne Interpreter: gar nicht dekodieren. Für die Erkennung unten
  # genügt die Roh-Payload — sie enthält den Befehl als Teilstring. Das
  # triggert eher zu oft (ein "git commit" in einem anderen Feld), und einmal
  # zu viel scannen ist die sichere Richtung; ein leeres CMD würde dagegen
  # jeden Scan überspringen.
  CMD="$STDIN_JSON"
  {
    echo "⚠  secret-scan: kein python3/python gefunden — commit/push-Erkennung"
    echo "   läuft auf der Roh-Payload statt auf dem dekodierten Befehl."
    echo "   Backstops bleiben .githooks/pre-commit und die CI (gitleaks)."
  } >&2
fi

# Für die Erkennung normalisieren: `"git" commit`, `git 'commit'`, `git c\ommit`
# und eine Zeilenfortsetzung zwischen `git` und `commit` sind für die Shell
# derselbe Befehl, matchten das Muster unten aber nicht — der Scan entfiel.
# Zeilenumbrüche zu Leerzeichen kann zwei Befehle zusammenziehen und damit
# einmal zu oft scannen; das ist die sichere Richtung.
DETECT="$(printf '%s' "$CMD" | tr '\n' ' ' | tr -d "\"'\\\\")"

# (a) Nur bei git commit / git push aktiv werden.
if ! printf '%s' "$DETECT" | grep -Eq 'git[[:space:]]+([^|;&]*[[:space:]])?(commit|push)'; then
  exit 0
fi

# (b) Toolchain vorhanden?
if ! command -v gitleaks >/dev/null 2>&1; then
  echo "secret-scan: gitleaks nicht installiert — Scan übersprungen (brew install gitleaks). CI erzwingt ihn trotzdem." >&2
  exit 0
fi

# Projekt-Config nutzen, falls vorhanden (sonst gitleaks-Defaults).
# (Kein leeres Array: macOS-Bash 3.2 + set -u vertragen keine leere
# Array-Expansion.)
CONFIG_OPT=""
[ -f .gitleaks.toml ] && CONFIG_OPT="--config=.gitleaks.toml"

# --ignore-gitleaks-allow in jedem Aufruf unten: ein `gitleaks:allow`-Kommentar
# auf der Secret-Zeile gäbe den Fund sonst frei — genau der Weg, den ein gerade
# geblockter Agent als erstes findet. Freigaben laufen allein über
# .gitleaks.toml, und die bearbeitet nur der Mensch (protect-secrets.sh).

# Attribute aus .gitattributes ausblenden: `* -diff` oder `binary` macht eine Datei
# im Diff zu "Binary files differ", und gitleaks sieht ihren Inhalt nicht. Der
# leere Tree als Attribut-Quelle braucht Git >= 2.41; ältere ignorieren die
# Variable — deshalb die Probe mit einer ungültigen Quelle und die Meldung.
if GIT_ATTR_SOURCE=kein-ref git check-attr diff -- x >/dev/null 2>&1; then
  if git grep --untracked -qE '(^|[[:space:]])(-diff|binary)([[:space:]]|$)' -- ':(glob)**/.gitattributes' 2>/dev/null; then
    echo "⚠  secret-scan: Git < 2.41 — per .gitattributes als -diff/binary markierte Dateien werden NICHT gescannt; die CI prüft sie." >&2
  fi
fi
GIT_ATTR_SOURCE="$(git hash-object -t tree /dev/null)"; export GIT_ATTR_SOURCE

# Merge-Commits zeigt `git log -p` ohne Zusatz nicht — siehe .githooks/pre-push.
MERGE_OPT="--remerge-diff"
git log -1 --remerge-diff --format= >/dev/null 2>&1 || MERGE_OPT="-m"

# --- Scan ----------------------------------------------------------------------
STATUS=0
RESULT=""

# Erst auf commit prüfen, dann auf push. Andersherum gewann "push" jeden
# Befehl, der das Wort irgendwo enthält — `git commit -m "erklaere git push"`
# landete im Push-Zweig, der die gestagten Änderungen gar nicht ansieht, und
# ein gestagtes Secret kam durch. Ein commit-mit-push (`git commit && git
# push`) gehört ebenfalls hierher: gescannt werden muss der neue Inhalt, und
# den sieht --staged.
if printf '%s' "$DETECT" | grep -Eq 'git[[:space:]]+([^|;&]*[[:space:]])?commit'; then
  # Commit: gestagte Änderungen scannen.
  RESULT="$(gitleaks git --staged --no-banner --redact --ignore-gitleaks-allow ${CONFIG_OPT:+"$CONFIG_OPT"} . 2>&1)" || STATUS=$?
  # Dazu die NICHT gestagten Änderungen an getrackten Dateien: `git commit -a`,
  # `git commit <pfad>` und `-i`/`-o` nehmen Inhalt aus dem Arbeitsbaum, den
  # --staged zum Zeitpunkt des Hooks nicht sieht — ein Secret kam so an dieser
  # Schicht vorbei. Die Flags zu parsen wäre fehleranfällig; einmal zu viel
  # scannen ist die sichere Richtung.
  if [ "$STATUS" -eq 0 ]; then
    RESULT="$(gitleaks git --pre-commit --no-banner --redact --ignore-gitleaks-allow ${CONFIG_OPT:+"$CONFIG_OPT"} . 2>&1)" || STATUS=$?
  fi
  # `git add x && git commit` in EINEM Befehl: der Hook läuft davor, die Datei
  # ist noch ungetrackt und für beide Scans oben unsichtbar. Deshalb den
  # Arbeitsbaum in einen Wegwerf-Index stagen und den scannen — der echte
  # Index bleibt unberührt. `add -A` nimmt ALLE nicht ignorierten Dateien,
  # nicht nur die genannten Pfade: einmal zu viel scannen ist die sichere
  # Richtung. Ein Verzeichnis statt einer mktemp-Datei, weil Git eine leere
  # Datei nicht als Index liest.
  if [ "$STATUS" -eq 0 ] && printf '%s' "$DETECT" | grep -Eq 'git[[:space:]]+([^|;&]*[[:space:]])?add'; then
    if SCAN_TMP="$(mktemp -d 2>/dev/null)"; then
      cp "$(git rev-parse --git-path index 2>/dev/null)" "$SCAN_TMP/index" 2>/dev/null || true
      # Ohne die ausgeblendeten Attribute: `git add` braucht sie für seine
      # Filter — sonst landeten LFS-Dateien in voller Größe im Objektspeicher.
      if (unset GIT_ATTR_SOURCE; GIT_INDEX_FILE="$SCAN_TMP/index" git add -A) >/dev/null 2>&1; then
        RESULT="$(GIT_INDEX_FILE="$SCAN_TMP/index" gitleaks git --staged --no-banner --redact --ignore-gitleaks-allow ${CONFIG_OPT:+"$CONFIG_OPT"} . 2>&1)" || STATUS=$?
      else
        echo "secret-scan: 'git add' erkannt, aber der Probe-Index ließ sich nicht füllen — neu hinzugefügte Dateien sind NICHT gescannt. Es trägt .githooks/pre-commit." >&2
      fi
      rm -rf "$SCAN_TMP"
    else
      echo "secret-scan: 'git add' erkannt, aber mktemp scheiterte — neu hinzugefügte Dateien sind NICHT gescannt. Es trägt .githooks/pre-commit." >&2
    fi
  fi
else
  # Push: die Commits scannen, die upstream noch fehlen.
  RANGE=""
  if UPSTREAM="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)"; then
    RANGE="${UPSTREAM}..HEAD"
  elif git rev-parse --verify origin/main >/dev/null 2>&1; then
    RANGE="origin/main..HEAD"
  fi
  if [ -n "$RANGE" ] && [ -n "$(git rev-list "$RANGE" 2>/dev/null | head -1)" ]; then
    RESULT="$(gitleaks git --no-banner --redact --ignore-gitleaks-allow ${CONFIG_OPT:+"$CONFIG_OPT"} --log-opts="$MERGE_OPT $RANGE" . 2>&1)" || STATUS=$?
  elif [ -z "$RANGE" ]; then
    # Kein Upstream und kein origin/main (typisch: allererster Push eines
    # frischen Repos) -> gesamte lokale Historie scannen statt gar nicht.
    RESULT="$(gitleaks git --no-banner --redact --ignore-gitleaks-allow ${CONFIG_OPT:+"$CONFIG_OPT"} --log-opts="$MERGE_OPT --full-history --all" . 2>&1)" || STATUS=$?
  fi
fi

if [ "$STATUS" -ne 0 ]; then
  {
    echo "🔒 Secret-Scan blockiert diesen Befehl: potenzielle Secrets/Keys gefunden."
    echo
    printf '%s\n' "$RESULT" | tail -n 40
    echo
    echo "Optionen:"
    echo "  - Echtes Secret? Entfernen und über .env / Umgebungsvariable laden."
    echo "  - Bereits committet? Commit amenden/entfernen UND das Secret rotieren."
    echo "  - Falsch-positiv? Dem Nutzer einen .gitleaks.toml-Eintrag vorschlagen (Claude darf die Datei nicht bearbeiten)."
  } >&2
  exit 2
fi

exit 0
