#!/usr/bin/env bash
#
# scaffold-feature.sh — generates the empty file skeleton for a new feature.
#
# USAGE:
#   ./scripts/scaffold-feature.sh <feature-name> <Noun> [--org=<org>] [--dry-run]
#
# EXAMPLES:
#   ./scripts/scaffold-feature.sh transactions Transaction --org=acme
#   ./scripts/scaffold-feature.sh dashboard Dashboard --org=example --dry-run
#
# ARGUMENTS:
#   <feature-name>   Lowercase package suffix and folder name (e.g. transactions)
#   <Noun>           PascalCase domain noun (e.g. Transaction). Used in class names.
#
# FLAGS:
#   --org=<org>      Org name for the package root (default: example). Becomes com.<org>.feature.<name>
#   --dry-run        Print actions without writing files
#   --feature=<F>    PascalCase feature name override (default: derived from <feature-name>)
#
# This script:
#   1. Creates the feature module folder structure under feature/<name>/.
#   2. Copies templates from templates/ into the appropriate package paths.
#   3. Substitutes <org>, <feature>, <Feature>, <Noun>, <noun> placeholders.
#
# The generated files are starting points — they have TODO markers and example code that
# you must adapt to your domain. Run quality gates after filling them in.
#

set -euo pipefail

# ---------- Args ----------
FEATURE=""
NOUN=""
ORG="example"
DRY_RUN=false
FEATURE_PASCAL_OVERRIDE=""

for arg in "$@"; do
  case "$arg" in
    --org=*) ORG="${arg#*=}" ;;
    --dry-run) DRY_RUN=true ;;
    --feature=*) FEATURE_PASCAL_OVERRIDE="${arg#*=}" ;;
    --help|-h)
      sed -n '2,30p' "$0"
      exit 0
      ;;
    *)
      if [[ -z "$FEATURE" && "$arg" != --* ]]; then
        FEATURE="$arg"
      elif [[ -z "$NOUN" && "$arg" != --* ]]; then
        NOUN="$arg"
      fi
      ;;
  esac
done

if [[ -z "$FEATURE" || -z "$NOUN" ]]; then
  echo "ERROR: feature name and Noun required." >&2
  echo "Usage: $0 <feature-name> <Noun> [--org=<org>] [--dry-run]" >&2
  exit 2
fi

# ---------- Derived names ----------
# feature: lowercase, no dashes (e.g. "transactions")
# Feature: PascalCase (e.g. "Transactions")
# Noun:    PascalCase (e.g. "Transaction")
# noun:    lowercase (e.g. "transaction")

if [[ -n "$FEATURE_PASCAL_OVERRIDE" ]]; then
  FEATURE_PASCAL="$FEATURE_PASCAL_OVERRIDE"
else
  FEATURE_PASCAL="$(echo "${FEATURE:0:1}" | tr '[:lower:]' '[:upper:]')${FEATURE:1}"
fi

NOUN_LOWER="$(echo "$NOUN" | tr '[:upper:]' '[:lower:]')"

# ---------- Paths ----------
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
if [[ ! -f "$PROJECT_ROOT/settings.gradle.kts" && ! -f "$PROJECT_ROOT/settings.gradle" ]]; then
  candidate="$(pwd)"
  while [[ "$candidate" != "/" ]]; do
    if [[ -f "$candidate/settings.gradle.kts" || -f "$candidate/settings.gradle" ]]; then
      PROJECT_ROOT="$candidate"
      break
    fi
    candidate="$(dirname "$candidate")"
  done
fi

if [[ ! -f "$PROJECT_ROOT/settings.gradle.kts" && ! -f "$PROJECT_ROOT/settings.gradle" ]]; then
  echo "ERROR: could not locate Gradle project root from $(pwd)" >&2
  exit 2
fi

MODULE_PATH="$PROJECT_ROOT/feature/$FEATURE"
PACKAGE_PATH="com/$ORG/feature/$FEATURE"
SRC_PATH="$MODULE_PATH/src/main/kotlin/$PACKAGE_PATH"
TEMPLATES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../templates" && pwd)"

# ---------- Helpers ----------
say()   { echo "→ $*"; }
write() {
  local target="$1"
  local content="$2"
  if [[ "$DRY_RUN" == "true" ]]; then
    say "[dry-run] would write: $target"
  else
    mkdir -p "$(dirname "$target")"
    printf '%s\n' "$content" > "$target"
    say "wrote: $target"
  fi
}

