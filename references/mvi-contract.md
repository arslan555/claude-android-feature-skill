# MVI Contract — UiState / Intent / Event / ViewMapper

> The four sealed types that define the boundary between the View and the ViewModel. Once
> these are right, the rest of the screen falls into place.

## The four types at a glance

| Type        | Direction         | Lifetime    | Purpose                                       |
|-------------|-------------------|-------------|-----------------------------------------------|
| `UiState`   | ViewModel → View  | Persistent  | What the View renders. Single source of truth |
| `Intent`    | View → ViewModel  | Transient   | What the user did. Triggers state changes     |
| `Event`     | ViewModel → View  | One-shot    | Side effects (navigate, snackbar)             |
| `ViewMapper`| Domain → UiState  | Pure fn     | Format domain models into render-ready UI     |

## UiState

Sealed interface. **One `UiState` per screen**, not a generic `Resource<T>` shared across
features. NIA settled this in discussion #842: per-screen sealed types yield clearer code
and tighter compile-time checks.

### Rules

- **Sealed interface.** `when (state)` must be exhaustive in the View.
- **Immutable.** All properties `val`. State updates produce new instances via `copy()`.
- **No domain types.** The State holds **UiModels** — strings already formatted, enums
  already mapped to colors. The ViewMapper does the conversion.
- **No Compose imports.** The State must be testable in unit tests without Compose.
- **No `null` for "not loaded yet".** Use `Loading`/`Empty` variants instead.

### Template

```kotlin
package com.<org>.feature.transactions.presentation.state

sealed interface TransactionsUiState {
    data object Loading : TransactionsUiState

    data class Success(
        val transactions: List<TransactionUi>,
        val isRefreshing: Boolean = false,
    ) : TransactionsUiState

    data object Empty : TransactionsUiState

    data class Error(
        val message: String,
        val isRetryable: Boolean,
    ) : TransactionsUiState
}

/** UI-shaped model — formatted strings, enum colors. Built by the ViewMapper. */
data class TransactionUi(
    val id: String,
    val merchantName: String,
    val amountFormatted: String,    // "AED 123.45"
    val statusLabel: String,        // localized
    val statusColor: StatusColor,
    val occurredAtFormatted: String, // "12 May, 14:32"
)

enum class StatusColor { Pending, Success, Error, Neutral }
```

### Common variants

Most reactive list screens have these four variants. Adapt to the screen:

- `Loading` — initial fetch, no data yet.
- `Success(...)` — data is available; may also be refreshing in the background.
- `Empty` — request succeeded but the list is empty (often needs a CTA different from
  Error).
- `Error(message, isRetryable)` — fetch failed and there is no cached data.

For form screens, the variants look different:

```kotlin
sealed interface LoginUiState {
    data class Editing(
        val emailError: FieldError? = null,
        val passwordError: FieldError? = null,
        val isSubmitting: Boolean = false,
    ) : LoginUiState
    data object Submitted : LoginUiState
    data class Error(val message: String) : LoginUiState
    data object RequiresMfa : LoginUiState
}
```

The shape of the State follows the shape of the screen. Don't force a list-state pattern
onto a form.

### Don't introduce a generic `Resource<T>`

```kotlin
// ❌ Generic wrapper — loses screen-specific variants
sealed class Resource<T> {
    object Loading : Resource<Nothing>()
    data class Success<T>(val data: T) : Resource<T>()
    data class Error(val message: String) : Resource<Nothing>()
}

// ✅ Per-screen sealed type — explicit Empty + Refreshing + RequiresMfa
sealed interface TransactionsUiState { … }
```

The generic wrapper saves a few lines per ViewModel but loses the ability to model
`Empty`, `Refreshing`, `RequiresMfa`, etc. without introducing a parallel hierarchy.

## Intent

Sealed interface. Every user action on the screen — **and only user actions**. Named from
the **user's perspective**, not the system's.

### Rules

- **Sealed interface.** `when (intent)` exhaustive in the ViewModel.
- **Names from the user.** `LoginClicked`, `PullToRefresh`, `TransactionTapped(id)` — not
  `SubmitForm`, `LoadData`, `OnItemClick`.
- **Carry only what the user provided.** A `TransactionTapped(id)` carries the id; it does
  not carry the full `Transaction` object (the ViewModel already has it).
- **One Intent per screen.** Don't share an Intent type across screens.

### Template

```kotlin
package com.<org>.feature.transactions.presentation.intent

sealed interface TransactionsIntent {
    data object Loaded                              : TransactionsIntent  // composable entered composition
    data object PullToRefresh                       : TransactionsIntent
    data object RetryClicked                        : TransactionsIntent
    data class  TransactionTapped(val id: String)   : TransactionsIntent
    data object ErrorDismissed                      : TransactionsIntent
}
```

### `Loaded` vs `init { }`

When the ViewModel needs to know the screen has been displayed, prefer an explicit
`Intent.Loaded` over kicking off work in `init { }`. Reasons:
- Tests can replay the lifecycle by sending `Loaded` explicitly.
- `init { }` runs at construction, which is *before* the View subscribes — work can be
  wasted if the screen is destroyed quickly.
- It matches the UDF principle: nothing happens until the user (or the system) intends it.

For purely reactive screens (`stateIn` upstream from a use case), no `Loaded` is needed —
the upstream starts when the View subscribes.

### Intent vs Action

Some teams distinguish `Intent` (user-perspective) from `Action` (system-perspective inside
the ViewModel — e.g. `Intent.LoginClicked` triggers `Action.SubmitLogin(credentials)`). The
microfrontend skill uses this two-layer pattern. For most features, **Intent alone is
enough** — the ViewModel can translate the Intent inline without a separate Action sealed
type. Add Action only when the feature is large enough that the indirection helps testing.

