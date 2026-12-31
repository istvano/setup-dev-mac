# Local media generation. Opt-in and deliberately not part of the default set.
#
# This profile is the second documented exception to the "no local inference
# runtime in the baseline" rule in profiles/AGENTS.md, after local-llm (ADR-025).
# See ADR-063 for the reasoning and the operating constraints.
#
# The app bundles its own Python environment and PyTorch. Nothing lands in the host
# Python, mise or uv, and the repository creates and maintains none of it. PyTorch
# is named in the profiles/AGENTS.md exclusion; the placement test matches literal
# tokens and cannot see it inside the bundle, so the exception is stated here.
#
# Four things to keep in mind, the first three shared with LM Studio:
#
#   1. It updates itself. The cask carries auto_updates, so new code arrives
#      without passing `brew upgrade` or ./script/update-report.
#   2. Its server must stay on loopback, matching the serving invariant in
#      AGENTS.md. Do not start it with a listen address other than 127.0.0.1.
#   3. The weights are a trust surface. Prefer safetensors; avoid pickle-backed
#      .ckpt, .pt and .bin checkpoints, which execute code on load.
#   4. Custom nodes are arbitrary Python fetched from GitHub and run with the
#      user's privileges. This is a larger trust surface than anything LM Studio
#      has. Read a node before installing it.
#
# The cask declares `depends_on arch: arm64` upstream; both supported Macs satisfy it.
#
# It is separate from local-llm because it is not an LLM runtime and the two are
# selected independently.
cask "comfy" # Node-based generator for image, video and audio using local diffusion models.