substitute() {
  # stdin → stdout with placeholders replaced
  sed -e "s|<org>|$ORG|g" \
      -e "s|<feature>|$FEATURE|g" \
      -e "s|<Feature>|$FEATURE_PASCAL|g" \
      -e "s|<Noun>|$NOUN|g" \
      -e "s|<noun>|$NOUN_LOWER|g"
}

template_to() {
  local template="$1"
  local target="$2"
  if [[ ! -f "$TEMPLATES_DIR/$template" ]]; then
    echo "WARNING: template not found: $template" >&2
    return
  fi
  if [[ -f "$target" ]]; then
    say "skip (exists): $target"
    return
  fi
  if [[ "$DRY_RUN" == "true" ]]; then
    say "[dry-run] would generate: $target"
  else
    mkdir -p "$(dirname "$target")"
    substitute < "$TEMPLATES_DIR/$template" > "$target"
    say "generated: $target"
  fi
}

# ---------- Banner ----------
echo "Scaffolding feature '$FEATURE' with noun '$NOUN' under com.$ORG.feature.$FEATURE"
echo "Module path: $MODULE_PATH"
echo "Templates:   $TEMPLATES_DIR"
[[ "$DRY_RUN" == "true" ]] && echo "(dry run — no files will be written)"
echo

# ---------- Build.gradle.kts ----------
BUILD_GRADLE="$MODULE_PATH/build.gradle.kts"
if [[ ! -f "$BUILD_GRADLE" ]]; then
  build_content="$(cat <<EOF
plugins {
    // Replace these aliases with your project's convention plugin namespace, e.g.:
    // alias(libs.plugins.android.library)
    // alias(libs.plugins.kotlin.android)
    // alias(libs.plugins.kotlin.serialization)
    // alias(libs.plugins.androidx.room)
    // alias(libs.plugins.ksp)
    // alias(libs.plugins.hilt)
    // alias(libs.plugins.compose.compiler)
    // alias(libs.plugins.kover)
    // alias(libs.plugins.detekt)
    // alias(libs.plugins.roborazzi)
}

android {
    namespace = "com.$ORG.feature.$FEATURE"
    compileSdk = 34
    defaultConfig {
        minSdk = 24
        testInstrumentationRunner = "androidx.benchmark.junit4.AndroidBenchmarkRunner"
    }
    buildFeatures {
        compose = true
    }
    testOptions {
        unitTests {
            isIncludeAndroidResources = true   // required for Roborazzi
        }
    }
    // Microbenchmarks need release build for realistic numbers — uncomment to enable:
    // testBuildType = "release"
}

dependencies {
    // ─── Project deps ────────────────────────────────────────────────
    // implementation(projects.core.designsystem)
    // implementation(projects.core.ui)
    // implementation(projects.core.common)
    // implementation(projects.core.database)         // <Org>Database lives here

    // ─── Multiplatform-friendly libs (matches a KMP counterpart stack) ────
    // implementation(libs.kotlinx.coroutines.core)
    // implementation(libs.kotlinx.coroutines.android)
    // implementation(libs.kotlinx.serialization.json)
    // implementation(libs.kotlinx.datetime)
    // implementation(libs.benasher44.uuid)

    // ─── Ktor (CMP-ready HTTP client) ────────────────────────────────
    // implementation(libs.ktor.client.core)
    // implementation(libs.ktor.client.content.negotiation)
    // implementation(libs.ktor.client.logging)
    // implementation(libs.ktor.serialization.kotlinx.json)
    // implementation(libs.ktor.client.okhttp)

    // ─── Room (with KMP-ready setup) ─────────────────────────────────
    // implementation(libs.androidx.room.runtime)
    // ksp(libs.androidx.room.compiler)

    // ─── DI: Hilt ────────────────────────────────────────────────────
    // implementation(libs.hilt.android)
    // ksp(libs.hilt.compiler)

    // ─── Logging: Kermit (CMP-ready) ─────────────────────────────────
    // implementation(libs.kermit)

    // ─── Compose ─────────────────────────────────────────────────────
    // implementation(platform(libs.androidx.compose.bom))
    // implementation(libs.androidx.compose.runtime)
    // implementation(libs.androidx.compose.foundation)
    // implementation(libs.androidx.compose.material3)
    // implementation(libs.androidx.compose.ui.tooling.preview)
    // implementation(libs.androidx.lifecycle.viewmodel.compose)
    // implementation(libs.androidx.lifecycle.runtime.compose)
    // implementation(libs.androidx.hilt.navigation.compose)

    // ─── Tests (commonTest-equivalent with kotlin.test) ──────────────
    // testImplementation(libs.kotlin.test)
    // testImplementation(libs.kotlinx.coroutines.test)
    // testImplementation(libs.turbine)
    // testImplementation(libs.mockk)

    // ─── Roborazzi screenshot tests ──────────────────────────────────
    // testImplementation(libs.roborazzi.core)
    // testImplementation(libs.roborazzi.compose)
    // testImplementation(libs.roborazzi.junit.rule)
    // testImplementation(libs.robolectric)
    // testImplementation(libs.androidx.compose.ui.test.junit4)

    // ─── Microbenchmark (androidTest) ────────────────────────────────
    // androidTestImplementation(libs.androidx.benchmark.junit4)
    // androidTestImplementation(libs.androidx.test.ext.junit)
}

