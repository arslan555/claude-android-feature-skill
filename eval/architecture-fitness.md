# Architecture Fitness — Qualitative Review

> The boolean checklist catches obvious violations. This file's job is the harder
> question — *is this architecture sound for what the feature actually does?* Walk these
> questions before approving non-trivial changes.

The questions are open-ended. The right answer is rarely yes/no; it's "yes, because…" or
"no, but here's why we're OK with that". Capture the answer in the PR review.

---

## 1. Boundaries — does each layer keep its lane?

- Pick a random file in `domain/`. Open it. Are there any `androidx.*`, `com.google.*`, or
  `io.ktor.*`, `androidx.room.*` imports? **There must not be any.** If there are,
  something has leaked.
- Pick the repository implementation. Does it return any DTO or Entity types upward?
  Search for `Network` and `Entity` in the file's return types.
- Pick the ViewModel. Does it import anything from `data.datasource.*`? It should depend
  on use cases or repository **interfaces** only.
- Pick the View. Does it import anything from `data.*` or `domain.*`? The View should know
  about UI models in `presentation/state/` only.

A leak between layers means a refactor will break in unexpected places. Reject.

## 2. Dependency direction — does the arrow always point inward?

- Open `feature/<this>/build.gradle.kts`. List every project dependency.
- For each dependency, decide: is this `:core:*`, `:feature:<other>:api`, or `:feature:<other>:impl`?
  **`:impl` cross-feature dependencies are a red flag** — features depend on contracts, not
  implementations.
- Are there any circular dependencies? A → B → A means a redesign is required.

## 3. Single source of truth — what is the truth, and who owns it?

- For each piece of state the user sees, ask: *where does this live in storage?*
- If the answer is "Room", confirm:
  - The local DB is the source of truth, sync writes to it, the UI reads from it.
  - There is no second storage (DataStore, in-memory cache) holding the same data —
    that's two truths racing.
- If the answer is "remote" (no local cache), confirm the screen genuinely doesn't need
  offline support. A balance screen without offline cache is a bug; a stocks ticker without
  offline cache might be acceptable.

## 4. Reactivity — is the UI a pure function of state?

- Trace the path: user action → Intent → ViewModel state update → View renders.
- Are there any side channels? (A direct method call from View → DataSource is a side
  channel. A View component reading `SharedPreferences` directly is a side channel.)
- Does the screen survive process death? Trigger "Don't keep activities" in dev settings;
  rotate; navigate away and back. The state should restore from the source of truth, not be
  lost.
- Does rotation cause an unwanted refetch? `WhileSubscribed(5_000)` should ride through.

## 5. Error handling — is the user told the right thing?

- For each external interaction (network call, DB read, deep link parse), ask:
  - What happens if it fails? Is the user told?
  - Is the error retryable?
  - Does the rest of the screen still work? (Network failure shouldn't block reading the
    cached list.)
- Are errors *typed*? `Result<T>` with specific exception types beats a generic `Result<T,
  String>`.
- Crashlytics: would this error report enough to debug, without leaking user data?

## 6. Use case discipline — does each one earn its place?

- Open every use case in the feature. For each, ask:
  - Does it apply a business rule, or is it a pass-through to a single repository call?
  - If it's a pass-through, is the indirection paying for itself? (Reuse across 2+ VMs?
    Stable API for a consumer in another module?)
- Pass-through use cases are ceremony. Either give them substance (move validation into
  them) or delete them and inject the repository directly.

## 7. Sealed types — exhaustive and meaningful?

- Open the `UiState` for the screen.
- Are all variants meaningful, or is `Loading` paired with a redundant `isLoading: Boolean`
  inside `Success`? (One or the other, never both.)
- Is `Empty` a separate variant or a `Success(emptyList())`? **Empty should be its own
  variant** when the empty UI differs from the success UI.
- Open the `Intent`. Are the names from the user's perspective? (`PullToRefresh` good;
  `RefreshTriggered` ambiguous; `OnRefresh` system-perspective.)
- Open the `Event`. Is anything in here that should be in `UiState`? (Persisted UI
  properties belong in `UiState`; one-shot effects belong in `Event`.)

## 8. Compose stability — will the UI thrash on every recomposition?

- Run the Compose compiler reports (`-PenableComposeCompilerReports=true`).
- Open the feature's report. Find the `*-classes.txt`. How many classes are marked stable?
- For unstable classes used as Compose inputs (`@Composable fun X(model: UnstableThing)`),
  every parent recomposition will re-render them. Annotate `@Stable` / `@Immutable` or fix
  the underlying instability (e.g. a `List<>` instead of `ImmutableList<>`).
- For lists, every `items(...)` call should have a `key`. Without a key, reordering forces
  full recomposition.

## 9. Testability — could you write a failing test for each behavior?

- Pick three behaviors the feature is supposed to exhibit (e.g. "shows error on sync
  failure", "navigates on row tap", "validates currency on submit").
- For each, identify the test class, the test method, and what it asserts.
- If you can't find one, the feature is under-tested. Don't approve until tests catch the
  three.

## 10. Future change — could you add Y to this feature?

- Pick a plausible change you might be asked for in three months:
  - "Add a filter dropdown."
  - "Add a 'mark as reviewed' action."
  - "Show a different layout on tablets."
- For each, mentally walk through the change. Does it require touching every layer? (That
  might be fine — a new domain action genuinely does.) Does it require a refactor, or does
  it slot into the existing structure?
- If you anticipate a refactor for a likely change, the architecture isn't quite right
  *yet* — discuss with the author whether to anticipate now or accept the future cost.

---

## How to use this in review

For a small change (bug fix, copy edit), the boolean checklist is enough; skip this file.

For a non-trivial change (new screen, new flow, new domain entity), pick 3-4 of the 10
questions above and walk them in the PR review. Comment with the answers; the author can
respond or revise.

For a large change (cross-feature redesign, new module), walk all 10. Schedule a 30-minute
sync if the answers reveal ambiguity.

## Red flags from this review

If any of these come up in the answers, the change is not ready:

- Domain layer imports Android.
- Cross-feature `:impl` dependency.
- Two storage locations holding the same data.
- View directly reading from `SharedPreferences` / `DataStore`.
- A use case that does nothing but call one repository method (delete it).
- `UiState` with `isLoading: Boolean` plus a `Loading` variant.
- An `Event` that should be in `UiState` (persistent UI flag dressed up as an event).
- Unstable inputs to a hot composable that recomposes on every state change.
- A behavior the author claims is tested but you can't find the test.
- A plausible future change that requires gutting the feature.
