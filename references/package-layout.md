# Package Layout (Authoritative)

For every feature `<name>` in module `:feature:<name>` (or `:feature:<name>:impl`), the
package root is `com.<org>.feature.<name>` and the layout is **exactly** as follows.

## Tree

```
com.<org>.feature.transactions/
│
├── presentation/
│   ├── screen/
│   │   ├── TransactionsScreen.kt          ← Stateful — collects ViewModel, side-effects, navigation
│   │   └── TransactionsView.kt            ← Stateless — pure rendering, fully previewable
│   ├── viewmodel/
│   │   └── TransactionsViewModel.kt       ← @HiltViewModel, owns state, processes Intents
│   ├── state/
│   │   └── TransactionsUiState.kt         ← Sealed interface — single source of truth for the View
│   ├── intent/
│   │   └── TransactionsIntent.kt          ← Sealed — every user action on the screen
│   ├── event/
│   │   └── TransactionsEvent.kt           ← Sealed — one-shot side-effects (navigate, snackbar, dial)
│   └── viewmapper/
│       └── TransactionsViewMapper.kt      ← Domain → UiModel (UI-shaped data, formatted strings)
│
├── domain/                                ← May live in `:core:domain` if shared
│   ├── model/
│   │   ├── Transaction.kt                 ← Immutable data class
│   │   └── TransactionStatus.kt           ← sealed interface
│   ├── repository/
│   │   └── TransactionRepository.kt       ← interface ONLY
│   ├── usecase/
│   │   ├── GetTransactionsUseCase.kt      ← One operation per file
│   │   ├── GetTransactionDetailUseCase.kt
│   │   └── SubmitTransactionUseCase.kt
│   └── mapper/
│       └── (rare — cross-domain mapping only)
│
├── data/                                  ← May live in `:core:data` if shared
│   ├── repository/
│   │   └── OfflineFirstTransactionRepository.kt   ← implements domain interface
│   └── datasource/
│       ├── network/
│       │   ├── TransactionRemoteDataSource.kt     ← Ktor wrapper
│       │   ├── HttpClientFactory.kt               ← configures Ktor HttpClient
│       │   └── dto/
│       │       ├── NetworkTransaction.kt          ← @Serializable + @SerialName
│       │       └── NetworkTransactionMapper.kt    ← extension fn: toDomain(), toEntity()
│       └── local/
│           ├── TransactionLocalDataSource.kt      ← DAO wrapper, returns Entities
│           ├── TransactionDao.kt                  ← @Dao Room
│           └── entity/
│               ├── TransactionEntity.kt           ← @Entity + @PrimaryKey
│               └── TransactionEntityMapper.kt     ← extension fn: toDomain()
│
├── di/
│   └── TransactionsModule.kt              ← @Module @InstallIn(SingletonComponent::class)
│
└── navigation/
    └── TransactionsNavigation.kt          ← @Serializable routes + NavGraphBuilder ext
```

## Rule table

The rules are non-negotiable. Detekt and the `run-quality-gates.sh` script enforce most of
them automatically.

| Layer        | Sub-package         | Contains                                                | Must NOT contain                            |
|--------------|---------------------|---------------------------------------------------------|---------------------------------------------|
| Presentation | `screen/`           | `<Feature>Screen` + `<Feature>View`                     | DI modules, repository code                 |
| Presentation | `viewmodel/`        | `@HiltViewModel`, exposes `StateFlow<UiState>`          | Compose imports                             |
| Presentation | `state/`            | `<Feature>UiState` sealed interface + UI models         | Domain types (use ViewMapper)               |
| Presentation | `intent/`           | `<Feature>Intent` sealed interface                      | Logic                                       |
| Presentation | `event/`            | `<Feature>Event` sealed (one-shot effects)              | State persistence                           |
| Presentation | `viewmapper/`       | `Domain → UiModel` mappers                              | Network/DB calls                            |
| Domain       | `model/`            | data classes + sealed interfaces, immutable             | Android, Compose, Room, Ktor            |
| Domain       | `repository/`       | repository INTERFACES only                              | Implementations                             |
| Domain       | `usecase/`          | one operation per class, `operator fun invoke`          | Android framework, data types               |
| Domain       | `mapper/`           | Cross-domain mappers (rare)                             | Network/DB types                            |
| Data         | `datasource/network` | `RemoteDataSource` + `Api` + `dto/`                    | Domain types in DTOs                        |
| Data         | `datasource/local`  | `LocalDataSource` + `Dao` + `entity/`                   | Domain types in Entities                    |
| Data         | `repository/`       | `OfflineFirst<Feature>Repository` (single class)        | Multiple repos for one aggregate            |
| DI           | `di/`               | One Hilt module per feature                             | Conditional bindings without justification  |
| Navigation   | `navigation/`       | `@Serializable` routes + `NavGraphBuilder` extensions   | Composables                                 |

## Visibility

