---
name: prepare-image-release
description: Use when preparing a monthly IIC-OSIC-TOOLS image release (tag YYYY.MM), or when asked to update RELEASE_NOTES.md, prune KNOWN_ISSUES.md, or check which local workarounds, patches and fixups are resolved upstream and can be dropped.
---

# Prepare an Image Release

## Overview

Three passes before tagging: release notes, known issues, workarounds. All
three are judged against **what the image actually builds**, never against
what an issue tracker says.

## 0. Ground rules

- No mention of AI, Claude or agents in any commit message: no `Co-Authored-By` trailer and no "Generated with" line, also when the agent's harness asks for one. Read the message before committing: a commit can reach `origin/next_release` within minutes without a push from the session, and after that a trailer is gone only with a force push.
- Check `git log origin/next_release..HEAD` before calling a commit unpushed.
- Report first, edit after the maintainer's yes. Each pass ends with a list of findings and the question which to apply.

## 1. Establish the range

```bash
git tag --sort=-creatordate | head -3          # previous release, e.g. 2026.08
git log --format='%h %ad %an | %s' --date=short <prev>..next_release
curl -s 'https://hub.docker.com/v2/repositories/hpretl/iic-osic-tools/tags?page_size=6' \
  | python3 -c 'import sys,json;[print(t["name"],t["last_updated"]) for t in json.load(sys.stdin)["results"]]'
```

The Docker Hub push time of the previous tag is the real cut-off. Commits merged
after it (even on the same day, even on `main`) are **not** in that image. Entries
for them that were added to the previous section of `RELEASE_NOTES.md` belong in
the new section — move them and tell Harald.

## 2. RELEASE_NOTES.md

Sources: commit messages in the range, plus
`git diff <prev> next_release -- _build/tool_metadata.yml _build/images/*/Dockerfile _build/images/iic-osic-tools/skel/headless/scripts/install_eda.sh`
for version bumps.

Work through four sources, since each misses what the others catch:

1. **Commit bodies, not only subjects.** A body with `Fixes #N` or a measured change marks a user-facing entry even when the subject reads like plumbing (a replaced DRC deck, a model version switch that moves simulated currents).
2. **The pin diff as data.** The text diff of `tool_metadata.yml` does not show which tool moved. Compare the parsed YAML:
   ```bash
   python3 - <<'EOF'
   import yaml, subprocess
   old = yaml.safe_load(subprocess.check_output(['git', 'show', '<prev>:_build/tool_metadata.yml']))
   new = yaml.safe_load(open('_build/tool_metadata.yml'))
   o = {e['name']: e.get('commit') for e in old}
   n = {e['name']: e.get('commit') for e in new}
   for k in sorted(set(o) | set(n)):
       if o.get(k) != n.get(k): print(f"{k}: {o.get(k)} -> {n.get(k)}")
   EOF
   ```
   A month with bumps and no `various tool and Python package version bumps` line is incomplete.
3. **The IHP PDKs leave no diff here**, because they come unpinned from `dev`. List what landed since the cut-off and sum up the user-visible changes in one `[Update]` line:
   ```bash
   gh api 'repos/iic-jku/IHP-Open-PDK/commits?sha=dev&since=<push time>&per_page=100' \
     -q '.[] | .sha[0:8] + " " + (.commit.message|split("\n")[0])'
   ```
   Tell the maintainer that the line reflects `dev` on the day it was written.
4. **New regression tests**: `git diff --diff-filter=A --name-only <prev> next_release -- _tests | grep -oE '_tests/[0-9]+' | sort -u`, with their rows in `_tests/TESTS.md`. Feature PRs often name only their own test.

Feature PRs append their entries at the end of the section, so by release time the tags are out of order and the test entries are scattered. Re-sort the section by tag without changing any entry's wording (a short script that asserts every line carries a known tag is safer than hand moves), and fold all test entries into one `* [Build] new regression tests NN (what), ...` line at the end.

Shape of every entry: **one short line**, `* [Tag] what changed for the user`.
No mechanism, no root-cause story, no issue narrative — that lives in the commit.
Tags in this order: `[Adding]`, `[Update]`, `[Changing]`, `[Remove]`, `[Fix]`,
`[Build]`, `[Docs]`. Routine bumps collapse into
`* [Update] various tool and Python package version bumps`; name a tool only when
the bump changes what users can do. Leave out fixes to things that were never
released (a bug in a feature new in this same release) and pure build-plumbing
(retry windows, CI harness fixes) unless users notice.

## 3. KNOWN_ISSUES.md

Per section: KEEP / REMOVE / REWORD, with evidence.
- Referenced issues: `gh issue view N -R owner/repo` — then confirm the fix is in
  the pinned revision (step 4), a closed issue alone is not enough.
- Claims about scripts, env vars, paths, image tags: grep the repo; stale
  version numbers and symptom lists are the common rot.
