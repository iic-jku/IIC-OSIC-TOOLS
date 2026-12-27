---
name: remove-upstream-workaround
description: Use when an upstream issue or PR that one of our workarounds, patches or PDK fixups waits for reports a fix, when asked "can we remove our workaround now", or after a version bump to check which workarounds became obsolete.
---

# Remove a Workaround After an Upstream Fix

## Overview

Every local workaround carries a comment naming the upstream issue or commit it waits for (`AGENTS.md`, Conventions). When that upstream moves, the workaround may go. A closed issue decides nothing: the fix must be in the revision the image builds. Precedents: `e31b92d8` (Door Qt6 `sed`), the iverilog patches after the bump to `1df6f8bf`, the VACASK converter workarounds.

The monthly sweep over all workarounds is part of `prepare-image-release`. This skill is for one workaround, usually started from a link to an upstream comment.

## 1. Find the workaround and its pin

```bash
git grep -n '<issue number or upstream repo>' -- _build _tests KNOWN_ISSUES.md
```

Read the comment and the code it guards. Note every place that belongs to it: the code, its comment, a patch file, other scripts that mention it, the test that guards it, the `KNOWN_ISSUES.md` text and the release-note entry that introduced it.

The pin that decides:

| Upstream | Pin |
|---|---|
| Git tools | `_build/tool_metadata.yml` and `ARG <TOOL>_REPO_COMMIT` in the tool's Dockerfile |
| pip, cargo, gem | `==` and `@` pins in `install_eda.sh` |
| IHP PDKs | tip of `dev` of `iic-jku/IHP-Open-PDK` (unpinned) |
| sky130A, gf180mcuD | `OPEN_PDKS_REPO_COMMIT`, assembled by ciel from several source repos |

## 2. Prove the fix is in the pin

Evidence is one of:

- The upstream file at the pin, read in full where the workaround acts:
  ```bash
  gh api 'repos/<owner>/<repo>/contents/<path>?ref=<pin>' -q .content | base64 -d
  ```
  For Codeberg: `https://codeberg.org/<owner>/<repo>/raw/commit/<sha>/<path>`.
- The fix commit as an ancestor of the pin: `gh api repos/<owner>/<repo>/compare/<fix>...<pin> -q .status` returns `ahead` or `identical`. `behind` or `diverged` means the pin lacks it.
- For a PyPI package, the release that contains the fix: compare the fix commit's date with the upload time in `https://pypi.org/pypi/<pkg>/json`, then read the file in the released sdist or wheel.

Verdicts:

- **REMOVABLE**: the fix is in the pin.
- **REMOVABLE AFTER BUMP**: the fix is upstream but newer than the pin. Bump first, unless the pin is held (`hold:` in `tool_metadata.yml`, `# version-hold:` in `install_eda.sh`).
- **STILL NEEDED**: quote the line at the pin that still has the defect.
- **UNCLEAR**: say what would settle it, usually a build.

Traps:
- A fixup that skips when its pattern does not match proves nothing. The pattern may only have moved.
- For sky130A and gf180mcuD the installed tree is post-processed by ciel and open_pdks. A fix in a source repo is not enough without the built tree or a build log.
- If the upstream fix differs from ours (another value, another place), check that it fixes the case our test exercises.
- If it is unclear, keep the workaround and say why. A kept workaround with a refreshed comment is a fine outcome.

## 3. Remove it

On a feature branch (`git switch --no-track -c <name> origin/next_release`) or on `next_release` if the maintainer asks:

- Remove the code, its comment and the patch file.
- `git grep` again for the issue number and the script or patch name, and update what remains: other comments, `KNOWN_ISSUES.md` (remove or reword the entry), a docstring that mentions it.
- Keep the guarding test. It now checks that upstream stays fixed. If no test guards the behaviour, write one first, as `AGENTS.md` asks for every workaround.
- If only the reason went away but the code works either way, fix the comment and leave the code.
- Add a release-note line only when users notice (a fixed bug they saw, a restriction lifted).

## 4. Verify

The change counts as verified only after an image build and the affected tests pass (`AGENTS.md`). Before that, check what can be checked without a build and say which check ran:

- **A PDK fixup**: as root in the nightly image (`ghcr.io/iic-jku/iic-osic-tools:nightly`), export the `ARG` pins of `_build/images/open_pdks/Dockerfile`, point `PDK_ROOT` at a scratch directory, run the install script without the fixup, then the guarding test.
- **A tool patch**: as root in the nightly image, clone at the pin, build without the patch into a scratch prefix, run the guarding test with that prefix first in `PATH`.
- **A built `next` or nightly image**: confirm the workaround is gone from it and the test passes there.

## 5. Commit and close the loop

- One removal per commit. Subject like `Drop the <tool> <what> workaround, fixed upstream in <ref>`. The body names the upstream fix and the pin that contains it. No mention of AI or agents, no `Co-Authored-By` trailer.
- With the maintainer's yes, add a short note on the upstream issue saying the workaround is gone from the image and since which pin. Upstream text follows `report-upstream-bug`, section "Writing for upstream".

## Common Mistakes

| Mistake | Reality |
|---|---|
| "Issue closed, drop it" | Only the pinned revision decides |
| Removing on a fix that is newer than a held pin | The hold keeps the old revision, the workaround stays until the hold moves |
| Dropping the test with the workaround | The test now guards against an upstream regression |
| Leaving the issue number in other files | `git grep` for it and for the script or patch name before committing |
| Calling a container check verified | Only an image build with the affected tests passing is |