| Type                                | Visibility |
|-------------------------------------|------------|
| Domain models, sealed states        | `public`   |
| Repository **interface**            | `public`   |
| Repository **implementation**       | `internal` |
| Use cases                           | `public`   |
| DTOs (`@Serializable`)              | `internal` |
| DTO mapper extension fns            | `internal` |
| Entities (`@Entity`)                | `internal` |
| Entity mapper extension fns         | `internal` |
| `Api` interface (Ktor)          | `internal` |
| `RemoteDataSource`, `LocalDataSource` | `internal` |
| `Dao`                               | `internal` |
| `Screen` composable                 | `public`   |
| `View` composable                   | `internal` (or private when only used inside Screen) |
| `ViewModel`                         | `public`   |
| Hilt `@Module`                      | `internal abstract class` |
| Navigation routes (`@Serializable`) | `public`   |
| `NavGraphBuilder.<feature>Screen()` | `public`   |

If you cannot make something `internal`, document why in a comment.

## Naming conventions

| Element                  | Convention                                | Example                                |
|--------------------------|-------------------------------------------|----------------------------------------|
| Use case                 | `VerbNounUseCase`                         | `GetUserProfileUseCase`                |
| Repository interface     | `NounRepository`                          | `TransactionRepository`                |
| Repository impl          | `OfflineFirstNounRepository`              | `OfflineFirstTransactionRepository`    |
| Remote data source       | `NounRemoteDataSource`                    | `TransactionRemoteDataSource`          |
| Local data source        | `NounLocalDataSource`                     | `TransactionLocalDataSource`           |
| ViewModel                | `FeatureNameViewModel`                    | `TransactionsViewModel`                |
| UiState                  | `FeatureNameUiState` (sealed)             | `TransactionsUiState`                  |
| Intent                   | `FeatureNameIntent` (sealed)              | `TransactionsIntent`                   |
| Event                    | `FeatureNameEvent` (sealed)               | `TransactionsEvent`                    |
| ViewMapper               | `FeatureNameViewMapper`                   | `TransactionsViewMapper`               |
| Screen composable        | `FeatureNameScreen`                       | `TransactionsScreen`                   |
| View composable          | `FeatureNameView`                         | `TransactionsView`                     |
| DTO                      | `Network<Noun>` or `<Noun>Dto`            | `NetworkTransaction`                   |
| Entity                   | `<Noun>Entity`                            | `TransactionEntity`                    |
| DAO                      | `<Noun>Dao`                               | `TransactionDao`                       |
| API interface            | `<Noun>Api`                               | `TransactionApi`                       |
| Hilt module              | `<Feature>Module`                         | `TransactionsModule`                   |
| Navigation route         | `<Feature><Subscreen>Route`               | `TransactionsListRoute`, `TransactionDetailRoute` |
| Test class               | `<ClassUnderTest>Test`                    | `GetTransactionsUseCaseTest`           |
| Test method              | `given X when Y then Z` (backticks)       | `` `given valid id when invoke then returns transaction` `` |

## Plural vs singular

- **Feature folder name**: plural when the screen shows a list (`transactions/`), singular
  when it shows one entity (`profile/`, `transaction-detail/`).
- **Domain model**: always singular (`Transaction`, `Profile`, never `Transactions`).
- **Repository**: singular (`TransactionRepository`, never `TransactionsRepository`).
- **DAO / Entity**: singular (`TransactionEntity`, `TransactionDao`).

The feature is plural; the domain is singular.

## When code lives in `:core:domain` or `:core:data`

If two or more features share the same domain entity (e.g. `User`, `Account`, `Currency`):

1. Move models, repository interfaces, and use cases into `:core:domain`.
2. Move DTOs, entities, and `OfflineFirst<X>Repository` into `:core:data`.
3. The feature module retains only `presentation/`, `di/`, `navigation/`.

This is **promotion**, not duplication. Don't pre-empt promotion: start in the feature, move
when the second feature needs it.

## Banned package names

These are common naming mistakes that produce confusing layouts:

- ❌ `helpers/`, `utils/`, `common/` — use specific names: `formatting/`, `validation/`, `extensions/`.
- ❌ `manager/`, `service/` — too vague. Use `repository/`, `usecase/`, `controller/` (rare).
- ❌ `models/` at the feature root — split into `domain/model/`, `data/.../dto/`, `data/.../entity/`, `presentation/state/`.
- ❌ `interfaces/`, `abstractions/` — interfaces live next to their domain, not in a separate folder.
- ❌ `impl/` next to `repository/` — `OfflineFirst<X>Repository` is the impl name; no folder needed.

## See also

- `architecture.md` — why this layout exists
- `domain-layer.md` — what goes in `domain/`
- `data-layer.md` — what goes in `data/`
- `presentation-layer.md` — what goes in `presentation/`
- `mvi-contract.md` — the State/Intent/Event/ViewMapper contract
- `templates/` — copy-paste skeletons matching this layout
