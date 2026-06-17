# Software Design & Development Best Practices

This document encodes the engineering principles that guide all feature development. Use this as your checklist when writing code, reviewing PRs, or making architectural decisions.

---

## Engineering Foundation

You are writing enterprise-grade software. Every decision should prioritize:
- **Correctness** — Code does what it claims, handles errors, and fails predictably.
- **Clarity** — A teammate can understand your code without a 30-minute explanation.
- **Testability** — Business logic is isolated from frameworks, mockable, and verified.
- **Maintainability** — Changes are localized; refactoring doesn't cascade through the codebase.
- **Performance** — Baseline targets are met; no synchronous I/O on the main thread.
- **Security** — No sensitive data logged; cryptography used correctly; input validated at boundaries.

---

## SOLID Principles

### Single Responsibility Principle (SRP)
> A class should have one, and only one, reason to change.

**In practice:**
- Each `UseCase` performs exactly one business operation. Name it as a verb: `GetUserProfileUseCase`, `ValidatePasswordUseCase`, `SubmitPaymentUseCase`.
- Each `DataSource` wraps one data origin. `UserRemoteDataSource` fetches from network. `UserLocalDataSource` reads from DB. They never overlap.
- A `ViewModel` manages state for one screen. It does not orchestrate multiple unrelated flows.
- A `Repository` implementation coordinates data sources for one domain entity.

**Violation to avoid:**
```kotlin
// ❌ Wrong — UserRepository doing too much
class UserRepository {
    fun getUser(): User { ... }
    fun sendAnalyticsEvent() { ... }  // SRP violation
    fun saveToFile() { ... }          // SRP violation
}

// ✅ Correct — focused responsibility
class UserRepositoryImpl(
    private val remote: UserRemoteDataSource,
    private val local: UserLocalDataSource
) : UserRepository {
    override suspend fun getUser(id: String): User = remote.getUser(id).toDomain()
}
```

---

### Open/Closed Principle (OCP)
> Open for extension, closed for modification.

**In practice:**
- Use sealed classes/interfaces for extensible state without modifying existing branches.
- Use interface + implementation pattern so new behaviours are additions, not edits.
- Gradle convention plugins are closed for modification but open for extension via new plugins.

**Example:**
```kotlin
// ✅ UIState is open for new states without breaking existing ones
sealed interface PaymentState {
    data object Loading : PaymentState
    data class Success(val transactionId: String) : PaymentState
    data class Error(val message: String) : PaymentState
    data object Idle : PaymentState  // new state — no existing code changes
}
```

---

### Liskov Substitution Principle (LSP)
> Subtypes must be substitutable for their base types without altering program correctness.

**In practice:**
- All `Repository` implementations must honour the full contract of their interface.
- A `MockRepository` used in tests must behave identically to the real one from the caller's perspective.
- Never throw unexpected exceptions from an override that the interface contract doesn't declare.

**Example:**
```kotlin
// ✅ Implementation fully honours the interface contract
interface SecurityRepository {
    suspend fun getDeleteAccountStatus(): AccountClosureStatus
}

class SecurityRepositoryImpl(
    private val dataSource: SecurityRemoteDataSource
) : SecurityRepository {
    override suspend fun getDeleteAccountStatus(): AccountClosureStatus {
        return dataSource.getDeleteAccountStatus().toDomain()
    }
}
```

---

### Interface Segregation Principle (ISP)
> Clients should not be forced to depend on interfaces they do not use.

**In practice:**
- Split large repository interfaces into focused ones: `UserReadRepository`, `UserWriteRepository`.
- Interactors (KMP) expose only the operations the presentation layer needs.
- Don't put `getUser`, `deleteUser`, `listUsers`, `exportUsers`, `uploadAvatar` all in one interface.

