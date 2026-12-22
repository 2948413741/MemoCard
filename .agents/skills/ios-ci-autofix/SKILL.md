---
name: ios-ci-autofix
description: Monitor GitHub Actions xcode-27 iPadOS builds via gh CLI, retrieve full failure logs (bypassing the 64 KiB truncation bug), fix Swift/XcodeGen compiler errors, and push a new commit until green.
---

# iOS Cloud CI Autofix Loop

Follow this closed-loop procedure after pushing commits to GitHub:

1. **Locate the triggered workflow run** for `HEAD`:
   ```bash
   RUN_ID=$(gh run list --commit "$(git rev-parse HEAD)" --limit 1 --json databaseId --jq '.[0].databaseId // empty')
   ```
   If empty, wait 3–5 seconds and re-check once.

2. **Watch until completion**:
   ```bash
   gh run watch "$RUN_ID" --compact --exit-status
   ```
   A non-zero exit code indicates the build or test failed.

3. **Extract failure diagnostics safely**:
   ```bash
   gh run view "$RUN_ID" --log-failed > ci-raw.log
   ```
   **Important (gh CLI 64 KiB line-truncation bug):** If `ci-raw.log` ends abruptly without showing the actual `error:` lines from `xcodebuild`, fetch the raw job log directly via GitHub REST API:
   ```bash
   JOB_ID=$(gh run view "$RUN_ID" --json jobs --jq '.jobs[] | select(.conclusion=="failure") | .databaseId' | head -n 1)
   gh api "repos/{owner}/{repo}/actions/jobs/${JOB_ID}/logs" > ci-full.log
   grep -nE "(error:|fatal error:|BUILD FAILED|failed)" ci-full.log | tail -n 80
   ```
   Ensure temporary `ci-*.log` files are ignored and never committed.

4. **Fix and push a NEW commit**:
   - Fix the root cause in Swift sources, `Packages/MemoCardCore`, or `project.yml` / `scripts/prepare_xcodegen.py`.
   - Commit and `git push origin main` so GitHub Actions builds the **new** `GITHUB_SHA`.
   - **Never** use `gh run rerun --failed` to test source fixes, as reruns reuse the old commit SHA.

5. **Repeat** until both `MemoCardCore` unit tests and both unsigned IPA variants (`no-widget` and `with-widget`) pass cleanly.
