# Quality Rubric — Scored

> Score the feature 0–4 across 10 axes, for a total out of 40. Used by the
> `run-quality-gates.sh` script to produce the final score in the report. Reviewers can
> agree or disagree with the script's score; the rubric is the rationale.

## Scoring scale (per axis)

| Score | Meaning                                                                  |
|-------|--------------------------------------------------------------------------|
| **4** | Exemplary — could be used as a reference for other features              |
| **3** | Good — meets all rules, no notable concerns                              |
| **2** | Acceptable — meets rules but has small smells worth flagging             |
| **1** | Concerning — violates one or more rules; needs revision before merge     |
| **0** | Blocker — fundamentally wrong; reject the PR                             |

A score of 1 or 0 on **any** axis blocks merge regardless of total. Aim for ≥ 32/40
overall.

---

## Axis 1 — Module structure (0–4)

- **4** — Module is in the correct shape (single vs api/impl), uses convention plugins,
  has minimal correct dependencies, includes a README and dependency graph.
- **3** — Correct shape and plugins; minor dependency hygiene issues.
- **2** — Correct shape but uses raw plugins, or has one questionable dependency.
- **1** — Wrong shape (e.g. unnecessary api/impl split for a single-consumer feature, or
  missing api/impl for a multi-consumer feature), or imports a `:impl` cross-feature.
- **0** — No convention plugins, circular dependencies, or app-level concerns leaking into
  the feature module.

## Axis 2 — Package layout (0–4)

- **4** — Folder structure matches `references/package-layout.md` exactly. All visibility
  rules followed. No banned package names.
- **3** — Layout matches with very minor deviations (e.g. one file in a slightly
  off-convention folder).
- **2** — Layout broadly matches but has 2–3 misplaced files or wrong visibility.
- **1** — Layout has a `helpers/`, `utils/`, `manager/`, or `models/` package, or many
  misplaced files.
- **0** — Layout doesn't follow the convention at all.

## Axis 3 — Domain purity (0–4)

- **4** — Zero Android imports in domain. Models use `Money`/`Currency`/`Instant` where
  applicable. Repositories are interfaces returning `Flow<T>` / `Result<T>`. Use cases use
  `operator fun invoke`. All checks pass.
- **3** — Pure Kotlin, but minor smells (e.g. one model uses `java.time.LocalDate` instead
  of `kotlinx.datetime`).
- **2** — Pure Kotlin, but a domain model uses `Double` for money, or a repository returns
  a non-Flow read.
- **1** — Domain imports Android (e.g. `Parcelable` on a domain model), or repositories
  return Ktor `HttpResponse`.
- **0** — Domain has direct dependencies on Ktor, Room, or Compose.

## Axis 4 — Data layer (0–4)

- **4** — DTOs `internal` with `@SerialName`. Entities `internal` with `@ColumnInfo`.
  Mappers as extension functions. `OfflineFirst<Noun>Repository` `@Singleton`.
  `@Dispatcher(IO)` injected. `flowOn` at edge. Sync errors return `Result.failure`.
- **3** — All key rules followed; minor gaps (e.g. a missing `@SerialName` on an
  internal-only field).
- **2** — Most rules followed but one significant violation (e.g. `Dispatchers.IO`
  hardcoded somewhere).
- **1** — Multiple violations: DTOs leaking past data layer, mappers as methods, missing
  offline-first behaviour.
- **0** — Repository is not offline-first when it should be; reads do network calls
  directly.

## Axis 5 — Presentation layer / MVI (0–4)

- **4** — `StateFlow<UiState>`. `WhileSubscribed(5_000)`. `Channel(Channel.BUFFERED)` for
  events. Sealed `UiState`/`Intent`/`Event`. `ViewMapper` injected. No domain types in
  state. No `runBlocking`.
- **3** — All key rules followed; minor smells (e.g. one `if/else` over a sealed
  `UiState`).
- **2** — Most rules; one violation (e.g. `Lazily` instead of `WhileSubscribed`, or events
  in `UiState`).
- **1** — Multiple violations: `LiveData`, public `MutableStateFlow`, missing
  `ViewMapper`, business logic in the ViewModel.
- **0** — Architecture broken: fragments handling state, View calling repository directly.

## Axis 6 — UI / Compose (0–4)

- **4** — Stateless View with `Modifier` last/defaulted/named. `LazyColumn` with `key`.
  `@PreviewLightDark` per state. `collectAsStateWithLifecycle()`. `contentDescription` on
  every icon. `stringResource` for all visible text. `MaterialTheme` for colors.
- **3** — All key rules followed; minor gaps (e.g. one Preview missing for an Empty
  state).
- **2** — Most rules; one violation (e.g. `collectAsState` in one place,
  hardcoded color literal).
- **1** — Multiple violations: business logic in composables, missing
  `contentDescription`, `Column { items.forEach }` for dynamic data.
- **0** — Stateful View, `hiltViewModel()` inside the View, no Previews at all.

## Axis 7 — Navigation (0–4)

- **4** — `@Serializable` typed routes. Single navigation file per feature. NavController
  extensions for callers. NavGraphBuilder extension exposed. Deep links validated.
- **3** — All key rules followed; minor smells.
- **2** — Most rules; one violation (e.g. routes not `@Serializable`, or NavController
  threaded through to the View).
