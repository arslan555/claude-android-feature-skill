# Modularization

## Module types

The project distinguishes four module types — same as Now in Android:

| Type             | Examples                                          | Depends on                 |
|------------------|---------------------------------------------------|----------------------------|
| `app`            | `:app`, `:app-<lob>`                              | features, core             |
| `feature`        | `:feature:transactions`, `:feature:dashboard`     | core, other features' `:api` |
| `core`           | `:core:design`, `:core:network`, `:core:database` | other core modules only    |
| `core:domain` / `core:data` (when shared) | `:core:domain`, `:core:data`     | core only                  |

**Rules of dependency direction:**
- `app` depends on every feature it composes + the core modules it needs.
- A feature `:impl` can depend on **other features' `:api`**, never on their `:impl`.
- A feature `:api` cannot depend on any other feature.
- `core` modules can depend on each other, but **never on a feature**.

## Single-module vs api/impl split

A new feature comes in one of two shapes. Pick before scaffolding.

### Shape A — single module `:feature:<name>`

Use when:
- Only the `app` module consumes this feature.
- No other feature needs to navigate to or call into it.
- The feature is small enough that a single module is not unwieldy.

Examples: settings detail screens, secondary flows, leaf screens.

```
:feature:profile-edit
:feature:transaction-detail
:feature:terms-and-conditions
```

### Shape B — `:feature:<name>:api` + `:feature:<name>:impl`

Use when:
- Another feature must navigate to this one (needs the route).
- Another feature must call business APIs of this one (e.g. `AuthInteractor.isLoggedIn()`).
- The feature is large enough that other developers benefit from a stable, fast-compile contract module.

Examples: login, dashboard, wallet, KYC.

The `api` module contains:
- Navigation routes (`@Serializable data class FooRoute`)
- Cross-feature service interfaces (`interface FooInteractor`)
- Public domain models that other features must reference (rare — usually move to `:core:model`)

The `impl` module contains everything else (presentation, domain, data, DI).

**Other features compile against `:api` only.** A wrong import that reaches into `:impl`
fails the build. This is encapsulation by Gradle.

For the full api/impl pattern, **see the `microfrontend-feature` skill** which covers
service contracts, cross-feature events, and DI wiring across the boundary.

## Convention plugins

Every `build.gradle.kts` must apply convention plugins. **Never apply raw Android plugins
directly.**

Common plugin aliases (the prefix `<build-logic>` is used here as a placeholder — substitute the
project's actual `build-logic` namespace):

| Plugin alias                          | When to apply                                                  |
|---------------------------------------|----------------------------------------------------------------|
| `libs.plugins.<ns>.android.application`  | The `:app` module only                                      |
| `libs.plugins.<ns>.android.library`      | Generic Android library module                              |
| `libs.plugins.<ns>.android.feature`      | Feature modules (adds Compose + Hilt + viewmodel + nav)     |
| `libs.plugins.<ns>.kotlin.android`       | Kotlin Android setup (compose-friendly, JVM 17)             |
| `libs.plugins.<ns>.android.library.compose` | Compose Compiler + BOM + Material 3                       |
| `libs.plugins.<ns>.hilt`                 | Hilt + KSP                                                   |
| `libs.plugins.<ns>.android.test`         | Test sources, Roborazzi, Hilt-testing                       |

Reference template for a feature module (`feature/transactions/build.gradle.kts`):

```kotlin
plugins {
    alias(libs.plugins.<ns>.android.feature)
    alias(libs.plugins.<ns>.android.library.compose)
    alias(libs.plugins.<ns>.hilt)
}

android {
    namespace = "com.<org>.feature.transactions"
}

dependencies {
    implementation(projects.core.designSystem)
    implementation(projects.core.ui)
    implementation(projects.core.common)
    implementation(projects.core.data)        // if data layer is shared
    implementation(projects.core.domain)      // if domain layer is shared

    testImplementation(projects.core.testing)
    androidTestImplementation(projects.core.testing)
}
```

## When to split a feature into more modules

A feature does **not** need to be split into `domain` / `data` / `presentation` / `compose`
sub-modules on Android. That granularity is the KMP pattern (see `a KMP counterpart` skill).

You **may** split when:
- The domain or data is shared by 2+ features → promote to `:core:domain` or `:core:data`.
- Compile times for a single feature module exceed 30s → consider splitting.
- Two teams work on the same feature concurrently and conflict on the build file → consider
  splitting along team lines.

You **must not** split when:
- It looks "cleaner" in a diagram. Granularity costs Gradle sync time.
- You "might" reuse the data layer somewhere else. YAGNI.

## Settings registration

`settings.gradle.kts` includes every module:

```kotlin
include(":feature:transactions")
// or for api/impl shape:
include(":feature:transactions:api")
include(":feature:transactions:impl")
```

Type-safe project accessors (`projects.feature.transactions`) require the `enableFeaturePreview`
line at the top of `settings.gradle.kts`:

```kotlin
enableFeaturePreview("TYPESAFE_PROJECT_ACCESSORS")
```

## Module dependency graph

Each module should ship a `README.md` containing a Mermaid graph of its dependencies. NIA
auto-generates these via a `graphUpdate` Gradle task. If your project has the same task,
re-run after dependency changes:

```bash
./gradlew :feature:transactions:graphUpdate
```

The generated graph helps reviewers spot accidental dependencies on `impl` modules or
upward-pointing arrows.

## References

- Now in Android — Modularization Learning Journey
  <https://github.com/android/nowinandroid/blob/main/docs/ModularizationLearningJourney.md>
- Android docs — Modularization
  <https://developer.android.com/topic/modularization>
