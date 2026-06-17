# Data layer (Android)

> Implements the contracts the domain layer defined. Knows about Ktor, Room, DataStore.
> Single source of truth: the local database. Network is a cache filler.

## What lives where

`com.<org>.feature.<feature>.data/`:

```
data/
├── repository/
│   └── OfflineFirst<Noun>Repository.kt    ← @Singleton, internal
└── datasource/
    ├── network/
    │   ├── <Noun>RemoteDataSource.kt       ← Ktor wrapper, @Inject internal
    │   ├── HttpClientFactory.kt            ← configures Ktor HttpClient
    │   └── dto/
    │       ├── Network<Noun>.kt            ← @Serializable internal
    │       └── Network<Noun>Mapper.kt      ← extension fn, internal
    └── local/
        ├── <Noun>Dao.kt                    ← Room @Dao, internal
        ├── <Noun>LocalDataSource.kt        ← wraps the Dao
        └── entity/
            ├── <Noun>Entity.kt             ← Room @Entity, internal
            └── <Noun>EntityMapper.kt       ← extension fn, internal
```

## Library choices

| Concern | Library | Why |
|---------|---------|-----|
| HTTP | Ktor 3.x | Multiplatform; same API works if the feature ever moves to KMP. kotlinx.serialization integrates cleanly. |
| Storage | Room 2.7+ | Stable, well-known API. KSP-based. Room 2.7 also runs on KMP — so the entity/DAO code is portable. |
| Serialization | kotlinx.serialization | Native to Kotlin. Compile-time-checked. No runtime reflection like Moshi/Gson. |
| Time | kotlinx.datetime | `Instant`, `LocalDate`, `Clock` — multiplatform. Never `java.util.Date` / `java.time`. |
| Logging | Kermit | Multiplatform; integrates with Crashlytics on Android. Replaces Timber. |
| UUID | com.benasher44.uuid | Multiplatform `uuid4()`. Replaces `java.util.UUID`. |

## DTOs (Network — Ktor + kotlinx.serialization)

### Rules

1. **`@Serializable` and `internal`.**
2. **Match the wire format exactly.** `@SerialName` for any deviation.
3. **Nullable fields when the API may omit them.** Validate in the mapper.
4. **No business logic.** No computed properties.
5. **One DTO per request/response shape.** Don't reuse a domain model as a DTO.

### Template

```kotlin
package com.<org>.feature.transactions.data.datasource.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
internal data class NetworkTransaction(
    @SerialName("id")            val id: String,
    @SerialName("account_id")    val accountId: String,
    @SerialName("amount_minor")  val amountMinor: Long,
    @SerialName("currency")      val currency: String,
    @SerialName("description")   val description: String?,
    @SerialName("created_at")    val createdAt: String,        // ISO-8601 string
    @SerialName("status")        val status: String,
)
```

### DTO mapper

```kotlin
package com.<org>.feature.transactions.data.datasource.network.dto

import com.<org>.feature.transactions.domain.model.*
import kotlinx.datetime.Instant

internal fun NetworkTransaction.toDomain(): Transaction = Transaction(
    id        = TransactionId(id),
    accountId = AccountId(accountId),
    amount    = Money(amountMinor, Currency(currency)),
    description = description.orEmpty(),
    createdAt = Instant.parse(createdAt),
    status    = status.toTransactionStatus(),
)

private fun String.toTransactionStatus(): TransactionStatus = when (uppercase()) {
    "PENDING"  -> TransactionStatus.Pending
    "POSTED"   -> TransactionStatus.Posted
    "FAILED"   -> TransactionStatus.Failed
    else       -> TransactionStatus.Pending
}
```

## RemoteDataSource (Ktor)

### Rules

1. **`internal` class, @Inject constructor.**
2. **Returns DTOs only** — no domain types.
3. **No retries here** — the repository handles resilience.
4. **No coroutine context switching** — caller controls the dispatcher.
5. **HttpClient is INJECTED** — never `HttpClient { … }` here.
6. **Centralized config** (timeouts, ContentNegotiation, Logging, auth) lives once in DI.

### Template

