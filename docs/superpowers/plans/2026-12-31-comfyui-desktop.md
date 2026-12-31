# ComfyUI Desktop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the Comfy Desktop app installable through a new opt-in `local-media` profile on the Mac and on the Windows PC, the way LM Studio is through `local-llm`.

**Architecture:** One new profile per repository holding one package. On the Mac a new ADR widens the LM-Studio-only rule; on Windows the profile joins the catalogue and the posture listener list. No script logic changes in either repository.

**Tech Stack:** Homebrew Bundle fragments, chezmoi templates and bash tests (`setup-dev-mac`); a PowerShell data file and Pester 6 (`setup-dev-win`).

**Spec:** `docs/superpowers/specs/2026-12-31-comfyui-desktop-design.md`

## Global Constraints

- Profile name: `local-media`, identical in both repositories. Never `ai`.
- Mac package: `cask "comfy"`. Windows package: winget `Comfy.ComfyUI-Desktop`, Name `ComfyUI`.
- Opt-in only. `DEFAULT_PROFILES` (Mac) and `Default` (Windows) do not change.
- Windows: winget only, newest stable, no version pin.
- No `comfy-cli`, no MCP server, no GPU selection, no models or custom nodes.
- `setup-dev-linux` and `setup-dev-linux-wsl` are not touched.
- Do not commit, branch or push in either repository; both `AGENTS.md` files reserve that for the operator. Leave the work in the tree and report.
- Do not install the app on this machine. Facts that need a running app become `TASKS.md` entries.
- Paths below are relative to each repository root: `~/workspace/setup/setup-dev-mac` and `~/workspace/setup/setup-dev-win`.

## Review Focus

- A machine that selects `local-media` without `local-llm`: must render and install ComfyUI and no LM Studio, and must not add `~/.lmstudio/bin` to `PATH`. Pinned in Task 1 step 1.
- The default render: must contain no `cask "comfy"`. Pinned in Task 1 step 1.
- A Windows machine with a persisted profile list from before this change: `local-media` is absent, so nothing new installs. Covered by the existing persisted-profile tests; no new test.
- The Mac placement test matches literal tokens and cannot see the PyTorch bundled inside the app. No test can pin this; the ADR in Task 2 states it.
- A ComfyUI server bound to `0.0.0.0`: the Windows posture report must name it. Pinned in Task 3 step 1 by the listener-list test; the real process name stays unconfirmed until seen on hardware.

---

### Task 1: Mac — the `local-media` profile

