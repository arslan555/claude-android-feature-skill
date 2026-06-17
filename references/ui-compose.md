# UI Layer — Compose

> Two composables per screen: stateful **Screen** and stateless **View**. Previews on the
> View, never the Screen. Accessibility is a first-class concern, not an afterthought.

## Screen vs View — the split

```
Screen (stateful)              View (stateless)
─────────────────              ────────────────
hiltViewModel()                no DI
collectAsStateWithLifecycle()  state from parameter
LaunchedEffect for events      no side effects
NavController callbacks        callbacks bubble up
                               @PreviewLightDark
```

The Screen handles wiring. The View handles rendering. Tests target the View; the Screen is
trivial enough to verify visually.

## Screen template

```kotlin
package com.<org>.feature.transactions.presentation.screen

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.<org>.feature.transactions.presentation.event.TransactionsEvent
import com.<org>.feature.transactions.presentation.viewmodel.TransactionsViewModel
import kotlinx.coroutines.flow.collectLatest

@Composable
fun TransactionsScreen(
    onNavigateToDetail: (id: String) -> Unit,
    onShowSnackbar: (String) -> Unit,
    viewModel: TransactionsViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()

    LaunchedEffect(viewModel) {
        viewModel.events.collectLatest { event ->
            when (event) {
                is TransactionsEvent.NavigateToDetail -> onNavigateToDetail(event.id)
                is TransactionsEvent.ShowSnackbar    -> onShowSnackbar(event.message)
            }
        }
    }

    TransactionsView(
        state = state,
        onIntent = viewModel::onIntent,
    )
}
```

### Screen rules

- **`hiltViewModel()`** to acquire the ViewModel. Default parameter, type-inferred.
- **`collectAsStateWithLifecycle()`** — never `collectAsState()`. The lifecycle-aware
  variant pauses collection when the screen is in the background, saving CPU and avoiding
  stale work on resume.
- **`LaunchedEffect(viewModel)`** for events. Keying on `viewModel` (not `Unit`) ensures
  re-keying when the VM instance changes (rare but real with NavBackStackEntry-scoped VMs).
- **Navigation lambdas, never NavController.** The Screen receives `onNavigateTo*` callbacks
  from its parent; the parent (the NavHost) owns the NavController.
- **The Screen has no UI of its own** beyond the `<Feature>View(...)` call. Anything
  visual goes in the View.

## View template

```kotlin
package com.<org>.feature.transactions.presentation.screen

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.tooling.preview.PreviewLightDark
import com.<org>.core.designsystem.theme.AppTheme
import com.<org>.feature.transactions.presentation.intent.TransactionsIntent
import com.<org>.feature.transactions.presentation.state.TransactionsUiState

@Composable
fun TransactionsView(
    state: TransactionsUiState,
    onIntent: (TransactionsIntent) -> Unit,
    modifier: Modifier = Modifier,
) {
    when (state) {
        TransactionsUiState.Loading       -> LoadingView(modifier)
        TransactionsUiState.Empty         -> EmptyView(modifier)
        is TransactionsUiState.Success    -> ContentView(state, onIntent, modifier)
        is TransactionsUiState.Error      ->
            ErrorView(state.message, state.isRetryable, onIntent, modifier)
    }
}

@Composable
private fun LoadingView(modifier: Modifier = Modifier) {
    Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        CircularProgressIndicator()
    }
}

@Composable
private fun ContentView(
    state: TransactionsUiState.Success,
    onIntent: (TransactionsIntent) -> Unit,
    modifier: Modifier = Modifier,
) {
    LazyColumn(modifier = modifier.fillMaxSize()) {
        items(state.transactions, key = { it.id }) { tx ->
            TransactionRow(
                tx = tx,
                onClick = { onIntent(TransactionsIntent.TransactionTapped(tx.id)) },
            )
        }
    }
}

@PreviewLightDark
@Composable
private fun PreviewSuccess() {
    AppTheme {
        TransactionsView(
            state = TransactionsUiState.Success(PreviewFixtures.transactions),
            onIntent = {},
        )
    }
}

@PreviewLightDark
@Composable
private fun PreviewEmpty() {
    AppTheme {
        TransactionsView(state = TransactionsUiState.Empty, onIntent = {})
    }
}
```

### View rules

- **Stateless.** No `viewModel`, no `hiltViewModel()`, no DI.
- **`Modifier` last, defaulted, named.** Every public composable. Detekt's
  `ModifierMissing` rule enforces this.
- **`when` exhaustive over the sealed UiState.** No `else` branches; let the compiler
  prove all variants are handled.
- **`LazyColumn` always for lists.** Never `Column { items.forEach { … } }` for dynamic
  data. `key = { it.id }` for stable identities — avoids full recomposition on data shifts.
- **`@PreviewLightDark`** on every meaningful state (Loading, Success, Empty, Error).
  Multiple previews per state when the layout differs significantly.
- **No business logic in composables.** `if (transaction.amount > 1000) showWarning()` —
  that's a ViewModel decision, baked into UiState.
- **No `remember { ViewModel(...) }`.** The Screen owns the ViewModel; the View receives
  state.
