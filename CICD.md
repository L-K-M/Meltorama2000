# CI/CD

Every workflow carries the family contract: least-privilege `permissions:`,
an explicit `concurrency:` group, `timeout-minutes:` on every job, and
`gradle/actions/wrapper-validation` before anything executes the wrapper
(supply-chain gate against a tampered `gradle-wrapper.jar`).

**Mac jobs.** GitHub has few Mac machines, so the Mac jobs run only for releases and
when started by hand (`gh workflow run ci.yml --ref <branch>`). On pull requests and
pushes to `main` they are skipped.

## Workflows

### ci.yml — CI
- **Triggers:** push to `main`, `v*` tags, every PR, manual dispatch. The
  `macos` and `ios` jobs run only for releases and manual dispatch.
- **Permissions:** `contents: read`.
- **Concurrency:** `ci-${{ github.ref }}`; cancels superseded **PR** runs
  only — never an in-progress `main` run, because a permanently "cancelled"
  main commit masks breakage and breaks bisection.
- The `ios` job on macos-latest generates the Xcode project and checks
  the unsigned iPhone build and its bundled resources within 25 minutes.
  Signing and the on-device checks in [ios/README.md](ios/README.md)
  run locally. CI does not distribute an iOS app.
- **Job `android`** (45 min cap): checkout → license statement greps →
  wrapper-validation → Temurin JDK 17 → setup-gradle → `./gradlew
  testDebugUnitTest lintDebug assembleDebug` → third-party notices check on
  the APK (`scripts/android_notices.py check` and `scan`) → upload
  `goo-debug-<sha>` APK artifact (14-day retention,
  `if-no-files-found: error`).
- No Android SDK install step: the ubuntu runner image ships the SDK, and
  AGP resolves `compileSdk android-37.0` against it (paired with
  `android.suppressUnsupportedCompileSdk` in `gradle.properties`). If the
  runner image ever drops the SDK, add `android-actions/setup-android`.

### release.yml — Release
- **Trigger:** pushed `v*` tag. **Permissions:** `contents: read` by default;
  only the publish job receives `contents: write`.
- **Concurrency:** no cancellation — a half-cancelled publish is worse than
  a slow one.
- Trust split: read-only build jobs check out without persisted
  credentials. The Android job validates the wrapper, enforces the
  tag↔versionName gate, re-proves the license statements and
  `testDebugUnitTest lintDebug`, runs `assembleRelease`, checks the APK's
  third-party notices, and uploads `dist/meltorama-vX.Y.Z.apk` + `.sha256`.
  The `macos` job runs `scripts/test-macos.sh` and `scripts/build-macos.sh
  --universal`, checks `LICENSE` and `THIRD_PARTY_NOTICES.txt` inside the app
  and zip, and uploads `dist/meltorama-X.Y.Z-macos-universal.zip` +
  `.sha256`. A separate write-capable publish job waits for both, downloads
  only those artifacts and creates the GitHub Release, titled
  `Meltorama vX.Y.Z`, with generated notes. Every action in this privileged
  workflow is pinned to a verified immutable commit. `vX.Y.Z-rc.1`-style tags auto-mark as pre-release.
- **Signing:** both build types use the checked-in `app/debug.keystore`
  (see `docs/decisions/0002`). No signing secrets exist. Sideload-only by
  design; a future switch to a real key breaks upgrades for every
  installed user and must be treated as a product decision.

### zai-code-review.yml — GLM PR Review
- **Trigger:** `pull_request_target` (opened, reopened, synchronize,
  ready_for_review) — secrets are available to the job, hence the guards.
- **Guards:** runs only for non-draft PRs whose head repo IS this repo —
  fork PRs never see the secret or the write-capable token. The action is
  pinned to an immutable commit of `L-K-M/zai-code-review`. The workflow
  records the verified release tag beside its pin; verify SHA↔tag before
  bumping with `git ls-remote` against that upstream tag.
- **Concurrency:** keyed on the PR number (for `pull_request_target`,
  `github.ref` is the base branch and would collide across PRs); superseded
  reviews of an outdated diff are cancelled.
- **Graceful degradation:** if the `ZAI_API_KEY` secret is absent the job
  logs a skip and stays green.
- **Trust boundary:** the guard is same-repo, not admin-only — anyone with
  push access effectively hands `ZAI_API_KEY` and a write token to the
  pinned action. That is why the commit pin matters.

The reviewer starts requests at 12500 patch characters with a 330-minute step
budget and a 340-minute job backstop. Native Mac port PR #116 timed out after
170 minutes while reaching only chunk 11 of 23: repeated 25000-character
requests exhausted the output budget before retrying smaller sections.
Completed chunks are not checkpointed. The first full scan must finish before
hybrid follow-ups can reuse its baseline; scope/model labels cannot change
chunk size or reasoning effort. Those inputs belong to the trusted base
workflow, so changing them on an open PR's branch does not adjust that PR's
`pull_request_target` run. The pinned splitter plans 49 requests for the
final port; eleven successful smaller fallback requests averaged 5.9 minutes,
projecting about 289 minutes. The budget includes about 41 minutes of margin,
without guaranteeing completion. The workflow is the source of truth for these
values; keep this explanation in step when tuning it. After merging a tuning
change, push or reopen the affected PR. Changing labels alone does not trigger
this workflow.

## Native macOS CI

For releases and when started by hand, `ci.yml` also runs a `macos` job on
the hosted Mac runner. It verifies the
mechanical GLSL translation, runs Swift document/input/session/renderer/export
tests, checks the build/install CLI in isolated temporary fixtures, and builds
an independent ad-hoc-signed application zip, then checks that the app and
zip carry `LICENSE` and `THIRD_PARTY_NOTICES.txt`. GPU tests
explicitly skip when the runner has no accelerated display context; actual
Mac smoke checks are recorded in `macos/VERIFICATION.md`. The native zip and
SHA-256 sidecar are uploaded as that run's artifacts. Local Developer ID signing
is available through `MELTORAMA_SIGN_IDENTITY`; distribution notarization
requires the developer's Apple credentials.

## Secrets

| Secret | Used by | Purpose |
| ------ | ------- | ------- |
| `ZAI_API_KEY` | zai-code-review.yml | Z.ai API key for GLM reviews. Set with `gh secret set ZAI_API_KEY --repo L-K-M/Meltorama2000`. Absent ⇒ reviews skip, everything else unaffected. |

No release-signing secrets exist, deliberately (decision 0002).

## Dependabot

Weekly `github-actions` and `gradle` update PRs. `gradle/actions` major
updates are ignored with a recorded reason (v6 relicensed its caching
component under a proprietary ToU; we stay on fully-open v5). Gradle
updates are grouped (`androidx`, `kotlin`+`ksp`) so toolchain-coupled bumps
land as one PR.

## Troubleshooting

| Symptom | Likely cause / fix |
| ------- | ------------------ |
| `wrapper-validation` fails | `gradle-wrapper.jar` doesn't match an official checksum — restore it from a trusted clone; do not "update" it to make CI pass. |
| CI can't find compileSdk / platform | Runner image changed. Add `android-actions/setup-android` to the job, or bump the pinned platform. |
| Release job fails at the version gate | Tag was created by hand or on the wrong commit. Delete the tag and re-cut with `scripts/release.sh X.Y.Z --push`. |
| "works in debug, breaks in release" | Missing R8 keep rule — `app/proguard-rules.pro`, see AGENTS.md. |
| Review workflow skipped on a PR | Draft PR, fork PR (by design), or `ZAI_API_KEY` unset. |
