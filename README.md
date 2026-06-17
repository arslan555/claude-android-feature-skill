# android-feature

A **plug-and-play Claude skill** that builds production-grade Android features end-to-end — Kotlin, Jetpack Compose, Hilt, MVI, offline-first — following a Clean Architecture blueprint derived from [Now in Android](https://github.com/android/nowinandroid).

Drop it into any Android project's `.claude/skills/` directory. No project-specific configuration required; all code uses `<org>/<feature>/<Noun>` placeholders that get substituted at generation time.

---

## What it does

Generates a complete, layered feature from one prompt: domain (models, repository interfaces, use cases) → data (DTOs, Room entities, data sources, offline-first repository) → presentation (MVI: UiState/Intent/Event/ViewModel/ViewMapper) → UI (stateful Screen + stateless previewable View) → DI (Hilt) + type-safe Compose navigation. Ships with 19 reference guides, 25 file templates, quality rubrics, and runnable scripts.

---

## Install

```bash
# Per-project
cp -r android-feature /path/to/project/.claude/skills/

# Or globally for Claude Desktop
#   macOS:   ~/Library/Application Support/Claude/skills/
#   Windows: %APPDATA%\Claude\skills\
#   Linux:   ~/.config/Claude/skills/
```

Restart Claude, then invoke with `/android-feature`.

---

## Token usage (measured, not estimated)

The skill is a **router + on-demand library**. Activating it loads only `SKILL.md` (~3.6K). References, templates, and eval files load *individually* as Claude needs them — you pay only for what a given task touches.

| What you ask for | Files loaded | Tokens |
|------------------|--------------|--------|
| Skill activation only | SKILL.md | **~3.6K** |
| One reference (e.g. "show mvi-contract") | SKILL.md + 1 ref | **~5–7K** |
| Single layer (e.g. "generate domain only") | SKILL.md + layer ref + layer templates | **~7–9K** |
| Backend (domain + data) | SKILL.md + 2 refs + templates | **~14–18K** |
| **Standard full feature** | SKILL.md + ~8 core refs + templates | **~25–32K** |
| Full feature + tests + benchmarks | + testing, benchmarking, screenshot refs + templates | **~40–48K** |
| **"Complete with all references"** | Everything (refs + templates + eval + config) | **~74K** |

Per-reference cost: software-design 4.0K · testing 3.6K · data-layer 3.5K · mvi-contract 3.0K · ui-compose 2.9K · presentation-layer 2.9K · package-layout 2.8K · performance 2.6K · domain-layer 2.5K · quality-gates 2.4K · navigation 2.2K · benchmarking 2.1K · dependency-injection 2.0K · architecture 2.0K · security 1.6K · modularization 1.6K · screenshot-testing 1.5K · library-map 1.4K · anti-patterns 5.1K (lookup table).

**The lever that matters:** templates are reusable. Once Claude has loaded the template set in a session, subsequent features in that same session reuse them — the marginal cost of feature #2 is mostly the new business logic, not the scaffolding.

---

## Commands

| Use case | Prompt | Approx. tokens |
|----------|--------|----------------|
| **Full feature** | `Build [Feature]` | ~25–32K |
| Full + verify against design rules | `Build [Feature], then check it against software-design and quality-gates` | ~32–40K |
| Everything (tests, benchmarks, all refs) | `Build [Feature] complete with all references` | ~74K |
| Minimal (no tests/benchmarks) | `Build [Feature], skip benchmarking and screenshot tests` | ~18–22K |
| Multi-module (api/impl split) | `Build [Feature] as an api/impl module split` | ~30K |
| Domain layer only | `Generate the domain layer for [Feature]` | ~7–9K |
| Data layer only | `Generate the data layer for [Feature] (domain already exists)` | ~9–12K |
| Presentation only | `Generate the MVI presentation layer for [Feature]` | ~9–11K |
| UI only | `Generate the Compose Screen + View for [Feature]` | ~7–9K |
| DI + navigation only | `Generate the Hilt module and navigation for [Feature]` | ~6–8K |
| Add tests | `Write unit tests for [Feature] targeting 85% coverage` | ~6–8K |
| Add benchmarking | `Add micro + macro benchmarks for [Feature]` | ~5–7K |
| Add offline-first | `Convert [Feature]'s data layer to offline-first` | ~6–8K |
| Fix one file | `Fix [Feature]'s ViewModel: [describe the issue]` | ~5–7K |
| Read a reference | `Show me [reference-name]` (no code) | ~5–7K |
| Templates only | `Show me the feature templates` | ~14K (all) |
| Verify existing code | `Verify [Feature] against the quality-gates checklist` | ~6–8K |

Reference names: `architecture`, `modularization`, `package-layout`, `domain-layer`, `data-layer`, `presentation-layer`, `mvi-contract`, `ui-compose`, `navigation`, `dependency-injection`, `software-design`, `quality-gates`, `testing`, `screenshot-testing`, `benchmarking`, `performance`, `security`, `anti-patterns`, `library-map`.

---

## The blueprint (what gets generated)

For a feature `transactions` in `:feature:transactions`, package `com.<org>.feature.transactions`:

```
presentation/
├── screen/      TransactionsScreen.kt (stateful) + TransactionsView.kt (stateless)
├── viewmodel/   TransactionsViewModel.kt
├── state/       TransactionsUiState.kt (sealed)
├── intent/      TransactionsIntent.kt (sealed)
├── event/       TransactionsEvent.kt (sealed, one-shot)
└── viewmapper/  TransactionsViewMapper.kt
domain/
├── model/       pure Kotlin
├── repository/  interfaces only
├── usecase/     one operation per class, operator fun invoke
└── mapper/
data/
├── repository/  OfflineFirstTransactionsRepository.kt
└── datasource/
    ├── network/ RemoteDataSource + Api + dto/
    └── local/   LocalDataSource + Dao + entity/
di/              TransactionsModule.kt (Hilt)
navigation/      TransactionsNavigation.kt (@Serializable routes)
```

---

## Non-negotiable rules the skill enforces

- Domain has **zero Android imports** (pure Kotlin).
- DTOs and Entities are `internal`; domain models are `public`.
- Mappers are **extension functions**, never methods on the DTO/Entity.
- Repository is `@Singleton`, **offline-first** (Flow from local DB; writes sync to local first).
- Dispatchers are **injected** via qualifier — never hardcoded `Dispatchers.IO`.
- ViewModel exposes **only** `StateFlow<UiState>` via `stateIn(viewModelScope, WhileSubscribed(5_000), Loading)`.
- State / Intent / Event are **sealed**; `when` is exhaustive.
- One-shot effects via `Channel(BUFFERED).receiveAsFlow()`.
- Screen uses `collectAsStateWithLifecycle()`, never `collectAsState()`.
- View is **stateless** with `@PreviewLightDark` for each meaningful state.
- Hilt **binds interfaces**, never concrete classes.
- Navigation routes are `@Serializable`; features expose `NavGraphBuilder.<feature>Screen(...)`.
- No `LiveData`, anywhere. `StateFlow` always.

---

## What's inside

```
android-feature/
├── SKILL.md            router + the 6-step recipe + hard rules
├── references/         19 deep-dive guides (load on demand)
├── templates/          25 .template files (domain/data/presentation/ui/di/nav/test/benchmark)
├── config/             starter detekt.yml + libs.versions.toml (zero authoring to adopt)
├── eval/               pre-PR checklist, architecture-fitness questions, 0–48 scored rubric
├── .github/workflows/  CI: skill-validation + android-quality-gates (see .github/README.md)
└── scripts/
    ├── scaffold-feature.sh      generates the empty file skeleton
    └── run-quality-gates.sh     build + detekt + lint + tests + coverage → Markdown report
```

**Scripts:**
```bash
./scripts/scaffold-feature.sh transactions Transaction --org=acme
./scripts/run-quality-gates.sh transactions          # add --bench for macrobenchmarks
```

---

## Quality bar

A feature is "done" when it passes the 6 gates in `references/quality-gates.md`:
1. SOLID / KISS / DRY / YAGNI review
2. Detekt (Kotlin static analysis)
3. Android Lint
4. Security review (no logged secrets, encrypted storage, validated deep links)
5. Compose quality (lifecycle-aware collection, stateless previews, lazy lists)
6. Build verification

Score it with `eval/quality-rubric.md` (12 axes × 0–4 = max 48).

---

## Customizing for your project

The skill is generic by design. To adapt:
- **Org/package:** pass `--org=yourorg` to the scaffold script, or tell Claude your package root.
- **Build flavors:** examples use `debug`; if you have a `dev` flavor, the variant becomes `devDebug`, etc.
- **Convention plugins:** the modularization guide assumes `build-logic` convention plugins (NiA-style). Substitute your own plugin aliases.
- **DI:** this skill is Hilt-based. A KMP/iOS target needs a JVM-independent DI (e.g. Koin) — out of scope here.

---

## Scope

**In scope:** single-platform Android feature development, generation through quality verification.

**Out of scope (handle with your own process or other skills):** git/PR workflow, peer code-review process, cross-feature microfrontend contracts, KMP/multiplatform. The skill stays focused on building one feature well.

---

## Maintaining this skill

This is a **blueprint** — keep it project-agnostic. When editing, never reintroduce
company/app/module names; always use the placeholders `<org>`, `<feature>`, `<Noun>`, and
`:<module>:`. Examples use the flavorless `debug`/`release` variants; mention product flavors
as optional rather than hardcoding them. The `skill-validation` CI workflow enforces this
(it fails the build on any project-specific leak).

## Credits & license

Architecture derived from [android/nowinandroid](https://github.com/android/nowinandroid) (Apache-2.0). Further reading:
- [Now in Android — Architecture Learning Journey](https://github.com/android/nowinandroid/blob/main/docs/ArchitectureLearningJourney.md)
- [Android architecture guide](https://developer.android.com/topic/architecture)
- [WhileSubscribed(5000) deep-dive](https://blog.p-y.wtf/whilesubscribed5000)

Released under Apache-2.0 (see `LICENSE`).
