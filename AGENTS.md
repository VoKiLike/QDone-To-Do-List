# QDone — entry instructions for coding agents

Read [AGENT_ENTRYPOINT_RU.md](AGENT_ENTRYPOINT_RU.md) first, then only the architecture, design and tests relevant to the assigned change. Follow the user's latest task and the repository's established behavior. Treat historical QA as historical, not proof of the current commit.

## Boundaries
- Work only on `preview/qdone-0.6` or an isolated branch/check-out based on it. Do not merge to main, force-push, tag, change production package/signature or publish a release without the owner's explicit instruction.
- Main `7a7f7881b4f11cda9a896bb55f84300a5bda84c8` (0.5.12+62) is a reference for compatibility, old behavior and migration, not a destination for edits.
- Android first, including Huawei/EMUI without Google services. Do not claim on-device behavior without a physical test. Keep data local. Do not bundle or commit private KEEPER weights, tokenizer, datasets, user exports, profiles, keystores or credentials. Preserve accepted complete-set manifests and old working model installation; explicit validated replacement only.
- No task mutation directly from a rendering widget or model output. Use the existing task transaction, reminder reconciliation and completion history. Assistant proposals require explicit review and a user tap on the current fully resolved, editable card or the normal form. Never save from typed confirmation alone. Release APK must not have INTERNET permission; model download routes via explicit external browser action only, and require an approved configured source.
- Preserve the original calendar-day overdue rule, schema/import compatibility, haptic feedback and intentional classic vs modern appearance. Do not globally restyle or replace functioning sections without evidence/need.

## Working method
1. Inspect actual branch/commit and relevant code/tests; use entry point for navigation, not as evidence of completion. Search named classes/symbols rather than relying on stale line numbers.
2. In parallel work, agree on file ownership; isolate changes and communicate shared interface changes. Add/update tests for each behavior, including failure, accessibility and lifecycle edges. Prefer minimal fixes over sweeping rewrites.
3. Run formatter on changed Dart files, `flutter analyze`, `flutter test`, and relevant Python/Kotlin checks; run the signed Preview build via [workflow](docs/PREVIEW_GIT_WORKFLOW_RU.md) if SDK and original signing identity are available. Clearly distinguish not run, blocked, failed, and passed. Hardware/overnight, launcher, frame timing and migration acceptance must be performed on the actual device.
4. **Before handoff**, update the affected rows in [AGENT_ENTRYPOINT_RU.md](AGENT_ENTRYPOINT_RU.md), the canonical architecture/design/readiness documents as applicable, and the change log. Record what was actually changed (symbol/file + test), new invariants/limitations, and what remains. Subagents must do this in their scoped notes; the integrator reconciles those notes and the entry point after all changes. For code-only fixes not changing entry points, record the test result and why no map change was necessary. No full rewrite for a trivial change.
5. Provide one cumulative commit/bundle and concise handoff. No generated APK, private local model material or secret in Git. Review staged paths and test evidence before export.

See [design system](docs/DESIGN_SYSTEM_RU.md), [architecture](docs/ARCHITECTURE_RU.md), [release gates](docs/RELEASE_READINESS_RU.md).

Изменения установщика KEEPER: сверить [контракт пакета](docs/preview/KEEPER_SIGNED_PACK_RU.md). Никогда не включать закрытый ключ или веса в Git, APK и публичные артефакты.
