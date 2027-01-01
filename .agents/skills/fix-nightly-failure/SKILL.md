---
name: fix-nightly-failure
description: Use when a "Nightly build failed" issue (label nightly-failure) is open on iic-jku/IIC-OSIC-TOOLS, or when asked to debug a failed nightly run, fix it, open and merge the PR, and update and close the issue.
---

# Fix a Failed Nightly Run

## Overview

The nightly workflow (`.github/workflows/nightly.yaml`, section "Nightly build" of `_build/README.md`) resets branch `nightly` from `next_release`, bumps every pin without a hold, builds amd64 and arm64, publishes `ghcr.io/iic-jku/iic-osic-tools:nightly`, runs the regression tests on both, and on a failure opens the issue labelled `nightly-failure` or comments on the open one. A later failing night adds a comment with its own report, so the issue can hold several runs.

The procedure: read the issue, find the cause, fix it on a feature branch, open a PR against `next_release`, merge it, comment on the issue and close it, clean up.

**Every outward step needs the maintainer's yes, one at a time**: commit, push and PR, merge, issue comment and close. Do not chain them. Never commit to `nightly`, the next run overwrites it.

## 1. Read the issue

```bash
gh issue list -R iic-jku/IIC-OSIC-TOOLS --label nightly-failure --state open
gh issue view <N> -R iic-jku/IIC-OSIC-TOOLS --comments
```

Each report gives the run URL, the failed jobs ("first one is where it broke"), the failed tests per architecture with exit code and run time, the non-`[INFO]` lines of each failed test log, the version bumps of that night and the held pins with newer upstream versions. Work from the newest report: an earlier one may already be fixed.

The bumps of the night are the first suspects. The IHP PDKs are not among them: they come unpinned from `dev` of `iic-jku/IHP-Open-PDK`, so list what moved there since the last green night:

```bash
gh api 'repos/iic-jku/IHP-Open-PDK/commits?sha=dev&since=<last green run>&per_page=50' \
  -q '.[] | .sha[0:8] + " " + .commit.committer.date[0:16] + " " + (.commit.message|split("\n")[0])'
```

## 2. Triage

```bash
gh run view <run-id> -R iic-jku/IIC-OSIC-TOOLS --json jobs -q '.jobs[] | "\(.conclusion) \(.name)"'
gh run download <run-id> -R iic-jku/IIC-OSIC-TOOLS -n failure-test-<arch>-<job> -D <scratch>/<arch>-<job>   # job 1 or 2, each runs half of the tests
gh run download <run-id> -R iic-jku/IIC-OSIC-TOOLS -n failure-build-<target>-<arch> -D <scratch>/build
```

A job log comes from `gh api repos/iic-jku/IIC-OSIC-TOOLS/actions/jobs/<job-id>/logs` (job IDs from `.../actions/runs/<run-id>/jobs`). `gh run view --log` prints nothing while the run is still going.

Sort the failure into one of these classes before touching code:

| Class | Signs | Fix |
|---|---|---|
| Transient | fails on one architecture only, the same commit passes on the other, a network or registry error (GHCR `DeadlineExceeded`, a clone or download timeout), the remote is reachable now | no PR: `gh run rerun <run-id> --failed` once the run has finished. A green rerun closes the issue and opens the version-bump PR by itself |
| Bump broke the build or a test | the failing tool or package moved this night | fix the build or the test, or hold the pin with a comment naming the upstream issue (`hold: <reason>` in `tool_metadata.yml`, `# version-hold: <pkg>` in `install_eda.sh`) |
| Upstream fix ahead of a test | `UNEXPECTED PASS` in tests 026, 031, 047 or 048 | the `KNOWN_FAILS` entry goes in iic-jku/open-pdks-regression-tests (PR to its `main`, see its `AGENTS.md`). Nothing changes in this repo, those tests clone `main` at run time |
| Upstream change breaks a fixup or a test expectation | an IHP `dev` commit, a moved pattern in a PDK fixup, a changed inventory (the PCell counts of test 027) | adapt the fixup or the expectation here, with a comment naming the upstream commit |
| Pin held behind a test repo | a test repo expects a deck or a version newer than a held pin (`open_pdks`) | backport the fix at install time until the hold is bumped, with a comment naming the upstream commit, or wait for the test repo |
| Fix already on `next_release` | the failing behaviour changed in a commit merged after the run's bump step started | nothing to fix: say so on the issue and let the next nightly confirm |

