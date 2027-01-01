---
name: add-pdk
description: Use when adding a new PDK or a companion library (standard cells, IO, SRAM) to the IIC-OSIC-TOOLS image, or when asked which files a new PDK touches. Covers the open_pdks install, sak-pdk, the SAK DRC/LVS/PEX support, KLayout, xschem, simulators, LibreLane, tests and docs.
---

# Add a PDK or a Companion Library

## Overview

A PDK is installed in the `open_pdks` image (`_build/images/open_pdks/`) into `$PDK_ROOT/<pdk>` and made usable by the SAK scripts, the profile setup, the tests and the docs. `AGENTS.md` has the checklist for a tool. This is the one for a PDK. Precedents: `f8656d0d` ASAP7 (#467), `dc162bd5` ics55 (#468), `61351953` TR-1um (#520), and the EZ130 8T library in both IHP PDKs (`install_ez130.sh`).

## 1. Before writing code

- **License.** Read the PDK's license and the license of every part the image would ship (models, decks, cells, PCells, data copied from elsewhere such as gm/ID tables). Shipping in a public image is redistribution. Report anything unclear to the maintainer before implementing.
- **Scope.** List what the PDK provides and what the image can support: schematic (xschem), simulation (ngspice, Xyce, VACASK), layout (KLayout tech, PCells), DRC and LVS (KLayout, Magic, Netgen), PEX, digital flow (LibreLane, OpenROAD). Agree with the maintainer on what is in and what is explicitly out (e.g. "no Magic decks"), and write the out-of-scope parts into the PDK's README.
- **Source and pin.** A git repository pinned to a commit, or release assets pinned by tag and checked against a SHA-256 list. An unpinned source (as the IHP PDKs on `dev`) is a deliberate exception, not the default.
- **Name.** The directory name under `$PDK_ROOT` is what users type in `sak-pdk <name>`. Keep it the upstream name where one exists.

## 2. Install

- `_build/images/open_pdks/Dockerfile`: `ARG <PDK>_REPO_URL`, `ARG <PDK>_REPO_COMMIT` (and a tag ARG for release assets), and a `RUN` that calls `scripts/install_<pdk>.sh`.
- `_build/images/open_pdks/scripts/install_<pdk>.sh`: SPDX header, `set -e`, `[INFO]`/`[ERROR]` messages. Clone per `AGENTS.md` (`--filter=blob:none --no-checkout`, then `git checkout`). Copy into `$PDK_ROOT/<pdk>`, never leave a `.git` behind, and write what the install came from (a `COMMIT` or `SOURCES` file).
- `tar -x` of an upstream archive gets `--no-same-owner`, files copied from the build context end with `chmod -R a+rX`. Foreign owners in the image break rootless Podman pulls.
- Gzip large Liberty files from the start (`gzip_liberty.sh`, only `.lib.gz` ship).
- Local additions that are not upstream (a LibreLane config, a KLayout LVS deck, a README) go into `_build/images/open_pdks/<pdk>/` and are copied by the install script. Fixups of upstream files follow the workaround rules of `AGENTS.md`: comment with the upstream issue, a test that fails without them.
- `_build/tool_metadata.yml`: one entry per pinned source, matching the Dockerfile ARGs (`<TOOL>` is the YAML name upper-cased, `-` to `_`, or the bump scripts skip it silently). Add `hold: <reason>` where two pins must move together.

## 3. Make it usable

- `skel/foss/tools/sak/sak-pdk-script.sh`: the PDK in the selection logic, its default `STD_CELL_LIBRARY`, and `SPICE_USERINIT_DIR` (unset it when the PDK has no ngspice init file).
- `_build/images/base/skel/etc/profile.d/iic-osic-tools-setup.sh`: the same defaults for a container started with this PDK.
- `sak_drc.py`, `sak_lvs.py` (and `sak_pex.py` if supported) and `PDK_FAMILIES` in `sak_common.py`: the engines the PDK has decks for. An engine without a deck refuses with a clear message (as Magic for `ics55` and `TR-1um`). `sak_tech.py` and `sak-render.py` where they hold per-PDK data.
- KLayout: the technology (`.lyt`) under `libs.tech/klayout/tech`, whose name a new layout picks up (test 078), PCell and cell libraries.
- xschem: `xschemrc` and symbols. Simulators: model includes for ngspice, and VACASK or Xyce where supported.
- LibreLane: a `config.tcl` per standard-cell library, and an example design if it helps users start.

## 4. Test

- A new test in the next free `_tests/NNN/` per `AGENTS.md`: `sak-pdk <pdk>`, a schematic netlisted and simulated, DRC and LVS of standard cells with a passing and a deliberately failing case, and each `sak-*` path the PDK supports, including the refusals. Add its row to `_tests/TESTS.md`, and add it to `_tests/runtimes.tsv` if it runs longer than 60 s.
- Extend the tests that loop over all PDKs (e.g. test 078, the KLayout technology of each PDK).
- Try the install script without an image build first: as root in the nightly image, export the Dockerfile's ARGs, point `PDK_ROOT` at a scratch directory, run the script, then run the new test as the normal user. Say that this is not the image build `AGENTS.md` asks for.

## 5. Document

- `README.md`: the PDK table, the block with its `export` lines, a paragraph on what is included and what is not, and the bullet in the PDK list.
- `AGENTS.md` and `.github/copilot-instructions.md` where they list the PDKs.
- `$PDK_ROOT/<pdk>/README.md` for a PDK with local additions or limits.
- `RELEASE_NOTES.md`: one `[Adding]` line, first in the newest section, with what users can do and how to select it (`sak-pdk <pdk>`).

## Common Mistakes

| Mistake | Reality |
|---|---|
| Implementing before checking the licenses | The image redistributes everything it ships |
| A `tool_metadata.yml` name that does not match the ARG | The bump scripts skip it without an error |
| Root-owned or foreign-owned files from `tar` | Use `--no-same-owner` and `chmod -R a+rX` |
| Supporting a SAK engine with no deck | Refuse with a message, as for Magic on `ics55` |
| Forgetting the tests that loop over all PDKs | They fail on the first nightly with the new PDK |