## Event

Sealed interface. **One-shot side effects** — navigation, snackbars, toasts, dialer
intents, biometric prompts. Anything that happens once and shouldn't be part of restorable
UI state.

### Rules

- **Sealed interface.**
- **Sent via `Channel(Channel.BUFFERED).receiveAsFlow()`** in the ViewModel.
- **Collected once** in the Screen via `LaunchedEffect(viewModel) { viewModel.events.collect { … } }`.
- **Never put in `UiState`** — replays cause duplicate navigations, double snackbars.
- **Don't carry domain objects** — for navigation, carry the id; the destination's
  ViewModel re-fetches. (Saves on Parcelable/Serializable on routes.)

### Template

```kotlin
package com.<org>.feature.transactions.presentation.event

sealed interface TransactionsEvent {
    data class NavigateToDetail(val id: String) : TransactionsEvent
    data class ShowSnackbar(val message: String) : TransactionsEvent
}
```

### Channel buffer policy

`Channel.BUFFERED` is the default for events. Reasons:
- Holds events emitted before a subscriber attaches (rotation in flight).
- Avoids back-pressure dropping events.
- Cap is 64 by default — more than enough for one-shot effects.

`Channel.RENDEZVOUS` (no buffer) drops events if no one is collecting. **Don't use** —
events get lost during rotation.

`Channel.UNLIMITED` is wasteful — events should be small, infrequent.

## ViewMapper

A class (or set of extension functions) that converts **domain models into UI models**.
Responsibilities:
- Format money: `Money(123, USD)` → `"USD 1.23"`.
- Format time: `Instant` → `"5 min ago"`.
- Map domain enums to UI enums: `TransactionStatus.Failed` → `StatusColor.Error`.
- Localize labels (with a `StringProvider` injected).

### Why a class, not a method on the ViewModel?

- **Testable in isolation.** Mappers are pure functions; the ViewModel test doesn't need to
  re-test the mapping.
- **Reusable.** A second screen showing the same domain model uses the same mapper.
- **DI for formatters.** `MoneyFormatter`, `TimeFormatter`, `StringProvider` are injected
  into the mapper, not the ViewModel.

### Template

```kotlin
package com.<org>.feature.transactions.presentation.viewmapper

import com.<org>.feature.transactions.domain.model.Transaction
import com.<org>.feature.transactions.domain.model.TransactionStatus
import com.<org>.feature.transactions.presentation.state.StatusColor
import com.<org>.feature.transactions.presentation.state.TransactionUi
import javax.inject.Inject

class TransactionsViewMapper @Inject constructor(
    private val moneyFormatter: MoneyFormatter,
    private val timeFormatter: TimeFormatter,
) {
    fun toUi(domain: Transaction): TransactionUi = TransactionUi(
        id                  = domain.id,
        merchantName        = domain.merchant.name,
        amountFormatted     = moneyFormatter.format(domain.amount),
        statusLabel         = domain.status.label,
        statusColor         = domain.status.color,
        occurredAtFormatted = timeFormatter.formatRelative(domain.occurredAt),
    )

    fun toUi(list: List<Transaction>): List<TransactionUi> = list.map { toUi(it) }
}

private val TransactionStatus.label: String
    get() = when (this) {
        TransactionStatus.Pending   -> "Pending"
        TransactionStatus.Completed -> "Completed"
        TransactionStatus.Reversed  -> "Reversed"
        is TransactionStatus.Failed -> "Failed"
    }

private val TransactionStatus.color: StatusColor
    get() = when (this) {
        TransactionStatus.Pending   -> StatusColor.Pending
        TransactionStatus.Completed -> StatusColor.Success
        TransactionStatus.Reversed  -> StatusColor.Neutral
        is TransactionStatus.Failed -> StatusColor.Error
    }
```

### When a class is overkill

For trivial mappers (one field rename, no formatters), a top-level extension function is
enough:

```kotlin
fun Profile.toUi() = ProfileUi(displayName = "$firstName $lastName")
```

Promote to a class only when the mapper has injected dependencies.

### Localization

Don't put localized strings in the mapper. Pass `StringRes` IDs through the UiModel and
resolve them in the View:

```kotlin
data class TransactionUi(
    val statusLabel: StringResource,  // a wrapper around @StringRes int + args
    // …
)
```

Or inject a `StringProvider` that already wraps `Context.getString(...)`. Either is fine;
pick one project-wide.

## Putting it together — the data flow

```
[ User taps a row ]
        │
        ▼
View calls onIntent(TransactionTapped(id="tx-9"))
        │
        ▼
ViewModel.onIntent(TransactionTapped("tx-9"))
        │
        ├─ no state change needed (the row was already in Success state)
        │
        └─ launches: _events.send(NavigateToDetail("tx-9"))
                                    │
                                    ▼
                            events: Flow<Event>
                                    │
                                    ▼
            Screen.LaunchedEffect collects → onNavigateToDetail("tx-9")
                                    │
                                    ▼
                            NavController.navigate(TransactionDetailRoute("tx-9"))
```

Reactive state updates:

```
Room emits new transaction list
        │
        ▼
RepositoryImpl maps Entity → Transaction (domain)
        │
        ▼
GetTransactionsUseCase sorts by occurredAt
        │
        ▼
ViewModel.state Flow.map → ViewMapper.toUi → UiState.Success
        │
        ▼
View collects state, recomposes Success branch with new list
```

Two separate channels: state for "what to draw", events for "what to do once".

## See also

- `presentation-layer.md` — ViewModel patterns
- `ui-compose.md` — how the Screen and View use these types
- `templates/presentation/` — copy-paste skeletons
