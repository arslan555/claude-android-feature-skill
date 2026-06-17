# Testing — Per Feature

> Feature-level testing patterns. Combine with the project-wide `testing` skill for the
> full test pyramid, fixtures, coverage commands, and CI configuration.

## What to test

Per layer, what you must test:

| Layer            | Must test                                                     | Coverage target |
|------------------|---------------------------------------------------------------|-----------------|
| Domain           | Every use case — happy path, validation failures, edge cases | ≥ 90%           |
| Data — Repository | Mapping correctness, sync orchestration, offline-first behaviour | ≥ 80%       |
| Data — DataSource | Delegation to Api / Dao, parameter passing                  | ≥ 80%           |
| Data — Mapper    | Every variant in `when` branches, edge cases (null, unknown enums) | ≥ 95%      |
| Presentation — VM | Every state transition, every Intent, every Event           | ≥ 75%           |
| Presentation — ViewMapper | Formatting correctness, locale handling             | ≥ 90%           |
| UI — Screen      | Smoke test (collects state, dispatches intent)               | ≥ 30%           |
| UI — View        | Screenshot tests for each meaningful state                   | n/a (regression)|

## Test naming

```
given <precondition> when <action> then <expected outcome>
```

Backtick strings, JVM-only. Example:

```kotlin
@Test
fun `given valid id when invoke then returns transaction`() = runTest { … }

@Test
fun `given empty list when getTransactions then emits Empty state`() = runTest { … }

@Test
fun `given network error when sync then continues to emit cached data`() = runTest { … }
```

If there's no meaningful precondition, start with `when`:

```kotlin
@Test
fun `when markAsRead then delegates to repository exactly once`() { … }
```

## Use case test (with MockK)

```kotlin
@ExtendWith(MockKExtension::class)
class SubmitTransactionUseCaseTest {

    @MockK private lateinit var repository: TransactionRepository
    private lateinit var useCase: SubmitTransactionUseCase

    @BeforeEach
    fun setUp() { useCase = SubmitTransactionUseCase(repository) }

    @Nested
    inner class Validation {

        @Test
        fun `given non-positive amount when invoke then returns failure`() = runTest {
            val params = SubmitTransactionParams("acc-1", amountMinorUnits = 0, "USD", note = null)
            val result = useCase(params)
            assertTrue(result.isFailure)
            assertIs<IllegalArgumentException>(result.exceptionOrNull())
        }

        @Test
        fun `given non-ISO currency when invoke then returns failure`() = runTest {
            val params = SubmitTransactionParams("acc-1", 100, "USDOLLAR", null)
            assertTrue(useCase(params).isFailure)
        }

        @Test
        fun `given blank account id when invoke then returns failure`() = runTest {
            val params = SubmitTransactionParams("", 100, "USD", null)
            assertTrue(useCase(params).isFailure)
        }
    }

    @Nested
    inner class Delegation {

        @Test
        fun `given valid params when invoke then delegates to repository`() = runTest {
            val params = SubmitTransactionParams("acc-1", 100, "USD", null)
            coEvery { repository.submitTransaction(params) } returns Result.success("tx-99")

            val result = useCase(params)

            assertEquals("tx-99", result.getOrNull())
            coVerify(exactly = 1) { repository.submitTransaction(params) }
        }
    }
}
```

`@Nested inner class` to group by scenario. Each method is one assertion.

## Repository test (fakes, no MockK)

NIA's strong opinion: **prefer fakes over mocks for repositories and data sources.** Fakes
implement the real interface and provide test-only hooks; tests exercise more code and read
more like specifications.

```kotlin
class OfflineFirstTransactionRepositoryTest {

    private val local = FakeTransactionLocalDataSource()
    private val remote = FakeTransactionRemoteDataSource()
    private lateinit var repository: OfflineFirstTransactionRepository

    @BeforeEach
    fun setUp() {
        repository = OfflineFirstTransactionRepository(
            local = local,
            remote = remote,
            ioDispatcher = UnconfinedTestDispatcher(),
        )
    }

    @Test
    fun `when sync then writes mapped entities to local`() = runTest {
        remote.setNext(listOf(networkTransaction(id = "tx-1")))

        repository.syncTransactions()

        assertEquals(listOf("tx-1"), local.snapshot().map { it.id })
    }

    @Test
    fun `given local emits when observe then maps entities to domain`() = runTest {
        local.emit(listOf(transactionEntity(id = "tx-1", status = "COMPLETED")))

        repository.observeTransactions().test {
            val first = awaitItem()
            assertEquals("tx-1", first.single().id)
            assertEquals(TransactionStatus.Completed, first.single().status)
            cancelAndIgnoreRemainingEvents()
        }
    }

    @Test
    fun `given remote fails when sync then returns failure but reads continue from cache`() = runTest {
        local.emit(listOf(transactionEntity(id = "cached-1")))
        remote.setError(IOException("Network down"))

        val syncResult = repository.syncTransactions()
        assertTrue(syncResult.isFailure)

        // Reads still work
        repository.observeTransactions().test {
            assertEquals(listOf("cached-1"), awaitItem().map { it.id })
            cancelAndIgnoreRemainingEvents()
        }
    }
}
```

