# Domain Layer

> Pure Kotlin. Zero Android. Zero framework. If you find yourself importing `androidx.*` or
> `com.google.android.*` anywhere in `domain/`, the design is wrong — push the dependency
> out, or pass it as a parameter.

## What lives here

- **Models** — immutable data classes / sealed interfaces describing the *what* of the
  business: a `Transaction`, a `User`, a `MfaStatus`. No serialization, no Room, no
  Compose.
- **Repository interfaces** — *contracts* for data access. The Domain owns the contract;
  the Data layer owns the implementation. This is the Dependency Inversion Principle at the
  layer boundary.
- **Use cases** — single-responsibility classes encoding one business operation. Optional
  but encouraged when the operation has rules, validation, or combines multiple
  repositories.
- **Mappers** — extension functions transforming between domain types. Rare. Most mappers
  live in the data layer (`DTO.toDomain()`, `Entity.toDomain()`).

## Models

### Rules

- `data class` for product types, `sealed interface` for sum types.
- `val` only — domain models are immutable.
- No nullability unless absence is part of the domain (`description: String?` is fine;
  `id: String?` is not).
- **Money:** never `Double`/`Float`. Store amounts as `Long` minor units (cents/fils) and a
  `Currency` value class. Convert to display strings in the `ViewMapper`, not in the model.
- **Time:** `kotlinx.datetime.Instant` — KMP-friendly, immutable, no time-zone bugs. Avoid
  `java.util.Date` and `java.time.*` (the latter requires desugaring or API 26+).
- **No `@Serializable`, `@Entity`, `@Parcelable`** on domain models. Those annotations are
  layer leaks. Parcelable wrappers, if needed for navigation, live in the presentation
  layer.

### Example — product type

```kotlin
package com.<org>.feature.transactions.domain.model

import kotlinx.datetime.Instant

data class Transaction(
    val id: String,
    val amount: Money,
    val merchant: Merchant,
    val status: TransactionStatus,
    val occurredAt: Instant,
    val description: String?,
)

data class Money(
    val amountMinorUnits: Long,
    val currency: Currency,
)

@JvmInline
value class Currency(val code: String) {
    init { require(code.length == 3) { "ISO 4217 currency must be 3 chars" } }
}
```

### Example — sum type

```kotlin
sealed interface TransactionStatus {
    data object Pending   : TransactionStatus
    data object Completed : TransactionStatus
    data object Reversed  : TransactionStatus
    data class  Failed(val reason: String) : TransactionStatus
}
```

`sealed interface` over `enum class` because:
- Variants can carry payloads (`Failed(reason)`).
- Future variants can be added without affecting the enum's stable ordinal.
- `when` is exhaustive at compile time.

## Repository interfaces

### Rules

- **`interface` only.** Never `abstract class`.
- **Reads return `Flow<T>`.** Offline-first; the implementation reads from the local DB
  which the syncer keeps fresh.
- **Writes are `suspend fun … : Result<T>`** when failure is expected (network down,
  validation rejection). Throw only for programmer errors.
- **Domain types only.** Never expose DTOs, Entities, or Ktor `HttpResponse` from the
  interface.
- **One repository per aggregate root** (`Transaction`), not per screen.
- The interface must be substitutable — no `@Throws(SomeImplSpecificException::class)`.

### Example

```kotlin
package com.<org>.feature.transactions.domain.repository

import com.<org>.feature.transactions.domain.model.Transaction
import kotlinx.coroutines.flow.Flow

interface TransactionRepository {

    /** Hot stream of all transactions. Backed by the local DB; sync writes update it. */
    fun observeTransactions(): Flow<List<Transaction>>

    /** Single transaction by id, reactive. Emits null when the transaction is unknown. */
    fun observeTransaction(id: String): Flow<Transaction?>

    /** Trigger a remote sync; local is updated and the Flow re-emits. */
    suspend fun syncTransactions(): Result<Unit>

    /** Submit a new transaction. */
    suspend fun submitTransaction(params: SubmitTransactionParams): Result<String>
}

data class SubmitTransactionParams(
    val toAccountId: String,
    val amountMinorUnits: Long,
    val currency: String,
    val note: String?,
)
```

The `SubmitTransactionParams` is a **parameter object** — preferred over long parameter
lists. Detekt's `LongParameterList` rule fires at 6+; introduce a `Params` data class
before that point.

## Use cases

### When to write one

A use case earns its place when **at least one** is true:
- It applies a business rule (validation, threshold, derived state).
- It combines multiple repositories.
- It is reused in two or more ViewModels.