**Files:**
- Create: `profiles/local-media.Brewfile`
- Modify: `script/lib/profiles.sh` (add `local-media` after `local-llm` in `VALID_PROFILES`)
- Modify: `chezmoi/.chezmoi.toml.tmpl:7` (add `"local-media"` after `"local-llm"` in `$profileChoices`)
- Modify: `tests/render-brewfile.sh` (near lines 69, 154, 175)
- Modify: `tests/chezmoi-templates.sh:157` (add `"local-media"` to the all-optional fixture's `profiles`)
- Regenerate: `docs/TOOLS.md` with `./script/tools --write`

- [ ] **Step 1: Write the failing assertions in `tests/render-brewfile.sh`**

Beside the existing `refute_match '^cask "lm-studio"'` on the default render:

```bash
refute_match '^cask "comfy"' "$TMP/Brewfile"
```

Add `local-media` to the `--profiles` list of the optional render at line 154, and beside `grep -q 'cask "lm-studio"'`:

```bash
grep -q 'cask "comfy"' "$TMP/optional.Brewfile"
```

Then a separate render proving the two profiles are independent:

```bash
"$ROOT/script/render-brewfile" --profiles core,local-media --output "$TMP/media.Brewfile" >/dev/null
grep -q 'cask "comfy"' "$TMP/media.Brewfile"
refute_match '^cask "lm-studio"' "$TMP/media.Brewfile"
```

- [ ] **Step 2: Run it and see it fail**

Run: `./tests/render-brewfile.sh`
Expected: FAIL, `local-media` is not a valid profile.

- [ ] **Step 3: Create `profiles/local-media.Brewfile`**

Follow the header style of `profiles/local-llm.Brewfile`. The header must state: opt-in and not in the default set; the documented second exception to the no-local-runtime rule, with the ADR number from Task 2; the app bundles its own Python and PyTorch; it self-updates (`auto_updates`) outside `brew upgrade` and `./script/update-report`; its server must stay on loopback; custom nodes are arbitrary Python and checkpoints should be safetensors, not pickle. The one entry, with the purpose comment `script/tools` reads:

```ruby
cask "comfy" # Node-based generator for image, video and audio using local diffusion models.
```

- [ ] **Step 4: Register the profile** in `script/lib/profiles.sh`, `chezmoi/.chezmoi.toml.tmpl` and the `tests/chezmoi-templates.sh` fixture, each directly after `local-llm`.

- [ ] **Step 5: Regenerate the catalogue**

Run: `./script/tools --write`
Expected: `docs/TOOLS.md` gains a `local-media — 1 package(s)` section.

- [ ] **Step 6: Run the tests**

Run: `./tests/render-brewfile.sh && ./tests/chezmoi-templates.sh && ./script/tools --check`
Expected: all pass. If the profile-catalogue consistency check names another place that lists profiles, add `local-media` there after `local-llm`.

- [ ] **Step 7: Check the token against Homebrew**

Run: `./script/check-tokens`
Expected: `comfy` resolves. Needs network; say so if it could not run.

---

### Task 2: Mac — the decision and the documentation

**Files:**
- Modify: `docs/DECISIONS.md` (append `## ADR-063`; add a row to the ADR-046 table near line 2194)
- Modify: `AGENTS.md:38-39`, `profiles/AGENTS.md:34-37`, `README.md:137` and `README.md:167-171`
- Modify: `docs/OPERATIONS.md` (new subsection after `### LM Studio: opt-in local-llm profile`, line 1172)
- Modify: `docs/MANUAL-SECURITY.md` (only if a telemetry opt-out is found)
- Modify: `TASKS.md`
- Modify: `profiles/local-media.Brewfile` (fill in `ADR-063`)

**Interfaces:**
- Consumes: the `local-media` profile and `cask "comfy"` from Task 1.

- [ ] **Step 1: Research telemetry from primary sources**

Read docs.comfy.org and the `Comfy-Org/desktop` repository for what the desktop app reports and how it is turned off. Record the source URLs. Three outcomes:
- a verified opt-out exists: add the row to ADR-046 and the clicks to `docs/MANUAL-SECURITY.md`, marked MANUAL;
- it reports and has no opt-out: stop and tell the operator; ADR-046 forbids such a tool;
- it could not be established without the installed app: add a placeholder row saying so, as the Slack row does, and a `TASKS.md` entry.

- [ ] **Step 2: Write `## ADR-063: A second local inference application, for media, in its own opt-in profile`**

Status accepted. Model it on ADR-025 and cover, in this order: why (video and animation for presentations and training material, on the Apple GPU); that ADR-025's reasoning carries over because the exclusion was about an always-present self-updating runtime in the baseline, which an opt-in profile avoids; why a separate `local-media` profile and not a line in `local-llm`; the three ADR-025 properties as they apply here (self-updating, loopback only, weights as trust surface); what is worse than LM Studio (custom nodes are arbitrary Python from GitHub; the app bundles PyTorch, which `profiles/AGENTS.md` names and the literal-token placement test cannot see); what was not chosen (`comfy-cli` source install, postponed; a container, which loses the Apple GPU); licence classification, verified from the upstream repository; what is unverified (bind address and port, `PATH` additions, video model support on Apple silicon). Do not claim anything true of only one of the two Macs.

- [ ] **Step 3: Update the one-runtime wording**

Each place that says LM Studio is the only permitted local inference runtime now names both: LM Studio via `local-llm` (ADR-025) and ComfyUI via `local-media` (ADR-063), both opt-in. `profiles/AGENTS.md` keeps the Ollama, llama.cpp, PyTorch and Open WebUI exclusion and adds that ComfyUI's bundled PyTorch is the recorded exception. `README.md` gains a `local-media` line in the profile list after `local-llm`.

- [ ] **Step 4: Add the `docs/OPERATIONS.md` subsection `### ComfyUI: opt-in local-media profile`**

Same shape as the LM Studio one: the `./bootstrap plan --profiles ...,local-media` line, first-launch notes, keep the server on loopback, prefer safetensors, review a custom node before installing it, and that updates arrive outside the reviewed flow.

- [ ] **Step 5: Add `TASKS.md` entries** (unfinished work only)

- confirm on hardware that the ComfyUI server binds `127.0.0.1`, and record the port in ADR-063;
- confirm whether the app adds anything to `PATH`;
- `comfy-cli` and driving ComfyUI from Claude: postponed by the operator on 2026-12-31; needs its own placement decision;
- the telemetry entry, if Step 1 ended in a placeholder.

- [ ] **Step 6: Run the full gate**

Run: `REQUIRE_LINTERS=1 REQUIRE_CHEZMOI=1 ./script/test`
Expected: `All repository tests passed`. Then `./bootstrap plan --profiles core,local-media` shows `comfy` and no `lm-studio`.

---

### Task 3: Windows — the `local-media` profile

Work in `~/workspace/setup/setup-dev-win`. Run `git status` first; do not overwrite unrelated work.

**Files:**
- Modify: `profiles/apps.psd1` (`Order` at line 13; new entry after `local-llm` at line 50)
- Modify: `tests/Apps.Tests.ps1:14-15,53,101`
- Modify: `script/lib/PostureChecks.psm1:24-26` and its test file under `tests/`
- Modify: `script/setup.ps1:10`, `script/verify.ps1:13` (help text profile lists)
- Modify: `README.md:37`, `docs/OPERATIONS.md:114,120,657`, `docs/DECISIONS.md` (append `## ADR-036`), `TASKS.md`

- [ ] **Step 1: Write the failing tests in `tests/Apps.Tests.ps1`**

- rename the first test to "the nine profiles" and expect `@('core', 'dev', 'security', 'productivity', 'backup', 'productivity-extra', 'local-llm', 'local-media', 'lab')`;
- add the case `@{ Profile = 'local-media'; Ids = @('Comfy.ComfyUI-Desktop') }`;
- the unknown-name message becomes `'*nope*Valid: core, dev, security, productivity, backup, productivity-extra, local-llm, local-media, lab*'`.

In the posture tests, find the test that covers the listener process list and add `'ComfyUI'` to what it expects; if no test names the list, add one asserting `$script:ListenerProcesses` contains `'ComfyUI'` through `InModuleScope PostureChecks`.

- [ ] **Step 2: Run and see them fail**

Run: `pwsh -File script/test.ps1`
Expected: the edited tests FAIL. If `pwsh` is not on this machine, say so and continue; the gate then runs in CI.

- [ ] **Step 3: Edit `profiles/apps.psd1`**

`Order` gains `'local-media'` between `'local-llm'` and `'lab'`, and:

```powershell
        'local-media' = @(
            @{ Id = 'Comfy.ComfyUI-Desktop'; Name = 'ComfyUI' }
        )
```

- [ ] **Step 4: Edit `script/lib/PostureChecks.psm1`**

Append `'ComfyUI'` to `$script:ListenerProcesses` and extend the comment above it: ComfyUI's owning process name is also unconfirmed until seen on hardware.

- [ ] **Step 5: Update the documentation**

- `script/setup.ps1` and `script/verify.ps1` help text: add `local-media` after `local-llm`.
- `README.md` and `docs/OPERATIONS.md` tables: a `local-media | no | ...` row after `local-llm`; the opt-in-to-everything command gains `local-media`.
- `docs/OPERATIONS.md` near line 657: an acceptance item to confirm ComfyUI's process name with the app running and correct `$script:ListenerProcesses` if it differs.
- `docs/DECISIONS.md`: `## ADR-036: local-media, ComfyUI as a second opt-in local inference application`. Status accepted, 2026-12-31. Nine profiles now; ComfyUI runs on Windows directly, not in WSL, by operator decision; one instance on the default GPU; winget, unpinned (ADR-016); the listener check covers it with an unconfirmed process name; `comfy-cli` and Claude integration postponed. Note in ADR-022 that the count of eight is superseded by ADR-036.
- `TASKS.md`: the postponed `comfy-cli` and Claude work, and confirming the winget package installs unelevated.

- [ ] **Step 6: Run the gate**

Run: `pwsh -File script/test.ps1 -RequireLinters`
Expected: all pass. Then `grep -rn "eight profiles\|local-llm, lab" --exclude-dir=.git --exclude-dir=superpowers .` returns nothing that still lists profiles without `local-media`.

---

### Task 4: Report

- [ ] **Step 1:** Run `git status` and `git diff --stat` in both repositories.
- [ ] **Step 2:** Report to the operator: what changed in each repository, which gates ran and their result, what could not be tested (installing and launching the app, bind address, GPU video models, Windows behaviour if `pwsh` was absent), and the telemetry finding. Ask whether to branch, commit and open pull requests.
