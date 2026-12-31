# ComfyUI on the Mac and the Windows PC — design

Date: 2026-12-31. Covers `setup-dev-mac` and `setup-dev-win`. Size: a small change in
each repository.

## Intent

The operator wants ComfyUI on the Mac and on the Windows PC to make video and
animation: text to video, video to video and related work, for business presentations,
chess explanation videos and training material for the kids. The Mac uses its own GPU;
the Windows PC uses the RTX 4090.

It should be installed and treated the way LM Studio is: an opt-in desktop application,
native on each machine.

## Goals

1. Selecting one opt-in profile installs the Comfy Desktop app on the Mac.
2. Selecting one opt-in profile installs the Comfy Desktop app on Windows.
3. The default profile selection on both machines is unchanged.
4. The Mac's "LM Studio is the only permitted local inference runtime" rule is widened
   by a recorded decision, not silently.

## Non-goals

- Linux and WSL. Neither Linux repository changes. ComfyUI does not run in WSL.
- `comfy-cli` and driving ComfyUI from Claude. Postponed by the operator; recorded as
  unfinished work in each repository's `TASKS.md`.
- Choosing or pinning a GPU. One instance, the app's default device.
- Models, custom nodes and workflows. The repositories install the app and nothing
  inside it.

## Anti-goals

- ComfyUI in the default profile set of either machine.
- A PyTorch or Python environment that the repositories create or maintain.
- A ComfyUI server reachable from the network.

## Constraints

- Mac: `AGENTS.md` and ADR-025 permit LM Studio only; `profiles/AGENTS.md` excludes
  PyTorch from the baseline. The app bundles its own Python and PyTorch.
- Mac: the profile catalogue is declared in four places and
  `./script/test` checks they agree. `tests/placement-policy.sh` refutes an `ai`
  profile name.
- Windows: applications come from winget only, newest stable, never pinned.
- Both: every server the workstation runs binds loopback.

## Approaches

- **A. Comfy Desktop app on both, opt-in (chosen).** Homebrew cask `comfy` on the Mac,
  winget `Comfy.ComfyUI-Desktop` on Windows. Same shape as LM Studio, smallest change,
  nothing in the host Python. It updates itself outside the reviewed update flow.
- **B. Source install managed by `comfy-cli`.** Pinned versions and full CLI control,
  at the cost of a PyTorch environment to maintain and an exception to winget-only.
  Not chosen: the operator wants it to work like LM Studio and postponed the CLI.
- **C. Desktop on the Mac, a GPU container in WSL on Windows.** Rejected by the
  operator: ComfyUI runs on Windows directly.

## Design

Builder's calls are marked "(call)"; the operator has not decided them.

### Mac (`setup-dev-mac`)

- New opt-in profile `local-media` (call) holding `cask "comfy"`. A separate profile,
  not a second line in `local-llm`, because ComfyUI is not an LLM runtime and the two
  should be selectable independently. The name avoids the refuted `ai` token.
- Register the profile everywhere `local-llm` is declared: `script/lib/profiles.sh`,
  `chezmoi/.chezmoi.toml.tmpl`, the profile lists in `tests/`, `README.md`,
  `docs/TOOLS.md`.
- New ADR, modelled on ADR-025, recording:
  - a second local inference application is permitted, opt-in only;
  - it self-updates (`auto_updates`), so it is outside `brew upgrade` and
    `./script/update-report`;
  - its server must stay on loopback;
  - custom nodes are arbitrary Python from GitHub and are a larger trust surface than
    LM Studio's models; prefer safetensors, avoid pickle checkpoints;
  - telemetry: find out whether the app reports usage and how to turn it off, and add
    the row to ADR-046 (verified opt-outs only).
- Update the one-runtime wording in `AGENTS.md`, `profiles/AGENTS.md`, `README.md` and
  the local-AI section of `docs/OPERATIONS.md`.

### Windows (`setup-dev-win`)

- New opt-in profile `local-media` (call, same name as the Mac) in
  `profiles/apps.psd1` with `Comfy.ComfyUI-Desktop`, added to `Order`.
- Update the profile lists in `tests/Apps.Tests.ps1`, `script/setup.ps1`,
  `script/verify.ps1`, `README.md`, `docs/OPERATIONS.md` and `docs/DECISIONS.md`.
- Add the app's server process to the listener watch list in
  `script/lib/PostureChecks.psm1`, marked unconfirmed until seen on hardware, as
  LM Studio's is.

### Checks to make while building

- The cask token `comfy` and the winget ID `Comfy.ComfyUI-Desktop` still resolve.
- The app's server binds `127.0.0.1` on both machines, and which port.
- Whether the Mac app adds anything to `PATH` that the shell templates must handle, as
  LM Studio's `~/.lmstudio/bin` does.
- Whether the video models the operator wants run on the Apple GPU. This is a fact to
  report, not something the repository can fix.

## Left to the builder

The ADR number and wording, the exact test edits, and the `TASKS.md` entries for the
postponed CLI and Claude work.

## Testing

Mac: `REQUIRE_LINTERS=1 REQUIRE_CHEZMOI=1 ./script/test`, a rendered Brewfile with the
new profile, and `./script/check-tokens`. Windows: the Pester suite. Installing and
launching the app on each machine is a manual check by the operator.
