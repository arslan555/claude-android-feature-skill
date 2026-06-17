# Dependency injection (Android — Hilt)

> Hilt is the chosen DI for Android features in this skill.
> One module per feature. Repositories `@Singleton`. Dispatchers via qualifier.

## Why Hilt (not Dagger raw, not Koin) for Android

- Compile-time graph verification — runtime DI errors surface at build time, not at user
  click time.
- Generated boilerplate (Application/Activity/ViewModel components, factories) — not your code to maintain.
- KSP integration; no KAPT.
- Standard for Android; widely known by Android teams.

If you later target KMP/iOS, Hilt is JVM-only and can't compile to native — that target needs
a JVM-independent DI (e.g. Koin). That migration is out of scope for this Android skill.

## When to `@Binds` vs `@Provides`

| Use                        | When                                                                |
|----------------------------|---------------------------------------------------------------------|
| `@Binds abstract fun`      | Binding an interface to its implementation. Zero runtime cost.      |
| `@Provides fun`            | Providing an instance built from other dependencies (Ktor `HttpClient`, Room `Dao` extracted from a `@Database`, builder patterns) |

If your provide-fn body is `return repoImpl` — that's a `@Binds`. If it's `return Foo.builder()...build()` — that's a `@Provides`.

## Feature module template

```kotlin
package com.<org>.feature.transactions.di

import co.touchlab.kermit.Logger
import com.<org>.core.database.<Org>Database
import com.<org>.feature.transactions.data.datasource.local.TransactionDao
import com.<org>.feature.transactions.data.datasource.network.configuredHttpClient
import com.<org>.feature.transactions.data.repository.OfflineFirstTransactionRepository
import com.<org>.feature.transactions.domain.repository.TransactionRepository
import dagger.Binds
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import io.ktor.client.HttpClient
import javax.inject.Singleton

// Bindings: interface → impl
@Module
@InstallIn(SingletonComponent::class)
internal abstract class TransactionsBindingModule {

    @Binds
    @Singleton
    internal abstract fun bindTransactionRepository(
        impl: OfflineFirstTransactionRepository,
    ): TransactionRepository
}

// Provides: framework-built instances
@Module
@InstallIn(SingletonComponent::class)
internal object TransactionsProvidesModule {

    @Provides
    @Singleton
    internal fun provideHttpClient(): HttpClient =
        configuredHttpClient(baseUrl = BuildConfig.API_BASE_URL)

    @Provides
    internal fun provideTransactionDao(db: <Org>Database): TransactionDao = db.transactionDao()

    @Provides
    @Singleton
    internal fun provideLogger(): Logger = Logger.withTag("Transactions")
}
```

## Dispatcher qualifier

We never reference `Dispatchers.IO` directly in business code. The qualifier lives in
`:core:common`:

```kotlin
@Qualifier
@Retention(AnnotationRetention.RUNTIME)
annotation class Dispatcher(val type: DispatcherType)

enum class DispatcherType { Default, IO, Main }

@Module
@InstallIn(SingletonComponent::class)
internal object DispatchersModule {
    @Provides @Singleton @Dispatcher(DispatcherType.IO)
    fun ioDispatcher(): CoroutineDispatcher = Dispatchers.IO

    @Provides @Singleton @Dispatcher(DispatcherType.Default)
    fun defaultDispatcher(): CoroutineDispatcher = Dispatchers.Default

    @Provides @Singleton @Dispatcher(DispatcherType.Main)
    fun mainDispatcher(): CoroutineDispatcher = Dispatchers.Main
}
```

Repositories and use cases inject:

```kotlin
class OfflineFirstTransactionRepository @Inject constructor(
    @Dispatcher(IO) private val ioDispatcher: CoroutineDispatcher,
    …
)
```

This makes the dispatcher a contract — the test substitutes `StandardTestDispatcher`,
production uses real `IO`. No code path references `Dispatchers.IO` directly.

## Scopes

| Scope                     | Use for                                                              |
|---------------------------|----------------------------------------------------------------------|
| `@Singleton`              | App-lifetime, expensive, shared. Repositories, OkHttp client, Ktor `HttpClient`, Room database, Kermit Logger |
| (no scope)                | Use cases, mappers, ViewMappers — cheap to construct, stateless      |
| `@HiltViewModel`          | ViewModels — one per Compose Nav back-stack entry                    |

Don't `@Singleton` use cases — they're cheap and stateless; making them singletons hides
ownership.

## ViewModel injection

```kotlin
@HiltViewModel
class TransactionsViewModel @Inject constructor(
    private val savedStateHandle: SavedStateHandle,
    private val getTransactions: GetTransactionsUseCase,
    private val syncTransactions: SyncTransactionsUseCase,
    private val viewMapper: TransactionsViewMapper,
) : ViewModel() {
    …
}
```

In the Composable:

```kotlin
@Composable
fun TransactionsScreen(
    onNavigateToDetail: (id: String) -> Unit,
    onShowSnackbar: (String) -> Unit,
    viewModel: TransactionsViewModel = hiltViewModel(),
) { … }
```

`hiltViewModel()` is the bridge; never call the constructor directly.

## Multi-module wiring

The application module declares `@HiltAndroidApp`:

```kotlin
@HiltAndroidApp
class TheApp : Application()
```

Each feature module's Hilt modules are auto-discovered when included in the dependency
graph. No explicit "register feature modules" step.

The `<Org>Database` lives in `:core:database`. Each feature module's `@Provides` for
the Dao depends on the database via Hilt — no manual wiring needed:

```kotlin
@Provides
internal fun provideTransactionDao(db: <Org>Database): TransactionDao = db.transactionDao()
```

`<Org>Database` itself is provided once in `:core:database`'s Hilt module:

```kotlin
@Module
@InstallIn(SingletonComponent::class)
internal object DatabaseModule {
    @Provides
    @Singleton
    fun provideDatabase(@ApplicationContext context: Context): <Org>Database =
        Room.databaseBuilder(context, <Org>Database::class.java, "<org>.db")
            .addMigrations(<Org>Database.Migrations)
            .build()
}
```

## Anti-patterns

| Anti-pattern                                                | Fix                                                              |
|-------------------------------------------------------------|------------------------------------------------------------------|
| `@Provides fun provideRepo(impl: …) = impl`                 | Use `@Binds` — zero runtime cost vs a method call                |
| `@Singleton class GetTransactionsUseCase`                   | Don't `@Singleton` use cases; stateless, cheap to construct       |
| `@Inject lateinit var` field injection                      | Constructor injection only                                       |
| `Dispatchers.IO` in business code                           | Inject `@Dispatcher(IO) CoroutineDispatcher`                     |
| Module not `internal`                                       | Hilt modules don't need `public` — make them `internal`          |
| `@Provides` for an interface where `@Binds` would work      | `@Binds` is preferred when binding a single interface            |
| Repository module in `:app/`                                | Each feature's module lives in the feature module                |
| `KAPT` for Hilt                                             | Use KSP — Hilt supports it; faster builds                        |

## Coverage

Hilt-generated code is excluded from coverage automatically (see `kover.gradle.kts`).
Your modules don't need test coverage — your code under test does.

## R8 / ProGuard

Hilt's annotation processor generates the keep rules you need. Don't write `-keep` rules
for Hilt classes manually — that's a sign something's off in your Hilt setup.

## References

- Hilt official docs — https://dagger.dev/hilt/
- Hilt + KSP migration — https://developer.android.com/build/migrate-to-ksp
