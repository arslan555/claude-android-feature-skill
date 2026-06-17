# Pre-PR Checklist

> Run through this before opening a PR. The `run-quality-gates.sh` script automates many of
> these; the script's report fills in the boolean status for each item it can verify.
> Items the script can't verify are marked **manual**.

Treat any unchecked box as a blocker for review. If a box is intentionally unchecked,
document why in the PR description.

---

## Module structure

- [ ] Module is in the right shape (single module vs `:api`/`:impl` split).
- [ ] `build.gradle.kts` uses convention plugins, no raw Android plugins.
- [ ] `namespace` matches the package root (`com.<org>.feature.<name>`).
- [ ] Dependencies are direction-correct (no upward imports, no `:impl` cross-feature imports).
- [ ] `settings.gradle.kts` includes the new module.

## Package layout

- [ ] Folder structure matches `references/package-layout.md`:
      `presentation/{screen,viewmodel,state,intent,event,viewmapper}`,
      `domain/{model,repository,usecase,mapper}`,
      `data/{repository,datasource/{network,local}}`,
      `di/`, `navigation/`.
- [ ] No `helpers/`, `utils/`, `common/`, `manager/` packages.
- [ ] No `models/` at the feature root — split into domain/data/presentation models.

## Domain layer

- [ ] No `androidx.*` or `com.google.*` imports anywhere in `domain/`.
- [ ] Models are immutable (`data class` with `val` only).
- [ ] No `@Serializable`, `@Entity`, `@Parcelable` annotations on domain models.
- [ ] Money as `Long` minor units + `Currency` value class (if applicable).
- [ ] Time as `kotlinx.datetime.Instant` (if applicable).
- [ ] Repository contracts are `interface` (not `abstract class`).
- [ ] Reads return `Flow<T>`; expected-failure writes return `suspend fun … : Result<T>`.
- [ ] Use cases use `operator fun invoke`; one operation per class.
- [ ] Use cases inject the repository **interface**, not the implementation.

## Data layer

- [ ] DTOs are `internal` and have `@SerialName` on every field.
- [ ] Entities are `internal` and have `@ColumnInfo` on every column.
- [ ] Mappers are extension functions, not methods inside DTO/Entity classes.
- [ ] Repository implementation is named `OfflineFirst<Noun>Repository`.
- [ ] Repository is `@Singleton`.
- [ ] Repository takes `@Dispatcher(IO)` injected, not `Dispatchers.IO` hardcoded.
- [ ] `flowOn(ioDispatcher)` is at the repository edge.
- [ ] Sync errors return `Result.failure`; reads continue from cache.
- [ ] One `RemoteDataSource` per Api group, one `LocalDataSource` per Dao.

## Presentation layer

- [ ] ViewModel is `@HiltViewModel` with `@Inject constructor`.
- [ ] Exposes `StateFlow<UiState>`, never `LiveData`.
- [ ] Built with `stateIn(viewModelScope, WhileSubscribed(5_000), Loading)`.
- [ ] Events via `Channel(Channel.BUFFERED).receiveAsFlow()`, not in `UiState`.
- [ ] `_state` is private; public exposure via `state.asStateFlow()` or `stateIn`.
- [ ] `UiState`, `Intent`, `Event` are `sealed interface` with exhaustive `when`.
- [ ] No domain types in `UiState` — UI models only.
- [ ] `ViewMapper` is a class with `@Inject constructor`.
- [ ] No `Dispatchers.IO` references in the ViewModel.
- [ ] No `runBlocking { }` in production code.

## UI / Compose

- [ ] Screen uses `collectAsStateWithLifecycle()`, not `collectAsState()`.
- [ ] Screen uses `LaunchedEffect(viewModel) { events.collect ... }` for events.
- [ ] Screen receives navigation lambdas; never holds `NavController`.
- [ ] View is stateless; no `hiltViewModel()` inside.
- [ ] `Modifier` is the last parameter, defaulted, named.
- [ ] `LazyColumn` for dynamic lists, with `key = { it.id }`.
- [ ] `@PreviewLightDark` on every meaningful state (Loading, Success, Empty, Error).
- [ ] `contentDescription` set on every icon/image (or explicitly `null` for decorative).
- [ ] `stringResource(R.string.…)` for all visible text (no hardcoded strings).
- [ ] `MaterialTheme.colorScheme.…` for colors (no `Color(0xFF…)` literals).
- [ ] `when (state)` over `UiState` is exhaustive — no `else` branches.

## Navigation

