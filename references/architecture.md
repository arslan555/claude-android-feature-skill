# Architecture Overview

> Read this before any other reference. It frames the *why* behind every other rule.

## Three layers, one direction

The feature follows the **official Android architecture guidance** with **Clean Architecture
discipline** at the layer boundaries:

```
┌──────────────────────────────────────────────────────────────────┐
│  UI Layer (Compose)                                              │
│  Stateless composables ← state ← Stateful Screen ← ViewModel     │
└──────────────────────────────────────────────────────────────────┘
                              ▲
                              │  StateFlow<UiState>, Channel<Event>
                              │
┌──────────────────────────────────────────────────────────────────┐
│  Presentation Layer                                              │
│  ViewModel — owns state, processes Intents, calls UseCases       │
└──────────────────────────────────────────────────────────────────┘
                              ▲
                              │  suspend fun / Flow<T>
                              │
┌──────────────────────────────────────────────────────────────────┐
│  Domain Layer (pure Kotlin)                                      │
│  Models · Repository interfaces · UseCases · Mappers             │
└──────────────────────────────────────────────────────────────────┘
                              ▲
                              │  interface contracts (DIP)
                              │
┌──────────────────────────────────────────────────────────────────┐
│  Data Layer                                                      │
│  RepositoryImpl · DataSources (Remote, Local) · DTOs · Entities  │
└──────────────────────────────────────────────────────────────────┘
                              ▲
                              │
                  ┌──────────────────────┐
                  │  Network · Database  │
                  └──────────────────────┘
```

## Three rules, no exceptions

1. **Higher layers depend on lower layers.** UI → Presentation → Domain → Data. The arrow
   never reverses; never have Domain reach into Presentation, never have Data import a
   ViewModel.
2. **Lower layers depend on lower-layer abstractions.** Domain defines the `Repository`
   interface; Data implements it. The Domain has no idea Ktor or Room exist.
3. **Events flow down, data flows up.** User intents flow down through the layers; data
   flows up as `Flow<T>` or `suspend` returns. This is **Unidirectional Data Flow (UDF)** and
   it is non-negotiable.

## Reactive by default

The codebase is reactive end-to-end:

- **Reads return `Flow<T>`.** The local database is the source of truth; a remote sync
  writes into the local DB; the `Flow` re-emits and the UI updates. The user sees stale
  data, not an empty screen, when the network is slow.
- **Writes are `suspend fun … : Result<T>`.** Failure is a value (not an exception) when it
  is an expected outcome (network down, validation failed). Real bugs still throw.
- **State is a single `StateFlow<UiState>`.** The View renders `state` exhaustively via
  `when (state)`. There are no half-states or partial-update side channels.
- **One-shot effects (navigation, snackbar) go through a `Channel<Event>.receiveAsFlow()`.**
  These do not survive process death; they are not part of the restorable UI.

## Offline-first

Every feature with both remote and local data follows the same recipe:

1. **Local DB (Room) is the source of truth.** UI reads from Room only.
2. **`syncXxx()` writes to Room.** Any remote source (Ktor, push, WebSocket) is a
   *cache filler*, not a read source.
3. **Errors during sync do not kill reads.** A network failure shows the cached list, not
   an error screen. Sync errors surface via `Result<Unit>` to the ViewModel.

This pattern is straight from Now in Android's `OfflineFirstNewsRepository` and is
particularly important in fintech: users must always be able to see their last-known
balance even on a flaky train Wi-Fi.

Detail in `data-layer.md`.

## Why "Clean Architecture" (relaxed)

The project is **not** a textbook Clean Architecture (no separate `entities` / `interactors`
/ `controllers` / `presenters` rings). It is the official Android layered architecture with
two Clean ideas borrowed:

1. **Dependency inversion at the data boundary** — the Domain owns the `Repository`
   interface, the Data owns the implementation.
2. **Use cases as the unit of business logic** — one class per operation, `operator fun
   invoke`. Use cases are *optional*: skip them when the ViewModel would just delegate to a
   single repository call. Add them when (a) the operation combines multiple repositories,
   (b) it applies business rules, or (c) it is reused in two or more ViewModels.

NIA's note (worth quoting in spirit): "the official Android architecture is different from
other architectures, such as 'Clean Architecture'. Concepts from other architectures may not
apply here, or be applied in different ways."

We **do not** introduce extra layers (`Interactor`, `Presenter`, `Controller`) because they
add ceremony without value in a Compose + ViewModel codebase.

## What lives where — at-a-glance

| Concern                          | Layer          | Class type                       |
|----------------------------------|----------------|----------------------------------|
| Money formatting, time-ago text  | Presentation   | `ViewMapper` (or VM private fn)  |
| ISO currency validation          | Domain         | `UseCase` (Fail Fast)            |
| Mapping API field names          | Data           | DTO `@SerialName` + ext fn       |
| Caching policy, sync orchestration | Data         | `RepositoryImpl`                 |
| "Should I show MFA?" decision    | Domain         | `UseCase`                        |
| "Should I show a spinner?" decision | Presentation | `ViewModel` → `UiState.Loading`  |
| Navigating to detail screen      | Presentation   | `Event` → `Screen` → `NavController` |

When in doubt: ask which layer would still need this code if you swapped Compose for Views,
Ktor for any other HTTP client, Hilt for Koin. Domain code survives all three swaps. Data
code survives the Compose swap. Presentation survives the network/storage swap. UI survives
only itself.

## Companion reading

- `modularization.md` — single module vs api/impl split
- `domain-layer.md` — model, repository interface, use case, mapper
- `data-layer.md` — DTO, entity, datasources, offline-first repository
- `presentation-layer.md` — ViewModel, StateFlow, stateIn
- `mvi-contract.md` — UiState / Intent / Event / ViewMapper rules
