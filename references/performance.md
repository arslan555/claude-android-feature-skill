# Performance

> Performance is a layer-by-layer concern. The biggest wins come from getting the data
> layer right (offline-first, single source of truth) and the Compose layer right (stable
> models, lazy lists, no allocations in hot paths). The rest is fine-tuning.

## Targets

| Metric                                | Target                          |
|---------------------------------------|---------------------------------|
| Cold start to first meaningful frame  | ≤ 2.0 s on a mid-range device   |
| Frame time (steady state)             | ≤ 16.6 ms (60 fps)              |
| Recompositions per frame (steady state) | ≤ 2                           |
| ANR rate                              | ≤ 0.05% sessions                |
| Crash-free rate                       | ≥ 99.9%                         |
| Time to interactive on list screens   | ≤ 500 ms after data loads       |

Measure via Macrobenchmark (cold/warm/hot start), Layout Inspector (recomposition counts),
Crashlytics / Vitals (ANR, crash rate).

## Data layer performance

- **Offline-first means instant.** Local DB read returns in ms; the user sees data before
  the network responds. Never block the UI on a network call.
- **`flowOn(ioDispatcher)` at the repository edge** — keeps mapping work off Main.
- **Pagination for large lists** — Paging 3 with `RemoteMediator`. Don't load 5000 rows
  into memory.
- **Index your Room queries** — `@ColumnInfo(index = true)` on columns used in `WHERE` /
  `ORDER BY`. Verify with `EXPLAIN QUERY PLAN` if performance is suspect.
- **`@Transaction` on multi-statement DAO methods.** Prevents partial writes and is faster
  than separate transactions.
- **Replace-all sync uses `OnConflictStrategy.REPLACE`** in a single transaction. Don't
  `delete-all` then `insert-all` — that emits two Flow events and re-renders the UI twice.

## Network performance

- **OkHttp connection pool.** Reuse the singleton `OkHttpClient` via DI; never create
  per-request.
- **HTTP/2 enabled** — server-side concern, but ensure OkHttp negotiates it.
- **Gzip compression** — automatic in OkHttp; verify the server sends it.
- **Cache headers respected** — `Cache-Control: max-age=...` lets OkHttp's disk cache serve
  GETs without a round-trip. Combine with offline-first: the disk cache is a fallback for
  endpoints not yet in Room.
- **Retry with backoff** for transient failures only (5xx, network timeouts). Never retry
  4xx — those are user errors that won't fix themselves.
- **Timeouts** — `connectTimeout = 10s`, `readTimeout = 30s`, `writeTimeout = 30s`.
  Aggressive enough to surface failures fast, generous enough for poor mobile networks.

## Compose performance

The cardinal rule: **fewer recompositions, smaller recomposition scope.**

### Stable / Immutable

```kotlin
@Immutable
data class TransactionUi(
    val id: String,
    val merchantName: String,
    val amountFormatted: String,
    // …
)
```

`@Immutable` tells the compiler all properties are immutable and `equals` is value-based.
Compose can skip recompositions that pass the same value.

`@Stable` is a weaker guarantee: equals is reliable, properties may change but
notifications happen via Compose's State. Use for objects with `MutableStateFlow`-backed
properties.

`data class` with `val` properties is automatically stable for built-in types. Annotate
explicitly when:
- A property is a custom type the compiler can't prove stable (e.g. `kotlinx.datetime.Instant`).
- The class lives in a module without the Compose compiler — annotation makes it stable
  cross-module.

Run `./gradlew assembleRelease -PenableComposeCompilerMetrics=true
-PenableComposeCompilerReports=true` and inspect `build/compose-reports/` to see which
classes are unstable.

### Lazy lists

```kotlin
LazyColumn {
    items(transactions, key = { it.id }) { tx -> TransactionRow(tx) }
}
```

- **`key = { it.id }`** — stable identity. When the list reorders, Compose reuses item
  composables instead of rebuilding from scratch.
- **`contentType = { it::class }`** when the list is heterogeneous (headers + items) —
  enables better view recycling.
- **`derivedStateOf`** for filter/search results derived from the list.

### Hoist allocations

```kotlin
// ❌ New Modifier chain per recomposition
Box(modifier = Modifier
    .fillMaxWidth()
    .padding(16.dp)
    .clickable { onClick() }
)

// ✅ Stable Modifier (Compose handles this for plain chains, but for complex composition use remember)
val rowModifier = remember(onClick) {
    Modifier
        .fillMaxWidth()
        .padding(16.dp)
        .clickable { onClick() }
}
Box(modifier = rowModifier)
```

In practice, the Compose compiler is smart about plain chains — only hoist when the
profiler shows allocation pressure.

### `derivedStateOf`

For state derived from multiple `State` reads:

```kotlin
val canSubmit by remember {
    derivedStateOf { email.isValid && password.length >= 8 }
}
```

Without `derivedStateOf`, every `email` or `password` change recomposes the consumer.
With it, the consumer only recomposes when `canSubmit` actually flips.