**Example:**
```kotlin
// ❌ Bloated interface
interface UserRepository {
    suspend fun getUser(): User
    suspend fun deleteUser()
    suspend fun exportData(): ByteArray
    suspend fun uploadAvatar(bytes: ByteArray)
}

// ✅ Segregated — each client depends only on what it uses
interface UserProfileRepository {
    suspend fun getUser(): User
}
interface UserDeletionRepository {
    suspend fun deleteUser()
}
interface UserAvatarRepository {
    suspend fun uploadAvatar(bytes: ByteArray)
}
```

---

### Dependency Inversion Principle (DIP)
> High-level modules should not depend on low-level modules. Both should depend on abstractions.

**In practice:**
- `UseCase` depends on `Repository` interface, not `RepositoryImpl`.
- `ViewModel` depends on `UseCase`, not on `DataSource` or `ApiService`.
- DI (Hilt for Android, Koin for KMP) wires the concrete implementations at the composition root — never inside business logic.

**Example:**
```kotlin
// ✅ UseCase depends on abstraction
class GetUserProfileUseCase(private val repository: UserRepository) {
    suspend operator fun invoke(userId: String): User = repository.getUser(userId)
}

// ✅ Hilt/Koin provide the implementation at the root
@Provides
fun provideUserRepository(impl: UserRepositoryImpl): UserRepository = impl
```

---

## KISS — Keep It Simple, Stupid

**What it means:**
- Prefer the simplest solution that satisfies the actual requirement.
- A `Flow<T>` is simpler than a `SharedFlow` with replay and buffer when you just need a one-shot result.
- A single `data class` is simpler than a hierarchy of 5 abstract classes when there's no polymorphism needed.
- Avoid clever one-liners that need a comment to explain. Clear beats clever.

**Practical rules:**
- If a function needs a comment to explain *what* it does (not *why*), rename it or split it.
- Default to `suspend fun` returning a value before reaching for `Flow` — only use `Flow` when the data is genuinely reactive/streaming.
- Prefer Kotlin stdlib over writing custom utilities: `groupBy`, `partition`, `maxByOrNull`, `flatMap` cover most cases.

**Example:**
```kotlin
// ❌ Over-engineered
class ResultWrapper<T> {
    abstract fun transform(): Observable<Either<Error, T>>
}

// ✅ KISS — simple and clear
suspend fun getBalance(): Result<Balance> = runCatching {
    api.getBalance().toDomain()
}
```

---

## DRY — Don't Repeat Yourself

**What it means:**
- Every piece of business logic has a single authoritative source.
- If the same mapping appears in two `Repository` implementations, extract a `Mapper` or extension function.
- Shared Compose components live in `:core:design`. They are not copy-pasted into feature modules.
- Gradle convention plugins encode shared build config once — never duplicated across modules.

**Practical rules:**
- Before writing a utility function, search the codebase for existing equivalents.
- String resources are defined once in `strings.xml`. Never hardcode UI strings.
- Error handling patterns (network retry, error mapping) are defined in shared infrastructure, not per-feature.

**Example:**
```kotlin
// ❌ DRY violation — same mapping in two places
// In UserRepositoryImpl.kt
fun NetworkUser.toDomain() = User(id = this.id, name = this.name)
// In ProfileRepositoryImpl.kt (duplicated)
fun NetworkUser.toDomain() = User(id = this.id, name = this.name)

// ✅ DRY — defined once as an extension
// UserMapper.kt
fun NetworkUser.toDomain() = User(id = this.id, name = this.name)
```

---

## YAGNI — You Aren't Gonna Need It

**What it means:**
- Do not build abstractions for hypothetical future requirements.
- Don't create a `BaseViewModel` with 15 helper methods "in case" they're needed — add them when the second ViewModel actually needs them.
- Don't add `pagingEnabled: Boolean = false` parameters to a data fetching function that currently never paginates.
- Don't build a plugin system when you have one concrete use case.

