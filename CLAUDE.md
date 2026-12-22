# CLAUDE.md

Kontextdatei für Claude Code. Vor jeder Aufgabe lesen.

<!-- Das hier ist der Kontext DIESES Repos. Die auszuliefernde Vorlage mit
     <PLATZHALTERN> liegt unter templates/CLAUDE.md — dorthin gehören
     Änderungen an dem, was Zielprojekte bekommen. -->

## Projektbeschreibung

Claude-Code-Default-Setup: ein wiederverwendbarer Werkzeugkasten, den man per
`./setup.sh <ziel>` in ein anderes Projekt kopiert. Er bringt dorthin
Agenten-Definitionen, Skills, Schutz-Hooks gegen Secret-Leaks, CI-Vorlagen und
eine `CLAUDE.md`-Vorlage. Das Repo enthält keinen Anwendungscode — sein Produkt
sind Anweisungen (Markdown) und Shellskripte.

## Tech Stack

- **Sprache/Runtime**: Bash (Zielversion 3.2, siehe Harte Grenzen) + Markdown
- **UI**: keins (CLI)
- **Daten/Backend**: keins — reine Dateikopien
- **Externe Dienste**: `gh` (nur `setup-github.sh`), `gitleaks` (optional,
  überall mit Graceful Degradation)
- **Tests**: `tests/hook-selftest.sh` · **Lint**: `shellcheck -S warning`

## Projektstruktur

```
setup.sh                    # kopiert/vergleicht/aktualisiert/prüft (--doctor) den Werkzeugkasten
setup-github.sh             # serverseitige GitHub-Schalter (Rulesets, Push Protection)
CLAUDE.md                   # DIESE Datei — Kontext des Template-Repos
VERSION / CHANGELOG.md      # Template-Version (SemVer); Release = Bump + Eintrag + Git-Tag
templates/CLAUDE.md         # die auszuliefernde Vorlage mit <PLATZHALTERN>
tests/hook-selftest.sh      # das verbindliche Gate (siehe unten)
.claude/hooks/              # die Schutz-Hooks — das eigentliche Produkt
.claude/agents/             # Agenten der Feature-Pipeline
.claude/skills/             # /feature, /fix, /bootstrap
.githooks/                  # gitleaks bei jedem Commit (pre-commit) und Push (pre-push), auch ohne Claude; install.sh aktiviert sie
.github/workflows/          # *.yml aktiv; *.yml.example sind Vorlagen für Zielprojekte
docs/requirements-status.md # Roadmap-Vorlage (wird mitkopiert)
```

## Harte Grenzen (nicht verhandelbar)

- **`./tests/hook-selftest.sh` muss grün bleiben.** Es ist das einzige Gate
  über den Skripten. Neue Funktionalität bekommt neue Assertions dort — sonst
  ist sie nicht abgesichert. Verbindlich ist „0 fehlgeschlagen und keine
  bestehende Assertion verloren", nicht eine absolute Zahl: die Zahl der
  übersprungenen Tests hängt daran, ob `npm`/`gitleaks` im PATH liegen.
- **Bash 3.2 kompatibel** (macOS-Standard-Bash). Keine assoziativen Arrays,
  kein `${var,,}`, keine leeren Array-Expansionen unter `set -u`. Zu den
  bekannten Fallen stehen bereits Kommentare im Code — lies sie, bevor du sie
  umschreibst. `shellcheck` prüft das NICHT, nur der
  macOS-Job in `hook-selftest.yml`.
- **Keine neuen Laufzeit-Abhängigkeiten.** Erlaubt: bash, git, coreutils,
  optional `gitleaks` und `python3`/`python` — beide nur mit Fallback, nie als
  Voraussetzung. Kein `jq`, keine neuen Sprach-Runtimes, keine npm-/pip-Pakete
  für die Hooks.
- **Ein Hook darf nie still ausfallen.** Fehlt eine Toolchain, gehört das auf
  stderr, samt Benennung der Schicht, die stattdessen trägt. „Sieht geschützt
  aus, ist es nicht" ist der gefährlichste Zustand dieses Setups.

