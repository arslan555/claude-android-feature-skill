---
name: quality-gates
description: >
  Code quality verification for an Android feature. Covers Detekt static analysis,
  Android Lint, SOLID/KISS/DRY/YAGNI review checklist, security checks, and
  Compose-specific quality rules. Run before every PR.
---

# Quality Gates — Code Quality Verification

## Overview

Every PR goes through these gates in order:
1. **SOLID / Principles Review** — Architectural correctness
2. **Detekt** — Kotlin static analysis
3. **Android Lint** — Android-specific issues
4. **Security Review** — Sensitive data, storage, network
5. **Compose Lint** — Compose-specific checks
6. **Build Verification** — Ensures code compiles

> **Gradle command conventions.** Examples below assume the flavorless `debug`/`release`
> build types. If your project defines product flavors (e.g. NiA uses `demo`/`prod`, your
> project may use `dev`/`staging`/`prod`), prefix the variant accordingly:
> `assembleDebug` → `assembleDevDebug`, `lintDebug` → `lintDemoDebug`, etc.
> Replace `:<module>:` with your actual Gradle module path (e.g. `:feature:transactions`, `:core:data`).

---

## Gate 1: SOLID / Principles Checklist

Review every changed file against this checklist before running any tool.

### Single Responsibility
- [ ] Each class/object/function has one clear reason to change.
- [ ] No `ViewModel` doing network calls or file I/O directly.
- [ ] No `UseCase` with two unrelated operations.
- [ ] No `Repository` emitting analytics events or logging business metrics.

### Open/Closed
- [ ] New behaviour was added via extension, not by modifying existing sealed classes mid-hierarchy.
- [ ] New variants of sealed states/results are additions, not edits of existing variants.

### Liskov Substitution
- [ ] Every interface implementation is fully substitutable — no unexplained exceptions thrown from overrides.
- [ ] Test doubles (`FakeRepository`, `MockK`) can replace real implementations without caller knowledge.

### Interface Segregation
- [ ] Interfaces have ≤ 5–7 methods. Anything larger is a candidate for splitting.
- [ ] No class is forced to implement methods it doesn't use (`TODO()` / `error("Not implemented")`).

### Dependency Inversion
- [ ] `ViewModel` depends on `UseCase`/`Interactor` interfaces or classes — not on `DataSource` or `ApiService`.
- [ ] `UseCase` depends on `Repository` interface — not `RepositoryImpl`.
- [ ] No `ViewModel` creating instances with `= SomeRepositoryImpl()`.

### KISS
- [ ] Every function is understandable without a "what does this do" comment.
- [ ] No nested lambdas more than 2 levels deep when a named function would be clearer.
- [ ] `Flow` is only used for genuinely reactive/streaming data — not to wrap a single value.

### DRY
- [ ] No copy-pasted mapping code. Shared mappers exist as extension functions.
- [ ] No hardcoded UI strings — all in `strings.xml` or `Res.string.*` (KMP).
- [ ] Repeated build configuration is in a convention plugin, not duplicated per `build.gradle.kts`.

### YAGNI
- [ ] No function parameters added "for future use".
- [ ] No abstract base classes with only one concrete subclass (unless a test double exists).
- [ ] No feature flags for non-existent features.

---

## Gate 2: Detekt (Kotlin Static Analysis)

### Setup

