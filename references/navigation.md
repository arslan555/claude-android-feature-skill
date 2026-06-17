# Navigation

> Type-safe Compose Navigation 2.8+. `@Serializable` routes. Each feature exposes a single
> `NavGraphBuilder` extension. The app graph is short, declarative, and reads top-to-bottom
> like a sitemap.

## Core rules

- **Routes are `@Serializable` data classes / objects.** Never `String` route templates.
- **Each feature exposes one `NavGraphBuilder.<feature>Screen(...)` extension** that adds
  itself to the graph.
- **Navigation lambdas, not `NavController`.** Features never see the `NavController` —
  they receive `onNavigateToX` callbacks and emit them.
- **Routes live in `presentation/navigation/`** — colocated with the feature, not in a
  central nav module. Other features that need to navigate here import the route directly
  (when the feature is `:feature:<name>`) or via the `:api` module (when it's an api/impl
  split).
- **The `NavHost` is in `:app`.** It composes `NavGraphBuilder` extensions from each
  feature.

## Route definitions

```kotlin
package com.<org>.feature.transactions.presentation.navigation

import kotlinx.serialization.Serializable

@Serializable
data object TransactionsListRoute

@Serializable
data class TransactionDetailRoute(val transactionId: String)
```

### Why `@Serializable`?

Compose Navigation 2.8+ uses `kotlinx.serialization` to encode routes into the back stack.
Benefits:
- Type-safe arguments — no manual `Bundle.getString("id")`.
- Compile-time check that arguments match the route.
- IDE rename across the whole app.
- No string-template typos (`/transaction/{id}/detail` vs `/transactions/{id}/detail`).

## NavGraphBuilder extension

```kotlin
package com.<org>.feature.transactions.presentation.navigation

import androidx.navigation.NavController
import androidx.navigation.NavGraphBuilder
import androidx.navigation.compose.composable
import androidx.navigation.toRoute
import com.<org>.feature.transactions.presentation.screen.TransactionDetailScreen
import com.<org>.feature.transactions.presentation.screen.TransactionsScreen

/** Extension on NavController for callers to navigate here without knowing the route. */
fun NavController.navigateToTransactions() = navigate(TransactionsListRoute)
fun NavController.navigateToTransactionDetail(id: String) = navigate(TransactionDetailRoute(id))

/** Adds this feature's destinations to the parent NavHost graph. */
fun NavGraphBuilder.transactionsGraph(
    onTransactionClick: (id: String) -> Unit,
    onBack: () -> Unit,
    onShowSnackbar: (String) -> Unit,
) {
    composable<TransactionsListRoute> {
        TransactionsScreen(
            onNavigateToDetail = onTransactionClick,
            onShowSnackbar = onShowSnackbar,
        )
    }

    composable<TransactionDetailRoute> { backStackEntry ->
        // Args are auto-extracted from the BackStackEntry via toRoute()
        TransactionDetailScreen(
            onBack = onBack,
            onShowSnackbar = onShowSnackbar,
        )
    }
}
```

The `TransactionDetailScreen`'s `ViewModel` gets the args via:

```kotlin
@HiltViewModel
class TransactionDetailViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
) : ViewModel() {
    private val transactionId: String = savedStateHandle.toRoute<TransactionDetailRoute>().transactionId
}
```

## App-level NavHost

In `:app`:

```kotlin
@Composable
fun AppNavHost(
    navController: NavHostController,
    snackbarHostState: SnackbarHostState,
    modifier: Modifier = Modifier,
) {
    val coroutineScope = rememberCoroutineScope()
    val showSnackbar: (String) -> Unit = { msg ->
        coroutineScope.launch { snackbarHostState.showSnackbar(msg) }
    }

    NavHost(
        navController = navController,
        startDestination = HomeRoute,
        modifier = modifier,
    ) {
        homeGraph(
            onNavigateToTransactions = { navController.navigateToTransactions() },
            onShowSnackbar = showSnackbar,
        )
        transactionsGraph(
            onTransactionClick = { id -> navController.navigateToTransactionDetail(id) },
            onBack = { navController.popBackStack() },
            onShowSnackbar = showSnackbar,
        )
        // … other feature graphs
    }
}
```

The `:app` graph is short — one extension call per feature. Adding a new feature is one
line.

## Nested graphs

For features with multi-screen flows (onboarding, KYC, transfer wizard), use a nested graph:

