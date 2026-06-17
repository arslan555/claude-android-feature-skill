# Anti-patterns — Consolidated Rejection Table

> A single-page reference for code review. Every row is a real mistake found in production
> Android codebases; the right column is what to do instead. Layered by topic so reviewers
> can scan the relevant section.

---

## Architecture

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| Domain importing `androidx.*` or `com.google.*`                    | Domain is pure Kotlin; pass platform types as parameters      |
| Domain depending on Data                                           | Data depends on Domain via interface                          |
| ViewModel calling Ktor / Room directly                         | Inject UseCase or Repository                                  |
| Fragment / Activity with business logic                            | Logic in ViewModel + UseCase; UI is a thin shell              |
| Single God-class `TransactionManager` doing everything             | Split into Repository, UseCases, ViewModel                    |
| Cross-feature imports of `:impl` modules                           | Other features depend on `:api` only                          |
| Pre-emptive splitting into `:domain`/`:data` per feature on Android | Single feature module; promote to `:core:` when shared       |
| `manager/`, `helpers/`, `utils/`, `common/` packages               | Specific names: `formatting/`, `validation/`, `extensions/`   |

## Domain layer

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| `data class Transaction(val amount: Double)`                       | `Money(amountMinorUnits: Long, currency: Currency)`           |
| `java.util.Date`, `java.time.LocalDate` in domain models           | `kotlinx.datetime.Instant`                                    |
| `enum class TransactionStatus { PENDING, COMPLETED, FAILED }`      | `sealed interface TransactionStatus { … data class Failed(reason) }` |
| `@Serializable`, `@Entity`, `@Parcelable` on domain models         | Annotations only on DTOs/Entities; map to/from domain         |
| `interface TransactionRepository` exposing `HttpResponse<T>`           | Domain types only; no Retrofit / OkHttp leak                  |
| `fun execute(params)` on a use case                                | `operator fun invoke(params)`                                 |
| `class TransactionUseCase { fun get(); fun submit(); fun cancel() }` | One class per operation                                     |
| Use case injecting `RepositoryImpl`                                | Inject the interface (DIP)                                    |
| Validation in `RepositoryImpl`                                     | Validation in the use case                                    |
| Use case returning `Flow<DTO>` or `Flow<Entity>`                   | Domain types only                                             |
| Pass-through use case (one repo call, no logic)                    | Skip the use case; inject the repository directly             |
| Repository per screen (`TransactionsListRepository`)               | One repository per aggregate root (`TransactionRepository`)   |

## Data layer

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| Repository returning `NetworkTransaction`                          | Map to `Transaction` at the repository edge                   |
| `class TransactionRepositoryImpl(api: TransactionApi)` directly    | Wrap the Api in a `RemoteDataSource`                          |
| `Dispatchers.IO` hardcoded                                         | `@Dispatcher(IO)` injected                                    |
| Mapper as a method inside the DTO                                  | Extension function on the DTO                                 |
| DTO without `@SerialName`                                          | Always `@SerialName` for every field                          |
| Repository fetches remote on every `observeXxx()`                  | Local DB is source of truth; sync writes to local             |
| Network failure throws upward                                      | Sync returns `Result<Unit>`; reads continue from cache        |
| Multiple DataSources for one origin                                | One `RemoteDataSource` per Api group, one `LocalDataSource` per Dao |
| Storing `Double` for money                                         | `Long` minor units everywhere                                 |
| `@Entity` and domain model are the same class                      | Always separate; map between them                             |
| DTO/Entity exposed as `public`                                     | `internal` visibility, never crosses the layer boundary       |
| `delete-all` then `insert-all` instead of `OnConflictStrategy.REPLACE` | Single transaction with `REPLACE` + `deleteIfNotIn`        |
| Ktor `HttpResponse` exposed past the data source                | DataSource unwraps; throws on non-2xx                         |
| Caching policy in the ViewModel                                    | Caching policy in the repository                              |