Config: `config/detekt/detekt.yml` (a starter config ships in this skill's `config/` folder)
Baseline: `config/detekt/baseline.xml` (only for intentionally-accepted existing issues)
Plugins: detekt-formatting (ktlint rules) + detekt-compose (Compose rules)

**Run commands:**
```bash
# All modules
./gradlew detekt

# Specific module
./gradlew :<module>:detekt          # e.g. :feature:transactions:detekt

# Auto-format fixable issues
./gradlew detekt --auto-correct

# Generate/update baseline (only when intentionally accepting existing issues)
./gradlew detektGenerateBaseline
```

> Some projects wire a `detektAll` aggregate task in the root `build.gradle.kts` to run every
> module in parallel. If yours does, use that instead of `detekt`.

### Key Detekt Rules Enforced

| Rule | What it catches |
|---|---|
| `ComplexCondition` | Boolean expressions with > 4 operands |
| `CyclomaticComplexMethod` | Functions with cyclomatic complexity > 15 |
| `LongParameterList` | Functions with > 6 parameters |
| `MagicNumber` | Raw numbers in code (use named constants) |
| `UnusedPrivateMember` | Dead code — private properties/functions never used |
| `ForbiddenComment` | `TODO`, `FIXME`, `STOPSHIP` in production code |
| `MaxLineLength` | Lines > 120 characters |
| `NoBlankLineBeforeRbrace` | Formatting consistency |
| `ComposableNaming` | Compose functions must be PascalCase |
| `ComposableFunctionName` | Preview functions must start with `Preview` prefix |

### Detekt Violations to Never Suppress Without Justification

- `MagicNumber` — Always extract to a named constant.
- `LongParameterList` — Refactor to a parameter object.
- `CyclomaticComplexMethod` — Break into smaller private functions.
- `UnusedPrivateMember` — Delete it.

Legitimate suppression pattern (with mandatory reason):
```kotlin
@Suppress("MagicNumber") // SDK constant: Android API level minimum for feature X
val MIN_API_LEVEL = 26
```

---

## Gate 3: Android Lint

Config: `app/lint-baseline.xml` (baseline of accepted existing issues)

**Run commands:**
```bash
# Primary — used in CI
./gradlew lintDebug

# Generate lint report only
./gradlew lintDebug --continue

# Check lint on all variants
./gradlew lint
```

**Key lint checks that must pass:**

| Lint ID | What it catches |
|---|---|
| `MissingKeepAnnotation` | Missing @Keep on Reflection-accessed classes |
| `HardcodedText` | UI strings not in resources |
| `SetTextI18n` | String concatenation in `TextView.setText()` |
| `UnusedResources` | Dead resource files bloating the APK |
| `ContentDescription` | Missing accessibility labels |
| `TypographyDashes` | Using hyphen instead of em/en dash |
| `ObsoleteSdkInt` | `@RequiresApi` / `Build.VERSION.SDK_INT` checks for versions below `minSdk` |

**Lint violations that block PR:**
- Any `Error` severity lint issue not in the baseline.
- Any `MissingKeepAnnotation` in ProGuard-excluded classes.

---

## Gate 4: Security Review

Applies in all features; mandatory for authentication, payment, storage, and network code.

**Checklist:**
- [ ] No sensitive data logged (`Log.d`, `println`, Timber) — PINs, tokens, card numbers, account numbers.
- [ ] API tokens not stored in `SharedPreferences` unencrypted — use `EncryptedSharedPreferences`.
- [ ] Biometric auth uses `BiometricPrompt` only.
- [ ] SSL pinning is not disabled for development builds without a feature flag.
- [ ] No hardcoded API keys, secrets, or credentials in source files.
- [ ] `BuildConfig` secrets are injected via CI environment variables, not committed.
- [ ] ProGuard/R8 rules preserve classes that rely on reflection or serialization.
- [ ] Network responses with PII are not cached in plain text (check `OkHttp` cache config).
- [ ] Deep links validate input parameters before passing to the domain layer.

---

## Gate 5: Compose Quality

- [ ] Every `Screen` composable collects state via `collectAsStateWithLifecycle()` (not `collectAsState()`).
- [ ] Every `View` composable is stateless and has a `@PreviewLightDark` or `@Preview` annotation.
- [ ] `remember` is used for expensive computations inside composables.
- [ ] `derivedStateOf` is used when state is derived from multiple state sources.
- [ ] `LazyColumn`/`LazyRow` for any list — never `Column { items.forEach { ... } }` for dynamic lists.
- [ ] `contentDescription` is set on all meaningful `Icon`/`Image`/`AsyncImage`.
- [ ] No `GlobalScope` or `CoroutineScope(Dispatchers.Main)` inside composables — use `rememberCoroutineScope()`.
- [ ] No direct state mutation inside composable body — only through event callbacks.

---

## Gate 6: Build Verification

Always verify the build compiles cleanly before pushing.

```bash
# Debug build (fastest — use for local verification)
./gradlew assembleDebug

# Release build (use before creating a PR to main/release)
./gradlew assembleRelease

# Compile only, no APK (fast feedback while iterating)
./gradlew compileDebugKotlin

# Dependency/task verification without building artifacts
./gradlew assembleDebug --dry-run
```

> Multi-target/KMP projects also build per-target (e.g. `./gradlew :composeApp:assembleDebug`
> for the Android target, `./gradlew build` for all targets). That's out of scope here.

---

## CI Quality Gate (CI-agnostic)

Run the same gates on every PR, regardless of CI provider (GitHub Actions, GitLab CI,
Codemagic, Bitrise, Jenkins). A single command that fails fast:

```bash
./gradlew --no-configuration-cache \
  lintDebug \
  testDebugUnitTest \
  :<module>:testDebugUnitTest \
  createDebugUnitTestCoverageReport \
  :<module>:createDebugUnitTestCoverageReport
```

**Artifacts to publish from CI:**
- `app/build/reports/lint-results-debug.html`
- `**/build/reports/coverage/test/debug/index.html` (per-module coverage)
- `**/build/test-results/**/*.xml` (JUnit results for the CI test reporter)

**Merge rule:** a PR cannot merge if any gate command exits non-zero.

---

## Quick Reference: Common Violations and Fixes

| Violation | Fix |
|---|---|
| `ComplexCondition` with 5+ booleans | Extract to a named `val` or function |
| `MagicNumber` `if (status == 3)` | `private const val STATUS_ACTIVE = 3` |
| Hardcoded string in Compose `Text("Hello")` | `stringResource(R.string.hello)` |
| `LongParameterList` (7+ params) | Introduce a `data class Params(...)` |
| DIP violation: `val repo = UserRepositoryImpl(...)` | Inject via Hilt/Koin |
| SRP violation: ViewModel making API call directly | Extract to UseCase |
| Missing `contentDescription` on icon | add `stringResource(...)` |
| Log with sensitive data | Remove log or redact: `"token=${token.take(4)}..."` |
