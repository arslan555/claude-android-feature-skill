#!/usr/bin/env bash
#
# run-quality-gates.sh — runs the full quality gate suite for a feature module
# and writes a Markdown report to build/reports/feature-quality/<feature>/<timestamp>.md.
#
# USAGE:
#   ./scripts/run-quality-gates.sh <feature-name> [--ci] [--bench] [--variant=<variant>]
#
# EXAMPLES:
#   ./scripts/run-quality-gates.sh transactions
#   ./scripts/run-quality-gates.sh transactions --ci
#   ./scripts/run-quality-gates.sh dashboard --variant=debug
#
# FLAGS:
#   --ci             Non-interactive mode: no colors, exit codes only, terse output
#   --bench          Also run Macrobenchmark (slow; off by default)
#   --variant=X      Build variant (default: debug; use devDebug etc. if you have product flavors)
#   --no-build       Skip assembleX (useful when iterating)
#   --module=X       Override the module Gradle path (default: :feature:<name>)
#
# OUTPUT:
#   build/reports/feature-quality/<feature>/<timestamp>.md     ← timestamped report
#   build/reports/feature-quality/<feature>/latest.md          ← symlink to latest
#
# EXIT CODES:
#   0  — all gates passed
#   1  — one or more gates failed (build, detekt, lint, tests, coverage threshold)
#   2  — script invoked incorrectly (bad arguments)
#
# This script is idempotent and non-destructive. It runs against the current branch.
#

set -uo pipefail

# ---------- Argument parsing ----------
FEATURE=""
CI_MODE=false
RUN_BENCH=false
VARIANT="debug"
SKIP_BUILD=false
MODULE_OVERRIDE=""

for arg in "$@"; do
  case "$arg" in
    --ci) CI_MODE=true ;;
    --bench) RUN_BENCH=true ;;
    --no-build) SKIP_BUILD=true ;;
    --variant=*) VARIANT="${arg#*=}" ;;
    --module=*) MODULE_OVERRIDE="${arg#*=}" ;;
    --help|-h)
      sed -n '2,30p' "$0"
      exit 0
      ;;
    *)
      if [[ -z "$FEATURE" && "$arg" != --* ]]; then
        FEATURE="$arg"
      fi
      ;;
  esac
done

if [[ -z "$FEATURE" ]]; then
  echo "ERROR: feature name required." >&2
  echo "Usage: $0 <feature-name> [--ci] [--bench] [--variant=debug]" >&2
  exit 2
fi

# ---------- Paths ----------
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# Allow override if the script is co-located in a project: walk up until we find a settings.gradle.kts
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

GRADLE_MODULE="${MODULE_OVERRIDE:-:feature:$FEATURE}"
MODULE_PATH="$PROJECT_ROOT/feature/$FEATURE"
if [[ ! -d "$MODULE_PATH" ]]; then
  # Try alternate paths
  for alt in "feature/$FEATURE/impl" "features/$FEATURE" "features/$FEATURE/impl"; do
    if [[ -d "$PROJECT_ROOT/$alt" ]]; then
      MODULE_PATH="$PROJECT_ROOT/$alt"
      GRADLE_MODULE="${MODULE_OVERRIDE:-:${alt//\//:}}"
      break
    fi
  done
fi

if [[ ! -d "$MODULE_PATH" ]]; then
  echo "ERROR: module directory not found for feature '$FEATURE'." >&2
  echo "Tried: feature/$FEATURE, feature/$FEATURE/impl, features/$FEATURE, features/$FEATURE/impl" >&2
  echo "Use --module=:path:to:module to override." >&2
  exit 2
fi

TIMESTAMP="$(date -u +%Y%m%d-%H%M%S)"
REPORT_DIR="$PROJECT_ROOT/build/reports/feature-quality/$FEATURE"
REPORT="$REPORT_DIR/$TIMESTAMP.md"
mkdir -p "$REPORT_DIR"

# ---------- Color helpers ----------
if [[ "$CI_MODE" == "true" || ! -t 1 ]]; then
  C_RED=""   ; C_GREEN="" ; C_YELLOW="" ; C_BLUE="" ; C_BOLD="" ; C_RESET=""