```kotlin
package com.<org>.feature.transactions.data.datasource.network

import com.<org>.feature.transactions.data.datasource.network.dto.NetworkTransaction
import io.ktor.client.HttpClient
import io.ktor.client.call.body
import io.ktor.client.request.get
import io.ktor.client.request.post
import io.ktor.client.request.setBody
import javax.inject.Inject

internal class TransactionRemoteDataSource @Inject constructor(
    private val client: HttpClient,
) {
    suspend fun fetchByAccount(accountId: String): List<NetworkTransaction> =
        client.get("/v1/accounts/$accountId/transactions").body()

    suspend fun fetchById(id: String): NetworkTransaction =
        client.get("/v1/transactions/$id").body()
}
```

### Ktor `HttpClient` setup

```kotlin
internal fun configuredHttpClient(baseUrl: String): HttpClient =
    HttpClient(OkHttp) {
        install(ContentNegotiation) {
            json(Json {
                ignoreUnknownKeys = true
                explicitNulls = false
            })
        }
        install(Logging) { level = LogLevel.HEADERS }
        install(HttpTimeout) {
            requestTimeoutMillis = 30_000
            connectTimeoutMillis = 10_000
            socketTimeoutMillis  = 30_000
        }
        defaultRequest { url(baseUrl) }
    }
```

This factory lives in `data/datasource/network/HttpClientFactory.kt` and is provided
once via `@Provides @Singleton` in the feature's Hilt module.

## Room database

### Rules

1. **`@Entity` and `@Dao` are `internal`.**
2. **`@ColumnInfo` on every column** — decouples DB column names from Kotlin names.
3. **`syncedAt` Long for staleness tracking.**
4. **One `.kt` per entity** — don't co-mingle entities.
5. **Schema versioned + exportSchema = true.** Every version bump ships a Migration.
6. **Database lives in `:core:database`**, not in the feature module — a single
   `<Org>Database` aggregates entities from all features.

### Entity

```kotlin
@Entity(
    tableName = "transaction",
    indices = [Index("account_id"), Index("created_at")],
)
internal data class TransactionEntity(
    @PrimaryKey @ColumnInfo(name = "id")            val id: String,
    @ColumnInfo(name = "account_id")                val accountId: String,
    @ColumnInfo(name = "amount_minor")              val amountMinor: Long,
    @ColumnInfo(name = "currency")                  val currency: String,
    @ColumnInfo(name = "description")               val description: String,
    @ColumnInfo(name = "created_at")                val createdAtIso: String,
    @ColumnInfo(name = "status")                    val status: String,
    @ColumnInfo(name = "synced_at")                 val syncedAtEpochMillis: Long,
)
```

### Dao

```kotlin
@Dao
internal interface TransactionDao {

    @Query("SELECT * FROM transaction WHERE account_id = :accountId ORDER BY created_at DESC")
    fun observeByAccount(accountId: String): Flow<List<TransactionEntity>>

    @Query("SELECT * FROM transaction WHERE id = :id LIMIT 1")
    suspend fun findById(id: String): TransactionEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertAll(items: List<TransactionEntity>)

    @Query("DELETE FROM transaction WHERE account_id = :accountId")
    suspend fun deleteByAccount(accountId: String)
}
```

### Entity mapper

```kotlin
internal fun TransactionEntity.toDomain(): Transaction = Transaction(
    id = TransactionId(id),
    accountId = AccountId(accountId),
    amount = Money(amountMinor, Currency(currency)),
    description = description,
    createdAt = Instant.parse(createdAtIso),
    status = status.toTransactionStatus(),
)

internal fun Transaction.toEntity(syncedAtEpochMillis: Long): TransactionEntity =
    TransactionEntity(
        id = id.value,
        accountId = accountId.value,
        amountMinor = amount.amountMinorUnits,
        currency = amount.currency.code,
        description = description,
        createdAtIso = createdAt.toString(),
        status = status.toWire(),
        syncedAtEpochMillis = syncedAtEpochMillis,
    )
```

## LocalDataSource (Room Dao wrapper)

### Rules

1. **`internal` class, @Inject constructor.**
2. **Returns Flows** for observable reads.
3. **Maps Entity → Domain inside the data source** so the repository sees domain only.
4. **Dispatcher is INJECTED via `@Dispatcher(IO)`.**
5. **Use kotlinx.datetime.Clock** for the syncedAt timestamp.

### Template