## Presentation layer

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| `LiveData<UiState>`                                                | `StateFlow<UiState>`                                          |
| `_state` exposed publicly                                          | `private val _state`; expose `state.asStateFlow()`            |
| `runCatching { … }` around a Flow                                  | `.catch { }` on the Flow                                      |
| `Dispatchers.IO` in the ViewModel                                  | Don't dispatch in the VM — repository handles IO              |
| `GlobalScope.launch`                                               | `viewModelScope.launch`                                       |
| `navigateTo: String?` field in `UiState`                           | `Event.NavigateTo(...)` via `Channel`                         |
| TextField text in `UiState`                                        | `private var` field buffer                                    |
| ViewModel calling `Ktor` / `Room` directly                     | Inject a UseCase / Repository                                 |
| Mapping domain → UI in the ViewModel                               | Inject a `ViewMapper`                                         |
| `if/else` over a sealed `UiState`                                  | Exhaustive `when`                                             |
| Multiple `StateFlow`s exposed                                       | Combine into one `StateFlow<UiState>`                         |
| Initial state computed in `init { }` block                          | Initial `UiState.Loading`; let the Flow emit                  |
| `SharingStarted.Lazily` on `stateIn`                               | `SharingStarted.WhileSubscribed(5_000)`                       |
| `SharingStarted.Eagerly` on `stateIn`                              | `SharingStarted.WhileSubscribed(5_000)`                       |
| Generic `Resource<T>` wrapper for state                            | Per-screen sealed `<Feature>UiState`                          |
| Channel `RENDEZVOUS` for events                                    | `Channel(Channel.BUFFERED).receiveAsFlow()`                   |

## UI / Compose

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| `collectAsState()` in a Screen                                     | `collectAsStateWithLifecycle()`                               |
| `Column { items.forEach { … } }` for a dynamic list                 | `LazyColumn { items(...) { … } }`                             |
| `items(list)` without `key`                                        | `items(list, key = { it.id }) { … }`                          |
| `Text("Hello")` literal                                            | `Text(stringResource(R.string.hello))`                        |
| `Color(0xFF1A73E8)` literal                                        | `MaterialTheme.colorScheme.primary` or design token           |
| `Modifier` parameter not last                                      | Last parameter, defaulted, named                              |
| ViewModel acquired in a stateless View                             | ViewModel only in the Screen                                  |
| Business logic in the composable                                   | Decision baked into UiState by the ViewModel                  |
| Missing `contentDescription`                                        | Always set; `null` only for purely decorative icons           |
| `if (state is X) { … }` instead of `when`                          | Exhaustive `when` over sealed UiState                         |
| `else -> {}` to silence the compiler                               | Handle every variant explicitly                               |
| Multiple Previews showing the same state                            | One `@PreviewLightDark` per meaningful state                  |
| Hardcoded dp values everywhere                                      | Read from theme dimension tokens                              |
| `@Composable` calling itself with new lambdas every recomposition   | Hoist allocations into `remember { }` when allocations matter |

## Navigation

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| `composable("transaction/{id}") { … }` string route                 | `composable<TransactionDetailRoute> { … }` typed route        |
| Feature exposing `NavController` to its callers                    | Feature exposes `onNavigateToX` lambdas only                  |
| `NavController` as a ViewModel parameter                            | Navigation in the Screen via `LaunchedEffect(events)`         |
| Routes scattered across feature presentation files                  | One `<feature>Navigation.kt` file per feature                 |
| Carrying a Parcelable domain object in a route arg                 | Carry the id; the destination re-fetches                      |
| Manual `Bundle.getString("id")`                                    | `savedStateHandle.toRoute<Route>().id`                        |
| String concatenation for deep links                                | `navDeepLink<Route>(basePath = …)`                            |
| Deep link param trusted as-is                                       | Validate host + path + params before use                      |

## Dependency injection

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| `@Provides fun bindRepository(impl: …) = impl`                     | `@Binds abstract fun bind…(impl: …): Interface`               |
| `@Singleton` on a use case                                         | No scope — use cases are lightweight                          |
| Binding the implementation, not the interface                       | Always bind to the interface                                  |
| `Dispatchers.IO` hardcoded in a class                              | `@Dispatcher(IO)` injected                                    |
| Modules in random packages                                          | One module per feature in `<feature>/di/`                     |
| KAPT for new modules                                                | KSP                                                           |
| Provider modules with constructor params                            | Provider modules are `object`; bindings are `abstract class`  |
| `@Reusable` cargo-culted everywhere                                | `@Reusable` only when documented and genuinely cheap          |
| Hilt module installed in `ActivityComponent` for app-wide bindings | `SingletonComponent` for app-wide bindings                    |

