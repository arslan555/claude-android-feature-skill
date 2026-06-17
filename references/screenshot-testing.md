# Screenshot testing (Android)

> Catch UI regressions before they ship. Every meaningful UiState gets a screenshot test.
> The goal is not perfect pixel matching — the goal is **a fast signal** when a layout,
> spacing, color, or typography change accidentally affects another screen.

## Tool: Roborazzi

We use **Roborazzi** (not Paparazzi) because:

- Runs on the JVM in `androidUnitTest` — no device, no emulator, no CI Android image.
- Plays well with **interactions and animations** via Compose's test harness.
- Robolectric backend — closer to real device rendering than pure-shadow alternatives.
- Same testing API as standard Compose UI tests; no separate DSL to learn.

(Paparazzi is also fine — pure JVM rendering, faster, but no interaction support and
diverges from real-device pixels more often. Pick one and don't mix.)

## What gets a screenshot test

For every Composable that represents a **state** the user sees:

- Each variant of `<Feature>UiState`: Loading, Empty, Success (multiple meaningful
  Success snapshots if the layout differs by content — tall list, single row, error
  inline).
- Light theme **and** dark theme. Both Roborazzi and Compose support `@PreviewLightDark`
  out of the box.
- Each significant breakpoint (compact, medium, expanded) if the screen has adaptive
  layout.
- RTL where text-flow matters (banking screens with mixed-direction content frequently
  break in RTL).

What does **not** get a screenshot test:

- Loading spinners that animate forever. Test the static frame, not the animation.
- Pure layout primitives (Box, Row) that get exercised by every test that uses them.
- One-off composables only used once — covered by their parent's screenshot.

## Where the tests live

```
src/test/kotlin/com/<org>/feature/<feature>/screenshot/
└── <Feature>ViewScreenshotTest.kt
```

Tests are in `src/test/`, not `src/androidTest/` — Roborazzi runs on the JVM via
Robolectric and uses the unit test source set.

## Test structure

Every test:
1. Sets up a `@Composable` under test inside `MaterialTheme` / your design-system theme.
2. Configures the device (`RuntimeEnvironment.setQualifiers("+night")` for dark mode,
   etc.).
3. Calls `captureRoboImage(filePath)` to write the snapshot.
4. The CI/local mode determines record vs verify (`-Pcom.github.takahirom.roborazzi.compare`,
   etc.).

## Template

See `templates/test/ScreenshotTest.kt.template`. It exercises every UiState variant for
a feature in light and dark mode and keeps to roughly 40 lines.

## Running

```bash
# Generate snapshots (first run, or after intentional UI change)
./gradlew :feature:<feature>:recordRoborazziDebug

# Verify against committed snapshots
./gradlew :feature:<feature>:verifyRoborazziDebug

# Compare with diff visualisation
./gradlew :feature:<feature>:compareRoborazziDebug
```

The quality-gates script runs `verify` by default and fails the gate if any screenshot
diverges. The PR author commits the new snapshots when the change is intentional.

## Storing snapshots

Snapshots are **committed to Git** in `src/test/snapshots/<package>/`. They are
binary PNGs, kept small by virtue of being device-density-independent at the test-runner
level.

A `.gitattributes` rule treats them as binary so Git handles them without LF/CRLF
mangling:

```
*.png binary
src/test/snapshots/** filter=lfs diff=lfs merge=lfs -text
```

If snapshots get large for a project (e.g., many wide screens), enable Git LFS for
the `snapshots/` directory.

## CI integration

CI runs `verifyRoborazziDebug`. On failure:

1. The CI job uploads `build/outputs/roborazzi/diff/` as an artifact.
2. The reviewer downloads, inspects, and either:
   - Asks the author to fix the actual UI regression, **or**
   - Asks the author to re-record (`./gradlew recordRoborazziDebug`) and commit the new snapshots.

## Avoiding flakiness

Screenshot tests can become noisy if not disciplined. Rules:

- **Pin a fixed device qualifier.** Use `RuntimeEnvironment.setQualifiers("w360dp-h640dp-xhdpi")`
  in `@Before` so all developers on all machines render identical pixels.
- **Pin the Compose preview theme.** Wrap every test in `MaterialTheme` (or your design
  system theme) with explicit color scheme — `lightColorScheme()` / `darkColorScheme()`,
  not `dynamicColorScheme()` which varies per device.
- **Disable animations.** Set `Animator.setDurationScale(0f)` if a screen has implicit
  animations.
- **Pin time and locale.** If the screen shows time-since text or formatted dates,
  inject a fake `Clock` and a pinned `Locale.US` for the test.
- **Pin random data.** If the screen renders content from a list, use a fake repository
  with deterministic data, not a `Random.nextInt()`.

## Anti-patterns

| Anti-pattern                                              | Fix                                                    |
|-----------------------------------------------------------|--------------------------------------------------------|
| Snapshot includes the system clock / "2 minutes ago"      | Inject a fake `Clock`, pin the rendered string         |
| Snapshot fails after a Compose lib bump because of 1 px   | Acceptable — re-record and review the diff             |
| Different snapshot per developer machine                  | Pin device qualifier + theme + locale in `@Before`     |
| Hundreds of snapshots per feature                         | Snapshot only meaningful states, not every Composable  |
| `assertThat(captured).isEqualTo(expected)` byte-equality  | Roborazzi handles the compare; let it write the diff   |
| Snapshots in `build/`                                     | Snapshots are committed source; live under `src/test/` |
| One snapshot test that covers 10 states with `if/else`    | One test per state — fail signals which state broke    |

## Quality-gate axis

The `run-quality-gates.sh` script verifies:

1. A `*ScreenshotTest.kt` exists for every `*View.kt` in the feature.
2. `verifyRoborazziDebug` runs clean (no diffs unless `--record` mode).
3. Snapshots are committed under `src/test/snapshots/`.

A feature with no screenshot tests scores 0 on the screenshot axis — see
`eval/quality-rubric.md`.
