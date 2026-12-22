# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/de/1.1.0/), Versionen
nach [SemVer](https://semver.org/lang/de/). Ein Release = Versions-Bump in
`VERSION` + Eintrag hier + Git-Tag (`vX.Y.Z`).

## [Unreleased]

## [1.2.0] — 2026-12-22

**Vor `--update` in Zielprojekten:**

- Eigene Hooks in `.githooks/` (z. B. `commit-msg`) ruft Git nicht mehr auf —
  nach `.git/hooks/` kopieren. `install.sh` benennt sie.
- PROJEKT-Dateien von Hand nachziehen: in `.claude/settings.json` den Matcher
  `Edit|Write|NotebookEdit` und die neuen deny-Regeln, in `.gitignore` die neuen
  Muster, in `.github/rulesets/main-schutz.json` die `integration_id`. Ein schon
  importiertes Ruleset ändert `setup-github.sh` nicht — dort die Quelle des
  Checks in den GitHub-Settings auf „GitHub Actions" stellen.
- Eine schon aktivierte `core-drift.yml` setzt noch `core.hooksPath`. Sie läuft
  weiter, meldet das aber bei jedem Lauf; den Schritt aus
  `core-drift.yml.example` übernehmen.
- Claude kann `.envrc` und `*.tfvars` nach `--update` nicht mehr bearbeiten,
  auch wenn ein Projekt sie ohne Secrets nutzt. Lesesperre und `.gitignore`
  greifen erst mit den nachgezogenen PROJEKT-Dateien.
- Der CI-Scan sieht jetzt Merge-Commits und `-diff`/`binary`-Dateien. Er kann
  deshalb Funde in alter Historie melden, die bisher unsichtbar waren.

### Security

- Git-Hooks laufen als Kopie aus `.git/hooks` (neu: `.githooks/install.sh`)
  statt über `core.hooksPath=.githooks`. Damit führte Git jeden Hook aus dem
  Arbeitsbaum aus: ein PR mit `.githooks/post-checkout` lief beim bloßen
  Auschecken. Bestehende Klone stellen `session-start.sh` und `--update` um.
- `secret-scan.yml`: eine `.gitleaksignore`, die im PR ein Symlink ist, wird
  nicht mehr durchschrieben. Auf das gitleaks-Binary gerichtet, leerte sie den
  Scanner, und das harte Gate endete ohne Scan grün.
- Alle gitleaks-Schichten blenden `.gitattributes` aus. `* -diff` oder `binary`
  machte Dateien für jeden Scan unsichtbar. Lokal braucht das Git >= 2.41;
  ältere melden die Lücke.
- `pre-push`, `secret-scan.sh` und `secret-scan.yml` scannen Merge-Commits. Ein
  erst beim Auflösen eines Konflikts eingefügtes Secret blieb unbemerkt.
- `pre-push` übersprang den Scan still bei: Force-Push über einen lokal
  unbekannten Remote-Stand, Erst-Push auf einen zweiten Remote, neuen Branches
  in SHA-256-Repos. Ein nicht berechenbarer Range blockiert jetzt.
- `protect-secrets.sh` greift auch bei `NotebookEdit`. Neue Muster in allen drei
  Listen: `id_ecdsa*`, `.git-credentials`, `.envrc`, `*.tfvars`, `*.tfstate`.
- `setup.sh`: `chmod +x` wirkt nicht mehr durch Symlinks auf Dateien außerhalb
  des Projekts.
- `main-schutz.json`: der gitleaks-Check ist an GitHub Actions gebunden
  (`integration_id`). Vorher erfüllte ihn jeder Commit-Status gleichen Namens.

### Changed

- `ci-python-uv.yml.example`: `astral-sh/setup-uv` v10.3.3 -> v10.4.0 -> v10.4.2.
- `ci-node.yml.example`: `actions/setup-node` v7.1.0 -> v7.2.0.

## [1.1.0] — 2026-11-12

**Vor `--update` in Zielprojekten:** `gitleaks:allow`-Kommentare geben keinen
Fund mehr frei — bestehende Einträge in die `.gitleaks.toml`-Allowlist
übertragen. Die neuen deny-Regeln stehen in `.claude/settings.json`
(PROJEKT-Datei) und müssen dort von Hand nachgezogen werden.

### Security

- `secret-scan.yml`: auf PRs gilt die `.gitleaks.toml` des Base-Branches.
  Vorher konnte ein PR sein eigenes Secret per Allowlist-Eintrag freigeben.
- `core-drift.yml.example`: `persist-credentials: false` — der Job führt
  `setup.sh` aus dem Template-Repo aus, das den Token sonst lesen könnte.
- `protect-secrets.sh` blockt Schreibzugriffe von Claude auf `.gitleaks.toml`:
  sonst konnte Claude einen Fund selbst als Falsch-Positiv freigeben.
- `ci-node.yml.example`: Node 20 -> 22 und `check-latest: true`. Node 20 ist
  seit 2026-04-30 End-of-Life und bekam die Security-Releases vom 2026-10-21
  nicht mehr; ohne `check-latest` baut setup-node bis zum nächsten
  Runner-Image mit dem alten Patch-Stand aus dem Toolcache. Der Selbsttest
  hält beides fest.
- `template-pin-check.yml`: hält denselben 7-Tage-Cooldown wie
  `dependabot.yml`. Fällig ist das höchste Release (nach Version), das älter
  ist; frischere stehen nur in der Step-Summary. Vorher meldete der Check
  jedes Release ab dem ersten Tag und drängte so zu genau dem Pin, gegen den
  der Cooldown schützt. Ein bewusst vorgezogener Pin (Security-Fix) gilt
  nicht als Rückstand, ein später veröffentlichter Backport nicht als fällig.
  Der Selbsttest führt den echten `run:`-Block gegen einen gh-Stub aus.
- Alle gitleaks-Schichten (`secret-scan.sh`, `pre-commit`, `pre-push`,
  `secret-scan.yml`) laufen mit `--ignore-gitleaks-allow`. Ein
  `gitleaks:allow`-Kommentar auf der Secret-Zeile gab den Fund überall frei —
  auch im harten CI-Gate, an der `.gitleaks.toml`-Sperre vorbei. **Wer den
  Kommentar bisher für Falsch-Positive nutzt, muss sie in die
  `.gitleaks.toml`-Allowlist übertragen.**
- `.gitleaksignore`: `protect-secrets.sh` blockt Claude dort, und
  `secret-scan.yml` ersetzt sie auf PRs durch die des Base-Branches.
- `secret-scan.yml`: hat der Base-Branch keine `.gitleaks.toml`, werden die
  Defaults ausdrücklich übergeben. Ohne `--config` lud gitleaks die des PRs.
- `secret-scan.sh`: steht im selben Befehl ein `git add`, werden auch
  ungetrackte Dateien gescannt (über einen Wegwerf-Index). `git add x && git
  commit` kam mit einem Secret an der Claude-Schicht vorbei.
- `session-start.sh`: ohne `package-lock.json` läuft `npm install` mit
  `--ignore-scripts` — sonst führte der Session-Start die Install-Skripte
  tagesfrischer Releases ungefragt aus. Mit Lockfile (`npm ci`) unverändert.
  Das Install-Log liegt in einem `mktemp`-Verzeichnis statt unter festem
  Namen in `/tmp`.
- `settings.json`: Read-Sperre auch für `.env.prod`, `.dev`, `.stage`,
  `.preview`, `.backup`, `.bak`. PROJEKT-Datei — bestehende Projekte ziehen
  die Zeilen von Hand nach.
- `template-pin-check.yml`: fasst nur von einem Bot angelegte Issues an; die
  Titelsuche traf auch ein von Dritten geöffnetes Issue.
- `protect-secrets.sh`: vergleicht kleingeschrieben und prüft bei Symlinks
  auch das Ziel. Auf macOS traf ein Schreibzugriff auf `.ENV` die echte
  `.env`; ein Symlink mit harmlosem Namen auf `.env` kam ebenfalls durch.
- `secret-scan.sh`: erkennt `"git" commit`, `git 'commit'`, `git c\ommit`
  und eine Zeilenfortsetzung zwischen `git` und `commit` — für die Shell
  derselbe Befehl, bisher ohne Scan.
- `setup.sh`: schreibt nicht mehr durch Symlinks im Zielprojekt (Kopieren,
  `--update`, Versionsstempel, CI-Aktivierung). Ein eingecheckter Symlink wie
  `.githooks -> ~` ließ `setup.sh` außerhalb des Projekts schreiben.
- Agenten: gelesener Inhalt (Diff, Quelltext, Doku) gilt ausdrücklich als
  Daten, nicht als Anweisung; im Review ist eine eingebettete Aufforderung
  ein HIGH-Finding.

### Fixed

- `secret-scan.sh`: scannt bei `git commit` auch nicht gestagte Änderungen an
  getrackten Dateien — `git commit -a` und Pfad-Commits kamen mit einem
  Secret an der Claude-Schicht vorbei.
- `setup.sh` (Kopier-Modus): überschreibt eine bestehende `core.hooksPath`
  (z. B. `.husky`) nicht mehr, sondern meldet sie — wie `--update` und
  `session-start.sh`.
- `setup.sh --doctor`: meldete falschen Kern-Verfall, wenn `setup.sh` kein
  Ausführungsbit hatte (interner Aufruf über `$0`).
- `session-start.sh` / `verify.sh`: prüfen das uv-Env per `python -m ruff`
  statt nacktem `ruff`. Ein global installiertes ruff täuschte ein
  vollständiges Env vor: session-start syncte nicht, verify.sh ließ die Gates
  gegen ein Env ohne Projekt-Dependencies laufen.
- `session-start.sh`: erkennt ein Dev-Extra (`[project.optional-dependencies]
  dev`) und synct mit `--extra dev`. Vorher fehlten ruff/pytest nach dem Sync,
  und verify.sh übersprang still alle Python-Gates.
- `secret-scan.yml`: `# pragma: allowlist secret` an `GITLEAKS_SHA256` —
  Zielprojekte mit detect-secrets wurden mit dem Kern-Update rot.

### Changed

- `ci-python-uv.yml.example`: `astral-sh/setup-uv` v10.0.1 -> v10.2.0 -> v10.3.0
  -> v10.3.2 -> v10.3.3.
- `ci-node.yml.example`: `actions/setup-node` v7.0.0 -> v7.1.0.
- `ci-python-pip.yml.example`, `ci-python-uv.yml.example`:
  `actions/setup-python` v7.0.0 -> v7.1.0.
- `/feature` ist mit der Roadmap `docs/requirements-status.md` verdrahtet:
  die AK des passenden Punkts gehen wörtlich an den `requirements-engineer`,
  der sie in einer Tabelle "Roadmap-Bezug" auf ACs abbildet, und der Punkt
  wird im PR abgehakt. Vorher konnte ein Roadmap-AK unbemerkt wegfallen, und
  der Punkt blieb nach dem Merge offen.
- Feature-Specs (`requirements.md`, `architecture.md`) beginnen mit einem
  Planungsstand-Vermerk: nicht nachgepflegt, maßgeblich ist der Code. `/fix`
  hängt bei geändertem, spezifiziertem Verhalten einen Einzeiler unter
  „Nachträge" an die Spec. Vorher hielt eine spätere Session eine veraltete
  Spec für den Ist-Zustand.

## [1.0.0] — 2026-08-21

Erstes versioniertes Release. Schließt die bekannten Schwächen des Setups:

### Added
- `.githooks/pre-push`: gitleaks-Scan über die exakten Commit-Ranges aus dem
  Push-Protokoll — fängt auch git-Aliasse, Skript-Pushes und
  `--no-verify`-Commits, die an der Claude-Schicht vorbeigehen.
- `setup.sh --doctor`: prüft alle Schutzschichten in einem Lauf (gitleaks,
  `core.hooksPath`, Hook-Verdrahtung, CLAUDE.md-Platzhalter, ci.yml,
  Lint-Gate, Kern-Deckung) und nennt je Befund den Behebungsbefehl.
- Verwaisten-Erkennung: `--diff`/`--update` melden Dateien in
  Kern-Verzeichnissen des Ziels, die das Template nicht kennt (ohne zu
  löschen, ohne den Exit-Code zu ändern).
- Template-Versionierung: `VERSION` + dieses Changelog; `setup.sh` stempelt
  `.claude/TEMPLATE_VERSION` ins Ziel, `--diff` meldet Template- vs.
  Projekt-Version.
- `.github/pull_request_template.md` mit dem MC-Checkbox-Gerüst.
- `session-start.sh` warnt beim Session-Start, wenn gitleaks fehlt.

### Changed
- `secret-scan.yml` ist jetzt KERN: der stack-unabhängige gitleaks-Backstop
  wird von `--update` aktualisiert statt still zu veralten.
- `core-drift.yml.example` klont das Template am letzten Release-Tag statt
  an `main` und zeigt die Versionsdifferenz in der Job-Zusammenfassung.
- `/feature`-Pipeline: maximal 3 Review-Zyklen, danach Eskalation an den
  User statt unbegrenztem Fix/Re-Review-Kreisen.
- `code-reviewer`/`qa-engineer` diffen gegen den erkannten Default-Branch
  statt hart gegen `main`.
- `verify.sh`: `ruff format --check` auch im pip-Pfad (Gleichstand mit uv).
- `session-start.sh`: Install-Output in Logdatei statt `/dev/null`; im
  Fehlerfall wird der Pfad genannt.
- `setup.sh` weist bei erkanntem Stack auf den auskommentierten
  Dependabot-Block (npm/pip/uv) hin.
