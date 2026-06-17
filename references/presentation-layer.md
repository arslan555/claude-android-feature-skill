# Presentation Layer

> Owns state. Processes intents. Calls use cases. Knows nothing about Compose internals or
> the Android `Context`.

## ViewModel rules

- **`@HiltViewModel class FeatureViewModel @Inject constructor(...) : ViewModel()`**
- **Expose only `StateFlow<UiState>`.** Never `LiveData`. Never `MutableStateFlow` publicly.
- **Build the StateFlow with `stateIn(viewModelScope, WhileSubscribed(5_000), Loading)`.**
  This is the canonical NIA pattern.
- **Events via `Channel(Channel.BUFFERED).receiveAsFlow()`.** One-shot side effects.
- **Form fields buffered as `private var`**, not as part of the public state.
- **`viewModelScope.launch`** for coroutine launching. Never `GlobalScope`. Never raw
  `CoroutineScope(...)`.
- **Inject use cases**, not repositories — except when the use case would be a pass-through
  (NIA discussion: skip the use case in that case and inject the repository directly).
- **`SavedStateHandle`** for restoring deep-link args and small UI state across process death.

## The `stateIn(WhileSubscribed(5_000))` pattern

NIA's standard recipe. Every reactive ViewModel uses it.

### Why a hot StateFlow?

Cold flows restart on every collection. With `stateIn`, the upstream chain (use cases →
repository → Room) runs once and the result is cached for new subscribers. Compose
re-collects on every recomposition, so cold flows would thrash the upstream.

### Why `WhileSubscribed(5_000)`?

- `Lazily` keeps the upstream alive forever — wastes battery in the background.
- `Eagerly` starts the upstream before any subscriber — wastes work on screens not visible.
- `WhileSubscribed()` (no timeout) tears down the upstream the instant the subscriber
  unsubscribes — *including during configuration changes*. Rotation triggers a teardown +
  rebuild, hammering the DB.
- `WhileSubscribed(5_000)` keeps the upstream alive for 5 seconds after the last subscriber
  leaves. This rides through configuration changes and brief navigation, then frees
  resources. NIA's Pierre-Yves Ricau wrote up the canonical defence:
  <https://blog.p-y.wtf/whilesubscribed5000>

### Template

```kotlin
val state: StateFlow<UiState> = upstream
    .map { … }
    .catch { emit(UiState.Error(...)) }
    .stateIn(
        scope = viewModelScope,
        started = SharingStarted.WhileSubscribed(5_000),
        initialValue = UiState.Loading,
    )
```

## Full ViewModel template

```kotlin
package com.<org>.feature.transactions.presentation.viewmodel

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.<org>.feature.transactions.domain.usecase.GetTransactionsUseCase
import com.<org>.feature.transactions.domain.usecase.SyncTransactionsUseCase
import com.<org>.feature.transactions.presentation.event.TransactionsEvent
import com.<org>.feature.transactions.presentation.intent.TransactionsIntent
import com.<org>.feature.transactions.presentation.state.TransactionsUiState
import com.<org>.feature.transactions.presentation.viewmapper.TransactionsViewMapper
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

@HiltViewModel
class TransactionsViewModel @Inject constructor(
    private val savedStateHandle: SavedStateHandle,
    private val getTransactions: GetTransactionsUseCase,
    private val syncTransactions: SyncTransactionsUseCase,
    private val viewMapper: TransactionsViewMapper,
) : ViewModel() {

    /** Single state output — the only thing the View reads. */
    val state: StateFlow<TransactionsUiState> =
        getTransactions()
            .map { domainList ->
                if (domainList.isEmpty()) TransactionsUiState.Empty
                else TransactionsUiState.Success(viewMapper.toUi(domainList))
            }
            .catch { throwable ->
                emit(TransactionsUiState.Error(
                    message = throwable.message ?: "Unknown error",
                    isRetryable = throwable !is IllegalArgumentException,
                ))
            }
            .stateIn(
                scope = viewModelScope,
                started = SharingStarted.WhileSubscribed(5_000),
                initialValue = TransactionsUiState.Loading,
            )

    /** One-shot side effects (navigation, snackbar). Do NOT replay across rotation. */
    private val _events = Channel<TransactionsEvent>(Channel.BUFFERED)
    val events = _events.receiveAsFlow()

    fun onIntent(intent: TransactionsIntent) {
        when (intent) {
            TransactionsIntent.Loaded         -> refresh()
            TransactionsIntent.PullToRefresh  -> refresh()
            TransactionsIntent.RetryClicked   -> refresh()
            is TransactionsIntent.TransactionTapped ->
                viewModelScope.launch { _events.send(TransactionsEvent.NavigateToDetail(intent.id)) }
            TransactionsIntent.ErrorDismissed -> { /* no-op for now */ }
        }
    }

    private fun refresh() {
        viewModelScope.launch {
            syncTransactions()
                .onFailure {
                    _events.send(TransactionsEvent.ShowSnackbar(it.message ?: "Sync failed"))
                }
        }
    }
}
```

## Decision: `Flow.map.stateIn` vs `MutableStateFlow + launch`

Both work. Pick the right one per feature.

### Use `Flow.map.stateIn` when