- **1** — String route templates, manual `Bundle.getString`, parcelable domain objects in
  routes.
- **0** — Navigation handled outside the navigation file; ad-hoc.

## Axis 8 — Dependency injection (0–4)

- **4** — One module per feature. `@Binds` for interfaces. `@Singleton` on repos.
  KSP, not KAPT. Dispatchers injected via qualifier. Modules are `internal`.
- **3** — All rules followed; minor smells.
- **2** — Most rules; one violation (e.g. `@Provides` returning impl directly when
  `@Binds` would do).
- **1** — Multiple violations: implementations bound instead of interfaces, KAPT, missing
  `@Singleton` on repos.
- **0** — Hilt usage broken: missing `@Inject`, runtime DI errors, manual factory wiring.

## Axis 9 — Testing (0–4)

- **4** — Use case ≥ 90%, repository ≥ 80%, ViewModel ≥ 75%, ViewMapper ≥ 90%. Repository
  tests use fakes. ViewModel tests use Turbine and cover every state transition. Test
  names follow `given/when/then`. Screenshot tests for the View.
- **3** — Coverage targets met; minor gaps in test quality (e.g. 1-2 missing edge-case
  scenarios).
- **2** — Coverage hits 80% of targets; tests exist but lack scenario diversity.
- **1** — Coverage well below targets; only happy paths tested.
- **0** — No tests, or tests that don't actually verify behaviour.

## Axis 10 — Quality / security / docs (0–4)

- **4** — Detekt clean (no new violations). Lint clean (no new errors). No `Log.d` /
  `println` in feature code. No PII in URLs. Module README updated. Dependency graph
  refreshed. PR description complete.
- **3** — Detekt + Lint clean; minor docs gaps (e.g. missing dependency graph).
- **2** — One Detekt or Lint warning; otherwise OK.
- **1** — Multiple Detekt / Lint violations or a security smell (hardcoded URL, log of a
  token).
- **0** — Major security issue (logged credentials, unencrypted token storage), or
  Detekt/Lint failures.

## Axis 11 — Screenshot tests (0–4)

- **4** — Roborazzi `*ScreenshotTest.kt` for every `*View.kt`. Every meaningful UiState
  variant has a snapshot in BOTH light and dark theme. Device qualifier, theme, locale,
  and time are pinned in `@Before`. Snapshots committed under `src/test/snapshots/`.
  `verifyRoborazziDebug` runs clean.
- **3** — All View files have screenshot tests; minor gaps (one missing dark-mode
  snapshot, or one missing UiState variant).
- **2** — Screenshot tests exist but coverage is partial (e.g. only Loading + Success;
  missing Empty/Error). Or no theme coverage.
- **1** — Skeletal screenshot test exists (one or two snapshots) but most variants are
  uncovered.
- **0** — No screenshot tests, or screenshot tests are flaky on second run (no pinned
  qualifier, no pinned theme/locale).

## Axis 12 — Benchmarking (0–4)

- **4** — If the feature has hot computation, a microbenchmark exists in
  `src/androidTest/.../benchmark/` and runs on release build. If the feature is on the
  cold-start critical path, a Macrobenchmark scenario exists in `:benchmarks/`. Baseline
  profile generator includes the primary screen. Composables have `Modifier.testTag(...)`
  declared.
- **3** — Microbenchmark or Macrobenchmark exists where genuinely needed; minor gaps
  (e.g. missing `testTag` on one composable used by macrobench).
- **2** — Benchmarks exist but are running on debug build (numbers are unreliable), OR
  benchmarks exist but don't represent real user journeys.
- **1** — Hot-path code is identifiable but no microbenchmark exists. OR macrobench
  doesn't drive the feature.
- **0** — No benchmarks AND the feature is on the critical path (cold-start, primary
  list screens). OR a "benchmark" exists but isn't actually instrumented (just a unit
  test masquerading).

  Note: If the feature has no hot computation and no critical-path UI, score 4 by
  default — benchmarks are not always required.

---

## Total interpretation

| Total      | Verdict                                                              |
|------------|----------------------------------------------------------------------|
| **44–48**  | Exemplary — merge with confidence; consider as a reference          |
| **38–43**  | Good — merge after addressing minor comments                         |
| **32–37**  | Acceptable — request changes for items below 3 before merge          |
| **26–31**  | Concerning — significant rework needed before merge                  |
| **< 26**   | Blocker — redesign portions before resubmitting                      |

A score of **1 or 0 on any axis blocks merge** regardless of total. The total is a measure
of overall quality once all blockers are clear.

---

## How `run-quality-gates.sh` scores automatically

The script can score axes 1, 4, 6, 8, 9, 10, 11, 12 mostly automatically (by parsing
build output, running grep checks, and comparing against thresholds). Axes 2, 3, 5, 7
require manual review — the script writes "MANUAL" in those slots and the reviewer fills
them in.

The report at `build/reports/feature-quality/<feature>/<timestamp>.md` includes:
- Axis-by-axis scores (auto-filled or "MANUAL").
- Total / 48.
- Verdict.
- Detailed breakdown of each automated check.
- Anchored links to the relevant `references/` files for failed checks.