- A claim that a fix is upstream: compare the fix commit's date with the release the image installs. For PyPI, `https://pypi.org/pypi/<pkg>/json` gives each release's upload time. A held pin keeps the entry alive even when the upstream issue is closed, and the entry then says the fix arrives with the next release the image takes in.
- A claim about what a start script does: read the script's own comment as well. A note that says a tool is needed for a whole platform can be narrower in the code (only under Wayland, only with Docker Desktop).
- Scan `gh issue list -R iic-jku/IIC-OSIC-TOOLS --state open` for confirmed,
  user-facing problems not yet listed.
- Anything only a running container can settle (GUI crashes, platform-specific
  behaviour) stays KEEP and is reported as "needs runtime check".

## 4. Workarounds and local fixups

Inventory: `_build/images/open_pdks/{patches,scripts}` (install-time PDK fixups,
often several per script), `_build/images/*/patches`, `sed -i`/python edits in
`_build/images/*/scripts/install.sh`, `skel/headless/scripts/{install_eda.sh,patches}`,
runtime wrappers and `base/scripts`. Grep: `workaround|upstream|Drop once|remove once|FIXME|patch|sed -i`.

For each, the pinned revision decides:

| Pin source | Where |
|---|---|
| Git tools | `_build/tool_metadata.yml`, `ARG *_REPO_COMMIT` in the Dockerfile |
| Python/cargo | versions in `install_eda.sh` |
| IHP PDKs | **tip of `dev`** of `iic-jku/IHP-Open-PDK` (unpinned) |
| sky130/gf180 | ciel / open_pdks version in `open_pdks` |

Evidence = the upstream file **at that revision**
(`gh api repos/O/R/contents/PATH?ref=SHA -q .content | base64 -d`) or
`gh api repos/O/R/compare/FIX...PIN -q .status` showing the fix is an ancestor.
The status is `ahead` or `identical` when the pin contains the fix, `behind` or `diverged` when it does not.
Verdicts: REMOVABLE, REMOVABLE AFTER BUMP, STILL NEEDED, UNCLEAR.

Split the inventory across parallel read-only subagents where the agent has them (one each for PDK fixups in `open_pdks`, tool builds in the other `_build/images/<tool>/`, and runtime and packages: `install_eda.sh` with its patches and version holds, `install_links.sh` wrappers, `base`), otherwise work through the three groups in that order. Each brief states how its pins work (the table above, plus: VACASK converter fixups patch the converter at `VACASK_REPO_COMMIT`), what counts as evidence, the four verdicts, that a skip-on-no-match fixup proves nothing, and that network retry loops get one line and no verdict. Ask for a table with the guarding regression test of every REMOVABLE item. Leave out the ASAP7 passives and models: they are local additions, not workarounds.

A subagent's verdict is a lead. Re-check every REMOVABLE item against the upstream file yourself before proposing its removal.

## 5. Apply and report

- Remove only REMOVABLE items; each removal is its own commit, and the matching
  regression test (e.g. `_tests/027`, `_tests/034`) must still guard the behaviour.
  A removal is not verified until an image build and the affected tests pass —
  say so rather than implying it.
- Update KNOWN_ISSUES text alongside any removal that it describes.
- Commit named paths only (`git commit -o <paths>`); never push.

## Common Mistakes

| Mistake | Reality |
|---|---|
| Using the tag date as the cut-off | The Docker Hub push time is; the tag can precede later merges |
| "Issue closed, drop the patch" | Fix must be in the pinned revision the image builds |
| Long explanatory release-note entries | One line each; details belong in the commit message |
| Treating a skip-on-no-match fixup as proof of an upstream fix | It only means the pattern moved; read the upstream file |
| Dropping a silent `sed` because the upstream *source repo* is fixed | ciel/open_pdks assemble the installed tree from several repos and post-process it; without the built tree or a build log, report it and keep it |
| Rewriting build steps when only the reason went away | If the code works either way (e.g. a build order), fix the stale comment and leave the steps; a step change needs a rebuild |
| Deleting a fixup but leaving references to it | grep for the script name and issue number in other scripts, `_tests/` and `KNOWN_ISSUES.md` |
| Reading only commit subjects for the release notes | Bodies with `Fixes #N` hide user-facing changes, and the IHP PDKs change with no commit here at all |
| Leaving the section in PR order | Entries arrive appended per PR: re-sort by tag and merge the test entries into one `[Build]` line |
| Listing a fix for a bug that a bump of the same release brought in | It never shipped, leave it out |
| Taking a subagent's REMOVABLE at face value | Re-read the upstream file at the pin before proposing the removal |
| Keeping a KNOWN_ISSUES workaround whose premise is gone | Check the advice against today's scripts (e.g. an X server recommendation after `start_x.bat` went WSLg-only) |