## ViewModel test (Turbine)

```kotlin
class TransactionsViewModelTest {

    private val getTransactions = FakeGetTransactionsUseCase()
    private val syncTransactions = FakeSyncTransactionsUseCase()
    private val viewMapper = TransactionsViewMapper(
        moneyFormatter = TestMoneyFormatter(),
        timeFormatter = TestTimeFormatter(),
    )

    private lateinit var viewModel: TransactionsViewModel

    @BeforeEach
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        viewModel = TransactionsViewModel(
            savedStateHandle = SavedStateHandle(),
            getTransactions = getTransactions,
            syncTransactions = syncTransactions,
            viewMapper = viewMapper,
        )
    }

    @AfterEach
    fun tearDown() { Dispatchers.resetMain() }

    @Nested
    inner class StateTransitions {

        @Test
        fun `given no data when subscribed then state is Loading then Empty`() = runTest {
            viewModel.state.test {
                assertEquals(TransactionsUiState.Loading, awaitItem())
                getTransactions.emit(emptyList())
                assertEquals(TransactionsUiState.Empty, awaitItem())
                cancelAndIgnoreRemainingEvents()
            }
        }

        @Test
        fun `given transactions when subscribed then state emits Success`() = runTest {
            viewModel.state.test {
                assertEquals(TransactionsUiState.Loading, awaitItem())
                getTransactions.emit(listOf(transaction(id = "tx-1")))
                val state = awaitItem()
                assertIs<TransactionsUiState.Success>(state)
                assertEquals(1, state.transactions.size)
                cancelAndIgnoreRemainingEvents()
            }
        }
    }

    @Nested
    inner class Events {

        @Test
        fun `given transaction tapped when intent then NavigateToDetail event fires`() = runTest {
            viewModel.events.test {
                viewModel.onIntent(TransactionsIntent.TransactionTapped("tx-9"))
                assertEquals(TransactionsEvent.NavigateToDetail("tx-9"), awaitItem())
                cancelAndIgnoreRemainingEvents()
            }
        }

        @Test
        fun `given sync fails when retry then ShowSnackbar event fires`() = runTest {
            syncTransactions.setNext(Result.failure(RuntimeException("boom")))
            viewModel.events.test {
                viewModel.onIntent(TransactionsIntent.RetryClicked)
                val event = awaitItem()
                assertIs<TransactionsEvent.ShowSnackbar>(event)
                cancelAndIgnoreRemainingEvents()
            }
        }
    }
}
```

## ViewMapper test (pure function)

Mappers are the easiest tests to write. No setup, no dispatcher.

```kotlin
class TransactionsViewMapperTest {

    private val mapper = TransactionsViewMapper(
        moneyFormatter = MoneyFormatter(),
        timeFormatter = TimeFormatter(fixedNow = Instant.parse("2025-05-04T12:00:00Z")),
    )

    @Test
    fun `given completed transaction when toUi then status is Success`() {
        val ui = mapper.toUi(transaction(status = TransactionStatus.Completed))
        assertEquals(StatusColor.Success, ui.statusColor)
    }

    @Test
    fun `given failed transaction when toUi then status is Error`() {
        val ui = mapper.toUi(transaction(status = TransactionStatus.Failed("DECLINED")))
        assertEquals(StatusColor.Error, ui.statusColor)
    }

    @Test
    fun `given amount in minor units when toUi then formatted with currency code`() {
        val tx = transaction(amount = Money(amountMinorUnits = 12345, currency = Currency("USD")))
        val ui = mapper.toUi(tx)
        assertEquals("USD 123.45", ui.amountFormatted)
    }
}
```

## Test fixtures

Define builder functions with sensible defaults so tests stay readable.