**Practical rules:**
- If an abstraction has only one concrete implementation and no test doubles, question whether the abstraction is needed yet.
- YAGNI and SOLID coexist: YAGNI prevents *premature* abstraction; SOLID guides *necessary* abstraction. When a second use case appears, refactor then.
- Feature flags are legitimate YAGNI exceptions — they enable safe progressive delivery.

**Example:**
```kotlin
// ❌ YAGNI violation
interface DataFetcher<T> {
    suspend fun fetch(
        page: Int = 0,
        pageSize: Int = 20,
        filter: FilterCriteria? = null
    ): List<T>
}

// ✅ Start simple
suspend fun getTransactions(): List<Transaction> = dataSource.fetchTransactions()

// When a second use case needs pagination, refactor then
```

---

## Other Principles

### Separation of Concerns
- UI composables don't make business decisions.
- Business logic never calls Compose APIs.
- Data layer never knows about presentation layer.

### Fail Fast
- Validate inputs at the boundary (UseCase entry point).
- Throw `IllegalArgumentException` early rather than propagating garbage data deep into the system.

### Composition Over Inheritance
- Prefer composing small `UseCase` objects in a `ViewModel` over inheriting from a `BaseFeatureViewModel`.
- Compose Multiplatform is itself an expression of this principle.

### Explicit Over Implicit
- Name parameters explicitly (`sendAnalytics = true`).
- Use named arguments in function calls with multiple booleans.
- Return `Result<T>` instead of `null` when failure has meaning.

### Immutability First
- `data class` with `val` properties.
- Immutable `UIState`.
- `StateFlow` (not `MutableStateFlow` exposed publicly).
- `copy()` for state updates.

---

## Design Patterns in This Codebase

### Repository Pattern
- Abstracts data sources behind a public interface.
- Coordinates multiple data sources (remote, local, cache).
- Returns domain models, never DTOs or Entities.

**Example:**
```kotlin
// Domain layer — pure interface
interface UserRepository {
    suspend fun getUser(id: String): User
    fun observeUser(id: String): Flow<User>
}

// Data layer — implements with offline-first strategy
class UserRepositoryImpl(
    private val remote: UserRemoteDataSource,
    private val local: UserLocalDataSource
) : UserRepository {
    override suspend fun getUser(id: String): User {
        val cached = local.getUser(id)
        if (cached != null) return cached.toDomain()

        val fetched = remote.getUser(id)
        local.save(fetched.toEntity())
        return fetched.toDomain()
    }
}
```

### MVI (Model-View-Intent)
- **Model** = `UiState` (sealed, immutable).
- **View** = Composable (renders state, emits events).
- **Intent** = User actions (sealed).
- **ViewModel** = Translates intents to state updates via use cases.

**Example:**
```kotlin
sealed interface PaymentState {
    data object Loading : PaymentState
    data class Success(val txnId: String) : PaymentState
    data class Error(val msg: String) : PaymentState
}

sealed interface PaymentIntent {
    data class Submit(val amount: BigDecimal) : PaymentIntent
    data object Retry : PaymentIntent
}

class PaymentViewModel(private val submitUseCase: SubmitPaymentUseCase) {
    private val _state = MutableStateFlow<PaymentState>(Loading)
    val state = _state.asStateFlow()

    fun handle(intent: PaymentIntent) = viewModelScope.launch {
        when (intent) {
            is PaymentIntent.Submit -> {
                _state.value = Loading
                val result = submitUseCase(intent.amount)
                _state.value = result.fold(
                    onSuccess = { PaymentState.Success(it.id) },
                    onFailure = { PaymentState.Error(it.message ?: "Unknown") }
                )
            }
            PaymentIntent.Retry -> handle(PaymentIntent.Submit(_lastAmount))
        }
    }
}
```

### Use Case Pattern
- One operation per class (SRP).
- Operator `invoke()` for readability.
- Pure logic — easy to test.

**Example:**
```kotlin
class SubmitPaymentUseCase(
    private val repository: PaymentRepository,
    private val validator: PaymentValidator
) {
    suspend operator fun invoke(amount: BigDecimal): Result<TransactionId> = runCatching {
        validator.validate(amount)  // Fails fast if invalid
        repository.submit(amount)
    }
}
```

