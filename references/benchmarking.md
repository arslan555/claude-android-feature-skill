# Benchmarking (Android)

> Two distinct concerns, two distinct tools:
>
> - **Macrobenchmark** — measure cold start, scroll jank, and key user journeys on a real
>   device. Per app, not per feature.
> - **Microbenchmark** — measure hot loops in business code (mappers, calculations,
>   parsing). Per module / per feature.

This reference covers both. Apply judgment — most features only need micro benchmarks if
they have hot computation. All apps with a UI need macrobenchmarks. Both feed into baseline
profile generation, which gives a measurable cold-start win.

## Macrobenchmark — app-level

### When to add a benchmark

- Cold-start regression watch — every release.
- Scroll-jank check on dense list screens.
- A specific user journey that the team cares about (login, transfer flow, etc.).

### Where it lives

A separate `:benchmarks` Gradle module at the project root — **not** inside the feature
module. Macrobenchmark requires its own AGP plugin (`androidx.benchmark.macro`) and a
release-signing config that mirrors the production build.

```
<project>/
├── app/
├── feature/
│   ├── transactions/
│   └── …
└── benchmarks/                       ← here
    └── src/androidTest/kotlin/com/<org>/benchmarks/
        ├── StartupBenchmark.kt
        ├── TransactionsScrollBenchmark.kt
        └── BaselineProfileGenerator.kt
```

Per-feature benchmarks live under the feature's slice within `:benchmarks`:

```
benchmarks/src/androidTest/kotlin/com/<org>/benchmarks/transactions/
└── TransactionsScrollBenchmark.kt
```

### Cold-start template

```kotlin
@RunWith(AndroidJUnit4::class)
class StartupBenchmark {

    @get:Rule
    val rule = MacrobenchmarkRule()

    @Test
    fun startup() = rule.measureRepeated(
        packageName = "com.<org>.app",
        metrics = listOf(StartupTimingMetric()),
        iterations = 5,
        startupMode = StartupMode.COLD,
    ) {
        pressHome()
        startActivityAndWait()
    }
}
```

Run with:

```bash
./gradlew :benchmarks:connectedReleaseAndroidTest \
    -Pandroid.testInstrumentationRunnerArguments.androidx.benchmark.suppressErrors=EMULATOR
```

Suppress the emulator error in CI; never on a developer machine where a real device is
available.

### Scroll / interaction template

```kotlin
@RunWith(AndroidJUnit4::class)
class TransactionsScrollBenchmark {

    @get:Rule
    val rule = MacrobenchmarkRule()

    @Test
    fun transactionsListScroll() = rule.measureRepeated(
        packageName = "com.<org>.app",
        metrics = listOf(FrameTimingMetric()),
        iterations = 5,
        startupMode = StartupMode.WARM,
    ) {
        startActivityAndWait()
        device.findObject(By.res("transactionsList")).also { list ->
            list.setGestureMargin(device.displayWidth / 5)
            repeat(3) { list.fling(Direction.DOWN) }
            device.waitForIdle()
        }
    }
}
```

The `By.res("transactionsList")` selector needs `Modifier.testTag("transactionsList")`
in the production composable. That's the contract: production code provides stable
test tags for every list/scrollable; benchmarks (and screenshot tests) consume them.

### Baseline profile generator

A baseline profile shrinks cold start by 20–30% on cold install. Generate it during the
benchmark run:

```kotlin
@RunWith(AndroidJUnit4::class)
class BaselineProfileGenerator {

    @get:Rule
    val rule = BaselineProfileRule()

    @Test
    fun generate() = rule.collect(
        packageName = "com.<org>.app",
        includeInStartupProfile = true,
    ) {
        pressHome()
        startActivityAndWait()
        // Walk through key user journeys here
        device.findObject(By.res("transactionsTab"))?.click()
        device.waitForIdle()
        // …
    }
}
```

Output is committed at `app/src/<flavor>/baselineProfiles/baseline-prof.txt` and is
applied automatically during R8 packaging.

### Interpreting results

Macrobenchmark prints:

```
StartupBenchmark.startup
  timeToInitialDisplayMs   median 312, P90 340, P95 348
  timeToFullDisplayMs      median 412, P90 442, P95 450
```

Watch the **median** (typical user) and **P95** (slowest 5%). A regression is a 10%+
increase in median, or a 20%+ increase in P95.

The CI pipeline records these to a tracked metric file; a regression check compares
against the last released baseline.

## Microbenchmark — per-feature

### When to add a microbenchmark

- A mapper or formatter that runs many times per UI render.
- Computational logic in domain code (sorting a transaction list, filtering, etc.).
- Anything where a recursive / nested-loop algorithm could regress silently.

If your feature has none of the above, it doesn't need a microbenchmark.

### Where it lives

Inside the feature module, in a separate `androidTest` source set:

```
feature/transactions/src/androidTest/kotlin/com/<org>/feature/transactions/benchmark/
└── TransactionsViewMapperBenchmark.kt
```

### Template

```kotlin
@RunWith(AndroidJUnit4::class)
class TransactionsViewMapperBenchmark {

    @get:Rule
    val rule = BenchmarkRule()

    private val mapper = TransactionsViewMapper(
        moneyFormatter = TestMoneyFormatter,
        timeFormatter = TestTimeFormatter,
    )

    private val transactions = (0..999).map { i ->
        Transaction(
            id = "tx_$i",
            amount = Money(amountMinorUnits = i * 100L, currency = Currency("USD")),
            occurredAt = Instant.fromEpochSeconds(1_700_000_000 + i),
            status = if (i % 7 == 0) TransactionStatus.Pending else TransactionStatus.Completed,
        )
    }

    @Test
    fun mapThousandTransactions() {
        rule.measureRepeated {
            mapper.toUi(transactions)
        }
    }
}
```

Run with:

```bash
./gradlew :feature:transactions:connectedDebugAndroidTest
```

The Microbenchmark plugin requires:

```kotlin
android {
    testBuildType = "release"
    defaultConfig {
        testInstrumentationRunner = "androidx.benchmark.junit4.AndroidBenchmarkRunner"
    }
}
```

Microbenchmarks **must** run on `release` build (R8 enabled) to give realistic numbers.

### Interpreting results

Microbenchmark prints nanoseconds per iteration:

```
TransactionsViewMapperBenchmark.mapThousandTransactions
  median 1,234,567 ns
  min    1,200,000 ns
```

Watch median. A regression is a 25%+ increase. Microbench numbers are noisier than
macro — small absolute changes are not signal.

## Anti-patterns

| Anti-pattern                                            | Fix                                                          |
|---------------------------------------------------------|--------------------------------------------------------------|
| Microbenchmark on debug build                           | Microbench requires release build                            |
| Macrobenchmark in the feature module                    | Put it in `:benchmarks/`, separate module                    |
| Hardcoded sleeps to "wait for animation"                | `device.waitForIdle()` or `By.res(...).waitForExists(...)`   |
| Benchmarks that depend on real network                  | Inject a fake; benchmarks must be deterministic              |
| One benchmark function with multiple `assertThat` calls | One scenario per `@Test`                                     |
| Benchmark on emulator without warning                   | Always warn / require physical device for representative numbers |
| No baseline profile generation                          | Generate per release; commit to source                       |
| Benchmark target without `Modifier.testTag(...)` in prod| Add testTags to composables that the benchmark drives        |

## Quality-gate axis

The `run-quality-gates.sh` script:

1. Verifies the feature has at least one screenshot test (above) — separate axis.
2. For features with hot computation paths, verifies a microbenchmark exists.
3. For app-level builds, verifies a startup macrobenchmark and a baseline profile
   are present.

Run macrobenchmarks separately in CI (slow); microbenchmarks run on every PR (fast).

## References

- Macrobenchmark — https://developer.android.com/topic/performance/benchmarking/macrobenchmark-overview
- Microbenchmark — https://developer.android.com/topic/performance/benchmarking/microbenchmark-overview
- Baseline profiles — https://developer.android.com/topic/performance/baselineprofiles/overview