- The state is **derived** from a reactive source (Flow from a use case or repository).
- The transformation is pure and idempotent.
- Example: list screens, dashboards, anything observing data changes.

### Use `MutableStateFlow + launch` when

- The state is **command-driven** — the user clicks a button, a new state appears.
- There is no reactive upstream; state is owned outright by the ViewModel.
- Example: a multi-step form, a wizard flow.

```kotlin
class MultiStepFormViewModel : ViewModel() {
    private val _state = MutableStateFlow<FormState>(FormState.StepOne())
    val state: StateFlow<FormState> = _state.asStateFlow()

    fun onIntent(intent: FormIntent) {
        when (intent) {
            is FormIntent.NextStep -> _state.update { it.next() }
            // …
        }
    }
}
```

A reactive screen and a wizard look different in the ViewModel; that's correct, not
inconsistent.

## Form field buffering

When the user types in a TextField, the keystrokes go to the ViewModel as Intents. They
should **not** end up in the public `UiState` (every keystroke would re-render the whole
View). Buffer them as `private var`:

```kotlin
class LoginViewModel : ViewModel() {
    private var emailBuffer: String = ""
    private var passwordBuffer: String = ""

    fun onIntent(intent: LoginIntent) {
        when (intent) {
            is LoginIntent.EmailChanged    -> emailBuffer = intent.email
            is LoginIntent.PasswordChanged -> passwordBuffer = intent.password
            LoginIntent.LoginClicked       -> submitLogin(emailBuffer, passwordBuffer)
        }
    }
}
```

The View holds its own field state via `remember { mutableStateOf("") }` for the visible
text; the ViewModel only sees the value when it becomes meaningful (typed, submitted).

## Error handling

Three error types, three patterns:

| Type                   | Where it arises             | Handle by                                       |
|------------------------|-----------------------------|-------------------------------------------------|
| **Validation**         | Use case `Result.failure()` | Surface as `UiState.Error(isRetryable=false)` or as a field-level error in a form state |
| **Network / I/O**      | Repository sync             | Surface as `UiState.Error(isRetryable=true)` or as a transient `Event.ShowSnackbar`     |
| **Programmer error**   | `IllegalStateException`     | Let it crash. Don't catch. Crashlytics will report it. |

The `.catch { }` operator on the upstream flow handles types 1 and 2. Don't `try { }
catch { }` around the use case call for those — let the typed `Result` flow up.

```kotlin
viewModelScope.launch {
    syncTransactions()
        .onFailure { _events.send(TransactionsEvent.ShowSnackbar(it.message ?: "Sync failed")) }
}
```

## Don't mix State and Event

A common mistake: putting a one-shot `navigateTo: String?` field in the State and `null`-ing
it after navigation. This breaks because:
- Configuration changes replay the State, navigating again.
- Two navigation events in quick succession overwrite each other.

Use a `Channel<Event>` instead. Channels guarantee one-shot delivery.

## SavedStateHandle

For deep links and process death survival:

```kotlin
@HiltViewModel
class TransactionDetailViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val getTransaction: GetTransactionDetailUseCase,
) : ViewModel() {

    private val transactionId: String = savedStateHandle.toRoute<TransactionDetailRoute>().transactionId

    val state: StateFlow<DetailState> = getTransaction(transactionId)
        .map { /* … */ }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), DetailState.Loading)
}
```

`toRoute<TransactionDetailRoute>()` is from Compose Navigation 2.8+. Requires
`@Serializable data class TransactionDetailRoute(val transactionId: String)`.

## Anti-patterns

| ❌                                                  | ✅                                                          |
|-----------------------------------------------------|-------------------------------------------------------------|
| `LiveData<UiState>`                                 | `StateFlow<UiState>`                                        |
| `_state` exposed publicly                           | `private val _state`; expose `state.asStateFlow()`          |
| `runCatching { … }` around a Flow                   | `.catch { }` on the Flow                                    |
| `Dispatchers.IO` in the ViewModel                   | Don't dispatch in the VM — the repository handles IO        |
| `GlobalScope.launch`                                | `viewModelScope.launch`                                     |
| `navigateTo: String?` in `UiState`                  | `Event.NavigateTo(...)` via `Channel`                       |
| TextField text in `UiState`                         | `private var` field buffer                                  |
| ViewModel calling `Ktor` / `Room` directly                | Inject a UseCase / Repository                               |
| Mapping domain → UI in the ViewModel                | Inject a `ViewMapper`                                       |
| `if/else` over a sealed UiState                     | Exhaustive `when`                                           |
| Multiple `StateFlow`s exposed                       | Combine into one `StateFlow<UiState>`                       |
| Initial state computed in `init { }` block         | Initial state is `UiState.Loading`; let the Flow emit       |

## Testing

See `testing.md`. Key points:
- Use **Turbine** for `StateFlow` and `events` testing.
- Mock use cases with **MockK**, or hand-write `FakeXxxUseCase` for readability.
- Test every state transition: Loading → Success, Loading → Empty, Loading → Error,
  Success → Refreshing → Success.
- Coverage target: ≥ 75%.

## See also

- `mvi-contract.md` — UiState / Intent / Event / ViewMapper rules
- `ui-compose.md` — how the View consumes the ViewModel
- `domain-layer.md` — what use cases look like