### Mapper Pattern
- Extension functions for clarity and reusability.
- Separate concerns: model shapes stay separate.
- Tests verify the transformation.

**Example:**
```kotlin
// Data layer — network to domain
fun NetworkUser.toDomain(): User = User(
    id = this.userId,
    name = this.fullName,
    email = this.contactEmail
)

// Presentation layer — domain to UI
fun User.toUi(): UserUiModel = UserUiModel(
    displayName = this.name.uppercase(),
    contactEmail = this.email
)
```

---

## Naming Conventions

Consistent naming makes code self-documenting.

| Element | Convention | Example |
|---|---|---|
| UseCase | `VerbNounUseCase` | `GetUserProfileUseCase`, `ValidatePaymentUseCase` |
| Repository interface | `NounRepository` | `SecurityRepository`, `TransactionRepository` |
| Repository impl | `NounRepositoryImpl` | `SecurityRepositoryImpl` |
| DataSource | `NounRemoteDataSource` / `NounLocalDataSource` | `UserRemoteDataSource`, `TransactionLocalDataSource` |
| ViewModel | `FeatureNameViewModel` | `PaymentViewModel`, `ProfileViewModel` |
| UIState | `FeatureNameState` (sealed) | `PaymentState`, `ProfileState` |
| Screen composable | `FeatureNameScreen` | `PaymentScreen`, `ProfileScreen` |
| View composable | `FeatureNameView` | `PaymentFormView`, `ProfileHeaderView` |
| DTO | `NetworkNoun` or `NounDto` | `NetworkUser`, `UserDto` |
| Mapper function | Extension: `.toDomain()`, `.toUi()` | `user.toDomain()`, `user.toUi()` |
| Module (Koin) | `featureLayerModule` | `authDomainModule`, `authDataModule` |
| Test class | `ClassUnderTestTest` | `GetUserProfileUseCaseTest` |
| Test method | `given X when Y then Z` | `given valid id when invoke then returns user` |

---

## Red Flags During Code Review

If you see any of these, stop and discuss:

1. **Mix of concerns** — DataSource making business decisions, or ViewModel calling APIs directly.
2. **No interfaces** — Concrete dependency injection, making tests hard to mock.
3. **God objects** — Classes >300 lines, or doing multiple unrelated things.
4. **Missing error handling** — `try/catch` swallowed, or errors ignored.
5. **Hardcoded values** — Credentials, timeouts, thresholds should be config.
6. **No tests** — New business logic without unit tests.
7. **Synchronous network** — Any `.get()` or `.await()` blocking the UI thread.
8. **Logging sensitive data** — Tokens, PINs, account numbers in logs.
9. **Mutable public state** — `MutableStateFlow`, `var`, `MutableList` exposed publicly.
10. **Over-abstraction** — Interfaces with only one implementation, factory classes for simple objects.

---

## Quick Checklist Before Committing

- [ ] Domain layer has zero Android/Compose imports.
- [ ] All public state is immutable (`StateFlow`, `sealed`, `val`).
- [ ] Business logic has corresponding unit tests (target >80% coverage).
- [ ] No synchronous network or database calls on the main thread.
- [ ] Error handling is explicit (no silent failures).
- [ ] Naming is consistent and self-documenting.
- [ ] No TODO, FIXME, or HACK comments left behind.
- [ ] Functions are <50 lines; classes are <300 lines.
- [ ] Dependencies are injected, not hardcoded.
- [ ] Sensitive data is never logged.

---

## References

- SOLID Principles — https://en.wikipedia.org/wiki/SOLID
- Clean Architecture — Robert C. Martin
- Kotlin Coroutines — https://kotlinlang.org/docs/coroutines-overview.html
- Compose Best Practices — https://developer.android.com/jetpack/compose/best-practices
