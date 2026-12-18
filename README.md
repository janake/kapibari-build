# kapibari-build

Nyilvános CI/CD-repó a (privát) `janake/kapibari` projekthez. A privát repo ingyenes GitHub
Actions-perckerete elfogyott (a tulajdonos nem fizet), a nyilvános repóban az Actions ingyenes — ezért
a **teljes CI/CD (tesztek, image-build, deploy, ütemezett feladatok) itt fut**, a privát repo Actions-fogyasztása ~0.
Eredetileg csak a backend/gateway GraalVM natív image-ének fordítója volt (KAP-773), a KAP-844 óta a teljes pipeline.

**Ebben a repóban NINCS alkalmazás-forráskód.** A workflow-k futás közben checkoutolják a privát repót
(SOURCE_READ_TOKEN, csak olvasás) egy ellenőrzött SHA-n. A futási logok NYILVÁNOSAK, ezért a logba csak
állapot és darabszám kerül; a részletes kimenet `age`-vel titkosítva, `logs-<run_id>-<job>` artifactként
töltődik fel (3 nap megőrzés), a titkos kulcs csak a tulajdonosnál van.

## Workflow-k

| Fájl | Szerep |
|---|---|
| `pr-ci.yml` | PR-CI (`pr`, `sha` bemenet): merge-teszt a main-re, tesztek, image-build push nélkül, Oracle-kapu; eredmény: `kapibari/ci` státusz a privát PR head-jén |
| `main.yml` | main CI/CD (`sha`): változott komponensek tesztje, image build + push (digest), deploy digest szerint, e2e-live; eredmény: `kapibari/deploy` |
| `tests.yml` | újrahasznosítható tesztek (web, backend, gateway, mobile, ask, secret scan) |
| `build-native.yml` | backend/gateway natív image (workflow_call → digest kimenet; workflow_dispatch az átmeneti időszakra) |
| `e2e-live.yml` | élő smoke (workflow_call) |
| `reconciler.yml` | */15: elveszett PR-/main-futások pótlása, elakadt `pending` státuszok helyreállítása |
| `nightly.yml` | watchdog + e2e-live (02:30), ask-archive (02:45), course-pdf (heti), ask-audit (heti) |
| `android.yml` | APK-build (main HEAD-ről; `release` environment) |
| `init-packages.yml` | egyszeri: üres `init` image az új GHCR-csomagokba (a tulajdonos privátra állítja, mielőtt valódi image megy) |

Indítás: **kizárólag `workflow_dispatch` és `schedule`**. `pull_request` / `pull_request_target` / `workflow_run`
trigger SOHA nincs. Az ügynök a privát repóból a `scripts/ci/kick-public-ci.sh`-val indítja a futásokat.

## Biztonsági modell (röviden)

- Minden titok **environmentben** van (`ci`, `deploy`, `e2e`, `ops`, `release`), mindegyik **csak a `main` ágra** korlátozva;
  repo-szintű titok nincs (egy branch-workflow elolvashatná).
- `permissions: {}` workflow-szinten, jobonként a minimum; minden action SHA-ra pinelve.
- A `pr-ci` csak `pr` + `sha` bemenetet kap; a bázist/main SHA-t a `resolve` job az API-ból számolja, a státuszt
  csak a hitelesített PR-head-re írja. A `main` deploy-őre: az SHA a privát main HEAD-je vagy az utolsó deploy leszármazottja.
- A deploy kizárólag **digest** szerint (`image@sha256:…`) húz, tag szerint soha.
- Privát kódot futtató job nem lát státusz-írási tokent; a státuszt külön `report` job írja.
- Nincs `$GITHUB_STEP_SUMMARY`, a problem matcherek eltávolítva, a titokból származó értékek nem íródnak ki.
- SSH: `StrictHostKeyChecking yes`, a host-kulcs kötelező (secret vagy a privát repo pinelt `deploy/ssh/known_hosts` fájlja).
- `CODEOWNERS`: `* @janake` (ruleset: Code Owner review kötelező).

## Beállítás

A teljes tulajdonosi lépéssor (environmentek, secret-nevek, PAT, ruleset, csomag-láthatóság):
a privát repo `docs`-ában / a KAP-844 Jira-jegyben (nem ebben a nyilvános repóban).
Opcionális repo-variable-ök: `CI_AGE_RECIPIENT` (age nyilvános kulcs), `NATIVE_BACKEND_XMX` (12g),
`NATIVE_BACKEND_PARALLELISM` (4), `NATIVE_BACKEND_OPTS`, `NATIVE_GATEWAY_XMX` (8g),
`NATIVE_GATEWAY_PARALLELISM` (4), `NATIVE_GATEWAY_OPTS`, `ANDROID_BUILD_OFFSET` (10000).