### Avoid composition-time work

Anything that runs in the composable body runs on every recomposition. Move expensive work
out:

- **One-time setup** → `LaunchedEffect(key)` (runs once per key change).
- **Initial computation** → `remember { … }`.
- **Per-frame work** → `produceState` or `LaunchedEffect`.

## Cold start

The path from "tap launcher icon" to "first frame visible" is dominated by class loading,
DI graph construction, and initial Compose composition.

### Baseline profiles

A baseline profile is a list of methods that are AOT-compiled into the APK. Methods on the
critical startup path are pre-compiled, eliminating JIT warm-up.

- Generate via the `benchmark` build variant + `BaselineProfileGenerator` Macrobenchmark.
- Re-generate after any startup-path change. Reviewers should ask "did you regenerate the
  baseline profile?" for changes touching `:app`, navigation, or the splash flow.
- The file lives at `app/src/main/baseline-prof.txt`.

### Lazy initialization

- **Hilt** — uses lazy `Provider<T>` injection where appropriate. Heavy singletons should
  not block app start.
- **Analytics SDKs / Crashlytics** — initialized on a background thread after the first
  frame draws, not in `Application.onCreate()`.
- **Database** — Room is lazy by default; the first query opens the DB.

### Splash screen

- Use the official `core-splashscreen` API (Android 12+ compatible).
- Keep the splash brief — exit when the first ViewModel emits its initial state, not after
  a hardcoded delay.

## ANR prevention

ANR = Application Not Responding = the main thread blocked > 5 seconds. Avoid via:

- **No synchronous I/O on Main.** Database, file, network — all `withContext(IO)` /
  `flowOn(IO)`.
- **No `runBlocking { }` in production code** — only in tests.
- **No deeply nested `forEach` / `map` on huge collections in the composable body.**
- **`Dispatchers.Default` for CPU-heavy work** (parsing big JSON, image processing).

Detekt has a `BlockingMethodInNonBlockingContext` rule — keep it on.

## Memory

- **No leaks of `Context`, `Activity`, `Fragment`, `View`** in long-lived objects. Use
  `@ApplicationContext` when a Context is required app-wide.
- **`Bitmap` recycling** — Coil 3 handles this; don't manage bitmaps manually.
- **Don't retain large lists in `MutableStateFlow`** beyond their UI lifetime — the GC
  can't collect them while the StateFlow is live. Use `Flow` for transient large data.
- **LeakCanary** in debug builds — catch leaks in development, not on Crashlytics.

## Build performance

Not runtime, but felt every day:

- **KSP, not KAPT.** ~2× faster annotation processing.
- **Convention plugins** for shared build config — Gradle caches better.
- **`org.gradle.parallel=true`, `org.gradle.caching=true`** in `gradle.properties`.
- **Configuration cache** enabled if all plugins support it.
- **Avoid dynamic versions (`1.+`)** — defeats Gradle's lockfile caching.
- **Module graph hygiene** — no transitive cycles. Visualize with `./gradlew :app:projectDependencies`.

## Compose compiler metrics

```bash
./gradlew assembleRelease \
  -PenableComposeCompilerMetrics=true \
  -PenableComposeCompilerReports=true
```

Reports in `build/compose-reports/`:
- `*-classes.txt` — stable / unstable classes.
- `*-composables.txt` — restartable / skippable / restart-only composables.
- `*-module.json` — counts.

Aim for 90%+ skippable composables. Unstable inputs are the usual culprit when
the number is low.

## Per-feature quality gates

The `run-quality-gates.sh` script runs Macrobenchmark only on demand (`--bench` flag) — too
slow for every PR. Run before merging any change to a critical user path (login, dashboard,
list screens).

## Anti-patterns

| ❌                                                  | ✅                                                          |
|-----------------------------------------------------|-------------------------------------------------------------|
| Network call in `Application.onCreate()`            | Lazy initialization on a background thread                  |
| `ViewModel.init { runBlocking { … } }`              | Reactive flow via `stateIn` — initial state `Loading`       |
| `LazyColumn` inside a vertically scrolling parent   | One scroll container per axis                               |
| `for (item in list) { ... composable... }`          | `LazyColumn { items(...) { ... } }`                         |
| `@Composable fun expensiveCalc(input)` runs every recomposition | `remember(input) { expensiveCalc(input) }`         |
| `Bitmap.create(...)` in a composable               | Coil's `AsyncImage` with proper sizing                      |
| Storing large parsed JSON in `MutableStateFlow`     | Stream as Flow; collect in the UI as needed                 |
| Skipping baseline profile regeneration              | Regenerate after any startup-path change                    |
| `Dispatchers.IO` overused for CPU-bound work        | `Dispatchers.Default` for CPU; `IO` only for blocking I/O   |

## See also

- `data-layer.md` — Room indexing, `flowOn` placement, sync strategies
- `ui-compose.md` — `key`, `derivedStateOf`, `@Stable` / `@Immutable`
- `eval/quality-rubric.md` — performance is one of the 10 scored axes