## Security

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| `Log.d("token = $token")`                                          | Redact: `Log.d("token = ${token.take(4)}…")`, or don't log    |
| `Log.d` in production code paths                                   | Logger wrapper; debug-only or disabled in release             |
| `SharedPreferences` for tokens                                     | `EncryptedSharedPreferences` or Keystore                      |
| `FingerprintManager` for biometrics                                | `BiometricPrompt`                                             |
| API key hardcoded as `const val`                                   | `BuildConfig` from CI environment variable                    |
| PII in URL query strings                                            | Use POST body or headers                                      |
| WebView with `setJavaScriptEnabled(true)` and JS interface         | Avoid WebView; if unavoidable, lock down                      |
| Token refresh logic in `RepositoryImpl`                            | OkHttp `Authenticator` / Ktor `Auth` plugin                   |
| Crashlytics breadcrumb with raw user input                         | Map to a domain code; never echo input                        |
| Trusting deep link parameters                                       | Validate host + path + every parameter                        |

## Performance

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| Network call in `Application.onCreate()`                           | Lazy initialization on a background thread                    |
| `ViewModel.init { runBlocking { … } }`                             | Reactive flow via `stateIn` — initial state `Loading`         |
| `LazyColumn` inside a vertically scrolling parent                  | One scroll container per axis                                 |
| `for (item in list) { ... composable... }`                         | `LazyColumn { items(...) { ... } }`                           |
| `@Composable fun expensiveCalc(input)` runs every recomposition    | `remember(input) { expensiveCalc(input) }`                    |
| `Bitmap.create(...)` in a composable                                | Coil's `AsyncImage` with proper sizing                        |
| Storing large parsed JSON in `MutableStateFlow`                    | Stream as Flow; collect in the UI as needed                   |
| Skipping baseline profile regeneration                              | Regenerate after any startup-path change                      |
| `Dispatchers.IO` overused for CPU-bound work                       | `Dispatchers.Default` for CPU; `IO` only for blocking I/O     |
| `runBlocking { }` in production code                                | `runBlocking` only in tests                                   |

## Testing

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| Mocking everything (incl. repositories)                            | Fakes for repos/data sources, MockK for narrow boundaries     |
| Test names like `testTransactionLoad()`                            | `` `given X when Y then Z` `` backtick strings                |
| One huge `@Test fun testEverything()`                              | One scenario per `@Test`, grouped via `@Nested`               |
| Calling `runBlocking` instead of `runTest`                         | `runTest` from kotlinx-coroutines-test                        |
| `Thread.sleep(1000)` waiting for a Flow                            | Turbine's `awaitItem()`                                       |
| Hardcoded test data with magic numbers                              | Builder functions with named defaults                         |
| Testing private methods directly                                    | Test through the public API                                   |
| Tests that depend on order                                          | Each `@Test` is independent; no shared mutable state          |
| `Dispatchers.IO` in tests                                          | `UnconfinedTestDispatcher` injected                           |
| Unit-testing pixel positions                                       | Screenshot tests (Roborazzi) for layout                       |

## Build / tooling

| ❌ Wrong                                                            | ✅ Right                                                       |
|--------------------------------------------------------------------|---------------------------------------------------------------|
| Applying Android plugins directly in `build.gradle.kts`            | Convention plugins from `build-logic`                         |
| Dynamic dependency versions (`1.+`)                                | Pinned versions in version catalog                            |
| Untracked `google-services.json` in repo                           | CI-injected                                                   |
| Running `./gradlew build` before merging                            | Run `scripts/run-quality-gates.sh <feature>`                  |
| Suppressing Detekt rules without justification                      | Suppress with `@Suppress("RuleId") // reason: …`             |
| Suppressing Lint with `tools:ignore="..."` blanket                  | Same — narrow scope, document the reason                      |

---

## Reviewing a PR

When reviewing a teammate's feature, scan in this order:

1. **Module structure** — single module vs api/impl correct?
2. **Package layout** — does it match `references/package-layout.md`?
3. **Domain layer** — is it pure Kotlin? Do models use `Money`/`Currency`/`Instant`?
4. **Data layer** — DTOs `internal`? Mappers as extension fns? `@Dispatcher(IO)` injected?
5. **Presentation layer** — `StateFlow` not `LiveData`? `WhileSubscribed(5_000)`? Events via `Channel`?
6. **UI** — `collectAsStateWithLifecycle()`? `LazyColumn` with `key`? `@PreviewLightDark` per state?
7. **DI** — `@Binds` for interfaces? `@Singleton` for repos? KSP, not KAPT?
8. **Tests** — Use cases ≥ 90%? Repository fakes? ViewModel state transitions covered?
9. **Quality gates** — script run? Report attached or linked?
10. **Security** — no logs of sensitive data? No PII in URLs?

If a row from this file fires, link the row in the review comment so the author can read
the rationale in the relevant `references/` file.
