---
name: handle-user-issue
description: Use when asked to look into, answer, fix or close a GitHub issue that a user opened on iic-jku/IIC-OSIC-TOOLS (a bug report, a question, a feature request), as opposed to a "Nightly build failed" issue, which fix-nightly-failure covers.
---

# Handle a User-Reported Issue

## Overview

A user reports against a released image (`latest` or a `YYYY.MM` tag) on their own machine, while the work happens on `next_release`. The first questions are therefore whether the problem is real in the image the user runs, and whether `next_release` already changed it. Precedents: `#287` (a regression test grew out of it), `#352` (fix, then the reporter was asked to test), `#406` (intended behaviour, answered with how to install the full PDK), `#409`, `#428`, `#453` (checked whether the next release already fixes it).

Every outward step needs the maintainer's yes, one at a time: posting a comment, pushing, opening and merging a PR, closing the issue.

## 1. Read the issue

```bash
gh issue view <N> -R iic-jku/IIC-OSIC-TOOLS --comments
```

Note the image tag, the host (OS, architecture, Docker or Podman, rootless or not), the start script and mode, and the exact error. If any of these is missing and matters, the first reply asks for it.

## 2. Classify

| Case | What to check | Outcome |
|---|---|---|
| Already fixed on `next_release` | `git log <tag>..origin/next_release` for the symptom, the files involved, `RELEASE_NOTES.md` | Reply with the commit and the release it will ship in |
| Intended behaviour | The commit or decision that made it so (e.g. removed files to save space) | Reply with the reason and a way to get what the user wants |
| Known issue | `KNOWN_ISSUES.md` | Reproduce first: a matching entry is a hypothesis, not a diagnosis. Update the entry from what survives |
| Bug in this repo | Reproduce | Fix, see step 4 |
| Bug upstream | Reproduce, find the owner | `report-upstream-bug`, and link it from the issue |
| Host setup | The start script's own logic for the user's platform (`DRY_RUN=1` prints the container command) | Reply with the setting or the fix of the start script |
| Feature request | Scope and cost | Propose to the maintainer, do not implement unasked |

## 3. Reproduce

- Use the image tag the user runs, pulled fresh, not the nightly and not a long-running interactive container.
- Reproduce the user's mode and engine where the bug depends on it (`start_x.sh` versus `start_vnc.sh`, Docker versus rootless Podman, amd64 versus arm64). The start scripts accept `DRY_RUN=1`.
- Then check `next_release`: run the same steps in the nightly image (`ghcr.io/iic-jku/iic-osic-tools:nightly`) to see whether it is fixed already.

## 4. Fix

- Feature branch from `origin/next_release` with `--no-track`, as `AGENTS.md` describes.
- A fix in one start script usually belongs in all four `.sh` scripts and, where Windows behaves the same, in the `.bat` twins.
- Add a regression test that fails without the fix when the bug can be tested in a container (`_tests/NNN/`, see `AGENTS.md`, Testing).
- Add a `RELEASE_NOTES.md` line under the newest section when users will notice the fix.
- Commit and PR text: short, says why, no mention of AI or agents, no `Co-Authored-By` trailer. PR against `next_release`, squash merge after the maintainer's yes.

## 5. Reply and close

Draft the reply and show it to the maintainer before posting. It is short and polite:

- What the cause is, in one or two sentences.
- What changed and where: the commit or PR, and the release it ships in (`next_release` reaches `latest` at the monthly release).
- What the user can do until then (a setting, a workaround, the `nightly` image), if anything.
- Where the user can help, ask them to test a specific image or command and report back.

```bash
gh issue comment <N> -R iic-jku/IIC-OSIC-TOOLS --body-file <file>
gh issue close <N> -R iic-jku/IIC-OSIC-TOOLS --comment-file <file>   # when nothing is left for the reporter
```

A PR into `next_release` with `Fixes #N` does not close the issue, because `next_release` is not the default branch. Close it by hand, or leave it open when the reporter was asked to confirm.

## Common Mistakes

| Mistake | Reality |
|---|---|
| Reproducing in the nightly or a hand-edited container | Use the user's image tag first, then check `next_release` |
| Treating a matching `KNOWN_ISSUES.md` entry as the diagnosis | Reproduce, the entry may be stale |
| Fixing one start script | The four `.sh` scripts share their logic, and often the `.bat` twins too |
| Posting the reply directly | The maintainer reads it first |
| Expecting the PR to close the issue | The base is not the default branch, close it by hand |