## KERN und PROJEKT

`setup.sh` unterscheidet zwei Sorten Dateien. Ordne jede neue Datei bewusst
zu — `is_core()` in `setup.sh` ist die maßgebliche Definition.

| Sorte | Was | Regel |
|---|---|---|
| **KERN** | `.claude/agents/`, `.claude/skills/`, `.claude/hooks/`, `.githooks/`, `.github/workflows/secret-scan.yml` | muss in allen Projekten identisch sein; `--update` überschreibt |
| **PROJEKT** | `CLAUDE.md`, `.claude/settings.json`, restliches `.github/**`, `.gitleaks.toml`, `.gitignore`, `.env.example`, `docs/requirements-status.md` | darf abweichen; wird nie überschrieben |

`secret-scan.yml` ist KERN, obwohl es unter `.github/` liegt: der
gitleaks-Backstop ist stack-unabhängig — als PROJEKT-Datei würde die
wichtigste Schutzschicht still veralten. `core-drift.yml.example` bleibt
PROJEKT, weil Zielprojekte es durch Umbenennen aktivieren.

Sonderfall `.claude/TEMPLATE_VERSION`: existiert nur in Zielprojekten
(Versionsstempel von `setup.sh`), wird von `--diff` gemeldet, aber nie
inhaltlich verglichen — Verfall misst allein der Datei-Vergleich.

Dazu eine dritte, ungeschriebene Sorte: **template-eigene Dateien**, die in
keinem Zielprojekt etwas zu suchen haben. Aktuell
`.github/workflows/hook-selftest.yml`, `.github/workflows/template-pin-check.yml`
und `.claude/hooks/verify-project.sh`. Sie werden in `process_tree()` namentlich
vom Kopieren ausgeschlossen, und je eine Assertion im Selbsttest belegt, dass
sie nach einem `setup.sh`-Lauf im Ziel fehlen. Legst du eine weitere solche
Datei an, gehört sie in beide Listen.

`LICENSE` gehört ebenfalls nicht ins Zielprojekt, kommt aber ohne Ausschluss
aus: `setup.sh` verarbeitet im Wurzelverzeichnis nur namentlich genannte
Dateien. Dasselbe gilt für `README.md` und alles unter `tests/`.

## Arbeitsweise

Verhaltensregeln gegen typische LLM-Fehler. Bei trivialen Aufgaben mit
Augenmaß anwenden.

**Erst denken, dann coden**
- Annahmen explizit benennen. Bei Unsicherheit nachfragen statt raten.
- Mehrdeutigkeiten offenlegen, nicht still eine Variante wählen.
- Gibt es einen einfacheren Weg, sag es. Begründeter Widerspruch ist erwünscht.

**Einfachheit zuerst**
- Minimaler Code, der das Problem löst. Nichts Spekulatives.
- Keine Features über das Verlangte hinaus, keine Abstraktion für
  Einmal-Code, keine ungefragte „Flexibilität".