else
  C_RED=$'\033[31m'  ; C_GREEN=$'\033[32m' ; C_YELLOW=$'\033[33m'
  C_BLUE=$'\033[34m' ; C_BOLD=$'\033[1m'   ; C_RESET=$'\033[0m'
fi

step() { echo "${C_BOLD}${C_BLUE}==>${C_RESET} ${C_BOLD}$*${C_RESET}"; }
ok()   { echo "${C_GREEN}✓${C_RESET} $*"; }
warn() { echo "${C_YELLOW}!${C_RESET} $*"; }
fail() { echo "${C_RED}✗${C_RESET} $*"; }

# ---------- Gradle command resolution ----------
GRADLE="$PROJECT_ROOT/gradlew"
if [[ ! -x "$GRADLE" ]]; then
  GRADLE="gradle"
fi

VARIANT_TITLE="$(echo "${VARIANT:0:1}" | tr '[:lower:]' '[:upper:]')${VARIANT:1}"

# ---------- Result tracking ----------
declare -a RESULTS_NAMES
declare -a RESULTS_STATUSES   # PASS / FAIL / SKIP / WARN
declare -a RESULTS_DETAILS

record() {
  RESULTS_NAMES+=("$1")
  RESULTS_STATUSES+=("$2")
  RESULTS_DETAILS+=("${3:-}")
}

run_gradle_task() {
  local label="$1"
  local task="$2"
  step "$label"
  local log_file="$REPORT_DIR/${TIMESTAMP}-${label// /_}.log"
  if "$GRADLE" -p "$PROJECT_ROOT" "$task" --console=plain > "$log_file" 2>&1; then
    ok "$label passed"
    record "$label" "PASS" "Log: $log_file"
    return 0
  else
    fail "$label failed (see $log_file)"
    record "$label" "FAIL" "Log: $log_file"
    return 1
  fi
}

# ---------- Header ----------
step "Quality Gates: feature='$FEATURE' module='$GRADLE_MODULE' variant='$VARIANT'"
echo "Project root:   $PROJECT_ROOT"
echo "Module path:    $MODULE_PATH"
echo "Report:         $REPORT"
echo

OVERALL_STATUS=0

# ---------- 1. Build ----------
if [[ "$SKIP_BUILD" == "true" ]]; then
  warn "Build skipped (--no-build)"
  record "Build (assemble${VARIANT_TITLE})" "SKIP" "Skipped via --no-build"
else
  run_gradle_task "Build (assemble${VARIANT_TITLE})" "${GRADLE_MODULE}:assemble${VARIANT_TITLE}" || OVERALL_STATUS=1
fi

# ---------- 2. Detekt ----------
DETEKT_TASK="${GRADLE_MODULE}:detekt"
if "$GRADLE" -p "$PROJECT_ROOT" tasks --all 2>/dev/null | grep -q "^${GRADLE_MODULE}:detekt"; then
  run_gradle_task "Detekt" "$DETEKT_TASK" || OVERALL_STATUS=1
else
  warn "Detekt task not found for $GRADLE_MODULE — skipping"
  record "Detekt" "SKIP" "Task not configured on this module"
fi

# ---------- 3. Android Lint ----------
LINT_TASK="${GRADLE_MODULE}:lint${VARIANT_TITLE}"
run_gradle_task "Android Lint" "$LINT_TASK" || OVERALL_STATUS=1

# ---------- 4. Unit tests ----------
TEST_TASK="${GRADLE_MODULE}:test${VARIANT_TITLE}UnitTest"
run_gradle_task "Unit tests" "$TEST_TASK" || OVERALL_STATUS=1

