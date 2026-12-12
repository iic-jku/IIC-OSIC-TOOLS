---
name: report-upstream-bug
description: Use when a failure in the image traces to a bug in an upstream tool or PDK (xschem, iverilog, KLayout, OpenROAD, LibreLane, VACASK, IHP-Open-PDK and others), to report it upstream and, if needed, add a local workaround until the fix reaches the pinned revision.
---

# Report an Upstream Bug and Work Around It

## Overview

Most failures in this image come from upstream: a tool bump, an IHP PDK change on `dev`, a PDK file that moved. The procedure is: find which project owns the bug, build a minimal reproduction, report it in a short text the maintainer reviews before it is posted, and add a local workaround only when the image cannot wait. Precedents: iverilog `#1871` and `#459`, KLayout `#2560`, OpenROAD `#12095`, the xschem `mkdir` and Codeberg issues, the VACASK converter issues.

Nothing is posted, filed or pushed without the maintainer's yes.

## 1. Find the owner

- Reproduce in the image that fails, not in a long-running interactive container that may carry hand edits.
- Find what changed: the version bumps of the failing night (`nightly-failure` issue), the pin diff since the last good image, or IHP `dev` commits since then (`gh api 'repos/iic-jku/IHP-Open-PDK/commits?sha=dev&since=<date>'`).
- Decide whether the tool or its input is at fault. In `#459` the question was iverilog or the PDK's Verilog: settle it with a minimal input that uses only standard constructs before blaming either side.
- Check upstream for an existing report or fix: `gh issue list -R <owner>/<repo> --search '<symptom>' --state all`, and the commits after our pin. If a fix exists, it may be a bump instead of a report.
- If the bug came with a recent upstream commit, name that commit. "This worked before" is the first question maintainers ask.

## 2. Build the minimal reproduction

- Smallest input that shows the bug, runnable with the upstream tool alone, without our SAK scripts or PDK fixups where possible.
- The exact version or commit, and the platform (amd64 or arm64, and the image tag if it matters).
- Expected and actual output, with the shortest log excerpt that shows the difference.

## 3. Writing for upstream

Issues, PRs and comments go out under the maintainer's name and read as the maintainer's own:

- Concise. A few sentences, the reproduction, the numbers. No background story.
- Report the bug only. Add a proposed change or a patch only when asked.
- No mention of AI, assistants or agents. No `Co-Authored-By` trailer, no "Generated with" line.
- Match the project's language and template (issue forms, labels).
- For an analysis on someone else's issue, a short lead-in such as "Maybe this helps, here's an analysis" and then the findings.
- A local issue in this repo, when users are affected, gets the short form and links the detailed upstream report.

Show the full text to the maintainer and post it only after the maintainer's yes:

```bash
gh issue create -R <owner>/<repo> --title '<title>' --body-file <file>
gh issue comment <N> -R <owner>/<repo> --body-file <file>
```

For Codeberg projects (xschem mirror, VACASK, PyOPUS), give the maintainer the text and the URL, or use the API with the maintainer's token when asked.

## 4. The local workaround

Add one only when the image cannot wait for the fix in the pinned revision.

- The narrowest change that works: a `sed` or patch at install time, a build flag, a held pin with a reason (`hold:` in `tool_metadata.yml`, `# version-hold:` in `install_eda.sh`). Holding a pin is often cleaner than patching.
- A comment of one or two lines next to it, naming the upstream issue or commit it waits for, so the release pass and `remove-upstream-workaround` can find it.
- A regression test that fails without the workaround (`AGENTS.md`). Prove it: run the test once with and once without.
- Fail loudly when the workaround stops applying (a patch that no longer applies stops the build). A silent skip hides the day upstream changes.
- A `KNOWN_ISSUES.md` entry if users see the bug in a released image.

## 5. Commit and follow up

- Commit subject short and imperative, the body says why and names the upstream issue. No mention of AI or agents.
- Once upstream fixes it, use `remove-upstream-workaround`.

## Common Mistakes

| Mistake | Reality |
|---|---|
| Reporting to the tool what is a PDK input problem (or the reverse) | Settle the owner with a minimal input first |
| A long issue with a proposed fix nobody asked for | Report the bug, concise, the fix only on request |
| Posting before the maintainer read it | Every upstream text is reviewed first |
| A workaround without the issue link | The release pass cannot tell when it can go |
| A silent `sed` that skips on no match | Make it fail, or the workaround rots unseen |