room {
    schemaDirectory("\$projectDir/schemas")
}
EOF
)"
  if [[ "$DRY_RUN" == "true" ]]; then
    say "[dry-run] would write: $BUILD_GRADLE"
  else
    write "$BUILD_GRADLE" "$build_content"
  fi
else
  say "skip (exists): $BUILD_GRADLE"
fi

# ---------- AndroidManifest.xml ----------
MANIFEST="$MODULE_PATH/src/main/AndroidManifest.xml"
if [[ ! -f "$MANIFEST" ]]; then
  manifest_content='<?xml version="1.0" encoding="utf-8"?>
<manifest />'
  write "$MANIFEST" "$manifest_content"
else
  say "skip (exists): $MANIFEST"
fi

# ---------- Generate templates ----------
template_to "domain/Model.kt.template"            "$SRC_PATH/domain/model/$NOUN.kt"
template_to "domain/Repository.kt.template"       "$SRC_PATH/domain/repository/${NOUN}Repository.kt"
template_to "domain/UseCase.kt.template"          "$SRC_PATH/domain/usecase/Get${NOUN}sUseCase.kt"

template_to "data/Dto.kt.template"                "$SRC_PATH/data/datasource/network/dto/Network${NOUN}.kt"
template_to "data/DtoMapper.kt.template"          "$SRC_PATH/data/datasource/network/dto/Network${NOUN}Mapper.kt"
template_to "data/Entity.kt.template"             "$SRC_PATH/data/datasource/local/entity/${NOUN}Entity.kt"
template_to "data/EntityMapper.kt.template"       "$SRC_PATH/data/datasource/local/entity/${NOUN}EntityMapper.kt"
template_to "data/Dao.kt.template"                "$SRC_PATH/data/datasource/local/${NOUN}Dao.kt"
template_to "data/RemoteDataSource.kt.template"   "$SRC_PATH/data/datasource/network/${NOUN}RemoteDataSource.kt"
template_to "data/LocalDataSource.kt.template"    "$SRC_PATH/data/datasource/local/${NOUN}LocalDataSource.kt"
template_to "data/OfflineFirstRepository.kt.template" "$SRC_PATH/data/repository/OfflineFirst${NOUN}Repository.kt"
template_to "data/HttpClientFactory.kt.template"  "$SRC_PATH/data/datasource/network/HttpClientFactory.kt"

template_to "presentation/UiState.kt.template"    "$SRC_PATH/presentation/state/${FEATURE_PASCAL}UiState.kt"
template_to "presentation/Intent.kt.template"     "$SRC_PATH/presentation/intent/${FEATURE_PASCAL}Intent.kt"
template_to "presentation/Event.kt.template"      "$SRC_PATH/presentation/event/${FEATURE_PASCAL}Event.kt"
template_to "presentation/ViewMapper.kt.template" "$SRC_PATH/presentation/viewmapper/${FEATURE_PASCAL}ViewMapper.kt"
template_to "presentation/ViewModel.kt.template"  "$SRC_PATH/presentation/viewmodel/${FEATURE_PASCAL}ViewModel.kt"

template_to "ui/Screen.kt.template"               "$SRC_PATH/presentation/screen/${FEATURE_PASCAL}Screen.kt"
template_to "ui/View.kt.template"                 "$SRC_PATH/presentation/screen/${FEATURE_PASCAL}View.kt"