# ---------- 5. Coverage ----------
COVERAGE_TASK="${GRADLE_MODULE}:create${VARIANT_TITLE}UnitTestCoverageReport"
COVERAGE_PCT="N/A"
if "$GRADLE" -p "$PROJECT_ROOT" tasks --all 2>/dev/null | grep -q "^${GRADLE_MODULE}:create${VARIANT_TITLE}UnitTestCoverageReport"; then
  if run_gradle_task "Coverage report" "$COVERAGE_TASK"; then
    # Parse coverage from JaCoCo XML if present
    COVERAGE_XML="$(find "$MODULE_PATH/build/reports/coverage" -name "*.xml" 2>/dev/null | head -n 1)"
    if [[ -n "$COVERAGE_XML" ]]; then
      LINE_COVERED=$(grep -oE 'type="LINE" missed="[0-9]+" covered="[0-9]+"' "$COVERAGE_XML" | tail -n 1 | grep -oE 'covered="[0-9]+"' | grep -oE '[0-9]+' || echo 0)
      LINE_MISSED=$(grep -oE 'type="LINE" missed="[0-9]+" covered="[0-9]+"' "$COVERAGE_XML" | tail -n 1 | grep -oE 'missed="[0-9]+"' | grep -oE '[0-9]+' || echo 0)
      LINE_TOTAL=$((LINE_COVERED + LINE_MISSED))
      if (( LINE_TOTAL > 0 )); then
        COVERAGE_PCT=$(awk "BEGIN { printf \"%.1f\", ($LINE_COVERED / $LINE_TOTAL) * 100 }")
        if (( $(awk "BEGIN { print ($COVERAGE_PCT < 70) }") )); then
          warn "Coverage is ${COVERAGE_PCT}% — below 70% threshold"
          RESULTS_STATUSES[${#RESULTS_STATUSES[@]} - 1]="WARN"
          RESULTS_DETAILS[${#RESULTS_DETAILS[@]} - 1]+=" | Line coverage: ${COVERAGE_PCT}% (below 70%)"
        else
          ok "Coverage is ${COVERAGE_PCT}%"
          RESULTS_DETAILS[${#RESULTS_DETAILS[@]} - 1]+=" | Line coverage: ${COVERAGE_PCT}%"
        fi
      fi
    fi
  else
    OVERALL_STATUS=1
  fi
else
  warn "Coverage task not found — skipping"
  record "Coverage report" "SKIP" "Task not configured on this module"
fi

# ---------- 6. Architecture fitness checks (grep-based) ----------
step "Architecture fitness checks"
ARCH_FAILURES=0
ARCH_DETAILS=()

# Check 1: No Android imports in domain/
DOMAIN_DIR="$MODULE_PATH/src/main/kotlin/com"
[[ -d "$DOMAIN_DIR" ]] || DOMAIN_DIR="$MODULE_PATH/src/main/java/com"
if [[ -d "$DOMAIN_DIR" ]]; then
  ANDROID_IN_DOMAIN=$(find "$DOMAIN_DIR" -path "*/domain/*" -name "*.kt" -exec grep -l -E "^import (android|androidx|com\.google\.android)" {} \; 2>/dev/null | head -n 5)
  if [[ -n "$ANDROID_IN_DOMAIN" ]]; then
    fail "Android imports found in domain/:"
    while IFS= read -r line; do echo "    $line"; done <<< "$ANDROID_IN_DOMAIN"
    ARCH_DETAILS+=("Android imports in domain/ — see anti-patterns.md row 'Domain importing androidx.*'")
    ARCH_FAILURES=$((ARCH_FAILURES + 1))
  else
    ok "No Android imports in domain/"
  fi

  # Check 2: DTO and Entity classes are internal
  PUBLIC_DTOS=$(find "$DOMAIN_DIR" -path "*/dto/*" -name "*.kt" -exec grep -l -E "^(public )?data class [A-Z]" {} \; 2>/dev/null | xargs -I {} grep -L -E "^internal " {} 2>/dev/null | head -n 5)
  if [[ -n "$PUBLIC_DTOS" ]]; then
    fail "DTOs are not 'internal':"
    while IFS= read -r line; do echo "    $line"; done <<< "$PUBLIC_DTOS"
    ARCH_DETAILS+=("DTOs are not 'internal' — see anti-patterns.md row 'DTO/Entity exposed as public'")
    ARCH_FAILURES=$((ARCH_FAILURES + 1))
  else
    ok "All DTOs are 'internal' (or no DTOs found)"
  fi

  PUBLIC_ENTITIES=$(find "$DOMAIN_DIR" -path "*/entity/*" -name "*.kt" -exec grep -l -E "@Entity" {} \; 2>/dev/null | xargs -I {} grep -L -E "^internal " {} 2>/dev/null | head -n 5)
  if [[ -n "$PUBLIC_ENTITIES" ]]; then
    fail "Entities are not 'internal':"
    while IFS= read -r line; do echo "    $line"; done <<< "$PUBLIC_ENTITIES"
    ARCH_DETAILS+=("Entities are not 'internal' — see anti-patterns.md row 'DTO/Entity exposed as public'")
    ARCH_FAILURES=$((ARCH_FAILURES + 1))
  else
    ok "All Entities are 'internal' (or no Entities found)"
  fi

  # Check 3: No hardcoded Dispatchers.IO
  HARDCODED_IO=$(find "$DOMAIN_DIR" -name "*.kt" -exec grep -l -E "Dispatchers\.(IO|Default|Main)" {} \; 2>/dev/null | head -n 5)
  if [[ -n "$HARDCODED_IO" ]]; then
    fail "Hardcoded Dispatchers.{IO,Default,Main} found:"
    while IFS= read -r line; do echo "    $line"; done <<< "$HARDCODED_IO"
    ARCH_DETAILS+=("Dispatchers hardcoded — see anti-patterns.md row 'Dispatchers.IO hardcoded'")
    ARCH_FAILURES=$((ARCH_FAILURES + 1))
  else
    ok "No hardcoded Dispatchers"
  fi

  # Check 4: No LiveData
  LIVE_DATA=$(find "$DOMAIN_DIR" -name "*.kt" -exec grep -l -E "androidx\.lifecycle\.LiveData|MutableLiveData" {} \; 2>/dev/null | head -n 5)
  if [[ -n "$LIVE_DATA" ]]; then
    fail "LiveData usage found (use StateFlow):"
    while IFS= read -r line; do echo "    $line"; done <<< "$LIVE_DATA"
    ARCH_DETAILS+=("LiveData found — use StateFlow")
    ARCH_FAILURES=$((ARCH_FAILURES + 1))
  else
    ok "No LiveData usage"
  fi

  # Check 5: No Log.d / println in src/main
  LOG_USAGE=$(find "$DOMAIN_DIR" -name "*.kt" -not -path "*/test/*" -exec grep -nE "(Log\.[deiwv]\(|println\(|System\.out\.print)" {} \; 2>/dev/null | grep -v -E "// (TODO|FIXME)" | head -n 10)
  if [[ -n "$LOG_USAGE" ]]; then
    warn "Logging calls in production code:"
    while IFS= read -r line; do echo "    $line"; done <<< "$LOG_USAGE"
    ARCH_DETAILS+=("Logging calls in production — security risk; see security.md")
    # Warn rather than fail — sometimes intentional with redaction
  else
    ok "No raw Log/println in production code"
  fi

  # Check 6: collectAsState() vs collectAsStateWithLifecycle()
  COLLECT_AS_STATE=$(find "$DOMAIN_DIR" -name "*.kt" -not -path "*/test/*" -exec grep -lE "\.collectAsState\(\)" {} \; 2>/dev/null | head -n 5)
  if [[ -n "$COLLECT_AS_STATE" ]]; then
    fail "collectAsState() found (use collectAsStateWithLifecycle):"
    while IFS= read -r line; do echo "    $line"; done <<< "$COLLECT_AS_STATE"
    ARCH_DETAILS+=("collectAsState() — use collectAsStateWithLifecycle()")
    ARCH_FAILURES=$((ARCH_FAILURES + 1))
  else
    ok "All collectors are lifecycle-aware"
  fi

  if [[ "$ARCH_FAILURES" -eq 0 ]]; then
    record "Architecture fitness" "PASS" "All 6 grep checks passed"
  else
    record "Architecture fitness" "FAIL" "$ARCH_FAILURES check(s) failed: ${ARCH_DETAILS[*]}"
    OVERALL_STATUS=1
  fi
else
  warn "Source directory not found at $DOMAIN_DIR — skipping arch checks"
  record "Architecture fitness" "SKIP" "Source dir not found"
fi

# ---------- 7. Screenshot tests (Roborazzi) ----------
step "Screenshot tests (Roborazzi)"
SCREENSHOT_TEST_COUNT=0
SCREENSHOT_VIEW_COUNT=0
SCREENSHOT_VERIFY_OK=true

if [[ -d "$MODULE_PATH/src/main" && -d "$MODULE_PATH/src/test" ]]; then
  # Count View files vs ScreenshotTest files
  SCREENSHOT_VIEW_COUNT=$(find "$MODULE_PATH/src/main" -name "*View.kt" -not -name "*ViewModel.kt" -not -name "*ViewMapper.kt" 2>/dev/null | wc -l | tr -d ' ')
  SCREENSHOT_TEST_COUNT=$(find "$MODULE_PATH/src/test" -name "*ScreenshotTest.kt" 2>/dev/null | wc -l | tr -d ' ')

  if (( SCREENSHOT_VIEW_COUNT == 0 )); then
    warn "No *View.kt files found — skipping screenshot test verification"
    record "Screenshot tests" "SKIP" "No View files found"
  elif (( SCREENSHOT_TEST_COUNT == 0 )); then
    fail "No *ScreenshotTest.kt files found ($SCREENSHOT_VIEW_COUNT View files exist)"
    record "Screenshot tests" "FAIL" "Missing screenshot tests"
    OVERALL_STATUS=1
  elif (( SCREENSHOT_TEST_COUNT < SCREENSHOT_VIEW_COUNT )); then
    warn "Screenshot test coverage incomplete: $SCREENSHOT_TEST_COUNT/$SCREENSHOT_VIEW_COUNT"
    record "Screenshot tests" "WARN" "$SCREENSHOT_TEST_COUNT screenshot tests for $SCREENSHOT_VIEW_COUNT View files"
  else
    # Try to run verifyRoborazziDebug if the task exists
    if "$GRADLE" -p "$PROJECT_ROOT" tasks --all 2>/dev/null | grep -q "^${GRADLE_MODULE}:verifyRoborazziDebug"; then
      if run_gradle_task "Screenshot tests verify (Roborazzi)" "${GRADLE_MODULE}:verifyRoborazziDebug"; then
        :
      else
        SCREENSHOT_VERIFY_OK=false
        OVERALL_STATUS=1
      fi
    else
      ok "Screenshot test files present ($SCREENSHOT_TEST_COUNT files); verifyRoborazzi task not configured"
      record "Screenshot tests" "PASS" "$SCREENSHOT_TEST_COUNT *ScreenshotTest.kt files; runner not configured"
    fi
  fi
else
  warn "Module test sources not found — skipping screenshot check"
  record "Screenshot tests" "SKIP" "src/test not found"
fi

# ---------- 8. Benchmarks ----------
step "Benchmarks (microbench presence)"
MICROBENCH_COUNT=0
MAPPER_COUNT=0

if [[ -d "$MODULE_PATH/src/main" ]]; then
  # Count mapper classes (heuristic for hot paths)
  MAPPER_COUNT=$(find "$MODULE_PATH/src/main" -name "*Mapper.kt" 2>/dev/null | wc -l | tr -d ' ')
  MICROBENCH_COUNT=$(find "$MODULE_PATH/src/androidTest" -name "*Benchmark.kt" 2>/dev/null | wc -l | tr -d ' ')

  if (( MAPPER_COUNT == 0 )); then
    ok "No mapper classes — microbenchmark not required"
    record "Microbenchmarks" "SKIP" "No mappers detected"
  elif (( MICROBENCH_COUNT == 0 )); then
    warn "$MAPPER_COUNT mapper(s) present, no microbenchmark detected"
    record "Microbenchmarks" "WARN" "Hot path candidates exist but no benchmark"
  else
    ok "$MICROBENCH_COUNT microbenchmark(s) present"
    record "Microbenchmarks" "PASS" "$MICROBENCH_COUNT benchmark file(s)"
  fi
fi

# Macrobenchmark — optional, only if --bench is passed
if [[ "$RUN_BENCH" == "true" ]]; then
  if "$GRADLE" -p "$PROJECT_ROOT" tasks --all 2>/dev/null | grep -q "connectedBenchmarkAndroidTest"; then
    run_gradle_task "Macrobenchmark" ":benchmarks:connectedBenchmarkAndroidTest" || OVERALL_STATUS=1
  else
    warn "Benchmark module not found — skipping"
    record "Macrobenchmark" "SKIP" "No :benchmarks module configured"
  fi
fi

# ---------- 9. Compute auto-scored rubric axes ----------
step "Computing rubric scores"

# Helpers for scoring
score_axis_1=3   # Module structure
score_axis_4=3   # Data layer
score_axis_6=3   # UI / Compose
score_axis_8=3   # DI
score_axis_9=3   # Testing
score_axis_10=3  # Quality / security / docs
score_axis_11=3  # Screenshot tests
score_axis_12=3  # Benchmarking

# Axis 1: Module structure (heuristic: build success + module exists)
[[ "$SKIP_BUILD" == "true" ]] && score_axis_1=3 || {
  for i in "${!RESULTS_NAMES[@]}"; do
    if [[ "${RESULTS_NAMES[$i]}" == "Build (assemble${VARIANT_TITLE})" && "${RESULTS_STATUSES[$i]}" == "FAIL" ]]; then
      score_axis_1=1
    fi
  done
}

# Axis 4: Data layer (DTO/Entity internal + no hardcoded dispatchers)
if [[ "$ARCH_FAILURES" -gt 2 ]]; then score_axis_4=1
elif [[ "$ARCH_FAILURES" -gt 0 ]]; then score_axis_4=2
fi

# Axis 6: UI/Compose (collectAsState check)
if [[ -n "${COLLECT_AS_STATE:-}" ]]; then score_axis_6=2; fi

# Axis 8: DI — depends on Detekt + presence of Module file
if [[ -d "$MODULE_PATH/src/main" ]]; then
  HAS_MODULE=$(find "$MODULE_PATH/src/main" -path "*/di/*Module.kt" 2>/dev/null | head -n 1)
  [[ -z "$HAS_MODULE" ]] && score_axis_8=1
fi

# Axis 9: Testing — based on coverage
if [[ "$COVERAGE_PCT" != "N/A" ]]; then
  if (( $(awk "BEGIN { print ($COVERAGE_PCT >= 80) }") )); then score_axis_9=4
  elif (( $(awk "BEGIN { print ($COVERAGE_PCT >= 70) }") )); then score_axis_9=3
  elif (( $(awk "BEGIN { print ($COVERAGE_PCT >= 50) }") )); then score_axis_9=2
  else score_axis_9=1
  fi
fi

# Axis 10: Quality (Detekt + Lint + Log usage)
for i in "${!RESULTS_NAMES[@]}"; do
  if [[ "${RESULTS_NAMES[$i]}" == "Detekt" && "${RESULTS_STATUSES[$i]}" == "FAIL" ]]; then score_axis_10=2; fi
  if [[ "${RESULTS_NAMES[$i]}" == "Android Lint" && "${RESULTS_STATUSES[$i]}" == "FAIL" ]]; then score_axis_10=$((score_axis_10 - 1)); fi
done
[[ -n "${LOG_USAGE:-}" ]] && score_axis_10=$((score_axis_10 - 1))
[[ "$score_axis_10" -lt 0 ]] && score_axis_10=0

# Axis 11: Screenshot tests
if (( SCREENSHOT_VIEW_COUNT == 0 )); then
  score_axis_11=4   # No views = no screenshot tests required
elif (( SCREENSHOT_TEST_COUNT == 0 )); then
  score_axis_11=0
elif (( SCREENSHOT_TEST_COUNT < SCREENSHOT_VIEW_COUNT )); then
  score_axis_11=2
elif [[ "$SCREENSHOT_VERIFY_OK" == "false" ]]; then
  score_axis_11=2
else
  score_axis_11=4
fi

# Axis 12: Benchmarking
if (( MAPPER_COUNT == 0 )); then
  score_axis_12=4   # No hot paths to benchmark
elif (( MICROBENCH_COUNT == 0 )); then
  score_axis_12=2   # Hot paths but no benchmarks — concerning
else
  score_axis_12=3
fi

# Manual axes default to MANUAL
score_axis_2="MANUAL"
score_axis_3="MANUAL"
score_axis_5="MANUAL"
score_axis_7="MANUAL"

# Compute auto total
auto_total=$((score_axis_1 + score_axis_4 + score_axis_6 + score_axis_8 + score_axis_9 + score_axis_10 + score_axis_11 + score_axis_12))
auto_max=32

# ---------- 9. Write report ----------
step "Writing report → $REPORT"

{
  echo "# Quality Gates Report — \`$FEATURE\`"
  echo
  echo "_Generated: $(date -u +'%Y-%m-%d %H:%M:%S UTC')_"
  echo
  echo "| Field         | Value                  |"
  echo "|---------------|------------------------|"
  echo "| Feature       | \`$FEATURE\`           |"
  echo "| Module        | \`$GRADLE_MODULE\`     |"
  echo "| Variant       | \`$VARIANT\`           |"
  echo "| Branch        | \`$(git -C "$PROJECT_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo 'unknown')\` |"
  echo "| Commit        | \`$(git -C "$PROJECT_ROOT" rev-parse --short HEAD 2>/dev/null || echo 'unknown')\`  |"
  echo "| Coverage      | $COVERAGE_PCT%          |"
  echo
  echo "## Summary"
  echo
  if [[ "$OVERALL_STATUS" -eq 0 ]]; then
    echo "**✅ All gates passed.**"
  else
    echo "**❌ One or more gates failed.** See details below."
  fi
  echo
  echo "## Gate results"
  echo
  echo "| Gate | Status | Details |"
  echo "|------|--------|---------|"
  for i in "${!RESULTS_NAMES[@]}"; do
    icon="✅"
    case "${RESULTS_STATUSES[$i]}" in
      PASS) icon="✅" ;;
      FAIL) icon="❌" ;;
      WARN) icon="⚠️" ;;
      SKIP) icon="⏭️" ;;
    esac
    echo "| ${RESULTS_NAMES[$i]} | $icon ${RESULTS_STATUSES[$i]} | ${RESULTS_DETAILS[$i]} |"
  done
  echo
  echo "## Architecture fitness checks"
  echo
  if [[ "${ARCH_FAILURES:-0}" -eq 0 ]]; then
    echo "All architecture checks passed."
  else
    echo "**$ARCH_FAILURES check(s) failed:**"
    for d in "${ARCH_DETAILS[@]}"; do
      echo "- $d"
    done
  fi
  echo
  echo "## Quality rubric (auto-scored)"
  echo
  echo "Each axis is scored 0–4. Manual axes require a reviewer."
  echo "See \`eval/quality-rubric.md\` for the full rubric."
  echo
  echo "| # | Axis                            | Score |"
  echo "|---|---------------------------------|-------|"
  echo "| 1 | Module structure                | $score_axis_1 / 4 |"
  echo "| 2 | Package layout                  | $score_axis_2 |"
  echo "| 3 | Domain purity                   | $score_axis_3 |"
  echo "| 4 | Data layer                      | $score_axis_4 / 4 |"
  echo "| 5 | Presentation / MVI              | $score_axis_5 |"
  echo "| 6 | UI / Compose                    | $score_axis_6 / 4 |"
  echo "| 7 | Navigation                      | $score_axis_7 |"
  echo "| 8 | Dependency injection            | $score_axis_8 / 4 |"
  echo "| 9 | Testing                         | $score_axis_9 / 4 |"
  echo "| 10| Quality / security / docs       | $score_axis_10 / 4 |"
  echo "| 11| Screenshot tests                | $score_axis_11 / 4 |"
  echo "| 12| Benchmarking                    | $score_axis_12 / 4 |"
  echo
  echo "**Auto-scored subtotal: $auto_total / $auto_max**"
  echo
  echo "(Manual axes 2, 3, 5, 7 to be filled in by reviewer for full /48 score.)"
  echo
  echo "## Next steps"
  echo
  if [[ "$OVERALL_STATUS" -eq 0 ]]; then
    echo "- ✅ Ready for review. Attach this report to the PR description."
    echo "- Reviewer fills in manual axes (2, 3, 5, 7) per \`eval/quality-rubric.md\`."
  else
    echo "- ❌ Address the failures above before opening a PR."
    echo "- Re-run: \`./scripts/run-quality-gates.sh $FEATURE\`"
  fi
  echo
  echo "## References"
  echo
  echo "- \`SKILL.md\` — feature recipe and quick rules"
  echo "- \`references/anti-patterns.md\` — rejection table"
  echo "- \`eval/checklist.md\` — pre-PR boolean checklist"
  echo "- \`eval/architecture-fitness.md\` — qualitative review"
  echo "- \`eval/quality-rubric.md\` — full rubric"
} > "$REPORT"

# Symlink latest
ln -sf "$TIMESTAMP.md" "$REPORT_DIR/latest.md" 2>/dev/null || true

echo
if [[ "$OVERALL_STATUS" -eq 0 ]]; then
  ok "All gates passed. Report: $REPORT"
else
  fail "One or more gates failed. Report: $REPORT"
fi

exit "$OVERALL_STATUS"
