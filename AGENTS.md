# QDone — entry instructions for coding agents

Read [AGENT_ENTRYPOINT_RU.md](AGENT_ENTRYPOINT_RU.md) first, then only the architecture, design and tests relevant to the assigned change. Follow the user's latest task and the repository's established behavior. Treat historical QA and release notes as historical, not proof of the current commit.

## Boundaries

- **QDone 1.0.1+64 is the stable release on `main`** (KEEPER patch over `1.0.0`, annotated tag `v1.0.1`; Universal versionCode `64`, ARM64 split `2064`; same production key and certificate as `1.0.0`). The previous main is archived as branch `archive/qdone-0.5.12` and tag `v0.5.12` at `7a7f7881b4f11cda9a896bb55f84300a5bda84c8` (0.5.12+62). The Preview branch `preview/qdone-0.6` remains a separate development branch with package `com.volkoweb.qdone.preview.v3`.
- Work on an isolated branch based on `main` (or on the Preview branch for Preview-only work). Do not merge to `main`, force-push, rewrite tags, change the production applicationId or signing key, or publish a release without the owner's explicit instruction.
- Never commit production keystores, signing passwords, `QDONE_RELEASE_*` values, private KEEPER weights, tokenizer payloads, datasets, user exports or profiles. The production signing key is stored outside Git; its public certificate SHA-256 is `48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631`. Release builds require `QDONE_RELEASE_*` environment variables via [BUILD_RELEASE_RU.md](docs/BUILD_RELEASE_RU.md); never silently replace production signing with debug/Preview keys.
- Android first, including Huawei/EMUI without Google Services. Do not claim on-device behavior without a physical test. Keep data local. Release APK must not declare `INTERNET`; model installation uses a locally chosen signed `.qkeeper`, and external links open only by an explicit user action from approved metadata.
- No task mutation directly from a rendering widget or model output. Use the existing task transaction, reminder reconciliation and completion history. Assistant proposals require explicit review and a user tap on the current fully resolved, editable card or the normal form. Never save from typed confirmation alone.
- Preserve the original calendar-day overdue rule, schema/import compatibility, haptic feedback and intentional classic vs modern appearance. Do not globally restyle or replace functioning sections without evidence/need. KEEPER package changes must follow [KEEPER_LITE_RU.md](docs/KEEPER_LITE_RU.md) and keep legacy 0.9/0.11 pins and signed `QKEEPER-SIGNED-1` verification intact.

## Working method

1. Inspect actual branch/commit and relevant code/tests; use the entry point for navigation, not as evidence of completion. Search named classes/symbols rather than relying on stale line numbers.
2. In parallel work, agree on file ownership; isolate changes and communicate shared interface changes. Add/update tests for each behavior, including failure, accessibility and lifecycle edges. Prefer minimal fixes over sweeping rewrites.
3. Run the formatter on changed Dart files, `flutter analyze`, `flutter test`, and `:app:testReleaseUnitTest` (with `-PqdoneKeeperLite=true` for KEEPER sources); run relevant Python/Kotlin/KEEPER host checks. For a release build use [tooling/build_release_1.0.1.ps1](tooling/build_release_1.0.1.ps1) with `QDONE_RELEASE_*` and verify with [verify-release-1.0.1.ps1](docs/android-qa/verify-release-1.0.1.ps1). Clearly distinguish not run, blocked, failed, and passed. Hardware/overnight, launcher, frame timing and migration acceptance must be performed on the actual device — an emulator is not a physical test.
4. **Before handoff**, update the affected rows in [AGENT_ENTRYPOINT_RU.md](AGENT_ENTRYPOINT_RU.md), the canonical architecture/design/readiness documents as applicable, and [CHANGELOG.md](CHANGELOG.md). Record what was actually changed (symbol/file + test), new invariants/limitations, and what remains. Subagents must do this in their scoped notes; the integrator reconciles those notes and the entry point after all changes. For code-only fixes not changing entry points, record the test result and why no map change was necessary. No full rewrite for a trivial change.
5. Provide one cumulative commit/bundle and a concise handoff. No generated APK, private local model material or secret in Git. Review staged paths and test evidence before export.

See [design system](docs/DESIGN_SYSTEM_RU.md), [architecture](docs/ARCHITECTURE_RU.md), [build and release](docs/BUILD_RELEASE_RU.md), [release gates](docs/RELEASE_READINESS_RU.md).

Изменения установщика KEEPER: сверить [KEEPER Lite](docs/KEEPER_LITE_RU.md). Никогда не включать закрытый ключ, веса или пароли в Git, APK и публичные артефакты.