```kotlin
@Serializable data object KycGraph
@Serializable data object KycPersonalInfoRoute
@Serializable data object KycDocumentUploadRoute
@Serializable data object KycReviewRoute

fun NavGraphBuilder.kycGraph(
    onCompleted: () -> Unit,
    onCancel: () -> Unit,
) {
    navigation<KycGraph>(startDestination = KycPersonalInfoRoute) {
        composable<KycPersonalInfoRoute> { /* … */ }
        composable<KycDocumentUploadRoute> { /* … */ }
        composable<KycReviewRoute> { /* … */ }
    }
}
```

The graph has its own back-stack scope, so a `popBackStack(KycGraph, inclusive = true)`
exits the entire flow.

## Deep links

Add deep links to a route via the `deepLinks` parameter:

```kotlin
composable<TransactionDetailRoute>(
    deepLinks = listOf(
        navDeepLink<TransactionDetailRoute>(basePath = "https://app.example.com/transactions"),
    ),
) { /* … */ }
```

The deep link `https://app.example.com/transactions/tx-123` resolves to
`TransactionDetailRoute("tx-123")` automatically. Validate the args in the ViewMapper or use
case — never trust deep link inputs.

## Result passing between screens

For a "select X, return to caller" flow (e.g. country picker), use the
`SavedStateHandle` of the previous back-stack entry:

```kotlin
// On the picker screen, after selection:
navController.previousBackStackEntry?.savedStateHandle?.set("selectedCountry", country)
navController.popBackStack()

// On the caller screen:
val selectedCountry = navController.currentBackStackEntry?.savedStateHandle
    ?.getStateFlow<Country?>("selectedCountry", null)
    ?.collectAsStateWithLifecycle()
```

This is type-erased; for stricter typing, define the result key as a `const val` somewhere
shared (often the picker's `presentation/navigation/` package).

## Cross-feature navigation

When `:feature:transactions` needs to navigate to `:feature:profile`:

- **Single-module shape** — import `:feature:profile`'s navigation extension. This creates a
  Gradle dependency `transactions → profile`, which may be acceptable for sibling features
  but creates coupling.
- **api/impl shape** — import `:feature:profile:api`. The `:api` module exposes the route
  and the `NavController` extension; the `:impl` module is invisible to other features. See
  the `microfrontend-feature` skill.

For most apps, the api/impl split is overkill until 5+ feature modules exist. Start with
single-module; promote when coupling becomes painful.

## Bottom navigation / top-level destinations

For a bottom nav bar with 3-5 top-level destinations (Home, Activity, Profile, etc.), define
a `TopLevelDestination` enum in `:app` and a `:NavHost` host that routes:

```kotlin
enum class TopLevelDestination(val route: Any, val label: Int, val icon: ImageVector) {
    Home(HomeRoute, R.string.home, Icons.Default.Home),
    Activity(TransactionsListRoute, R.string.activity, Icons.Default.List),
    Profile(ProfileRoute, R.string.profile, Icons.Default.Person),
}
```

The `TopLevelDestination`'s `route` is the same `@Serializable` route used by the feature.
Tapping a tab calls `navController.navigate(destination.route) { popUpTo(...) }` — the
canonical "single top, restore state" pattern.

## Anti-patterns

| ❌                                                  | ✅                                                          |
|-----------------------------------------------------|-------------------------------------------------------------|
| `composable("transaction/{id}") { … }` string route| `composable<TransactionDetailRoute> { … }` typed route      |
| Feature exposing `NavController` to its callers    | Feature exposes `onNavigateToX` lambdas only                |
| `NavController` as a ViewModel parameter            | Navigation in the Screen via `LaunchedEffect(events)`       |
| Routes scattered across feature presentation files  | One `<feature>Navigation.kt` file with all routes for the feature |
| Carrying a Parcelable domain object in a route arg | Carry the id; the destination re-fetches from the repo      |
| Manual `Bundle.getString("id")`                     | `savedStateHandle.toRoute<Route>().id`                      |
| String concatenation for deep links                | `navDeepLink<Route>(basePath = …)`                          |

## See also

- `presentation-layer.md` — ViewModel ↔ Navigation event handling
- `ui-compose.md` — Screen composable signature
- Compose Navigation docs — <https://developer.android.com/jetpack/compose/navigation>