- [ ] Routes are `@Serializable` data classes / objects.
- [ ] Single `<Feature>Navigation.kt` file with all routes for the feature.
- [ ] `NavController.navigateTo<Feature>()` extension exposed for callers.
- [ ] `NavGraphBuilder.<feature>Graph(...)` extension exposed for the app NavHost.
- [ ] Deep links validated host + path + params before use **(manual)**.

## Dependency injection

- [ ] One Hilt module per feature in `<feature>/di/`.
- [ ] `@Binds abstract` for interface bindings.
- [ ] `@Provides` for framework-built instances only (Ktor `HttpClient`, Room Dao).
- [ ] `@Singleton` on repository bindings.
- [ ] No `@Singleton` on use cases / mappers.
- [ ] KSP is the annotation processor (not KAPT).
- [ ] `@HiltViewModel` on the ViewModel; no manual ViewModel module needed.

## Security

- [ ] No `Log.d`, `Log.e`, `println` in production paths. Use Kermit `Logger`.
- [ ] No raw `SharedPreferences` for tokens/credentials — `EncryptedSharedPreferences` or Keystore.
- [ ] No hardcoded API keys, URLs, or secrets — use `BuildConfig` from CI.
- [ ] Biometrics via `BiometricPrompt`, not `FingerprintManager`.
- [ ] Deep link parameters validated **(manual)**.
- [ ] No PII in URL query strings **(manual)**.
- [ ] Crashlytics breadcrumbs do not echo user input verbatim **(manual)**.

## Testing

- [ ] Use case tests cover happy path + every validation branch.
- [ ] Repository tests use **fakes** for DataSources (NIA pattern).
- [ ] ViewModel tests cover every state transition (Loading → Success / Empty / Error / Refreshing).
- [ ] ViewModel tests cover every Event emission.
- [ ] ViewMapper tests cover every status branch.
- [ ] Test names follow `` `given X when Y then Z` `` backtick format.
- [ ] `runTest` (not `runBlocking`) in coroutine tests.
- [ ] Turbine for Flow assertions.
- [ ] Domain coverage ≥ 90%.
- [ ] Data coverage ≥ 80%.
- [ ] Presentation coverage ≥ 75%.

## Screenshot tests (Roborazzi)

- [ ] A `<Feature>ViewScreenshotTest.kt` exists in `src/test/kotlin/...screenshot/`.
- [ ] Each meaningful UiState has a snapshot test: Loading, Empty, Success(short list),
      Success(long list), Error.
- [ ] Each is captured in BOTH light and dark theme.
- [ ] `@Before` pins device qualifier (`"w360dp-h640dp-xhdpi"`), theme, and locale.
- [ ] Time, currency formatters, and any randomness are injected — no system clock.
- [ ] Snapshots committed under `src/test/snapshots/`.
- [ ] `verifyRoborazziDebug` runs clean on the current branch.
- [ ] Any composable using `Modifier.testTag(...)` retains its tag (benchmarks consume them).

## Benchmarking

- [ ] If the feature has a hot computation path (mapper over many items, list filter,
      formatter loop), a microbenchmark exists in `src/androidTest/.../benchmark/`.
- [ ] Module's `build.gradle.kts` sets `testBuildType = "release"` for benchmark variant.
- [ ] Benchmarks use injected test data — no `Random` or live network.
- [ ] If this feature is on the cold-start critical path, a Macrobenchmark scenario
      exists in `:benchmarks/...<feature>/`.
- [ ] Composables driven by Macrobenchmark have `Modifier.testTag(...)` declared.
- [ ] Baseline profile generator includes this feature's primary screen **(manual)**.

## Quality gates

- [ ] `scripts/run-quality-gates.sh <feature>` runs successfully.
- [ ] Detekt passes (no new violations).
- [ ] Android Lint passes (no new errors).
- [ ] Build report attached to PR description (`build/reports/feature-quality/<feature>/<ts>.md`).

## Performance (manual)

- [ ] `assembleRelease` succeeds with R8 (no missing keep rules).
- [ ] Feature-specific Macrobenchmark, if applicable, passes.
- [ ] Compose compiler reports inspected if the feature has dense UI; aim for 90%+ skippable.

## Documentation

- [ ] Feature module's `README.md` updated (purpose, public API, dependencies).
- [ ] Module dependency graph regenerated if structure changed.
- [ ] PR description summarises what changed and the why.
- [ ] Edge-cases README in the PR — documents assumptions and known gaps for reviewers.

---

## Sign-off

```
Author:   _________________________  Date: __________
Reviewer: _________________________  Date: __________
```