- Kein Error-Handling für unmögliche Fälle.
- Eine Datei/Klasse, eine Kernverantwortung: würde eine Änderung einer
  bestehenden Einheit eine zweite, fachfremde Verantwortung anbauen,
  stattdessen einen Split vorschlagen. Abstraktion auf Vorrat (Interfaces,
  Schichten „für später") bleibt trotzdem tabu.
- Faustregel: Würde ein Senior das als überkompliziert bezeichnen?
  Dann vereinfachen.

**Chirurgische Änderungen**
- Diffs minimal halten: kein Refactoring, keine Formatierung, keine
  Kommentare an Code, der nicht zur Aufgabe gehört.
- Bestehenden Stil übernehmen, auch wenn du es anders machen würdest.
- Nur durch die eigene Änderung verwaiste Imports/Variablen/Funktionen
  entfernen. Vorhandenen Dead Code nur melden, nicht ungefragt löschen.

**Zielgetriebene Umsetzung**
- Aufgaben in prüfbare Ziele übersetzen: „Validierung hinzufügen" →
  „Tests für ungültige Eingaben schreiben, dann grün machen".
- Bei mehrstufigen Aufgaben kurzen Plan nennen, je Schritt mit Verifikation.

## Konventionen

- **Sprache**: Kommentare, Doku und Skript-Ausgaben Deutsch; Bezeichner im
  Code Englisch.
- **Kommentare erklären das Warum**, meist mit dem konkreten Fehlmodus, den
  sie verhindern. Ein Kommentar, der wiederholt, was der Code tut, ist keiner.
- **Struktur**: Hooks halten ihren Exit-Code-Vertrag ein und dokumentieren ihn
  im Dateikopf (`0` = erlauben, `2` = blockieren mit Begründung auf stderr).
- **Im Klartext**: Bei Findings mit Entscheidungsbedarf (Review-Ergebnisse,
  Security-Punkte, Risiken) immer zusätzlich in nicht-technischer Sprache
  erklären, was das Problem für Nutzer/Betreiber konkret bedeutet. Reine
  Referenz-Tabellen (Dateilisten, Coverage-Maps) brauchen das nicht.
- **Secrets**: keine Secrets im Code — Konfiguration über `.env`
  (siehe `.env.example`).
- **Commits**: Conventional Commits (`feat:` / `fix:` / `docs:` / `test:` /
  `ci:` / `chore:`). Ein Thema = ein Commit.
- **Action-Pins**: immer Full-SHA plus Versionskommentar in der Zeile darüber.
  Dependabot parst `*.yml.example` NICHT — hebt es die aktiven Workflows,
  müssen die Vorlagen von Hand nachgezogen werden. Der Selbsttest erzwingt
  das (gleiche Action → gleicher SHA über alle Workflows).
- **Dependabot-`cooldown`**: jeder `package-ecosystem`-Block in
  `.github/dependabot.yml` trägt einen — auch die auskommentierten Vorlagen,
  die sonst beim Aktivieren ohne Wartezeit starten. Er deckt den einen Fall ab,
  den weder Audit noch CVE-Alert sehen: ein kompromittiertes Release am Tag
  seiner Veröffentlichung. Security-Updates sind ausgenommen und kommen
  weiterhin sofort. Der Selbsttest erzwingt die Anwesenheit, nicht die Tage.
  Für die Vorlagen-Pins, die Dependabot nicht sieht, hält
  `template-pin-check.yml` denselben Wert (`COOLDOWN_DAYS`) — die Gleichheit
  erzwingt der Selbsttest.

## Build & Dev Commands

Diese Befehle sind die verbindlichen Gates — CI, der Stop-Hook
(`.claude/hooks/verify-project.sh`) und der qa-engineer führen genau diese aus.

```bash
# install    — keiner nötig; optional: brew install gitleaks shellcheck
./tests/hook-selftest.sh                     # test (das Gate)
shellcheck -s bash -S warning \
  .claude/hooks/*.sh .githooks/pre-commit .githooks/pre-push .githooks/install.sh \
  setup.sh setup-github.sh tests/hook-selftest.sh    # lint
./setup.sh --diff <zielprojekt>              # Kern-Verfall prüfen (Exit 1 = Verfall)
```

Es gibt keinen Typecheck und keinen Build — das Repo kompiliert nichts.

## Environment Variables

Keine. `.env.example` im Root ist die Vorlage, die Zielprojekte bekommen, und
wird in diesem Repo selbst nicht benutzt.

## Sicherheitsmodell

Das Repo hat keine Laufzeit-Angriffsfläche — es kopiert Dateien. Was es
schützt, ist die Secret-Hygiene der Projekte, in die es kopiert wird:

0. `permissions.deny` in `.claude/settings.json` blockt Lesezugriffe auf
   `.env`-Dateien/Keys; `.claude/hooks/protect-secrets.sh` blockt
   Schreibzugriffe darauf (beides Best-Effort — indirekte Wege wie
   Shell-Redirects sind nicht abgedeckt; die harten Garantien liefern 1–4).
1. `.claude/hooks/secret-scan.sh` blockt `git commit`/`push` mit Secrets.
2. `.githooks/pre-commit` und `.githooks/pre-push` (gitleaks) blocken lokal
   jeden Commit bzw. Push — pre-push scannt die exakten Ranges aus dem
   Push-Protokoll und fängt so auch `--no-verify`-Commits, Aliasse und
   Skript-Pushes. Beide laufen als Kopie aus `.git/hooks`, die
   `.githooks/install.sh` anlegt (aufgerufen von `session-start.sh` und
   `setup.sh`). Bewusst NICHT per `core.hooksPath=.githooks`: damit führte
   Git jeden Hook aus, den ein ausgecheckter fremder Branch mitbringt.
3. CI `.github/workflows/secret-scan.yml` ist der nicht überspringbare Backstop.
4. GitHub Push Protection (per `setup-github.sh` aktiviert).

Alle Schichten schützen die Git-Historie bzw. direkte Tool-Zugriffe. Das
**Auslesen** von Secrets zur Laufzeit über die Shell (`cat .env`, Upload per
curl) deckt keine davon ab — dort ist die Grenze der Permission-Prompt von
Claude Code. Die Claude-Hooks selbst laufen aus dem Arbeitsbaum: wer in einem
ausgecheckten fremden Branch eine Claude-Session startet, führt dessen
`.claude/hooks/` und dessen `.githooks/install.sh` aus. Fremde PRs deshalb erst
lesen, dann dort Claude starten. Zweites bewusstes Restrisiko: `core-drift.yml.example` führt in
Zielprojekten `setup.sh` aus einem frischen Klon dieses Repos aus — wer
dieses Repo kompromittiert, erreicht deren CI (Mitigation: der Workflow läuft
mit `contents: read`, ohne Secrets).

Falsch-Positive: `.gitleaks.toml`-Allowlist, mit Begründungskommentar —
einzutragen vom Menschen, `protect-secrets.sh` blockt Claude dort. Auf
PRs prüft die CI mit der Allowlist des Base-Branches, nicht der des PRs —
eine Allowlist-Änderung kommt deshalb als eigener PR vor dem eigentlichen.
Die Allowlist ist der einzige Freigabeweg: `gitleaks:allow`-Kommentare
ignorieren alle Schichten (`--ignore-gitleaks-allow`), und `.gitleaksignore`
ist für Claude gesperrt wie die Allowlist; auf PRs gilt die des Base-Branches.
Bewusst NICHT gesperrt sind die Hooks selbst, `.claude/settings.json` und
`secret-scan.yml` — Claude pflegt sie. Ein Agent (oder PR), der sie
entschärft, hebelt die Schichten aus; sichtbar wird das nur im Diff-Review
und, für KERN-Dateien, über `--diff`/`core-drift`.
Dateien mit `-diff`/`binary` in `.gitattributes` und Merge-Commits sehen die
Schichten nur, weil jeder Aufruf das ausdrücklich herstellt
(`GIT_ATTR_SOURCE`, in der CI `.git/info/attributes`; `--remerge-diff`/`-m`) —
ein neuer gitleaks-Aufruf braucht beides ebenfalls. Echte Binärdateien und
Archive scannt gitleaks nicht.
`.env.example` ist der bewusste blinde Fleck aller gitleaks-Schichten — dort
dürfen NUR Platzhalter stehen. Deshalb ist es auch die einzige Datei, die
`protect-secrets.sh` als editierbare Vorlage durchlässt.

## Roadmap & Offene Punkte

`docs/requirements-status.md` ist in diesem Repo die auszuliefernde Vorlage,
keine gepflegte Roadmap. Arbeitspakete kommen hier direkt aus der Anfrage.

## Feature-Workflow (Agent-Team)

Für Änderungen an diesem Repo gilt: die Pipeline (`/feature`) ist meist
überdimensioniert — die typische Änderung ist ein Hook oder ein Workflow-Step
plus Assertion, also `/fix`-Format. Was immer gilt:

- Jede Verhaltensänderung an einem Skript braucht eine Assertion in
  `tests/hook-selftest.sh`, und die Assertion muss nachweislich rot werden,
  wenn man die Änderung zurücknimmt.
- Manuelle Prüfschritte, die kein Test abdecken kann, wandern als
  MC-Checkbox-Block in den PR-Body. Diese Haken setzt nur der Mensch; Claude
  hakt nie selbst ab und nimmt den PR nie selbst aus dem Draft-Status.

## CI/CD

- `secret-scan.yml` — gitleaks über die volle Historie, hartes Gate auf jedem
  PR. Der Job heißt `gitleaks (hard gate)`; das Branch-Ruleset verlangt genau
  diesen Namen.
- `hook-selftest.yml` — shellcheck + `tests/hook-selftest.sh`, dazu derselbe
  Selbsttest auf macOS mit der System-Bash 3.2 (ohne gitleaks). Läuft per
  Repo-Guard nur in diesem Repo.
- `template-pin-check.yml` — wöchentlich; prüft die Action-Pins der
  `*.yml.example` gegen das höchste Upstream-Release (nach Version, nicht
  Datum), das älter als der Cooldown ist, und meldet Rückstände als Issue.
  Frischere Releases stehen nur in der Step-Summary. Repo-Guard, einziger
  Workflow mit `issues: write`.
- `ci-*.yml.example` und `core-drift.yml.example` sind Vorlagen für
  Zielprojekte und laufen hier nicht.

Kein Deploy — die Verteilung ist `./setup.sh` von Hand.

## Known Issues & Technical Debt

- Die Pins in `*.yml.example` altern weiter still — Dependabot parst diese
  Dateien nicht —, aber es fällt jetzt auf: `template-pin-check.yml` vergleicht
  wöchentlich gegen die Upstream-Releases jenseits des Cooldowns und öffnet
  bei Rückstand ein Issue (Label `maintenance`, genau eines, wird
  aktualisiert statt dupliziert).
  **Das Heben selbst bleibt Handarbeit**, samt Prüfung der Breaking Changes
  übersprungener Major-Versionen gegen die tatsächliche Nutzung.
  Zuletzt geschehen: 2026-12-19 (setup-uv v10.4.0 -> v10.4.2 und setup-node
  v7.1.0 -> v7.2.0, beide jenseits des 7-Tage-Cooldowns). Kein Breaking
  Change für die Vorlagen. setup-uv: `action.yml` ändert nur einen
  Beschreibungstext; die Vorlage nutzt nur `enable-cache`. Neu ist, dass
  `download-from-astral-mirror: false` jetzt auch das Versions-Manifest
  direkt von GitHub holt statt vom Astral-Mirror (Default `true`, die
  Vorlage setzt es nicht). setup-node: `action.yml` bekommt nur den
  Opt-in-Input `allow-alpha` (Default `false`); die Vorlage nutzt
  `node-version: 22`, `check-latest` und `cache`. Zwei Verhaltensänderungen
  können Zielprojekte treffen: die Aliase `latest`/`current`/`node`
  überspringen Vorabversionen und brechen ab, wenn es keine stabile gibt;
  und an GitHub-Endpunkte geht der GitHub-Token statt des `mirror-token`
  (nur mit eigenem `mirror` relevant).
- Die Agenten-Tests im Selbsttest prüfen nur Struktur-Marker, nicht Verhalten
  — LLM-Ausgaben sind deterministisch nicht prüfbar.
- `setup.sh --diff` erkennt Kern-Verfall nur, wenn es jemand ausführt.
  `core-drift.yml.example` deckt das für Zielprojekte ab, muss dort aber
  einmal als `core-drift.yml` aktiviert werden.