- **`contentDescription`** on every meaningful icon, image, AsyncImage.
  Decorative-only icons get `contentDescription = null` explicitly.

## Modifier discipline

The `modifier` parameter is a contract: the **caller** controls layout (size, padding,
clickability), the **callee** controls content. Pass `modifier` exactly once, on the
top-level layout of the composable.

```kotlin
// ✅ Correct
@Composable
fun TransactionRow(tx: TransactionUi, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Row(modifier = modifier
        .fillMaxWidth()       // these are content-controlled
        .clickable(onClick = onClick)
        .padding(16.dp)
    ) { … }
}

// ❌ Wrong — caller's modifier is ignored
@Composable
fun TransactionRow(tx: TransactionUi, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Row(modifier = Modifier.fillMaxWidth()) { … }  // dropped the input modifier
}
```

## State hoisting in stateless composables

Stateless composables receive state and emit events. They do **not** own state.

```kotlin
// ✅ Caller owns the text; the field hoists state up
@Composable
fun EmailField(
    value: String,
    onValueChange: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    OutlinedTextField(value = value, onValueChange = onValueChange, modifier = modifier)
}
```

If a composable needs internal state (e.g. a tooltip's hover state), use
`remember { mutableStateOf(...) }` for **UI-only** state — never for data the ViewModel
should care about.

## Recomposition performance

- **`@Stable` / `@Immutable`** on data classes that flow through Compose. `data class` is
  already stable in many cases; annotate when the compiler can't prove it.
- **`derivedStateOf`** when state derives from multiple `State` sources.
- **`remember(key1, key2)`** for expensive computations dependent on inputs.
- **`key()`** in lazy lists — `items(list, key = { it.id })` — prevents full
  recomposition when items reorder.
- **No allocation in the composable body where avoidable.** A new `Modifier` chain or a new
  lambda per recomposition forces a recomposition of the child. Hoist into `remember { }`
  when allocations matter.

## Accessibility (non-negotiable)

- **`contentDescription`** on every icon and image with semantic meaning. Use
  `stringResource(R.string.…)` — never hardcoded.
- **`Modifier.semantics { contentDescription = … }`** for composite components where the
  individual icons are decorative but the whole row has meaning.
- **Touch targets ≥ 48dp.** Compose Material 3's defaults respect this; verify when using
  custom layouts.
- **Color contrast ≥ AA.** Use design system colors; don't hand-pick.
- **TalkBack pass on every screen** before merging significant UI changes.
- **Test with the Accessibility Scanner** in dev builds.

Detekt has a `ContentDescription` rule (or Compose Lint equivalent) — keep it on, never
suppress without justification.

## Theming

- Use `AppTheme { ... }` (project's design system) wrapper at the top of every Preview.
- Read colors from the theme: `MaterialTheme.colorScheme.primary`, never `Color(0xFF…)` in
  feature code.
- Read typography from the theme: `MaterialTheme.typography.bodyLarge`.
- Read spacing from a theme dimension token: `Dimens.spacing.medium` (project's token
  system).

A feature must look correct in light and dark modes — that's why `@PreviewLightDark` is
required.

## Strings

- **Always `stringResource(R.string.…)` for visible text.** Detekt and Lint both enforce.
- **Pluralization via `pluralStringResource`** — not `if (count == 1) "1 item" else "$count items"`.
- **Locale-aware formatting** for numbers, dates — through the design system's formatters.

## Anti-patterns

| ❌                                                  | ✅                                                          |
|-----------------------------------------------------|-------------------------------------------------------------|
| `collectAsState()` in a Screen                      | `collectAsStateWithLifecycle()`                             |
| `Column { items.forEach { … } }` for a dynamic list | `LazyColumn { items(...) { … } }`                          |
| `items(list)` without `key`                          | `items(list, key = { it.id }) { … }`                       |
| `Text("Hello")` literal                             | `Text(stringResource(R.string.hello))`                      |
| `Color(0xFF1A73E8)` literal                         | `MaterialTheme.colorScheme.primary`                         |
| `Modifier` parameter not last                        | Last parameter, defaulted, named                            |
| ViewModel acquired in a stateless View              | ViewModel only in the Screen                                |
| Business logic in the composable                    | Decision baked into UiState by the ViewModel                |
| Missing `contentDescription`                         | Always set; `null` only for purely decorative icons         |
| `if (state is X) { … }` instead of `when`           | Exhaustive `when` over sealed UiState                       |
| `else -> {}` to silence the compiler               | Handle every variant explicitly                             |
| Multiple Previews showing the same state             | One Preview per meaningful state                            |

## Testing

- **Compose UI tests** (Espresso/Compose test rule) for critical user journeys only —
  smoke + tap-through.
- **Screenshot tests** (Roborazzi) for layout regressions on the View. Cheap to write,
  fast to run on CI.
- **Don't unit-test pixel positions** — that's what screenshot tests are for.
- See `testing.md` for full patterns.

## See also

- `presentation-layer.md` — ViewModel + StateFlow contract
- `mvi-contract.md` — UiState / Intent / Event / ViewMapper rules
- `navigation.md` — NavController + typed routes
- `templates/ui/` — copy-paste skeletons