```kotlin
// In :core:testing or src/test/kotlin/.../Fixtures.kt
fun transaction(
    id: String = "tx-default",
    amount: Money = Money(10000, Currency("USD")),
    merchant: Merchant = Merchant("Test Merchant", mcc = null),
    status: TransactionStatus = TransactionStatus.Completed,
    occurredAt: Instant = Instant.parse("2025-05-04T12:00:00Z"),
    description: String? = null,
) = Transaction(id, amount, merchant, status, occurredAt, description)

fun transactionEntity(
    id: String = "tx-default",
    amountMinor: Long = 10000,
    currency: String = "USD",
    status: String = "COMPLETED",
) = TransactionEntity(
    id = id,
    amountMinor = amountMinor,
    currency = currency,
    merchantName = "Test Merchant",
    merchantMcc = null,
    status = status,
    occurredAtEpochMillis = 1714824000000L,
    description = null,
)

fun networkTransaction(
    id: String = "tx-default",
    status: String = "COMPLETED",
) = NetworkTransaction(
    id = id,
    amountMinor = 10000,
    currency = "USD",
    merchantName = "Test Merchant",
    merchantMcc = null,
    status = status,
    occurredAtIso = "2025-05-04T12:00:00Z",
    description = null,
)
```

Tests then read like specifications:

```kotlin
val tx = transaction(status = TransactionStatus.Pending)  // everything else is default
```

## Fake DataSource pattern

```kotlin
class FakeTransactionLocalDataSource : TransactionLocalDataSource(dao = NoOpDao()) {
    private val state = MutableStateFlow<List<TransactionEntity>>(emptyList())

    override fun observeAll(): Flow<List<TransactionEntity>> = state

    override suspend fun replaceAll(transactions: List<TransactionEntity>) {
        state.value = transactions
    }

    fun emit(items: List<TransactionEntity>) { state.value = items }
    fun snapshot(): List<TransactionEntity> = state.value
}
```

The fake **implements the same contract** as the real DataSource and provides
`emit`/`snapshot` test hooks. The repository under test sees no difference between fake and
real.

## Screenshot tests (Roborazzi)

Cheap regression coverage for UI:

```kotlin
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(qualifiers = "w360dp-h640dp-xxhdpi")
class TransactionsViewScreenshotTest {

    @get:Rule val composeRule = createComposeRule()

    @Test
    fun successState() {
        composeRule.setContent {
            AppTheme {
                TransactionsView(state = PreviewFixtures.successState, onIntent = {})
            }
        }
        composeRule.onRoot().captureRoboImage()
    }

    @Test
    fun emptyState() {
        composeRule.setContent {
            AppTheme {
                TransactionsView(state = TransactionsUiState.Empty, onIntent = {})
            }
        }
        composeRule.onRoot().captureRoboImage()
    }
}
```

Run `./gradlew recordRoborazziDebug` to capture the golden images. CI runs
`verifyRoborazziDebug` to compare against goldens.

## Coverage commands

```bash
# Per-module coverage
./gradlew :feature:transactions:createDebugUnitTestCoverageReport

# Aggregated
./gradlew testDebugUnitTest createDebugUnitTestCoverageReport
```

Report at `feature/transactions/build/reports/coverage/test/debug/index.html`.

The `run-quality-gates.sh` script runs coverage and includes the pass/fail in the report.

## Anti-patterns

| ❌                                                  | ✅                                                          |
|-----------------------------------------------------|-------------------------------------------------------------|
| Mocking everything (incl. repositories)              | Fakes for repos/data sources, MockK for narrow boundaries  |
| Test names like `testTransactionLoad()`             | `` `given X when Y then Z` `` backtick strings              |
| One huge `@Test fun testEverything()`               | One scenario per `@Test`, grouped via `@Nested`             |
| Calling `runBlocking` instead of `runTest`           | `runTest` from kotlinx-coroutines-test                      |
| `Thread.sleep(1000)` waiting for a Flow             | `turbine`'s `awaitItem()`                                   |
| Hardcoded test data with magic numbers              | Builder functions with named defaults                       |
| Testing private methods directly                    | Test through the public API                                 |
| Tests that depend on test order                     | Each `@Test` is independent — no shared mutable state       |
| Using `Dispatchers.IO` in tests                     | `UnconfinedTestDispatcher` injected                         |

## See also

- The project-wide `testing` skill — pyramid, fixtures, CI commands.
- `domain-layer.md` — what use case tests verify.
- `data-layer.md` — what repository tests verify.
- `presentation-layer.md` — what ViewModel tests verify.