template_to "navigation/Navigation.kt.template"   "$SRC_PATH/presentation/navigation/${FEATURE_PASCAL}Navigation.kt"

template_to "di/Module.kt.template"               "$SRC_PATH/di/${FEATURE_PASCAL}Module.kt"

# ---------- Screenshot tests (src/test/) ----------
TEST_PATH="$MODULE_PATH/src/test/kotlin/$PACKAGE_PATH"
template_to "test/ScreenshotTest.kt.template"     "$TEST_PATH/screenshot/${FEATURE_PASCAL}ViewScreenshotTest.kt"

# ---------- Microbenchmark (src/androidTest/) ----------
ANDROID_TEST_PATH="$MODULE_PATH/src/androidTest/kotlin/$PACKAGE_PATH"
template_to "benchmark/Microbenchmark.kt.template" "$ANDROID_TEST_PATH/benchmark/${FEATURE_PASCAL}ViewMapperBenchmark.kt"

# ---------- README ----------
README="$MODULE_PATH/README.md"
if [[ ! -f "$README" ]]; then
  readme_content="$(cat <<EOF
# :feature:$FEATURE

> $FEATURE_PASCAL feature module — TODO: describe purpose.

## Public API

- \`${FEATURE_PASCAL}Screen\` — entry composable
- \`${FEATURE_PASCAL}ListRoute\` / \`${FEATURE_PASCAL}DetailRoute\` — navigation
- \`NavController.navigateTo${FEATURE_PASCAL}()\` / \`navigateTo${FEATURE_PASCAL}Detail(id)\`

## Library stack (CMP-ready)

| Concern        | Library                              |
|----------------|--------------------------------------|
| HTTP client    | Ktor 3.x with OkHttp engine          |
| Storage        | Room 2.7+                            |
| Serialization  | kotlinx.serialization                |
| Time           | kotlinx.datetime                     |
| Logging        | Kermit                               |
| DI             | Hilt                                 |
| ViewModel      | androidx.lifecycle.viewmodel 2.8+    |
| UI             | Jetpack Compose + Material 3         |
| Tests          | kotlin.test + Turbine + runTest      |
| Coverage       | Kover                                |
| Screenshot     | Roborazzi (in androidUnitTest)       |
| Benchmark      | androidx.benchmark (in androidTest)  |

This stack matches a KMP counterpart stack, except DI (Hilt here, Koin there).
A future migration to KMP only swaps DI and adds expect/actual platform glue.

## Dependencies

TODO: list the \`:core:*\` modules and any cross-feature \`:api\` modules consumed.

## Architecture

Follows the project's android-feature skill:
- Presentation: MVI (UiState / Intent / Event / ViewMapper)
- Domain: pure Kotlin — models, repository interfaces, use cases
- Data: offline-first — \`OfflineFirst${NOUN}Repository\` (Ktor + Room)

## Quality

Run quality gates:

\`\`\`bash
./scripts/run-quality-gates.sh $FEATURE
\`\`\`

Reports written to \`build/reports/feature-quality/$FEATURE/\`.

## Testing

\`\`\`bash
# Unit + screenshot tests (fast, JVM)
./gradlew :feature:$FEATURE:testDebugUnitTest

# Verify screenshots match committed snapshots
./gradlew :feature:$FEATURE:verifyRoborazziDebug

# Re-record snapshots after intentional UI change
./gradlew :feature:$FEATURE:recordRoborazziDebug

# Microbenchmarks (release build, on device)
./gradlew :feature:$FEATURE:connectedReleaseAndroidTest
\`\`\`

Screenshot tests live in \`src/test/.../screenshot/\`. Microbenchmarks live in
\`src/androidTest/.../benchmark/\`. Macrobenchmarks live in the project's
\`:benchmarks/\` module.
EOF
)"
  write "$README" "$readme_content"
else
  say "skip (exists): $README"
fi

# ---------- Settings.gradle.kts reminder ----------
echo
say "Don't forget: add to settings.gradle.kts:"
echo "    include(\":feature:$FEATURE\")"
echo
say "Done. Next steps:"
echo "  1. Open the module's build.gradle.kts and apply your project's convention plugins."
echo "  2. Adapt the generated TODO markers in the templates."
echo "  3. Add dependencies to settings.gradle.kts and the parent app module."
echo "  4. Run: ./scripts/run-quality-gates.sh $FEATURE"