If none of the above is true, **skip the use case** and inject the repository directly into
the ViewModel. NIA does this for many of its screens. A pass-through use case is
ceremony.

### Rules

- **`operator fun invoke`** — non-negotiable. Caller writes `useCase(params)`, not
  `useCase.execute(params)`.
- **One operation per class.** `GetTransactionsUseCase`, not `TransactionUseCase` with five
  methods.
- **Either `suspend` or returning `Flow<T>`** — never blocking, never `runBlocking`.
- **Validation lives here** — at the entry of the domain, before any I/O. Use
  `Result.failure(IllegalArgumentException(...))` or `require { }` per house style.
- **Inject the repository interface**, never the implementation.

### Example — Flow use case (with sorting)

```kotlin
package com.<org>.feature.transactions.domain.usecase

import com.<org>.feature.transactions.domain.model.Transaction
import com.<org>.feature.transactions.domain.repository.TransactionRepository
import javax.inject.Inject
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

class GetTransactionsUseCase @Inject constructor(
    private val repository: TransactionRepository,
) {
    operator fun invoke(): Flow<List<Transaction>> =
        repository.observeTransactions()
            .map { list -> list.sortedByDescending { it.occurredAt } }
}
```

### Example — suspend use case with validation

```kotlin
package com.<org>.feature.transactions.domain.usecase

import com.<org>.feature.transactions.domain.repository.SubmitTransactionParams
import com.<org>.feature.transactions.domain.repository.TransactionRepository
import javax.inject.Inject

class SubmitTransactionUseCase @Inject constructor(
    private val repository: TransactionRepository,
) {
    suspend operator fun invoke(params: SubmitTransactionParams): Result<String> {
        if (params.amountMinorUnits <= 0) {
            return Result.failure(IllegalArgumentException("Amount must be positive"))
        }
        if (params.currency.length != 3) {
            return Result.failure(IllegalArgumentException("ISO 4217 currency must be 3 chars"))
        }
        if (params.toAccountId.isBlank()) {
            return Result.failure(IllegalArgumentException("Account id is required"))
        }
        return repository.submitTransaction(params)
    }
}
```

### Example — combining repositories

```kotlin
class GetDashboardSnapshotUseCase @Inject constructor(
    private val accountRepo: AccountRepository,
    private val transactionRepo: TransactionRepository,
) {
    operator fun invoke(): Flow<DashboardSnapshot> = combine(
        accountRepo.observeAccounts(),
        transactionRepo.observeTransactions(),
    ) { accounts, transactions ->
        DashboardSnapshot(
            totalBalance = accounts.sumOf { it.balance.amountMinorUnits },
            recentActivity = transactions.take(5),
        )
    }
}
```

This is the textbook case for a use case: combining streams from two repositories with a
business rule (top-5 recent activity).

## Mappers

Most mappers live in the **data layer** — `DTO.toDomain()`, `Entity.toDomain()`. Their
location next to the source type is a Kotlin idiom (extension functions co-located with the
receiver).

The Domain `mapper/` folder is for **cross-domain** mappers — converting between two domain
types when the conversion has business rules. Example: a `LegacyAccount → Account`
migration. These are rare; if you don't have one, the `mapper/` folder is empty.

## Anti-patterns

| ❌                                                  | ✅                                                          |
|-----------------------------------------------------|-------------------------------------------------------------|
| `data class Transaction(val amount: Double)`        | `Money(amountMinorUnits: Long, currency: Currency)`         |
| `interface TransactionRepository { abstract class }`| `interface TransactionRepository`                           |
| `enum class TransactionStatus { PENDING, … }`       | `sealed interface TransactionStatus { data object Pending }`|
| `fun execute(params)` in a use case                 | `operator fun invoke(params)`                               |
| `class TransactionUseCase { fun get(); fun submit() }` | One class per operation                                  |
| `useCase` injected with `RepositoryImpl`            | Inject the interface — DIP                                  |
| `useCase` returning `Flow<DTO>`                     | Domain types only — DTO is a data-layer leak                |
| Validation in `RepositoryImpl`                      | Validation in the use case                                  |
| `@Serializable` on a domain model                   | `@Serializable` on a DTO; map to domain                     |

## Testing

See `testing.md`. In short:
- Use case tests are **the most important tests in the codebase**. Aim for ≥90% coverage.
- Mock the repository (MockK) to focus on validation and orchestration.
- Test naming: `` `given X when Y then Z` `` in backticks.

## See also

- `data-layer.md` — how the data layer fulfills the domain contracts
- `presentation-layer.md` — how ViewModels consume use cases
- `templates/domain/` — copy-paste skeletons