```kotlin
internal class TransactionLocalDataSource @Inject constructor(
    private val dao: TransactionDao,
    @Dispatcher(IO) private val ioDispatcher: CoroutineDispatcher,
) {
    fun observeByAccount(accountId: String): Flow<List<Transaction>> =
        dao.observeByAccount(accountId)
            .map { rows -> rows.map { it.toDomain() } }
            .flowOn(ioDispatcher)

    suspend fun upsertAll(transactions: List<Transaction>) = withContext(ioDispatcher) {
        val syncedAt = Clock.System.now().toEpochMilliseconds()
        dao.upsertAll(transactions.map { it.toEntity(syncedAt) })
    }
}
```

## OfflineFirst Repository

### Rules

1. **Single source of truth: the local DB.**
2. **Reads return `Flow<T>` from the local data source.** Never poll.
3. **Sync writes to local first**, then the Flow re-emits (Room observer).
4. **Errors during sync are non-fatal for reads** — log with Kermit, return `Result.failure`
   for the write; reads keep working from cache.
5. **Dispatcher injected** — never hardcoded `Dispatchers.IO`.
6. **`flowOn(ioDispatcher)` at the END of the chain** — keeps `onStart { trySync() }`
   off the main thread.

### Template

```kotlin
@Singleton
internal class OfflineFirstTransactionRepository @Inject constructor(
    private val remote: TransactionRemoteDataSource,
    private val local: TransactionLocalDataSource,
    @Dispatcher(IO) private val ioDispatcher: CoroutineDispatcher,
    private val logger: Logger,
) : TransactionRepository {

    override fun observeTransactions(accountId: AccountId): Flow<List<Transaction>> =
        local.observeByAccount(accountId.value)
            .onStart { trySync(accountId) }
            .flowOn(ioDispatcher)

    override suspend fun refresh(accountId: AccountId): Result<List<Transaction>> =
        runCatching {
            withContext(ioDispatcher) {
                val response = remote.fetchByAccount(accountId.value)
                val domain = response.map { it.toDomain() }
                local.upsertAll(domain)
                domain
            }
        }.onFailure { logger.w(it) { "refresh failed for $accountId" } }

    private suspend fun trySync(accountId: AccountId) {
        runCatching { refresh(accountId).getOrThrow() }
            .onFailure { logger.d(it) { "background sync failed; serving cache" } }
    }
}
```

## Caching strategy

Three patterns, in order of preference:

1. **Local-first read, lazy refresh.** Default. Flow emits cache immediately; sync runs in background.
2. **Local-first read, refresh on demand.** Pull-to-refresh triggers a refresh.
3. **Network-first with local fallback.** Rare; only for highly volatile data.

## Anti-patterns

| Anti-pattern                                                  | Fix                                                                |
|---------------------------------------------------------------|--------------------------------------------------------------------|
| Repository returns `NetworkTransaction` or `TransactionEntity`| Map to domain in the repo / data source                            |
| DTO or Entity is `public`                                     | Mark `internal`                                                    |
| Mapper as a method on the DTO/Entity                          | Top-level extension function in the same package                   |
| Repository creates its own `HttpClient`                       | Inject; client is configured once in DI                            |
| `Dispatchers.IO` hardcoded                                    | Inject via `@Dispatcher(IO)`                                       |
| `Json { ... }` parsed inline in DTO                           | Configure once in `HttpClient { install(ContentNegotiation) }`     |
| LocalDataSource exposes `Flow<TransactionEntity>`             | Map to domain inside the data source                               |
| Network errors thrown from repo                               | Wrap in `Result.failure`; reads keep emitting cache                |
| Two source-of-truths (cache + UI variable)                    | Single source: DB Flow                                             |
| Schema bump without a Migration                               | Always ship a Migration; Room enforces this                        |
| Using `Moshi` / `Gson`                                        | Use kotlinx.serialization                                          |
| Using `Retrofit`                                              | Use Ktor — multiplatform-ready                                     |
| Using `Timber.d {}`                                           | Use Kermit `Logger`                                                |
| Using `java.util.Date` / `java.time.Instant`                  | Use `kotlinx.datetime.Instant`                                     |

## Why this discipline

- **One DB Flow drives the UI.** Pull-to-refresh writes to DB, UI updates automatically.
- **Offline by default.** Cold starts show last-known data while sync runs in the background.
- **Multiplatform-ready stack.** Same library set as the a KMP counterpart — if a feature
  needs to move to KMP, only DI and platform glue change.
- **Tests use fakes.** Fake `RemoteDataSource` + in-memory list for `LocalDataSource` —
  no Ktor MockEngine, no Room test driver in unit tests.