The bump of a run happens when the run leaves the `nightly` concurrency group, not at the cron time. A package published after that step started (check the run's bump step against the upload time on PyPI) is not in that image.

## 3. Reproduce and fix

Work on a feature branch, never on `next_release` itself (`AGENTS.md`, Conventions):

```bash
git fetch origin
git switch --no-track -c fix-nightly-<what> origin/next_release
git branch -vv   # no upstream
```

Reproduce in the image that failed, not in a long-running interactive container. Pull `ghcr.io/iic-jku/iic-osic-tools:nightly` and check that it is the run's image (`/foss/pdks/ihp-sg13g2/COMMIT`, `/foss/tools/<tool>/SOURCES`). A newer run may have replaced the tag.

- **A test or a SAK script**: start the image with the worktree mounted at `/foss/designs` and run the one test, e.g. `bash _tests/024/test_sak_drc.sh`, with the changed script first in `PATH`. Run it with and without the fix: it must fail without it.
- **A PDK install script**: as root in the nightly image, export the `ARG` pins of `_build/images/open_pdks/Dockerfile` with `PDK_ROOT` pointing at a scratch directory, run the script, then the PDK's tests as the normal user.
- **A tool build**: as root in the nightly image, install the build dependencies, clone at the pin, apply the repo's patches, install into a scratch prefix, run the guarding test with that prefix first in `PATH`.
- **The Bazel fetch of openroad**: run the clone and fetch lines of `_build/images/openroad/scripts/install.sh` in a plain `ubuntu:noble` container with the pinned bazelisk. Bazel absorbs one or two failed `git fetch` calls of a `git_override`, so a failure injected for a test must fail all three of its variants.

None of these is the image build that `AGENTS.md` asks for before a change counts as verified. Say which check ran, and that the next nightly is the first build.

A new workaround carries a comment naming the upstream issue or commit it waits for, and a test that fails without it (`AGENTS.md`).

## 4. Commit, PR and merge

Commit with a short imperative subject and a body that says why. No mention of AI, Claude or agents, and no `Co-Authored-By` or "Generated with" line. Check before each push:

```bash
git log --format=%B origin/next_release..HEAD | grep -i -E 'claude|co-authored|generated with|agent' && echo STOP
git push --set-upstream origin HEAD:refs/heads/fix-nightly-<what>
gh pr create -R iic-jku/IIC-OSIC-TOOLS --base next_release --head fix-nightly-<what> --title '<subject>' --body-file <file>
```

The PR body names the issue and the failing run, the cause, the fix, what was verified and how, and what was not. It follows the same no-AI rule.

After the maintainer's yes, merge with a squash, which keeps the linear `<subject> (#NNN)` history of `next_release`:

```bash
gh pr merge <PR> -R iic-jku/IIC-OSIC-TOOLS --squash --delete-branch
```

Timing: the nightly takes `next_release` at its bump step. A fix merged before that step is in the next image, one merged after it waits a night. When a test repo (tests 020, 022, 028, 032 clone the template repos, 026, 031, 047, 048 the open-pdks regression tests) and this repo both change, merge in the order the failure needs and on the same day.

## 5. Update and close the issue

`Fixes #N` does not close the issue, because the PR's base `next_release` is not the default branch. Close it by hand with a comment:

```bash
gh issue close <N> -R iic-jku/IIC-OSIC-TOOLS --comment-file <file>
```

The comment states, in plain short paragraphs:

- **Cause**: what failed, on which architectures, and why (with the upstream commit or bump that triggered it).
- **Fix**: the PR and its squash commit on `next_release`, or the PR in the other repo, or "no fix needed" for a transient failure or a fix already merged.
- **Verification**: what ran, where (which image), with what result, and what was not verified. The next nightly is the first build of the fix.

A transient failure fixed by a green rerun closes itself.

## 6. Clean up

- Delete the local feature branch once the merge is on `origin/next_release` (`git branch -D fix-nightly-<what>`).
- Remove scratch directories, downloaded artifacts, throwaway containers, and an `_run_tests_<id>.sh` left in the directory the test runner was started from.
- Old test run directories under `/tmp/iic-osic-tools-tests/` are deleted by hand.

## Common Mistakes

| Mistake | Reality |
|---|---|
| Fixing the first report of an issue with several runs | Work from the newest report, earlier causes may already be fixed |
| Opening a PR for a network error | Compare the architectures and the remote: a transient failure needs a rerun, not code |
| Changing this repo for an `UNEXPECTED PASS` | The `KNOWN_FAILS` list lives in iic-jku/open-pdks-regression-tests |
| Testing in a long-running interactive container | It may carry hand edits and an older image, use the run's nightly image |
| Calling a container check "verified" | Only an image build with the affected tests passing is, the next nightly is that build |
| Expecting `Fixes #N` to close the issue | The base is not the default branch, close it by hand |
| Chaining commit, push, merge and close | Each outward step waits for the maintainer's yes |
