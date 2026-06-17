# Android library map

> The default library set for android-feature. Same stack as a KMP counterpart except DI
> (Hilt here, Koin there). Sensible defaults — deviate only with a reason.

## What we use

| Concern               | Library                                | Why                                                              |
|-----------------------|----------------------------------------|------------------------------------------------------------------|
| Async                 | kotlinx.coroutines + Flow              | Standard. Multiplatform.                                         |
| Serialization         | kotlinx.serialization (JSON)           | Native to Kotlin. Pairs with Ktor.                               |
| Time                  | kotlinx.datetime                       | `Instant`, `LocalDate`, `Clock` — multiplatform.                 |
| UUID                  | com.benasher44.uuid                    | Multiplatform UUID — `uuid4()`.                                  |
| Networking            | Ktor Client (OkHttp engine)            | Multiplatform-ready stack. Same API on KMP if a feature migrates.|
| Storage               | Room 2.7+                              | Stable, well-known. Room 2.7 also runs on KMP.                   |
| DI                    | **Hilt**                               | Compile-time-verified DI. Generated boilerplate. Standard.       |
| Logging               | Kermit (Touchlab)                      | Multiplatform; integrates with Crashlytics.                      |
| Compose UI            | Jetpack Compose + Material 3           | Standard.                                                        |
| ViewModel             | androidx.lifecycle.viewmodel 2.8+      | Multiplatform from 2.8 — same VM if a feature migrates to KMP.   |
| Navigation            | Compose Navigation 2.8+ (typed)        | `@Serializable` data class routes.                               |
| Testing               | JUnit 5 + kotlin.test                  | Use kotlin.test in shared assertions; JUnit 5 runner.            |
| Coroutine testing     | kotlinx-coroutines-test                | `runTest`, `TestDispatcher`.                                     |
| Flow assertions       | Turbine                                | `awaitItem()`, `expectNoEvents()`.                               |
| Mocking               | MockK                                  | Kotlin-native; fakes preferred for repositories/data sources.    |
| Coverage              | Kover                                  | Kotlin-native coverage.                                          |
| Static analysis       | Detekt                                 | + Android Lint.                                                  |
| Screenshot tests      | Roborazzi (androidUnitTest)            | JVM-based; no device/emulator required.                          |
| Macro / micro bench   | androidx.benchmark                     | Macro for cold-start; Micro for hot loops.                       |

## What we deliberately don't use

| Library             | Reason                                                            |
|---------------------|-------------------------------------------------------------------|
| Retrofit            | JVM-only. Use Ktor — multiplatform-ready.                         |
| Moshi / Gson        | Reflection-based. Use kotlinx.serialization.                      |
| SQLDelight          | Standardised on Room 2.7+ across Android + KMP projects.          |
| Koin (in Android)   | Hilt is the chosen DI for the Android-only project.               |
| Timber              | JVM-only. Use Kermit.                                             |
| java.time.Instant   | JVM-only. Use kotlinx.datetime.Instant.                           |
| java.util.UUID      | JVM-only. Use com.benasher44.uuid.                                |
| LiveData            | Use StateFlow.                                                    |
| RxJava              | Heavy, JVM-only. Use Flow.                                        |
| JaCoCo              | Use Kover — Kotlin-native, simpler config.                        |
| Paparazzi           | We use Roborazzi (more flexible; supports interactions).          |
| KAPT                | Use KSP — faster, supported by Hilt + Room.                       |

## Why this overlap with KMP matters

This skill ships the same library set as the a KMP counterpart (Ktor, Room, kotlinx.*,
Kermit, Compose 2.8+, Kover, Detekt, Roborazzi, Macrobenchmark) — only the DI is different
(Hilt here, Koin in KMP).

The benefit: a feature can migrate from android-feature → a KMP counterpart with minimal code
churn. Domain stays. Data layer stays (same Ktor + Room code; only DI changes). UI stays
on Compose (Compose Multiplatform extends what's here). Tests stay on the same fakes.

Migration cost reduces to: replace Hilt annotations with Koin module declarations, swap
Hilt's `@HiltViewModel` / `hiltViewModel()` for `viewModelOf(::X)` / `koinViewModel()`,
add `expect`/`actual` for the Ktor engine and Room database file path. That's a 1-day
job instead of a 1-week one.

## Version pinning

Pin all of these in `gradle/libs.versions.toml`. Don't import bare
`"androidx.room:room-runtime:..."` — the catalog is the single source of truth. Major
bumps require a deliberate decision and a quality-gates run on every feature.
