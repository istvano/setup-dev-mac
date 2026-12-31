# Architectural decisions

## ADR-001: Use chezmoi as the configuration engine

**Status:** accepted

Chezmoi provides templating, machine-specific data, idempotent scripts and a
reviewable diff/apply boundary without introducing Nix as a second operating
system package model.

## ADR-002: Use a minimal Strap-inspired bootstrap

**Status:** accepted

The bootstrap installs only the initial trust set and applies conservative
screen-lock/firewall controls. It does not copy Strap's Desktop recovery-key
handling, automatic FileVault activation or broad system mutation.

## ADR-003: Keep the macOS host minimal, not empty

**Status:** accepted

Tools requiring native GUI, Keychain, display APIs, raw host networking,
system extensions or low-latency filesystem interaction stay native. Services,
databases and repeatable scanners belong to the project that uses them.

## ADR-004: Keep MLX dependencies project-local

**Status:** accepted

MLX is a Python dependency, so each project that needs it declares `mlx` in its
own uv environment. The workstation does not deploy a shared `native-ai`
environment or controller. MLX-LM, notebooks and serving tools are
project-specific additions; any development server must bind to loopback by
default and must not be presented as production-safe.

## ADR-005: Use Rancher Desktop with Moby as the free default runtime

**Status:** superseded by ADR-037

Moby provides the Docker API required by Compose and common development tools.
OrbStack is the paid alternative; Colima is the CLI-only alternative. Only one
runtime should be active.

## ADR-006: Use immutable image digests for execution

**Status:** accepted

Project repositories own image selection and should resolve mutable upgrade
inputs to reviewed immutable digests. This workstation repository does not
provide an image controller or shared scanner wrappers.

## ADR-007: Install BetterDisplay natively

**Status:** accepted

Display discovery, HiDPI scaling, DDC brightness and macOS display control
require host integration and are not meaningful container workloads.

BetterDisplay is a hard requirement rather than a convenience: this workstation
shares its monitors with a second Mac, and DDC input switching is how the
displays are moved between the two machines. Removing it removes the ability to
use both machines at one desk.

DDC support, brightness, volume, power and input switching are all free-tier
features, so no licence is required for this use case. Advanced keyboard
shortcuts are Pro-only, which matters only if input switching is to be bound to
a hotkey rather than driven from the menu bar.

Keyboard and pointer sharing between the two Macs is not a package decision:
macOS Universal Control provides it natively.

## ADR-008: Use `just` as a thin command UX, not an implementation layer

**Status:** accepted

The repository orchestrates named workflows rather than incremental file
builds. Shell scripts remain canonical; `justfile` recipes delegate to them.

## ADR-009: Use hierarchical AGENTS.md plus repo-local Codex skills

**Status:** accepted

Root instructions define global invariants; nested files narrow constraints by
directory. Skills provide progressive-disclosure workflows for broad
maintenance and tool-placement tasks.

## ADR-010: Keep service dependencies project-local by default

**Status:** accepted

Databases, queues, vector stores, scanners and similar dependencies are declared
in each project's own container configuration rather than run as a global
workstation stack. This keeps versions, configuration, data lifecycle and
teardown coupled to the project that owns them. The workstation repository does
not maintain or deploy a shared container stack.

## ADR-011: Do not depend on Ruby in repository automation

**Status:** accepted

Repository scripts, validation and CI do not install or invoke Ruby. Generated
Brewfiles are checked against the deliberately restricted `brew` and `cask`
entry syntax using Python, which is already required by the validation suite.
Homebrew Bundle may use Homebrew's own bundled Ruby internally; that is an
implementation detail of the selected host package manager, not a repository
runtime dependency.

## ADR-012: Keep hazardous and stateful capabilities out of the baseline

**Status:** accepted

The initial workstation does not run multiple container runtimes
simultaneously, install native PostgreSQL, Redis or Qdrant daemons, enable
FileVault automatically, export recovery keys or install Rosetta automatically.
These exclusions preserve explicit trust and execution boundaries and therefore
belong in the decision record rather than the operational backlog.

ADR-054 adds an opt-in Rosetta installer and leaves this exclusion standing: nothing
runs it, and it never accepts Apple's licence on the operator's behalf.

## ADR-013: Keep the default profile small and specialist capabilities opt-in

**Status:** accepted, amended by ADR-038 and ADR-062 (the ceiling).

ADR-038 moves `kubernetes` out of the specialist list and into the default set: this
workstation exists for Docker and Kubernetes development, so a default that cannot do
Kubernetes is incomplete rather than lean. The principle below is unchanged and still
governs cloud CLIs, data clients, privileged monitors and personal applications.

The default installation selects only `core`, `dev`, `security` and the minimal
`productivity` profile. Cloud providers, Kubernetes, data clients, privileged
security monitors and personal productivity applications use explicit profile
fragments. This prevents unrelated credentials, background components,
permissions and update surfaces from entering the default trusted computing
base while keeping reviewed specialist tools reproducible.

## ADR-014: Isolate browser contexts with separate data roots

**Status:** accepted

When `productivity-extra` is selected, the workstation provisions `personal`
and `work` data roots for both Chrome and Firefox Developer Edition. A
repository-owned launcher passes the supported browser command-line options
instead of editing browser-owned profile registries or preference databases.
Additional contexts are explicit. Browser account sync remains a user decision
because signing multiple contexts into the same sync account can weaken the
intended separation.

## ADR-015: Permit single-binary scanners on the host as an opt-in profile

**Status:** accepted

ADR-010 keeps repeatable, CI-equivalent scanning inside each project's own
containers, and that remains the rule for anything reproducible. The
`security-scan` profile additionally permits a specific class of tool on the
host: single static binaries with no daemon, no persistent state and no
privileged access, used interactively to inspect an artefact before deciding to
trust it.

`trivy`, `syft`, `grype`, `osv-scanner`, `trufflehog`, `hadolint` and `dive`
qualify. Anything requiring a service, a database, credentials or elevated
privileges does not, and stays in the project container.

The profile is opt-in and is not part of the default selection.

## ADR-016: Declare macOS defaults in a table and verify them by read-back

**Status:** accepted

macOS silently ignores `defaults` keys it no longer honours: the write succeeds,
the value is stored and nothing changes. A write-only script cannot distinguish
"applied" from "accepted and ignored", and the set of ignored keys changes with
every macOS release.

`script/macos-defaults` therefore declares each setting once as
`section|scope|domain|key|type|value` and drives `apply`, `--dry-run`, `--diff`
and `--verify` from that single table. `--verify` reads every value back and
exits non-zero on drift, so `script/hardening-check` can gate on it and the
keys this macOS version ignores become a recorded, reviewable list.

Previous values are recorded before the first write so changes are reversible.
Privileged writes are listed and confirmed as a group rather than elevating
silently. Keys protected by TCC, such as the Safari domain, are reported as
unreadable rather than treated as failures.

## ADR-017: Sign commits with OpenPGP by default, and split work identity

**Status:** accepted

Commit signing is configured but disabled until a key is supplied, so the
default installation is unchanged.

`gitSigningMethod` selects the mechanism. **`gpg` is the default.** OpenPGP is
what the user asked for, it is verified by every forge without extra
configuration, and it extends to a key held on a hardware token without changing
the Git configuration. `gnupg` and `pinentry-mac` are in the `core` profile;
host placement is required because gpg-agent needs a GUI pinentry and, for a
smartcard key, direct USB access a container cannot be given.

`~/.gnupg` is managed with chezmoi's `private_` prefix so the directory is 0700;
gpg refuses to run otherwise. `gpg.conf` sets long key IDs and full
fingerprints, because short IDs are trivially collidable and must never identify
a key, and disables automatic key retrieval so fetching a key stays a deliberate
trust decision rather than a side effect of verifying a signature. gpg-agent
caches a passphrase for 30 minutes idle and 8 hours maximum, which is long
enough for a session but stops an unattended unlocked machine from signing
indefinitely.

gpg-agent does not serve SSH keys. `~/.ssh/config` uses the macOS agent or the
password manager's agent, and running two SSH agents makes it ambiguous which
key answers a request.

The `ssh` method remains available for a key held by 1Password, Secretive or a
YubiKey resident key, verified through an `allowedSignersFile`. That file is
emitted only for the `ssh` method; under `gpg` it is not consulted by Git.

Git identity is split by directory with `includeIf gitdir:`, mirroring the
`personal` and `work` browser data roots established in ADR-014. The same
isolation reasoning applies: contexts that should not be conflated should not
share an identity by default.

## ADR-018: Own backup in the repository rather than leaving it manual

**Status:** accepted

Encrypted, verifiable, off-site backup is a security control, not a
convenience, and leaving it entirely manual meant it stayed undone. The
`backup` profile installs `restic` and `rclone`, with the runbook in
`docs/OPERATIONS.md`.

Host placement is required: these tools read the real home directory and reach
external and off-site storage, which a project container deliberately cannot do.
They supplement encrypted Time Machine rather than replacing it. Scheduling
remains explicit and opt-in; this repository does not install a background agent
without the user asking.

## ADR-019: Allow Touch ID for sudo, opt-in, through `sudo_local`

**Status:** accepted

Touch ID for `sudo` reduces password exposure to shoulder-surfing and keyloggers
during frequent privileged operations. It is enabled only by the explicit
`./bootstrap install --with-touchid-sudo` flag and never by default.

The implementation writes `/etc/pam.d/sudo_local`, which Apple provides for
exactly this purpose and which survives macOS updates. Editing `/etc/pam.d/sudo`
directly is not done: system updates overwrite it, which can silently remove the
configuration or, worse, leave a broken PAM stack.

## ADR-020: Deliberate exclusions from the desktop and tap surface

**Status:** accepted

These were evaluated and rejected for the baseline, recorded here so they are
not silently reconsidered:

- **Santa** (binary allowlisting): a system extension that needs a rule
  management and distribution story. Valuable, but it is a fleet control, not a
  single-workstation default.
- **Karabiner-Elements**: installs a DriverKit extension that observes all
  keyboard input. That is a material expansion of the trusted computing base for
  a remapping convenience.
- **AeroSpace** and **tflint**: available only from third-party taps. Adding a
  tap extends the trusted software supply chain beyond homebrew-core and
  homebrew-cask, and needs its own decision rather than arriving as a
  side effect of wanting one tool.

## ADR-021: Consolidate runtime management on mise

**Status:** accepted

Node, Go, Java, Rust and pnpm are declared in
`chezmoi/dot_config/mise/config.toml.tmpl`. Homebrew installs none of them.

Rust is the case that matters. mise manages Rust by driving rustup: it installs
rustup itself when absent and sets `RUSTUP_TOOLCHAIN` for the selected version.
A `brew "rustup"` alongside it is therefore not a second implementation but a
second *place the toolchain version is decided*, which is how a project ends up
building against a different compiler than the one its `mise.toml` names.

`uv` remains separate and stays in `core`. It is the Python package and
environment manager for project-local work, including MLX (ADR-004), and is not
competing with mise for the same responsibility.

This removes the rustup fix-up block from
`run_onchange_after_20_configure-runtimes.sh.tmpl` and the Homebrew rustup keg
from `PATH` in `dot_zshrc.tmpl`; `mise install` now provisions everything.

## ADR-022: One tool per job in the default profile

**Status:** accepted

The default profile carries exactly one tool for each job. Every entry is
software that executes on the host from first boot, so a second tool for the
same task is trusted code that buys nothing.

Removed, with the replacement that already covers the use case:

| Removed | Replacement |
|---|---|
| `htop` | `btop`, which shows the same process view plus CPU, memory, disk and network. htop is available opt-in in `productivity-extra` (ADR-053); the default keeps btop alone |
| `tree` | `eza --tree`, already aliased as `lt` in `dot_zshrc.tmpl` |
| `difftastic` | `git-delta`, already wired in as Git's pager and `diffFilter` |
| `wget` | the system `curl`, which the bootstrap and every repository script already use |

`tests/render-brewfile.sh` asserts both directions: each replacement is present
*and* each duplicate is absent. Asserting only the absence would let a future
change satisfy the rule by removing the capability instead of the duplicate.

Two exceptions are deliberate. `actionlint` depends on `shellcheck`, and `nmap`
depends on `openssl@3`; both are still declared explicitly. A tool that is
relied on directly should be declared directly, not acquired as a side effect of
another package's dependency graph, which can change without notice.

Two further carve-outs, stated rather than left to look like oversights:

- **AI coding agents are not one job.** `codex`, `claude-code` and `opencode`
  all sit in `dev`. They are not substitutes: each reaches a different model
  provider, and the plurality is the reason for having them. The rule targets
  redundant tools, not deliberate access to different backends.

  ADR-044 extended this to five, and the channel differs for each because the
  packaging does, not because the rule bent: `codex` and `claude-code` are casks,
  `opencode` a formula, `cline` an `npm:` tool declared in mise's config, and
  `aider` a pinned `uv` tool installed by chezmoi hook 29. None of the last two
  is in a Brewfile, and `tests/placement-policy.sh` asserts they stay out.
  OpenHands is a sixth, in a container, under ADR-043.
- **`curl` and `xh` coexist in `core`.** `curl` is what scripts and the
  bootstrap call and must not be removed; `xh` is for interactive API work,
  which is a daily task on this machine. Removing `xh` as a duplicate was the
  wrong call for this workload and was reversed.

Tools that are useful but not baseline stay in the profile commented out with
the reason, rather than deleted, so the evaluation is not repeated later. A
duplicate is deleted outright: leaving it commented invites reintroducing a
second tool for a job that is already covered.

## ADR-023: No pre-commit framework; `./script/test` and CI are the gate

**Status:** accepted

A `pre-commit` configuration briefly ran the lint and format checks on every
commit. It was removed after measuring it:

| Hook | Cost | Frequency |
|---|---|---|
| `tests/shell-syntax.sh` | 1633 ms | every commit |
| `tests/format.sh` | 815 ms | every commit |
| `script/test` | 5693 ms | every push |

Roughly 2.4 seconds per commit, and not constant: the format hook ran
`gitleaks detect` over the entire history each time, so the cost grew with every
commit ever made. The hooks also used `always_run` with `pass_filenames: false`,
so editing one comment re-linted every shell file in the repository.

The checks themselves are not in question — they run unchanged in
`./script/test` and in CI on every push, which is where a growing full-history
scan belongs. What was rejected is paying that cost on an operation as frequent
as `git commit`.

`brew "pre-commit"` is therefore not installed. If per-commit enforcement is
ever wanted again, scope it: `gitleaks protect --staged` is constant-time
because it reads only the staged diff, and shellcheck should receive changed
files rather than the whole tree.

## ADR-024: Keep continuously polling menu-bar agents out of the profiles

**Status:** accepted

`stats` was removed from `productivity-extra`. It polls hardware sensors
continuously to display a reading that `btop` produces on demand, so it is a
permanent background cost for an occasional need, and it duplicates a tool
already in `core` (ADR-022).

The same test applies to any future menu-bar utility: an agent that samples on a
timer forever must justify itself against running a CLI when the question is
actually asked. This does not apply to agents whose value *is* continuous
presence, such as the outbound firewall or the display manager.

## ADR-025: Permit one local inference runtime, in an opt-in profile

**Status:** accepted. ADR-063 later permits a second application, for media, in its
own opt-in profile; this decision's reasoning is unchanged.

`profiles/AGENTS.md` excludes Ollama, llama.cpp, PyTorch and Open WebUI from the
baseline. LM Studio bundles llama.cpp and MLX engines, so it falls under that
exclusion and is added only on explicit direction, as the maintainer skill
requires, and only in an opt-in `local-llm` profile. The default selection is
unchanged.

The exclusion was never about local inference being unwanted. It was about a
model runtime becoming an always-present, self-updating component of the
baseline. Confining it to an opt-in profile preserves that.

Three properties make this cask unlike anything else installed here, and they
are recorded because they are easy to forget:

- It self-updates. The cask carries `auto_updates`, so new code arrives without
  `brew upgrade` and never appears in `./script/update-report`. It is outside
  the reviewed update flow by construction.
- Its server must remain on loopback. The OpenAI-compatible endpoint defaults to
  `localhost:1234`; enabling "Serve on Local Network" would publish an
  unauthenticated inference endpoint, contradicting the serving invariant.
- The weights are the trust surface, not the application. GGUF and safetensors
  are data; pickle-backed `.bin` checkpoints execute code on load. Model
  publishers are a supply-chain dependency like any other.

The profile is named `local-llm`, not `ai`: `tests/placement-policy.sh` asserts
`profiles/ai.Brewfile` does not exist and refutes a bare `ai` token, which
enforces ADR-004's rule that there is no shared workstation AI environment.

Note that the placement test refutes the literal token `llama.cpp` and therefore
does not catch a bundled engine. The rule is stated here rather than left to a
check that cannot see it.

MLX placement is unchanged by this decision. It remains a project-local uv
dependency under ADR-004; `local-llm` installs a GUI application, not a Python
environment.

## ADR-026: Judge a candidate on maintenance, not popularity

**Status:** accepted

Three tools were proposed and evaluated together. Two were rejected on evidence
gathered before installing anything, and the rule they produced is recorded here
because star counts are the metric people reach for first and are the least
informative.

**Kap — rejected.** 19,300 stars, MIT, and effectively abandoned: last release
3.6.0 in October 2022, with one CI-config commit since. It bundles Electron
13.6.9, so its Chromium has had no security updates since 2021, and it holds
Screen Recording permission while doing so. Popularity measured a project that
was healthy years ago. CleanShot X in `paid` and the built-in Cmd+Shift+5 cover
the use case; `obs` is the free alternative if a non-paid recorder is wanted.

**Rockxy — rejected.** AGPL-3.0, 577 stars, but created in March 2026 with one
human contributor holding 448 of 453 commits, two watchers, 98 open issues and a
pre-1.0 version. It is also an intercepting proxy, so it would hold a trusted
root CA capable of decrypting every TLS session on the machine. That privilege
demands a maintenance story stronger than one person and four months. Replaced
by mitmproxy: MIT, 44,500 stars, commits landing daily, and no cask self-update
to bypass the reviewed upgrade flow.

**iTerm2 — accepted**, in `productivity-extra`. ADR-022 restricts one tool per
job to the *default* profile, so a second terminal is permitted opt-in. Ghostty
stays in `core` because the managed terminal configuration is written for it.

The checks that produced these decisions, in order of usefulness: date of the
last release (not the last commit — a CI tweak is not maintenance), number of
humans with meaningful commit counts, bundled runtime versions for anything
Electron-based, and whether the cask self-updates outside `brew upgrade`. Stars
came last and changed no outcome.

## ADR-027: Provide the isolated Linux VM the architecture already required

**Status:** accepted

`docs/ARCHITECTURE.md` and the placement matrix in
`.agents/skills/add-workstation-tool/references/placement.md` have always named
an isolated Linux VM as one of four execution domains, owning exploit
development, malware analysis, untrusted binaries, ptrace and GDB workflows, and
x86-specific testing.

No profile installed any VM tooling. For the repository's entire life the
placement matrix has been routing the most dangerous class of work to a boundary
that did not exist, which in practice means that work either did not happen or
happened somewhere less safe. Colima's VM is a container runtime and is not a
substitute: it exists to serve a Docker API, not to contain hostile code.

The `lab` profile closes this:

- **Lima** for the common case: scriptable, disposable Linux VMs declared in
  YAML, running arm64 guests on Virtualization.framework.
- **UTM** for what Lima cannot do: a GUI, non-Linux guests, and **x86_64
  emulation**, without which the architecture's x86-specific testing claim stays
  unmet. Emulation is slow, so it is a deliberate choice rather than a default.
- **Ansible** so lab machines are provisioned from source and can be destroyed
  and rebuilt rather than repaired.

The profile is opt-in. Two operating rules keep the boundary real rather than
nominal, and are documented in `docs/OPERATIONS.md`: no home, SSH or credential
directories are mounted into a lab VM, and snapshots are taken before running
anything untrusted and reverted afterwards. A VM that is continuously patched
in place is no longer isolated from what it has run.

## ADR-028: Add the product-management half of the toolchain

**Status:** accepted

The workstation was equipped for engineering and had almost nothing for the
product work done on the same machine: Obsidian for notes and no way to produce
a diagram or a document for someone who does not use a terminal.

The `docs` profile adds `d2` and `pandoc`, with `drawio` for GUI work.

Diagrams-as-code is preferred over a binary canvas for the same reason
infrastructure is code here: a `.d2` source reviews in a pull request, diffs
meaningfully, and outlives the tool that produced it. `drawio` is included
because some diagrams are genuinely faster to draw than to declare, and it works
offline, unlike the browser-based alternatives — but it self-updates outside
`brew upgrade`, so it does not pass through the reviewed update flow.

Figma, Miro, Notion and Linear were rejected: each is a browser application
wrapped in Electron, and the isolated browser contexts from ADR-014 already
provide access to them without adding a runtime to the trusted computing base.

## ADR-029: Manage MCP servers with an approved catalogue and container isolation

**Status:** accepted

An MCP server is arbitrary code holding tool access to the machine. The usual
way to run one is `npx -y some-package@latest`, which downloads and executes
unpinned remote code with full user privileges every time an agent starts. That
contradicts ADR-006 and the rule in `AGENTS.md` against unreviewed remote-script
execution outside the Homebrew bootstrap boundary. Config sprawl across four
agents is the visible problem; this is the actual one.

No single tool manages MCP. Enforcement, isolation and review are three separate
jobs, and the survey found one credible answer for each:

- `mcp-get` is archived upstream and deprecated in Homebrew.
- `mcpm` synchronises configuration across clients. It solves sprawl, not trust.
- Docker's MCP Gateway documents Docker Desktop 4.59+ as a prerequisite, which
  does not fit a Rancher Desktop workstation.

**Enforcement.** Claude Code's managed settings tier supports an approved
catalogue: `allowManagedMcpServersOnly` with `allowedMcpServers`, deployed to
`/Library/Application Support/ClaudeCode/managed-settings.json`. That tier
outranks user, project and local settings, so the catalogue cannot be widened
from a config file. `mcp/managed-settings.json` is the declared state and
`script/mcp-policy` installs and verifies it.

Two properties of the mechanism shape the design:

- **`serverName` is not a security control.** The name is a label the user
  assigns, so any server can be called `github`. `tests/mcp-policy.sh` rejects a
  `serverName` entry in the allowlist, because accepting one would look like
  enforcement while providing none.
- **`serverCommand` matches exactly**, every argument in order. That is the
  lever: allowlist a pinned command and every unpinned variant is refused. The
  test rejects `@latest` and unversioned package specs, which turns ADR-006 from
  a principle into a check that fails the build.

**Isolation, available but not deployed.** ToolHive runs each server in its own
container with minimal permissions and no local credentials, and works with any
Docker-compatible runtime, so Rancher's Moby qualifies. It is **not installed by
default**: nothing in the bootstrap, the profiles or the chezmoi apply path
brings it in. `script/install-toolhive` is an explicit, separate action, and it
fetches a release pinned by SHA-256 in `mcp/toolhive.lock` rather than using the
third-party tap that ADR-020 discourages.

It stays optional because it is pre-1.0, it depends on a running container
runtime, and it changes how servers are reached. Keeping it out of the default
path means the baseline does not acquire a pre-1.0 dependency that most sessions
never use.

Because it is optional, nothing else may assume it: `script/update-report` skips
the version check unless `thv` is actually installed, and `tests/mcp-policy.sh`
treats a missing lock file as valid rather than a failure.

**Review.** The `mcp` profile installs the official `mcp-inspector`, which shows
the tools a server actually exposes. Inspection happens before trust, not after.

### What the two controls cost each other

ToolHive exposes servers over HTTP on loopback rather than as stdio commands, so
a ToolHive-managed server is allowlisted by `serverUrl`, not `serverCommand`.
The allowlist therefore pins a port rather than a package version, and version
pinning moves into the container image ToolHive runs.

That is a deliberate trade, not an oversight: the allowlist entry becomes less
specific, and in exchange the server holds no host credentials and is cut off
from the host network. It is only an acceptable trade with a fixed port.
ToolHive assigns a random proxy port by default, and the only entry matching a
random port is a wildcard such as `http://127.0.0.1:*/*`, which would admit any
process listening on loopback. `tests/mcp-policy.sh` rejects a wildcard loopback
port and the runbook uses `thv run --proxy-port`.

### Stated limitations

**Enforcement covers the Claude Code CLI only.** Codex and opencode read their own
configuration and no allowlist mechanism for either could be confirmed from
their documentation; this decision does not claim one.

The Claude desktop app is a third, and its reason differs from the other two in a way
worth keeping distinct: a mechanism is documented to exist, and it lives somewhere this
repository cannot write. The desktop app's Code tab is Claude Code, but it supplies and
locks its own sessions' MCP servers from claude.ai organisation settings rather than
from the managed-settings tier this file deploys to (ADR-048). So the gap is not
"unknown" as with codex and opencode; it is known, located, and out of reach from a
file on this disk.

The ChatGPT desktop app is a fourth (ADR-052). Its connectors arrive through Developer
Mode, which OpenAI documents as beta, "powerful but dangerous", and explicitly not
verified by them — so this one is not merely ungoverned from here, it is a surface
whose own vendor says to be careful with it.

`script/hardening-check` asks for all four configs to be reviewed by hand and
says plainly that they are checked rather than enforced.

**Without ToolHive, the only control is the allowlist, and it covers one agent.**
That is the cost of leaving isolation optional, and it should not be discovered
later: a server started directly runs as your user, with your environment, your
credentials and your network. The allowlist governs *which* servers may load in
Claude Code; it does nothing to limit what one can reach once loaded, and it
does not apply to Codex or opencode at all. Reach for ToolHive when a server is
not fully trusted, needs credentials, or came from someone else.

**ToolHive is pre-1.0** (v0.41.0 at the time of writing). The lock file and the
update report are the compensating controls.

## ADR-030: Pin language runtime versions, and fix the shell keymap explicitly

**Status:** accepted

A line-by-line review of the managed dotfiles found several places where the
configuration did not do what its comments claimed. Two are recorded here because
the reasoning is durable rather than mechanical.

### Runtime versions are pinned

`mise` previously declared `node = "lts"`, `go = "latest"` and `pnpm = "latest"`.
Those float: the toolchain a project builds against can change with no edit to
any tracked file, which is the same objection ADR-006 raises about mutable image
tags and `tests/mcp-policy.sh` enforces against `@latest`. Applying the rule to
container images and MCP packages while exempting the compilers was inconsistent.

Runtimes are now pinned to explicit minor versions. Bumping one is a reviewed
edit. `rust = "stable"` is retained deliberately: mise delegates Rust to rustup,
where `stable` names a release channel that rustup resolves and records, not an
unpinned fetch.

**A reviewed edit is not the same as a reviewed edit that happens.** `go` sat at
1.25 until Go 1.27 shipped, at which point it fell outside Go's two-major support
window and stopped receiving security fixes — with no edit, no failure and no
report, because nothing compared the pin to anything. Pinning removes surprise
changes; it does not remove the obligation to look. `script/update-report` now
carries that check for every pin here, and asks each one the question its policy
actually poses: whether Go is still *supported*, whether `node` is still the active
LTS, whether the JDK list still contains the newest LTS.

### The zsh keymap is set explicitly

`bindkey -e` is now set. The zsh manual: *"If one of the VISUAL or EDITOR
environment variables contain the string 'vi' when the shell starts up then it
will be 'viins', otherwise it will be 'emacs'."* Because this configuration sets
`EDITOR=nvim`, the shell was silently starting in vi insert mode, and every
plugin binding was landing in a keymap nobody chose. A keymap should not be a
side effect of an unrelated variable.

### Ordering hazards now carry tests, not comments

Two defects were invisible because the result still worked:

- `fzf --zsh` initialised after `atuin init`, and both bind Ctrl-R, so the later
  one won and Atuin search was silently replaced. `tests/placement-policy.sh` now
  asserts the order.
- `Include ~/.ssh/config.d/*` sat below the `Host *` block. ssh uses the first
  value obtained for each keyword, so per-host overrides could never take effect,
  even though a comment invited them. The include now comes first.

A third case, found later in `dot_config/ghostty/config`, is the same lesson in
different clothing. `scrollback-limit` is measured in **bytes**, and Ghostty 1.4
renames it to `scrollback-limit-bytes` precisely because the units were
ambiguous. Set to `10000` as though it were a line count, it produced a 10 KB
scrollback buffer against the 10 MB default — wrong by three orders of magnitude,
while reading as entirely plausible. The comment justifying it was also wrong: it
claimed the limit kept history off disk, but Ghostty never writes scrollback to
disk.

The first fix was itself wrong, and in an instructive way. It switched to
`scrollback-limit-lines`, which says exactly what is meant — but that key arrives
in Ghostty 1.4 and `cask "ghostty"` installs 1.3.1, which rejects it as unknown.
Checking all 18 keys in the file against `Config.zig` at each tag found this: a
config written against the current documentation, for a version that is not the
one installed. Documentation describes the latest release; the cask decides what
runs.

The assertion in `tests/placement-policy.sh` is now on **magnitude rather than
key name**: a byte key must hold at least a megabyte, a lines key at most a
million. That catches the actual defect — a value plausible for the other unit —
which naming a key never could, and it stays correct after a 1.4 upgrade makes
the lines key available.

The general lesson, and the reason these are in a decision record: a
misconfiguration that still produces working behaviour will not be noticed by
use, so it needs an assertion. A comment describing intent is not a control — and
a comment can be confidently wrong, which is worse than no comment, because it
stops the next reader checking.

Where upstream provides a resolver, prefer it over reading the file:
`ghostty +show-config`, `ssh -G <host>`, `starship explain` and
`script/macos-defaults --verify` all report effective values after parsing,
precedence and compatibility renames. Every defect in this record would have been
visible in one of those outputs.

**But check what the resolver actually resolves.** `ghostty +show-config` reports
values after parsing, and that is all: it does not load a theme. The theme was
declared as `catppuccin-mocha`, in this repository's own naming style rather than
Ghostty's `Catppuccin Mocha`, and `+show-config` echoed it back without
complaint while Ghostty refused to start at all. `ghostty +validate-config`
resolves it and says `theme "…" not found`.

A resolver answers one question. Trusting it for a different one is how a check
comes to be believed without being right — the same shape as the checks in
ADR-033 that could not distinguish "not applied" from "not readable".

The font in the same file was wrong in the quieter way. `font-family` was
`JetBrainsMono Nerd Font`, and no such family exists: the cask installs only
monospaced variants, and `ghostty +list-fonts` exposes `JetBrainsMono Nerd Font
Mono`, `JetBrainsMono NFM` and their no-ligature counterparts. A bad theme stops
Ghostty starting; a bad font falls back silently to a default face, so the
terminal opens looking almost right. `+validate-config` passes either way.

Two names in one file, both written in this repository's naming style rather than
the one the tool uses, one loud and one silent. The loud one was found in
minutes. The silent one was found only because the loud one forced someone to
run `+list-fonts`.

## ADR-031: Offer fish as a mutually exclusive shell fragment, without reassigning the login shell

zsh is the default because macOS ships it, but the interactive shell is a
preference, not an architectural constraint. fish is offered as an alternative.

### Why a fragment, not a profile

The shell is a mutually exclusive choice, like the container runtime, the password
manager and the outbound firewall, so it uses the same mechanism:
`profiles/shell-zsh.Brewfile` or `profiles/shell-fish.Brewfile`, selected by
`--shell`. A profile would let both be selected at once, which is meaningless —
and worse, it would still work, so nobody would notice.

Selecting fish therefore *replaces* `zsh-autosuggestions` and
`zsh-syntax-highlighting` rather than adding to them. Those two formulae exist
only to give zsh what the fish reader already does natively, which is also why
fish needs one package where zsh needs two.

It is the only alternative with no `none`: a workstation always has an
interactive shell, so the fragment is appended unconditionally.

### No plugin manager, for either shell

fisher, oh-my-fish, Tide and the zsh frameworks all fetch code from GitHub at
runtime, outside the Homebrew trust boundary that `SECURITY.md` draws. Nothing
here needs them: the prompt is starship, history is Atuin, directory jumping is
zoxide and per-directory environments are direnv, and every one of those supports
fish directly. This is ADR-020 applied to shell plugins.

### The account login shell is not reassigned

Selecting fish sets Ghostty's `command` to run it. It does **not** run `chsh`, and
it does not add a line to `/etc/shells`.

This is the more defensive arrangement, not merely the more cautious one. A shell
configuration that fails to parse costs a terminal tab instead of the ability to
open a working login session, and zsh — which macOS guarantees is present —
remains what `$SHELL`, `ssh <host> <command>` and recovery mode get. Editing
`/etc/shells` also needs sudo, and this repository keeps privileged account
changes manual for the same reason FileVault and the Touch ID PAM entry are
manual: they are hard to reverse and they are the user's decision.

`chsh` is documented in `docs/OPERATIONS.md`, and a `run_onchange` hook reports
the divergence on every apply so it is visible rather than assumed. It is
`run_onchange` and not `run_once` because the selection is part of the script:
switching shells re-runs it, where a `run_once` script would stay silent through
exactly the change worth reporting.

### Two settings that are wrong in the ADR-030 way

Both were found by reading upstream sources rather than by using the result.

The Ghostty `command` line needs `--login`. fish applies
`/etc/paths` and `/etc/paths.d` only for a login shell — `status is-login && command
-sq /usr/libexec/path_helper`, in fish's own `share/config.fish` — and those files
are how macOS installers put themselves on `PATH`. Without `--login`, fish starts
normally and silently has a shorter `PATH` than zsh.

`fish_add_path` ignores a directory that does not exist, and says so only under
`--verbose`. `~/.local/bin` is on fish's `PATH` purely because chezmoi creates it
for `dot_local/bin`, whereas `.zshrc` prepends it unconditionally. If that
directory were emptied, zsh would keep the entry and fish would quietly lose it,
so `tests/placement-policy.sh` ties the two together.

The Control-R collision between fzf and Atuin is the same hazard as in
`.zshrc`: fish's fzf bindings run `bind \cr fzf-history-widget` and Atuin binds
Control-R too, so the later initialisation wins. The order is asserted for both
shells.

`.chezmoiignore` also gets an assertion. It has no `.tmpl` suffix, so the template
test's file selector cannot see it, and it fails open — a broken conditional
simply stops ignoring the target, which looks like nothing happening.

### What fish needs less of

Documented as absences in `config.fish`, because a missing setting otherwise reads
as an oversight: there is no `compinit`/`compaudit` (completions autoload, and
Homebrew's own fish formula "discovers Homebrew-managed completions
automatically"); no `HISTSIZE`, `SAVEHIST` or `SHARE_HISTORY` (history is unbounded
and shared by default, and a leading space already keeps a line out of it); no
`WORDCHARS` fix (Control-W is `backward-kill-path-component`, verified against
fish 4.8.1); and no `ZSH_HIGHLIGHT_MAXLENGTH` equivalent (highlighting and
autosuggestions are part of the reader, not sourced plugins).

What fish needs *more* of is a `status is-interactive` guard, because
`config.fish` is read by every fish process including non-interactive ones, and an
explicit `set -g fish_key_bindings`: that variable is conventionally universal, so
running `fish_vi_key_bindings` once at a prompt persists into every future
session. A global assignment shadows the universal one and keeps the reviewed file
authoritative — the same concern as the zsh keymap in ADR-030, reached by a
different route.

## ADR-032: Declare VS Code extensions with pinned versions; take Nerd Fonts from casks, not the upstream installer

Two additions with one shape in common: both install third-party content, and both
have an easy path that skips review.

### Extensions are the same trust problem as MCP servers

A VS Code extension is unreviewed third-party code running inside the editor
process, with the editor's filesystem access and network egress. The usual way to
install one is to click Install and take whatever the marketplace serves, then let
the editor update it silently forever.

`vscode/extensions.list` gets the answer ADR-029 already gave for MCP server
packages: an exact version on every entry, a stated purpose on every entry, and
`script/vscode-extensions` as the only thing that installs them. Version pinning
is enforced by `tests/vscode-extensions.sh`, which also rejects a commented-out
entry that would not parse if enabled — a trap that otherwise fires during an
apply rather than in CI.

`script/check-extensions` is the sibling of `script/check-tokens` and runs in the
same weekly workflow. A pin is a claim about an upstream registry, and it goes
stale without anyone touching this repository.

### Pinning depends on a setting this repository does not own

VS Code updates extensions itself unless `extensions.autoUpdate` is `false`. With
it on, every pin describes a version that was installed once rather than the one
running now, and the list becomes fiction while still looking maintained.

`settings.json` is a personal file and merging into it would be a destructive edit
of user-owned state, so the scripts do not write it. Instead `--verify` warns when
the setting is not `false` and reports drift regardless. A machine that ignores the
advice is noisy, not silently wrong.

### Only roots are declared

An extension pack installs its children. `ms-python.python` brings Pylance,
debugpy and the environments extension; `ms-toolsai.jupyter` brings four;
`remote-ssh` brings two; `vscode-docker` depends on Container Tools. Ten of the
sixteen declared entries' worth of extensions arrive this way.

Pinning a child would add a version moving on someone else's release schedule for
no benefit. But leaving them undeclared makes `--diff` report ten false
"undeclared" entries, and a diff nobody reads is not a control. So `--diff`
resolves pack membership from each installed extension's own `package.json` on
disk — local, authoritative, and impossible to leave stale, unlike a
hand-maintained table.

Nothing is uninstalled. An extension added by hand is reported and left alone,
the same treatment `script/update-report` gives Homebrew cleanup candidates.

### Nerd Fonts come from casks

The upstream project's `install.sh` clones a multi-gigabyte repository and runs a
remote script, which is outside the Homebrew trust boundary in `SECURITY.md`.
There is no need for it: the `font-*-nerd-font` casks are in `homebrew/cask`
proper — the `homebrew/cask-fonts` tap was merged and no `brew tap` is required,
so ADR-020 is satisfied — and each cask downloads the release archive from
`github.com/ryanoasis/nerd-fonts` with a pinned SHA-256. The result is the same
files through a reviewed, digest-verified path.

The `fonts` profile is opt-in and judged more leniently than the software
profiles, because a font executes nothing, opens no port and needs no permission.
It is still curated rather than complete: `homebrew/cask` carries 71 Nerd Font
casks, and installing all of them only makes the font picker unusable. The
symbols-only font earns its place on capability rather than taste — being glyphs
without an alphabet, it upgrades any unpatched font by fallback.

`font-jetbrains-mono-nerd-font` stays in `core` because
`dot_config/ghostty/config` names it, so the terminal depends on it whether or not
the profile is selected.

### Three failures found by building this, all of the ADR-030 kind

An unknown `font-family` is not an error in Ghostty: it falls back to a default
silently, and upstream carries a discussion titled "Setting the wrong font family
silently fails and the default font is used instead". The symptom is prompt and
`eza --icons` glyphs becoming replacement boxes — a configuration problem that
presents as a rendering problem. `tests/placement-policy.sh` now asserts the
font-family and the `core` cask as a literal pair. Deliberately not derived one
from the other: Homebrew's word splitting is not mechanical
("JetBrainsMono Nerd Font" is `font-jetbrains-mono-nerd-font`, "MesloLGS Nerd
Font" is `font-meslo-lg-nerd-font`), so any normalisation clever enough to pair
them is also wrong often enough to fail a valid change.

`comm` compares byte by byte while `sort` under a UTF-8 locale gives punctuation
no weight. `ms-vscode-remote.remote-ssh` and `ms-vscode.remote-explorer` therefore
sorted in an order `comm` did not expect, and `comm` warned on stderr but still
printed a result — one that listed the same extension as both missing and
undeclared. Every sort in `script/vscode-extensions` is `LC_ALL=C`.

Extension ids are case-sensitive as published, and `code --install-extension`
matches case-insensitively. `golang.go` therefore installs correctly and then
reports as permanently missing in `--verify`, because that compares text against
`--list-extensions`, which prints the published casing. `script/check-extensions`
reports the canonical casing as a failure rather than a note.

## ADR-033: The test suite must run on the target platform, not only in CI

Two defects found while reviewing before the first real install. Neither could
fail in CI, and both would have failed immediately on the Mac.

### macOS ships bash 3.2, and four test scripts required bash 4

Apple froze `/bin/bash` at 3.2.57 rather than ship GPLv3, and nothing here
installs a newer bash, so `#!/usr/bin/env bash` resolves to 3.2 on the only
machine this repository targets. `mapfile` arrived in bash 4.0.

`tests/shell-syntax.sh`, `tests/format.sh`, `tests/chezmoi-templates.sh` and
`tests/profiles.sh` all used it. Every one would have died with
`mapfile: command not found` on the first `./script/test` on the Mac, while
passing on bash 5 in Linux CI.

`bash -n` cannot catch this: a missing builtin is a runtime lookup failure, not a
syntax error. So the guard is a grep for bash 4 builtins in command position,
in `tests/shell-syntax.sh`, over the same file list the linters use. The
whole suite is now verified against bash 3.2.57 directly.

The general point: a test suite that only ever runs on the CI platform is
testing the CI platform. Where the target differs — bash version, BSD versus GNU
userland — the difference has to be either asserted or exercised. `stat` was
already handled this way, trying `stat -f` before `stat -c`; `mapfile` was not.

### chezmoi applied the repository's own documentation to the home directory

`chezmoi/AGENTS.md` is instructions for whoever edits the source state. chezmoi
makes no such distinction: every file under the source directory is a target, so
`chezmoi apply` wrote `~/AGENTS.md` containing that document. Nothing failed and
nothing warned — the home directory simply gained a file from the repository on
every apply.

It is now in `.chezmoiignore`, and `tests/chezmoi-templates.sh` requires every
managed file or directory target to be a dotfile, which catches the next
README, AGENTS.md or note added there for humans.

That test asks `chezmoi managed` rather than reading `.chezmoiignore`, for the
reason ADR-030 gives: whether a pattern excludes a path is chezmoi's decision,
and a grep for the pattern text only proves the text is present. The earlier
version of this test checked the rendered ignore file and would not have caught
the stray target at all.

### `command -v python3` is true on a machine where python3 cannot run

Found on the first run against a real Mac. `./script/test` reached
`tests/render-brewfile.sh`, which invokes `python3`, and macOS answered:

```
xcode-select: note: No developer tools were found, requesting install.
```

Before the Command Line Tools are installed, macOS ships **stubs** at `/usr/bin`
for `python3`, `git`, `clang` and others. Running one does not fail — it opens a
GUI installer dialog. Over SSH that is a command which appears to hang, with the
explanation on a screen nobody is looking at.

The damaging part is that `command_exists python3` returns **true** for a stub.
`script/check-tokens`, `script/check-extensions`, `script/setup` and
`script/vscode-extensions` all guarded on exactly that and would all have tripped
the installer anyway. A guard that cannot fail on the platform it was written for
is not a guard.

`xcode-select -p` reports the state without triggering anything; only
`xcode-select --install` opens the dialog. So `common.sh` gains
`developer_tools_installed`, `require_developer_tools` and `python3_available`,
and the four scripts use them instead. `script/test` checks once at the entry
point rather than in each of the five tests that need python3.

This is the same lesson as the two above, reached from a third direction: the
CI platform has a real python3 and no concept of a stub, so nothing about this
was visible until the code ran on macOS.

### The CI runner's Python is not the target's Python

Two more failures followed on the next run, from the same root: what ships with
`python3` differs by platform, and the suite assumed the richer one.

`tests/yaml.sh` preferred `yamllint` and fell back to PyYAML — but PyYAML is not
in the standard library and the Command Line Tools do not bundle it, so on a
freshly bootstrapped Mac neither exists. The fallback chain had no floor, and the
suite died on `ModuleNotFoundError: No module named 'yaml'` before the `dev`
profile that provides yamllint had been installed.

`tests/placement-policy.sh` used `tomllib`, which is Python 3.11+. The Command
Line Tools ship 3.9. Every CI runner has 3.11 or later, so this was invisible
too, and it would have failed two tests after the first one was fixed.

Both now fall back to a **skip that `REQUIRE_LINTERS=1` turns back into a
failure**, matching the contract shellcheck, shfmt, actionlint and gitleaks
already use. The distinction that matters is between "no parser available here"
and "the file is malformed": the TOML check uses an explicit sentinel exit code
for the former, because collapsing the two would let a broken config pass on
every machine without a parser.

The rule this yields: an optional dependency needs a floor, and the floor must
fail loudly under the flag CI sets. A chain of fallbacks ending in an unguarded
import is not a fallback chain — it is a hard dependency with extra steps.

## ADR-034: Discover the Homebrew prefix; support Intel as a development platform

**Status:** superseded by ADR-036.

Intel support was removed once the Apple Silicon machine existed and the test
workflow moved to a local arm64 macOS VM. The prefix-discovery half of this
decision survives in spirit — `brew_prefix` is still the single definition and
nothing hardcodes a path at its call site — but it now has one candidate, and
`/usr/local` is deliberately not a fallback because on Apple Silicon it means a
Rosetta x86_64 Homebrew. The reasoning below is kept as the record of why the
hardcoded prefix was a genuine bug.

Apple Silicon remains the target. Intel macOS is now supported so the workstation
can be built and tested before the arm64 machine exists — which is precisely when
finding the defects is cheap, and the alternative is discovering them on the
machine that is supposed to already work.

### Why the hardcoded prefix was a real bug, not a portability nicety

Homebrew installs to `/opt/homebrew` on Apple Silicon and `/usr/local` on Intel.
Twenty-one places named the first one directly, and almost all of them had this
shape:

```bash
if [[ -x /opt/homebrew/bin/brew ]]; then eval "$(/opt/homebrew/bin/brew shellenv)"; fi
```

On Intel that guard is simply false. Nothing errors, nothing warns: Homebrew is
never put on `PATH`, and the failure arrives much later as "command not found"
for a tool that is in fact installed. This is the ADR-030 pattern again — a
configuration that keeps working while doing nothing.

`script/lib/common.sh` gains `brew_prefix` and `activate_homebrew`. Apple Silicon
is checked first, deliberately: a Mac carrying both a native arm64 install and an
x86_64 one reached through Rosetta must resolve to the native one, and reversing
the order would put a translated toolchain on `PATH` — working, slower, and
subtly wrong.

### Three mechanisms, because there are three different constraints

- **Shell configurations** resolve at shell start, so one file works on either
  architecture and nothing machine-specific is baked in.
- **Chezmoi apply hooks** share a `.chezmoitemplates/brew-shellenv` partial. Five
  hooks previously carried the same snippet; single-sourcing it means the next
  fix lands in one place.
- **Ghostty's `command`** is the exception: a terminal config is a static string,
  not a shell, so it cannot ask `brew --prefix`. It resolves at apply time
  through `.chezmoitemplates/brew-prefix`, which falls back to the Apple Silicon
  path when neither exists so the target platform stays correct.

`tests/placement-policy.sh` now rejects any script or template naming
`/opt/homebrew` without also naming `/usr/local`, and
`tests/chezmoi-templates.sh` checks what the Ghostty line actually renders to —
a broken template would leave `command = /bin/fish --login`, a path that exists
on macOS and is the wrong shell entirely.

### Intel is warned about, not silently accepted

`require_macos_arm64` became `require_supported_mac`, which accepts arm64 and
x86_64 and warns on the latter. The two are not equivalent and the difference is
worth stating every time: the prefix differs, and arm64-only casks such as
`lm-studio` cannot be installed at all. A silent pass would let someone conclude
from a green Intel run that the Apple Silicon machine is covered.

What Intel *can* validate is most of the repository: every script, every chezmoi
template, both shell configurations, the profile catalogue and the whole test
suite. What it cannot validate is the cask set and anything architecture-specific
— those still need the real machine, and `TASKS.md` keeps them open.

### The gap is declared, reported and verified rather than remembered

"Which parts can this machine not prove?" is a question that decays into folklore
if the answer lives in someone's head. So it is declared next to the package as an
`arm64-only` marker in its purpose comment, and three things use it:

- `script/platform-gaps` reports what the current architecture cannot install and
  names the profiles to leave out. Offline, so it costs nothing at plan time.
- `bootstrap` runs it at plan time and again before install, where it asks rather
  than refuses — everything outside those profiles still installs, and dropping
  them is the operator's call.
- `script/check-tokens` verifies every marker against Homebrew's own
  `depends_on arch` **in both directions**, on the weekly schedule it already
  runs. A missing marker makes the report silently incomplete, so an Intel
  install fails with a raw `brew bundle` error; a stale one makes it exclude a
  profile that would have installed. Both are failures.

`tests/profiles.sh` additionally checks that `platform-gaps` still recognises the
marker form, against a fixture rather than against `profiles/` — deriving the
expectation from the same files being checked makes the test vacuous, which the
first version of it was.

### One unwritable directory fails every package

Found on the first real Intel install: 70 of 108 dependencies failed, all with
the identical message.

```
Error: The following directories are not writable by your user:
  sudo chown -R istvano /usr/local/share/man/man8
```

Homebrew checks prefix writability *before* installing anything, so a single
root-owned directory fails the whole run rather than only the packages that would
write there. The count made it look like a broad breakage; the cause was one
directory.

This is an Intel problem in practice. `/usr/local` is shared with the system and
with other installers, any of which can leave a root-owned subdirectory behind.
`/opt/homebrew` belongs to Homebrew alone and is created owned by the installing
user, so the Apple Silicon target does not meet it.

`require_writable_homebrew` now runs before `brew install` in `./bootstrap` and
again in the package apply hook — the hook as well, because `./script/setup`
reaches it without going through bootstrap, and that is the command used to
re-apply after a fix.

It **reports and refuses**; it does not repair. `sudo chown -R` on a system
directory is the privileged, hard-to-reverse operation `AGENTS.md` keeps manual,
and who should own a directory under `/usr/local` is a judgement about the
machine rather than something a bootstrap may assume. The error names the exact
command, which is the same one Homebrew itself suggests.

## ADR-035: An apply hook reports its failure; it does not abort the ones after it

chezmoi runs scripts in order and stops at the first non-zero exit. Every apply
hook was therefore a single point of failure for every hook after it, and the
first real install demonstrated this three times.

**`brew bundle` exiting non-zero cost every dotfile.** Nine formulae have no
bottle on macOS 13 and their source builds fail, so the package hook — a
`run_before` script — failed, and chezmoi abandoned the apply before writing a
single file. The machine ended with 195 packages installed and no `.zshrc`, no
`.gitconfig`, no terminal configuration: the least useful of the available
outcomes, caused by packages nobody had asked to be essential.

**`rdctl` returning 500 cost the four hooks after it.** Rancher Desktop answered
`list-settings` while still starting up and then rejected the write. The hook
already handled "rdctl is not there" but not "rdctl is there and refused", so the
VS Code extensions, the macOS defaults, the browser profiles and the security
reminder were all skipped by a container-runtime preference.

The rule these produce: **an apply hook configures something, and failing to
configure one thing is worth reporting rather than abandoning everything else.**
Nothing is swallowed — `./script/verify` fails on `brew bundle check` until the
packages are resolved, and `script/macos-defaults --verify` reports defaults that
did not take. The drift is still caught; it is caught by the verification step,
which can report all of it, instead of by an apply that stops at the first
problem and hides the rest.

`run_once_after_15`, `run_onchange_after_30` and `run_once_after_90` are exempt:
they report or print and cannot meaningfully fail.

### Only one thing may manage PATH

Found in the same install. Rancher Desktop defaults to a `rcfiles` path
management strategy, which appends this to `~/.zshrc`:

```
### MANAGED BY RANCHER DESKTOP START (DO NOT EDIT)
export PATH="/Users/istvano/.rd/bin:$PATH"
### MANAGED BY RANCHER DESKTOP END (DO NOT EDIT)
```

That file is chezmoi's. So every apply reported `.zshrc` as modified outside
chezmoi's control and prompted to overwrite; overwriting removed the block,
Rancher re-added it on next start, and the prompt returned forever. Two managers,
one file, no resolution — and the injected line carries an absolute home path,
which is the kind of value this repository keeps out of configuration.

`run_onchange_after_25` now also sets
`--application.path-management-strategy=manual`, and both shell configurations
add `~/.rd/bin` themselves.

They **append** it rather than prepend. `~/.rd/bin` also contains `kubectl`,
`helm` and `docker-compose`, and the versions this repository declares through
Homebrew should win over whatever Rancher happens to bundle (ADR-022). Rancher's
own `docker`, `nerdctl` and `rdctl` are still found, because nothing else
provides them.

### An audit that could not see what it was auditing

`script/hardening-check` reported this among its failures:

```
[FAIL] You need administrator access to run this tool... exiting!
```

`systemsetup -getremotelogin` refuses without administrator rights by printing to
**stdout and exiting 0**. The check tested the exit status, so its `review`
branch for "cannot inspect" never ran: the refusal text landed in the variable,
failed the match for `Off`, and became the name of a failed check.

The noise was the smaller problem. Remote Login was **on** — the SSH session
doing the testing proved it — and the check never saw it. An audit that reports a
permission error as a finding is not merely untidy; it is silently not auditing,
which is worse than having no check at all because it looks like one.

It now matches the refusal text explicitly, and was exercised against all four
outcomes: refusal, `On`, `Off`, and the command being absent.

The general point, and the reason it belongs next to the others here: a command's
exit status is only usable as a signal once you have checked that it actually
sets one.

### The same fault, twice more, in the verifier built to prevent it

`script/macos-defaults --verify` exists because macOS accepts a `defaults write`
for a key it no longer honours (ADR-016). Its first run on real hardware reported
four unset keys and one mismatch. All five were faults in the verifier.

`read_setting` used `sudo defaults read` for system-scope keys. Reading
`/Library/Preferences` requires no privilege — only writing does — so the sudo
was unnecessary, and wherever sudo could not prompt the read returned empty and
was reported as **unset**: precisely the signal that means "macOS ignored this".

`action_firewall_logging_verify` matched the word `enabled`, while macOS answers
`Log mode is on`. The setting was applied correctly and reported as drifted
every time. `script/hardening-check` matched `enabled|on` and passed the same
machine, so two checks of one setting contradicted each other and neither was
obviously wrong.

Both are the ADR-030 pattern in the tooling rather than the configuration: a
check that cannot distinguish "not applied" from "not readable" reports
confidently and means nothing. After the fix, `--verify` reports every declared
setting in effect on macOS 13.7.8, with no sudo, over SSH.

### The test for this was wrong in a way that looked right

The first version matched the hook's last line against globs including `*fi*`,
intending "ends in a closing `fi`". `browser-profile` contains the letters `fi`,
so an unguarded hook matched and passed. The check reported OK on a file that had
just been broken deliberately.

It now uses anchored regular expressions, and every guarded hook was unguarded in
turn to confirm each one is individually rejected. A test that has never been
seen to fail has not been shown to work — which is the same argument ADR-030
makes about configuration, applied to the tests themselves.

## ADR-036: Test the repository in a local macOS VM; drop Intel entirely

**Status:** accepted. Supersedes ADR-034.

`./bootstrap install` is the most consequential code path here and the only one
nothing could exercise. `./script/test` is static validation. `./script/verify`
inspects a machine that is already installed. Neither answers the question the
repository exists to answer: does a pristine macOS become a configured
workstation? Running it on the real machine answers that once, after which the
machine is no longer pristine and the answer cannot be reproduced.

The workstation was built on Linux and validated against an Intel macOS VM reached
over SSH. That arrangement has now outlived its purpose: Apple Silicon hardware
exists, and an Intel result says nothing about it. `TASKS.md` carried roughly
fifteen items whose only blocker was "requires the target Mac".

### Two machines, one architecture

The target is an M5 Max with 128 GB unified memory and 4 TB storage. The
repository is built and tested on a second Apple Silicon machine, an M1 Pro with
32 GB.

This is the same shape as the Intel arrangement it replaces, with one decisive
difference: both machines are `arm64`. Intel could not prove anything about the
target because the architecture differed — a different Homebrew prefix, casks that
declare `arch: arm64`, different bottles. The M1 Pro differs only in capacity and
generation, so a passing result there is evidence about the target rather than
merely evidence about a stand-in.

Where the two machines genuinely differ, the difference is DETECTED rather than
written down. Nested virtualization is the live case and the reason this section
exists: a flat "the VM cannot test a container runtime" would be true of the build
machine and false of the target, and it would go stale silently on the machine
where it stops being true.

### A golden image, cloned per run

The test VM is discarded and re-cloned from a golden image before every run, so
each run starts from the same pristine state.

That cadence is only affordable because of copy-on-write. `tart clone` is an APFS
clone: "a cloned VM won't actually claim all the space right away. Only changes to
a cloned disk will be written." A fresh guest costs a second and almost no disk,
against roughly half an hour to reinstall macOS from an IPSW. Without a cheap
reset, "repeatable" degrades to "occasionally", and a first-install test that is
run occasionally is a first-install test that is run once.

### Why not Lima, which was already installed

Lima was the obvious candidate — it is in homebrew-core, it is already in the
`lab` profile, and it gained experimental macOS guest support in v2.1. It cannot
do this job, for a reason that is structural rather than a rough edge:

`limactl snapshot` is implemented over `qemu-img` and does not support the `vz`
driver. macOS guests on Apple Silicon **require** `vz`. So there is no snapshot
primitive for a macOS guest at all, and every destructive run would pay for a full
reinstall.

Three further limitations point the same way. Lima's macOS guest is not headless —
its own template sets `video: display: "default"` with the note that the installer
requires a display device, and the documentation states there is "no support for
turning off the video display". There is no automatic port forwarding. And
passwordless sudo is disabled, which an unattended install cannot answer.

Lima stays in the `lab` profile. It remains the right tool for the Linux guests
ADR-027 provisioned it for; it is simply not a macOS test harness.

UTM was also considered and rejected for this purpose: it is already a declared
cask, but creating a macOS guest is GUI-driven and `utmctl` is a thinner
automation surface than a from-clean install test needs.

### Why tart is pinned from its release, not tapped

tart is carried only by a third-party tap, which is exactly what ADR-020 declined
for AeroSpace and tflint. Rather than argue with that rule, this sidesteps it:
`script/install-tart` installs a pinned release verified against `vm/tart.lock`,
mirroring `script/install-toolhive` and `mcp/toolhive.lock`.

Three things make the tap the worse route, independently of ADR-020:

- Homebrew 6 refuses to load a formula from an untrusted tap at all, so
  `brew bundle` cannot install it without a separate interactive `brew trust`
  step. A package that needs a trust prompt cannot live in a Brewfile.
- The formula depends on a second tap formula, `softnet`, widening the tap surface
  for something this repository does not use.
- The release is already pinnable, and better than most: a single universal
  archive with an upstream-published `checksums.txt`.

The pin is stronger than the tap would have been. `vm/tart.lock` records the
version, the SHA-256 **and** the Apple Developer Team Identifier that signed
`tart.app`, and the installer refuses on any mismatch. The signature is not
decoration: the bundle carries `com.apple.security.virtualization` and
`com.apple.vm.networking`, and those entitlements are only valid while the
signature is intact — which is also why the whole `.app` is installed rather than
the executable copied out of it.

**Licensing:** tart is "Fair Source", not OSI open source. It is free for
individual and small-organisation use with paid licensing above a threshold.
Recorded here because the package rules in `AGENTS.md` require a licence
classification, and "on GitHub" is not one.

### Why the golden image comes from Apple's IPSW

`tart create --from-ipsw latest` installs macOS from Apple's own image. The
alternative — cloning a prebuilt `ghcr.io/cirruslabs/macos-*` guest — is faster and
arrives with SSH and passwordless sudo already configured.

It is also a third party's macOS underneath a test of this repository's security
baseline. The result would describe their image as much as this configuration.
Pinning it by digest would satisfy ADR-006 and still not fix that.

The cost is real and is accepted: a freshly installed macOS boots into Setup
Assistant, which no script may click. Building the golden image is therefore a
one-time interactive step per macOS release. `./script/vm build` prints the
checklist; everything after it is automated.

### `script/vm seal`

A golden image decides whether every later result means anything, so it is
verified by read-back before it is trusted — the same argument ADR-016 makes about
macOS defaults.

Both halves are checked, and the second matters more. A golden that is not
**usable** fails every run for a reason that looks like a repository bug: annoying,
but self-announcing. A golden that is not **pristine** is worse. If Homebrew or the
Command Line Tools are already present, the install still reports success while
never exercising the code path under test. That is a green result that proves
nothing, which is the failure mode this repository keeps legislating against.

### Intel support is removed, not merely untested

Keeping a platform the test workflow no longer covers would mean shipping a
configuration nothing verifies. So it is gone rather than deprecated:

- `script/platform-gaps` is deleted. It reported which declared packages the
  current architecture could not install; with arm64 the only target, the answer
  is always none.
- `require_supported_mac` fails on x86_64 instead of warning.
- `--profiles all` no longer subtracts anything, so it expands straight from
  `VALID_PROFILES`.
- The two-way `arm64-only` marker reconciliation is out of `script/check-tokens`,
  and the marker is out of `profiles/local-llm.Brewfile`. A cask declaring
  `depends_on arch: arm64` now installs everywhere this repository runs.

### `/usr/local` is dropped for a second reason

The obvious cleanup is to stop treating `/usr/local` as a Homebrew prefix because
it was the Intel one. There is a sharper reason to remove it rather than leave it
as a harmless fallback.

On Apple Silicon that path still exists whenever an x86_64 Homebrew has been
installed under Rosetta. A fallback would therefore resolve to a **translated
toolchain on exactly the machine where `/opt/homebrew` is missing** — it would
work, slowly, with the wrong binaries, and report success. The correct answer there
is "Homebrew is not installed", which is what an empty result says.

`brew_prefix` is still a discovery function with one definition, and the
`brew-prefix` template still exists so the prefix is not inlined at call sites;
both simply have one candidate now. `tests/placement-policy.sh` asserts the
removal cannot half-revert, matching on `/usr/local/bin/brew` — the executable
form a reintroduced fallback would use — rather than on the bare prefix, which now
appears only in prose explaining its absence.

### What this VM cannot prove

Recorded because a test harness that hides its blind spots is worse than one that
names them:

- **Nested virtualization depends on which machine you are standing at, so it is
  detected.** Apple's Virtualization.framework supports it only on M3 and later.
  The build machine is an M1 Pro and cannot nest, so no container runtime starts
  inside its guest and
  `run_onchange_after_25_configure-container-runtime.sh.tmpl` is unprovable there.
  The M5 Max target can, so on the target that hook becomes testable.

  This is a limit of one machine, not of the design, and writing it down as a flat
  "cannot" would have been wrong in the direction that matters — declaring
  something untestable on the machine where it finally becomes testable.
  `nested_virtualization_supported` in `script/lib/common.sh` reads
  `hw.optional.arm.FEAT_NV`, and `script/test-install` either warns that the
  runtime cannot work here or points out that it now can. `--runtime none` remains
  the default because the smaller machine is where most runs happen.

  The negative branch is confirmed on M1 Pro; the positive branch is a claim to
  verify on the M5 Max, and `TASKS.md` carries it as such.
- **Two guests per host.** Apple's licence permits two macOS VMs on one host. The
  golden image plus one running clone is exactly two, so a matrix of selections
  runs sequentially. This is a design constraint, not a queueing preference.
- **Ghostty is unverified in the guest.** It needs Metal, and whether
  paravirtualized graphics satisfy it is unknown. `TASKS.md` records the result
  rather than predicting it.
- **Guest sizing defaults to the smaller machine.** 8 GB RAM and 4 CPUs suit the
  32 GB build machine, not the 128 GB target; `WORKSTATION_VM_MEMORY_GB` and
  `WORKSTATION_VM_CPUS` raise it. The default fits the machine where most runs
  happen rather than the roomier one.
- **Setup Assistant is manual**, so a macOS release that changes it makes golden
  rebuild manual again.

## ADR-037: Colima as the default container runtime, with a declared substrate

**Status:** accepted. Supersedes ADR-005 and refines ADR-010.

Rancher Desktop was chosen as the free default because Moby provides the Docker API
that Compose and Testcontainers need (ADR-005). That is still true, and it is also
true of every alternative, so it never distinguished Rancher from anything. What
distinguished Rancher was its cost, and the cost was structural:

- **It fights the configuration.** Its default path-management strategy, `rcfiles`,
  appends an export block to `~/.zshrc` — a file chezmoi owns. chezmoi then reports
  the target as modified outside its control on every apply and offers to overwrite;
  overwriting removes the block, Rancher re-adds it on next start, forever. Hook 25
  existed largely to set that strategy to `manual`.
- **It cannot be configured without being running.** `rdctl` answers
  `list-settings` before it will accept a write, and returned 500 to a `set` while
  still starting. Hook 25 carried a sixty-iteration wait loop for this, and
  `TASKS.md` still listed the result as unproven.
- **It installs what this configuration then disables.** A bundled Kubernetes
  control plane, switched off; a desktop GUI, for a workflow driven from a terminal.
- **An idle-CPU issue on Apple Silicon**, on a machine where battery matters.

Colima has none of those. It is a CLI-managed Linux VM on Virtualization.framework
exposing the standard Docker socket: no GUI, no privileged background daemon, no
bundled control plane, and nothing that edits the shell files chezmoi manages.

Rancher remains selectable, so hook 25's Rancher branch is kept rather than deleted.
OrbStack stays the paid alternative — it is free only for personal or
non-commercial use, or under $10,000 a year of related revenue, so a workstation
used for employment needs a licence.

### Apple's `container` was evaluated and rejected, for now

Apple's native container tool reached 1.0 in June 2026 and is genuinely
interesting here: it runs each container in its own lightweight VM via
Virtualization.framework, which is *stronger* isolation than the single shared
Linux VM every Docker-compatible runtime uses, and would suit this repository's
threat model better than the incumbent.

It does not implement the Docker API. Anything that speaks to a Docker socket —
Compose, Testcontainers, kind, devcontainers — does not work with it, and the
community bridges are immature. `docs/ARCHITECTURE.md` requires that API for
project Compose stacks and CI-equivalent services, so this is a watch item and not
a candidate. Revisit when Compose and Testcontainers work against it.

### The substrate, and how it refines ADR-010

ADR-010 says the repository does not maintain or deploy a shared container stack,
and that services belong to the projects that own them. That still holds. But
performance work on a VM-backed runtime lands on four objects that are shared by
construction, and leaving them undeclared meant they were rebuilt by hand from a
document:

- **the VM** — sized deliberately; the only always-on cost
- **one Docker network** with a pinned subnet, so a future host route covers every
  cluster and the bridge address does not move
- **a shared image registry**, because every k3d node has its own containerd image
  store and a second cluster otherwise re-pulls everything the first already had
- **a persistent BuildKit builder**, because image build is the operation run most
  often and the one where a VM-backed runtime is weakest

`script/container-substrate` owns those, idempotently, with `--dry-run`, `--status`
and a `--verify` that exits non-zero.

The line this draws is **state**: the repository may own substrate that holds no
application state — a network, an image cache, a build cache, all rebuildable from
nothing — and still must not own services with data. A database, a queue, an
observability stack remain project-local. Nothing in `container-substrate` creates
one, and the distinction is what keeps ADR-010 intact rather than quietly widened.

Clusters stay out. A `k3d.yaml` belongs in the project repository so its shape is
version-controlled rather than tribal knowledge, and because cluster CIDRs and
ingress ports are project decisions.

### Performance: what is tuned, and what a flag cannot fix

OrbStack is the paid alternative and it is faster. The gap is worth naming honestly,
because most of it is closable and one part of it is not.

Set, and each for a measured reason rather than a default:

| Setting | Why |
|---|---|
| `--vm-type=vz` | Virtualization.framework rather than QEMU. The largest single difference. |
| `--mount-type=virtiofs` | The largest filesystem difference. Verified by read-back, because Colima silently discards the flag on an existing profile — a past defect had the flag saying virtiofs while the guest mounted `fuse.sshfs`. |
| `--vz-rosetta` | Amd64 images otherwise run under QEMU user-mode emulation, several times slower. Now DEFAULT — see below. |
| one narrow mount | `~/workspace` only. Every bind mount is a virtiofs path to traverse, so mounting `$HOME` taxes every lookup in every container. |
| persistent buildx builder | Image build is the most frequent operation and the weakest on a VM-backed runtime. |
| 45% RAM / `ncpu-2` / 300 GiB | Derived from the machine rather than configured. |

**Rosetta became a default, and that needed the rule read precisely.** `AGENTS.md`
forbids automatic Rosetta *installation*. Using Rosetta that the operator installed is
not the same act, so the flag defaults on while the installation stays a decision:
`script/container-substrate` refuses to build and prints the one command to run. It
never runs `softwareupdate --install-rosetta` itself, and `tests/vm.sh` keeps the two
apart by asserting the default is on and refuting `--agree-to-license`, the flag whose
only purpose is an unattended install.

Refusing was chosen over dropping the flag with a warning. A degraded start would leave
the profile translating nothing, every amd64 image slow for a reason nobody remembers,
and the declared configuration different from what runs — the same class of defect the
virtiofs read-back exists to catch.

**The part no flag fixes is where files live.** virtiofs is the fastest host mount
available and it still crosses the host/guest boundary on every operation, which is
precisely what a dependency tree or a build cache does thousands of times. A named
volume lives inside the VM's disk and never crosses it. Source code on a bind mount so
the editor sees it; everything the container generates in a named volume. That choice
moves throughput more than any Colima setting, and `docs/OPERATIONS.md` carries the
compose example.

**None of this is measured.** The settings are the correct ones for every knob Colima
exposes, which is not the same claim as a benchmark against OrbStack, and this
repository has never run one — Colima has never started on the build machine at all,
because the M1 Pro cannot nest virtualization. "Configured on the fast path" is what is
claimed here. `TASKS.md` carries the measurement.

### Everything the substrate publishes binds to loopback

A Docker port mapping without a host part binds `0.0.0.0`. `--port 5000` therefore
publishes an unauthenticated image registry to every network the laptop joins, and
`80:80` does the same for a cluster's ingress.

The repository already required container ports to bind `127.0.0.1`, and this is
the class of thing that invariant exists for: it is a laptop, it joins untrusted
networks, and the repository installs an outbound firewall precisely because of
that. So the registry is created as `--port 127.0.0.1:5000`, `--verify` fails when
an existing registry is published more widely, and the documentation gives cluster
port mappings the same treatment.

The same reasoning excludes the wildcard-DNS convenience. It is a genuine
quality-of-life win — hostnames instead of ports — but it needs dnsmasq running as
a privileged service, and dnsmasq listens on all interfaces unless told otherwise.
`AGENTS.md` forbids automatic network-service enablement and `bootstrap` states that
no network service is enabled by this repository. It stays out; an operator who
wants it should add `listen-address=127.0.0.1` and `bind-interfaces`, and know they
have taken on a listening daemon.

### Rosetta is opt-in

`--vz-rosetta` makes amd64-only images usable, and is free if never exercised. It
also requires Rosetta to be installed, and `AGENTS.md` forbids installing it
automatically. So `SUBSTRATE_VM_ROSETTA` defaults to false and warns when enabled.

### Colima settings that cannot be changed in place are verified by read-back

`--mount-type=virtiofs` is discarded on a profile created with anything else.
Colima emits one line —

    level=warning msg="'volume mount type' cannot be updated after initial setup, discarded"

— and then starts on the old value. Observed on the first real run here: the
repository declared virtiofs and the guest mounted `fuse.sshfs`, which is the slower
path and the one the tuning exists to avoid.

This is ADR-016's failure mode in a new place: a setting that is accepted, stored and
ignored, where the only symptom is that everything is quietly slower.
`container-substrate` therefore reads the mount type back out of the profile Colima
wrote, reports it in `--status` and fails `--verify` on a mismatch, rather than
trusting that passing the flag did anything.

Fixing it requires `colima delete`, which destroys the profile's contents. That is
affordable only because everything the repository puts in there is declared: the
network, the registry and the build cache are all rebuilt by the next apply, and
images are re-pullable by definition. A substrate holding application state could not
be treated this way, which is the same reason ADR-010's boundary is drawn at state.

### colima.yaml is deliberately not chezmoi-managed

`colima start` rewrites `~/.colima/default/colima.yaml`, because `--save-config`
defaults to true. Putting that file under chezmoi would recreate, exactly, the
Rancher `rcfiles` problem this decision exists to escape: a tool and a
configuration manager both claiming one file, with an overwrite prompt on every
apply. Settings are passed as flags, and `--save-config` then persists them so a
later bare `colima start` reuses them.

Sizing is verified rather than assumed. An existing profile keeps the sizing it was
created with: CPU and memory take effect on the next start, but a disk can only
grow. So `container-substrate` compares the declared sizing against
`colima list --json` and reports drift instead of starting an under-provisioned VM,
which would otherwise run — and simply be mysteriously slow.

### k3d and kind together, under ADR-022

ADR-022 allows one tool per job in the default profile, and two local-cluster tools
would normally be drift. This overlap is deliberate, and both live in the opt-in
`kubernetes` profile rather than the default:

- **k3d** runs k3s, which is what a single-machine cluster should be: Traefik,
  ServiceLB and metrics-server included, seconds to create and destroy. The daily
  driver.
- **kind** runs upstream Kubernetes, which is what a managed cloud cluster is. The
  parity tool when a project targets EKS, GKE or AKS.

Choosing by production target is the reason to keep both. Neither substitutes for
the other, and collapsing to one would silently cost whichever parity mattered.

### The package count rose while the installed surface fell

Replacing one cask with four formulae — colima, docker, docker-compose,
docker-buildx — raised the default selection from 48 entries to 51, so ADR-013's
ceiling moved from 50 to 55.

Worth recording because the number moved opposite to the thing it proxies for. What
is actually installed went down: no Electron application, no bundled Kubernetes
control plane, no privileged daemon, no GUI updater. A cask that installs a whole
desktop runtime counts as one entry; so does a single-purpose CLI binary. The
ceiling remains useful as a brake on casual additions and cannot be read as a
security metric by itself.

### Applying the substrate is not part of `chezmoi apply`

Hook 25 does not start the VM. Creating it downloads a guest image, takes minutes,
and commits 14 GiB of standing memory — and the VM never returns memory to macOS.
That belongs to a decision the operator makes, not to a side effect of applying
dotfiles, which is the same reasoning that keeps FileVault, Touch ID for sudo, the
macOS defaults and the MCP policy opt-in. The hook reports substrate state and names
the command that changes it.

## ADR-038: Kubernetes belongs in the default profile

**Status:** accepted. Amends ADR-013.

ADR-013 keeps the default selection small and makes specialist capabilities opt-in,
and it names Kubernetes among the specialists. The principle stands. The
classification was wrong for this machine.

This workstation exists for Docker, Kubernetes and AI development. A default
installation that cannot do Kubernetes is not a smaller default — it is an incomplete
one, and it pushes the operator into `--profiles` gymnastics for the thing the machine
was bought to do. "Specialist" should mean *not everyone needs this*, not *the owner
needs this on day one*.

So `kubernetes` joins `core,dev,security,productivity,backup`.

### What it costs, stated plainly

The default trusted computing base grows from 51 entries to 64: kubectl, helm, k3d,
kind, k9s, kubectx, stern, kubeconform, krew, argocd, kustomize, helmfile and
kubeseal. `tests/render-brewfile.sh` raises its ceiling from 55 to 70 to match, which
is a reviewed decision rather than drift — the point of that ceiling is to make growth
deliberate, and this is it being deliberate.

Every one of those is a single static binary. None installs a daemon, a system
extension, a login item or a GUI updater, and none holds credentials of its own. That
is why 13 additions are acceptable here where 13 casks would not be: ADR-013's real
concern is "unrelated credentials, background components, permissions and update
surfaces", and a CLI that reads a kubeconfig introduces none of those.

### What did NOT change

- ADR-013 itself. Cloud provider CLIs, data clients, privileged security monitors and
  personal productivity applications remain opt-in, for exactly the reasons it gives.
- ADR-022's one-tool-per-job rule. k3d and kind still both ship, still for the reason
  ADR-037 records: k3d runs k3s for single-machine parity, kind runs upstream
  Kubernetes for managed-cloud parity, and the production target decides which.
- The container runtime is still a mutually exclusive choice, and Kubernetes still
  needs one. Selecting `kubernetes` with `--runtime none` installs the clients and
  gives them nothing to talk to, which is a legitimate combination for working
  against remote clusters and a useless one for local development.

### Verification consequence

`script/test-install` defaults to the full set, so `k3d` is now present in the guest
and the Kubernetes half of the workstation is exercised by every destructive run
rather than needing a hand-written `--profiles` argument. That was the immediate
prompt for this decision: the first substrate verification reported `k3d absent`,
which was correct and also a sign the default did not match the machine's purpose.

## ADR-039: Registry credentials go to the Keychain; Git LFS is not optional

**Status:** accepted

Two gaps found by reviewing the provisioned workstation against what it is for.

### Registry credentials were stored in the clear

With no credential helper configured, `docker login` writes

    {"auths":{"ghcr.io":{"auth":"<base64 of user:token>"}}}

into `~/.docker/config.json`. Base64 is encoding, not encryption, so a registry token
was readable by anything that could read the file — on a machine whose purpose is
pulling and pushing images, in a repository whose SECURITY.md says no secrets belong
in plaintext. Anonymous pulls were unaffected, which is why nothing surfaced it.

`docker-credential-helper` provides `docker-credential-osxkeychain`, and it is declared
in `profiles/runtime-colima.Brewfile` rather than `core` because it is only useful
alongside the Docker CLI that fragment owns.

### The config file is modified, not owned

`~/.docker/config.json` is managed with chezmoi's `modify_` mechanism, which receives
the current content on stdin and writes the new content out. It is not a managed file,
deliberately: Docker writes to it itself — `auths` on login, `currentContext` on
context switch — so a fully managed file would be reported as modified outside
chezmoi's control on every apply, with a prompt to overwrite that would discard what
Docker had just stored. That is the Rancher Desktop `rcfiles` fight ADR-037 exists to
escape, and choosing it here would have been self-inflicted.

The script passes content through unchanged, with a warning, when `jq` is missing or
the existing file is not valid JSON. Silently skipping a security control is worse
than failing to apply it, and truncating a file that may hold credentials is worse
than both.

### Attribute order is load-bearing, and chezmoi does not enforce it

The entry was first written `private_modify_config.json.tmpl`. chezmoi consumed
`private_` and treated `modify_` as part of the filename, then created a literal
`~/.docker/modify_config.json` containing 3304 bytes of the script's own source. No
error, no warning; the credential store was simply never configured. `modify_` must
come before `private_`.

`tests/chezmoi-templates.sh` now fails when any managed target's name still begins
with a chezmoi attribute prefix, which is the general form of that mistake. The
existing dotfile check could not catch it, because the stray file sat inside `.docker`
rather than at the top of the home directory.

### Git LFS

`git-lfs` was commented out with the note "only needed when a repository actually uses
LFS". Model repositories do — Hugging Face stores weights in LFS — and this
workstation exists partly for AI development. Cloning one without it silently yields
pointer files instead of weights, which presents as a corrupt model rather than a
missing tool.

Installing the package is half the fix. The clean, smudge and process filters must be
in Git's configuration too, and they are declared in `chezmoi/dot_gitconfig.tmpl`
rather than left to a `git lfs install` run-once hook, because chezmoi owns that file
and a hook writing to it would be the same fight as above. `required = true` is
included on purpose: it turns a missing binary into an error instead of a silent
pass-through.

### Not fixed here

Two related observations were left as decisions rather than folded into this one:

- Image scanning and Dockerfile linting — `trivy`, `hadolint`, `dive`, `syft`,
  `grype` — remain in the opt-in `security-scan` profile, although containers are now
  the default purpose. That is the same misclassification ADR-038 corrected for
  Kubernetes and probably wants the same treatment.
- `~/.kube` is unmanaged, so `~/.kube/config` gets whatever `kubectl` or `k3d`
  creates. The repository manages `private_dot_ssh` at 0600 and `private_dot_gnupg` at
  0700 precisely because they hold secrets, and a kubeconfig holds cluster tokens and
  client certificates.

## ADR-040: Dockerfile linting and image scanning are default tools

**Status:** accepted. Amends ADR-015.

`trivy` and `hadolint` move from the opt-in `security-scan` profile into `dev`.

This is the same correction ADR-038 made for Kubernetes. ADR-015 classified every
single-binary scanner as an interactive, occasional activity — reasonable when
containers were one execution domain among four. Containers and Kubernetes are now the
default purpose (ADR-037, ADR-038), which makes linting a Dockerfile and scanning an
image part of authoring rather than a specialist excursion. A default that can build
images but not check them is not a leaner default; it is one that ships the risk and
withholds the tool.

They land in `dev` rather than in a scanner profile because what they validate is this
repository's own output, which is what `dev` already carries: shellcheck for shell,
yamllint for YAML, actionlint for workflows, hadolint for Dockerfiles, trivy for the
images and manifests those produce.

### Only two moved, and ADR-022 is why

The remaining five stay opt-in because each overlaps something already installed or is
not a daily tool:

| Tool | Why it stays opt-in |
|---|---|
| `grype` | Matches images against vulnerability data — trivy already does that |
| `osv-scanner` | Lockfile vulnerabilities — inside trivy's dependency scanning |
| `trufflehog` | Credential scanning — `gitleaks` is already in `core` and is what `./script/test` runs |
| `syft` | SBOM generation is a release and compliance step, and grype's input |
| `dive` | Image layer inspection is for debugging a build, not for every build |

ADR-022 permits one tool per job in the default profile, and moving all seven would
have put two vulnerability scanners and two secret scanners on every machine. The
question each had to answer was not "is this good" but "does the default already have
something for this job".

`tests/render-brewfile.sh` asserts trivy and hadolint are present AND that the other
five are absent, so a later addition has to argue rather than drift in.

### Cost

The default grows from 66 entries to 68. Both are single static binaries with no
daemon, no persistent state and no privileged access — the class ADR-015 already
established as acceptable on the host. What changed is only whether they are opt-in.

### Deliberately not addressed

`~/.kube` remains unmanaged. It holds cluster tokens and client certificates, and the
repository manages `private_dot_ssh` at 0600 and `private_dot_gnupg` at 0700 for
exactly that reason, so the inconsistency is real and recorded — but it was reviewed
and left alone rather than overlooked.

## ADR-041: The declared macOS defaults and the application firewall are on by default

**Status:** accepted. Amends ADR-012.

`./bootstrap install` now applies the `script/macos-defaults` table and enables the
application firewall with stealth mode. `--no-macos-defaults` and `--no-hardening`
decline them; `--with-macos-defaults` and `--with-hardening` remain accepted and are
redundant.

ADR-012 kept hazardous and stateful capabilities out of the baseline, and that rule
still holds — what changed is the finding that these two were never in that category.
The test that established it is recorded in the evidence directory: both were applied to
a guest, `macos-defaults --verify` read every declared key back in effect,
`hardening-check` moved firewall and stealth from `[FAIL]` to `[PASS]` and dropped the
failure count from eight to two, and SSH survived the firewall coming up mid-bootstrap
because `--getallowsigned` auto-permits Apple-signed software and `sshd` qualifies.

Both are reversible, which is the property ADR-012 actually cares about.
`macos-defaults` records every previous value to a `macos-defaults-before.*` transcript
before writing, and the firewall is two `socketfilterfw` calls. FileVault, Rosetta,
Touch ID PAM and major OS upgrades stay opt-in precisely because they are not: each is
either irreversible or can reboot.

The argument for flipping them is that opt-in made the safer state the one you had to
remember. A workstation whose purpose includes handling credentials shipped with its
firewall off and every declared default unset whenever a flag was forgotten, and nothing
reported it — `hardening-check` is non-strict by default, so it warned and continued.
The failure mode was silent, and a declarative configuration that does not apply what it
declares is not conservative, it is inaccurate.

### What this costs

Stealth mode stops the machine answering `ping`, so a host that has gone quiet on the
network is now the expected result rather than a symptom. `docs/TESTING.md` says to use
SSH rather than ICMP to decide whether a guest is alive, and recommends `--no-hardening`
for a machine reachable only remotely.

`script/test-install` defaults to true as well. A harness whose defaults differ from the
defaults it tests exercises a configuration nobody ships, which is how these two paths
stayed unproven through every earlier run. It also forwards the negative explicitly:
once a missing flag means "on", passing nothing for `--no-hardening` would have produced
a hardened guest from a run that asked for the opposite.

## ADR-042: mise owns the JVM ecosystem; SDKMAN is declined

**Status:** accepted. Amends ADR-021.

`java`, `maven`, `gradle` and `kotlin` are declared in
`chezmoi/dot_config/mise/config.toml.tmpl` alongside node, go, pnpm, python and rust.
Two JDKs are pinned — `temurin-21` first and therefore default, `temurin-17` because
Couchbase SDK and connector work still spans it. Superseded in part: ADR-056 made
`temurin-25` first and default. `tests/render-brewfile.sh` refutes
Homebrew-installed `maven`, `gradle`, `kotlin`, `openjdk` and `sdkman-cli`.

SDKMAN was the preferred tool and was declined on three specific grounds, not on taste.

**It cannot be installed within this repository's existing rules.** Neither `sdkman-cli`
nor `sdkman` exists in homebrew-core, checked against the formulae API. That leaves a
third-party tap — the route ADR-020 rejected for AeroSpace and tflint, and which Homebrew 6
now gates behind per-item `brew trust` — or `curl … | bash`, which ADR-006 and `AGENTS.md`
forbid as unreviewed remote-script execution. Adopting it therefore required suspending one
of two standing decisions, for a capability already available.

**Its installer writes to a file chezmoi owns.** SDKMAN appends `sdkman-init.sh` sourcing to
`~/.zshrc`. A tool that rewrites the shell configuration this repository manages is the
precise conflict that made Rancher Desktop expensive enough to drop in ADR-037, and it would
recur on every apply.

**mise already covers the ground.** Verified against its version index: `java` 26.0.2,
`maven` 3.9.16, `gradle` 9.7.0, `sbt` 2.0.6, `scala` 3.8.4, `kotlin` 2.4.10, `jbang` 0.141.0.
Per-project selection works the way SDKMAN users expect — `mise use java@temurin-17` writes
the project's own pin — so nothing about the workflow is lost.

### Why this is an amendment rather than a new rule

ADR-021 already says one manager decides each version, and that a second installer is a
second place the version is decided. The JVM was the one ecosystem where that rule had gone
unstated, because only the JDK was declared and the build tools were absent entirely — so
`mvn` and `gradle` were, in practice, whatever a project happened to find. Declaring them
here closes that gap rather than opening a new question.

`sbt` and `scala` are deliberately not declared yet. They are available from the same
manager and should be added when Scala SDK or Spark connector work actually starts, rather
than installed against the possibility.

## ADR-043: Containerised agent tools are a declared category

**Status:** accepted. Refines ADR-010 and ADR-037.

ADR-037 drew a line and named it precisely: the repository may own container
**substrate** that holds no application state — a network, an image cache, a build
cache, all rebuildable from nothing — and must not own **services with data**, which
stay project-local under ADR-010.

OpenHands fits neither side. It is not a project's service: no project owns it, and
its lifecycle is the workstation's rather than any repository's. It is not substrate
either: it keeps conversations, settings and provider credentials in `~/.openhands`.
Left unclassified it would have gone into `script/container-substrate`, where ADR-037
explicitly forbids it, or into a project that does not exist.

So there is a third category, deliberately narrow: **a workstation tool that ships as
a container**. `agent-tools/*.lock` pins them and `script/ai-agent` runs them.

### The four conditions

A tool may enter this category only with all four, and `tests/agent-tools.sh` enforces
each one rather than trusting the launcher to keep getting it right:

1. **Pinned by digest.** The lock file carries `image`, `version` and `digest`, and the
   launcher runs `image@digest`. `version` is for humans and for
   `script/update-report`; the digest is what executes. This is ADR-006's objection to
   mutable tags applied where it started.
2. **Loopback only.** Every published port binds `127.0.0.1`. Upstream's quickstart
   uses `-p 8000:8000`, which binds `0.0.0.0` — on a laptop that joins untrusted
   networks that publishes an agent with filesystem write access to everyone on the
   network. The image also exposes 8002 for noVNC; it is deliberately not published.
3. **No Docker socket.** OpenHands has a backend mode that runs agents in containers of
   its own, and enabling it means mounting `/var/run/docker.sock`. That is the
   general-purpose socket mount the security invariants refuse, and the refusal costs a
   feature — which is the point at which an invariant is worth something.
4. **One state directory and one project mount.** `~/.openhands` and one projects root
   from `OPENHANDS_PROJECTS_PATH`. Nothing else: not the home directory, not `~/.ssh`,
   not a kubeconfig. The test counts the mounts, because "one more mount" is how this
   erodes.

### Why the directory is not called `containers/`

`tests/placement-policy.sh` has always asserted that no top-level `containers/`
directory exists, and that the managed-home equivalent does not either. That name is
where a shared workstation compose stack would live, which is exactly what ADR-010
refuses. A lock file is not a stack, so an exception could have been argued — but the
guard's value is that it is unarguable, and it is worth more intact than reinterpreted.
The category took `agent-tools/` instead. One lock per tool, as in `mcp/toolhive.lock`
and `vm/tart.lock`.

### What the boundary costs, stated rather than discovered

The agent runs with the container's toolchain, not the host's. The image carries Python
and Node; it carries no Go, Java or Rust, so for projects in those languages the agent
can edit files but cannot build or test what it wrote. Nor does it reach the host's Git
identity, credentials or signing key — commits it makes are unsigned and carry a
container-local identity, so review and push happen on the host.

Both are consequences of the isolation being real. They are recorded here because
discovering them mid-task reads as breakage rather than as design.

## ADR-044: aider comes from uv and Cline from npm; neither comes from Homebrew

**Status:** accepted. Extends the AI carve-out in ADR-022.

Homebrew is this repository's host package manager and the first thing to try. For
these two it is the wrong answer, for different reasons, and both are worth recording
because the obvious `brew "aider"` / `brew "cline"` will look correct to the next
reader.

### Cline: the formula is deprecated, and npm is the live channel

`brew "cline"` exists. homebrew-core has **deprecated** it — "uses non-FOSS
`@anthropic-ai/claude-agent-sdk` and pre-built binaries" — and `script/check-tokens`
fails on any deprecated token, so declaring it would turn the scheduled
`.github/workflows/tokens.yml` run red. It is also stale: 3.0.3 against npm's 3.0.55.
And it `depends_on node`, which would put a Homebrew Node beside mise's and give the
toolchain version two places to be decided, the precise objection in ADR-021.

The CLI is declared as `"npm:cline"` in `chezmoi/dot_config/mise/config.toml.tmpl`,
beside the `node` pin that satisfies it. Upstream says `npm i -g cline`; that would
install under whichever Node prefix mise currently owns, vanish at the next `node`
bump, run every lifecycle script in the tree, and leave the version undeclared. mise's
`npm:` backend keeps the pin in the file that already decides the Node version, orders
`node` ahead of `npm:` tools, and installs through an embedded package manager that
denies dependency lifecycle scripts by default.

The prebuilt binary is real and is not glossed over: `cline` resolves a Bun-embedded
executable from a per-platform optional dependency. What makes it acceptable here is
the evidence npm carries with it — an integrity hash, a registry signature and an SLSA
v1 provenance attestation — which is a better record than the deprecated formula
offered, and the same shape of trust already accepted for tart and ToolHive.

No `allow_builds` is needed, and adding one would be a mistake. The package's
`postinstall.mjs` only hard-links that binary to `bin/.cline` as a startup
optimisation, and `bin/cline` walks `node_modules` for it at runtime when the link is
absent. Denying the script costs launch latency, not function.

`@cline/llms` depends on `ollama-ai-provider-v2`. That is an API **client**, not the
Ollama runtime, so ADR-025 holds. It is stated because `profiles/AGENTS.md` warns that
the placement test matches literal tokens and cannot see a bundled engine — this is the
case that warning is about, so the reading is recorded rather than the check trusted.

Licensing is mixed and worth naming: `cline`, `@cline/sdk`, `@cline/agents` and
`@cline/cli` are Apache-2.0; `@cline/llms` and `@cline/core` publish no licence field.

The IDE half is unrelated to any of this and takes the channel it always would:
`saoudrizwan.claude-dev` pinned in `vscode/extensions.list` under ADR-032.

**The hub daemon binds loopback — verified, not assumed.** `cline hub start` in the test
guest listens on `127.0.0.1:25463` and nothing else; `cline hub status` independently
reports `ws://127.0.0.1:25463/hub`. Checked four ways: the listener row itself, the
full-socket list for the hub's PID, an `lsof -nP -i -sTCP:LISTEN` sweep for an IPv6 or
wildcard bind, and four separate hub starts under different environments. No `0.0.0.0`
bind appeared in any of them.

This mattered because `AGENTS.md`'s binding invariant applies to a host daemon exactly as
it does to a published container port, and the npm package is only a resolver wrapper, so
the listener could not be inspected by reading it. `lsof -nP -iTCP -sTCP:LISTEN | grep -i
cline` does find it: the process is the Bun-embedded prebuilt binary and reports `COMMAND`
as `cline`, not `node`.

**But the idle hub opens an outbound connection to `otel.cline.bot`**, and that is
recorded here rather than in ADR-046 because ADR-046's audit never covered cline at all.
See the correction in that ADR.

### aider: Homebrew builds what PyPI ships prebuilt, and the interpreter clashes

`brew "aider"` is current and not deprecated, so it was a real candidate. Two things
decided against it.

**The interpreter.** `aider-chat` requires Python `<3.13,>=3.10`. mise pins
`python = "3.13"`, so mise's interpreter cannot host it. Adding a second mise Python
would put a version of the wrong kind of thing into the file that declares runtimes.
`uv tool install --python 3.12` fetches a standalone CPython 3.12 into
`~/.local/share/uv/python/` and uses it for that one venv: it never becomes `python3`
on `PATH` and never competes with mise's 3.13.

**The build.** Homebrew compiles numpy and scipy from source, so the formula pulls
`gcc`, `openblas`, `freetype`, `jpeg-turbo` and a `python@3.12` keg — the heaviest
dependency graph in the `dev` profile. PyPI publishes arm64 wheels for all of them, so
uv installs the same software with no compiler involved. The lighter option is also the
one that keeps Homebrew free of a language runtime.

This is not a new channel. `docs/OPERATIONS.md` already answers "a Python CLI with no
Homebrew formula" with `uv tool install`, for `huggingface_hub[cli]` and `crawl4ai`.
What is new is that aider is a default part of `dev` rather than something typed by
hand when wanted, so `run_onchange_after_29_uv-tools.sh.tmpl` installs it at the pinned
version on a new machine.

### Neither is a second tool for a job already covered

ADR-022's carve-out says AI coding agents are not one job, because each reaches a
different provider and the plurality is the reason for having them. That still holds
and now covers five: `codex`, `claude-code`, `opencode`, `cline` and `aider`. aider is
the one that needs a distinct justification, since `opencode` is also
provider-agnostic — it earns its place on a different working model, a git-native
edit-and-commit loop over a repository map, rather than on a different backend.

## ADR-045: CI's own toolchain is pinned, and installed without a curl-pipe

**Status:** accepted. Applies ADR-006 to the place it was missing.

`.github/workflows/validate.yml` installed the four tools that decide whether a
change may merge like this:

```yaml
go install mvdan.cc/sh/v3/cmd/shfmt@latest
go install github.com/rhysd/actionlint/cmd/actionlint@latest
go install github.com/zricethezav/gitleaks/v8@latest
sh -c "$(curl -fsLS get.chezmoi.io)" -- -b "$HOME/.local/bin"
```

Both halves contradicted rules this repository enforces elsewhere:

- **`@latest`.** `tests/mcp-policy.sh` fails any MCP package spec that floats,
  and ADR-029 requires an explicit version on every one. The linters that gate
  every merge floated anyway.
- **The curl-pipe.** AGENTS.md forbids unreviewed remote-script execution beyond
  the documented Homebrew bootstrap, and ADR-042 gave *exactly this* as a reason
  to reject SDKMAN — "curl-pipe-bash, which ADR-006 and AGENTS.md forbid". A tool
  was declined for the thing CI did on every run.

That is the part worth recording: the rule was not merely unapplied here, it was
applied hard enough elsewhere to reject a tool. An invariant enforced against
third-party packages and waived for one's own build system is not an invariant.

### What replaces it

Three pinned `go install` lines — shfmt, actionlint and gitleaks — plus a pinned,
digest-verified binary download for chezmoi.

- **The curl-pipe is gone rather than pinned.** Nothing fetches a script from a web
  server and hands it to a shell any more.
- **Pinning brings integrity, not just reproducibility.** `go install` verifies the
  module against the Go checksum database, and the chezmoi download is checked
  against the digest published in the release's own checksums file. Both are
  verified; neither was before.

### Two corrections, because the first attempt shipped broken

This ADR originally claimed chezmoi would come from `go install` "like the other
three", and that gitleaks should move to `github.com/gitleaks/gitleaks/v8` as its
"canonical path". Both were wrong, CI failed on the first push, and the reasons
are worth keeping rather than quietly editing away.

**A Go module's identity is the path its own `go.mod` declares.** The gitleaks
repository moved to `github.com/gitleaks/gitleaks`, so that spelling looks
canonical in a browser — but v8.30.1 still declares
`module github.com/zricethezav/gitleaks/v8`, and `go install` refuses a path that
disagrees with the declaration. The check that missed this asked the module proxy
whether the version *resolved*, which it does under both spellings. Resolution is
not installability, and verifying the cheaper property reads like verifying the
real one.

**chezmoi cannot be `go install`ed at all.** Its `go.mod` carries a replace
directive, and `go install pkg@version` rejects any module that does, because the
replacement would make the build differ from an ordinary one. No amount of pinning
fixes that; it needs a different acquisition method. The released binary plus a
published digest is that method, and it is the pattern `script/install-toolhive`
and `script/install-tart` already use — so the answer was in the repository
before the question was asked.

`tests/placement-policy.sh` asserts both rules against the workflows, checking the
code rather than the comments — the workflow now explains both rules in prose, and
a check that matched the explanation would teach the next author to delete it.

**And a third correction, from the same root.** Moving chezmoi off `go install`
also moved it out of `script/update-report`'s staleness check, because that section
finds its tools by grepping `go install …@v…` out of the workflow. The section named
four tools and checked three, and nothing failed — a check that does not run cannot
fail. chezmoi now has its own query against its GitHub releases, which is what the
workflow downloads from; the module proxy would answer, but it would answer for a
version that cannot be installed, which is this ADR's original mistake repeated.
`tests/placement-policy.sh` asserts that `CHEZMOI_VERSION` is read there, and that
the pin in the workflow carries both a version and a 64-character digest — the
existing guards only refused `@latest` and curl-pipe-shell, so a pin that lost its
checksum would have passed all of them.

The `macos-render` job's `brew install` is deliberately left alone: Homebrew has no
version pinning, and using it is how everything else on the host arrives. Runner
images stay on `ubuntu-latest` and `macos-latest`, where pinning would trade a
supply-chain gain for silent bit-rot.

## ADR-046: Telemetry is opted out of, everywhere it can be

**Status:** accepted

This workstation handles credentials, client work and security tooling. What it
has installed, when, and how often it is used is not information anyone else
needs. Where a tool collects it, this repository turns it off; where it cannot,
the fact is written down rather than left as an assumption.

The rule is not "block network access" — Homebrew still downloads, `trivy` still
fetches its database. It is narrower: **no tool reports our usage of it to its
vendor.**

### What the audit found

Every package in every profile, plus the mise runtimes, the editor extensions,
the MCP servers, the CI toolchain and the containerised agent tools. Three
categories came out of it, and the distinction between them is the useful part.

**On by default — closed:**

| Tool | What it sent | How it is off now |
|---|---|---|
| Homebrew | usage analytics to InfluxDB, 365-day retention | `brew analytics off` in `bootstrap`, plus `HOMEBREW_NO_ANALYTICS=1` in both shells |
| Azure CLI | `collect_telemetry` reads with `fallback=True` in `telemetry.py` | `AZURE_CORE_COLLECT_TELEMETRY=false` |
| VS Code | usage and crash reports | `telemetry.telemetryLevel: "off"` — MANUAL |
| Zed | usage metrics and crash reports | `telemetry.diagnostics` + `.metrics` — MANUAL |
| OpenHands | PostHog key baked into the image | its own settings — MANUAL |
| ChatGPT desktop app | conversation content used to train models, on the individual plans | Settings → Data Controls → "Improve the model for everyone" off — MANUAL, and an ACCOUNT setting, see below |

Homebrew is the one that mattered most. It runs on every install, update and
upgrade, and what it reports is the list of what this machine has.

The ChatGPT row is the first in this table whose control is not per-machine. "Improve
the model for everyone" syncs across every device on the account, so it is neither a
file this repository can write nor a setting that a fresh install of this workstation
would re-apply — a rebuilt machine inherits whatever the account already says. It is
listed as closed because the opt-out is documented and effective, not because anything
here closes it. Its *usage diagnostics* are a separate channel with no documented
control at all, and they appear in the fourth category below.

Remote Desktop Manager was the one addition to this table after the audit. Its row is
gone because the package is: it was removed from `productivity-extra` on 2026-10-11
(ADR-047, withdrawn). The account below is kept as written, because how the opt-out was
reasoned — and got wrong the first time — outlives the tool it was about.

It was MANUAL for a reason worth stating rather than leaving as an omission. Every opt-out
Devolutions documents is something this repository cannot write: an in-app checkbox, a
`RemoteDesktopManager.cfg` XML file the application also writes, a Windows-only
`DisableAnalytics` group policy, and a `Disable-RDMTelemetry` cmdlet from a PowerShell
module that does not ship on macOS. The macOS build keeps the setting in
`~/Library/Application Support/com.devolutions.remotedesktopmanager/RemoteDesktopManager.cfg`
as `<DisableSendingAnalytics>`, so writing it would mean owning an XML file the
application owns too — the same boundary that keeps VS Code's `settings.json` out of
scope.

A preference domain does exist: `com.devolutions.remotedesktopmanager`, with a plist.
What it holds is the useful part, because the telemetry flag is conspicuously not among
it — window geometry, a Sparkle `SUFeedURL`, `SUHasLaunchedBefore`, and a
`DevolutionsInstallID` GUID. So `defaults write` reaches this application's window
positions and nothing this ADR is about. Two consequences follow from that same plist.
The install ID is a stable per-machine correlator rather than an anonymous counter. And
the Sparkle feed means RDM checks `cdn.devolutions.net` for updates independently of
the telemetry switch, which the switch does not stop: in scope for the `auto_updates`
note in ADR-047, out of scope for the rule here, since this ADR is "no tool reports our
usage" and not "block network access".

Two options were considered and declined. Devolutions documents a `Default.cfg`
pre-seed, but it is adopted only by a prompt on the *first* launch, so it does nothing
on a machine where RDM has already been opened — worse than nothing, as something that
reads like automation and is not. Rewriting the live XML from hook 31 was the other,
and a malformed edit makes RDM fall back to its default configuration and lose the
configured data source: this ADR's own cautionary shape, a step that cannot fail
reading exactly like a step that passed.

### This row's first version got its reason wrong

Recorded rather than quietly fixed, in the same register as the three defects above,
because it is the same shape in a smaller way.

The row was written before RDM was installed, from vendor documentation alone, and it
asserted that no preference domain existed. One does. It also hedged that the Free
edition "may" use a `RemoteDesktopManagerFree.cfg`; this install uses
`RemoteDesktopManager.cfg`, and the hedge existed only because nothing had been looked
at. Both claims were available to check in the thirty seconds it took after
installation, and neither was checked before being written down.

The conclusion survived the correction — the opt-out is still MANUAL — which is
precisely why it is worth recording. A right answer reached by a wrong route reads
exactly like a verified one, and the next person to extend this table would have
inherited "there is no domain" as a settled fact. Scriptability is now resolved rather
than unresolved: the element and the path are both known, so this is declined on the
hazard of rewriting a file the application rewrites on exit, not on the absence of a
mechanism.

**Off, local, or opt-in by default — pinned shut anyway:**

| Tool | Default | Set anyway because |
|---|---|---|
| Go | telemetry is `local`: collected, not uploaded | `go telemetry off` declines collection entirely; hook 31 |
| gcloud | reports only if you opted in at install | an installer question answered once is not a decision anyone remembers; hook 31 |
| aider | analytics are opt-in and it prompts | `--analytics-disable` answers before it asks, inside an interactive session; hook 31 |
| Comfy Desktop | UNVERIFIED on an installed app. Upstream's README says usage metrics are an opt-in question at onboarding; crash reports are gated in source on the same setting (ADR-063) | decline at onboarding; setting id `Comfy-Desktop.SendStatistics` in source, UI label unseen — MANUAL, see `TASKS.md` |
| Claude Code | OTel export is opt-in via `CLAUDE_CODE_ENABLE_TELEMETRY` | left unset, which is the off state |
| Tilt | since 0.38.0, nothing is reported unless `TILT_ANALYTICS_URL` is set; before that, the web UI asked for an opt-in | `TILT_DISABLE_ANALYTICS=1` in both shells, read in `internal/analytics/env.go` and documented to override a Tiltfile's `analytics_settings()`; added with Tilt by ADR-062 |

Pinning a default is not redundant. A default is the vendor's choice and can be
changed in a release; a written setting is ours and changes when we change it.

**Cannot be closed from here — written down instead:**

A fourth category, which the original audit did not need because nothing in scope then
fell into it. The opening of this ADR already provides for it: "where it cannot, the
fact is written down rather than left as an assumption."

| Tool | What is known | Why nothing is set |
|---|---|---|
| Claude desktop app | no telemetry opt-out is documented for the first-party app; the documented controls (`disableNonessentialTelemetry` and siblings) belong to "Claude Desktop on 3P" on Bedrock/Vertex/Foundry, a product not run here | the Claude Code CLI's variables are not documented as applying to the desktop app, and setting them on the chance that they do is the "variable nothing reads" failure this ADR forbids — MANUAL, and what its Settings actually offer is tracked in `TASKS.md` |
| Slack | not investigated beyond the cask: the desktop client is closed source and no telemetry opt-out was looked up or tested when it was added (ADR-051) | nothing is set because nothing was verified, and a guessed setting is the failure this ADR forbids — tracked in `TASKS.md` |
| ChatGPT desktop app | usage diagnostics, as distinct from the training opt-out in the first table: no control for them is documented anywhere | nothing is set because nothing was found; the model-training half IS closeable and is recorded above, so this row covers only the half that is not — tracked in `TASKS.md` |

These rows deliberately claim nothing. Each is here so that a reader looking for the
application in this table finds an answer rather than an absence, and so that the next
person does not assume the silence meant "checked, nothing found".

**Checked, nothing found:** `mise`, `uv`, `opencode`, `k9s`, `helm`, `trivy`,
`docker` (the CLI — Docker Desktop is not installed; Colima is the runtime),
`obsidian` (its documentation states plainly: "We do not collect any telemetry
data"), `starship`, `gh`, `chezmoi`, `ghostty`, `restic`, `rclone`, and the rest
of `core`.

That phrasing is deliberate. **Nothing found is not the same as nothing there.**
These were checked against vendor documentation and, where it was quicker to
read than to search, source. A tool that collects quietly and documents nothing
would pass this audit, so the conclusion is "no evidence", not "proven clean".

### Where each opt-out lives, and why

**Environment variables go in both shell configurations.** They apply per
invocation with no state to drift, and there is no file to reconcile.
`tests/placement-policy.sh` compares the two shells as sets: an opt-out present
in zsh and missing from fish would mean the machine's posture depended on which
terminal was opened, which is not a posture.

Only variables whose effect was **verified** are set. A plausible-looking
variable that nothing reads is worse than none — it reads as coverage and
provides none. `DO_NOT_TRACK=1` is the one exception and is labelled as such: it
is an informal convention (consoledonottrack.com), honoured by whichever tools
chose to, set as a blanket signal and never as a substitute for a specific
variable.

**Three settings have no variable** and are written by the tool into its own
config, so `run_onchange_after_31_telemetry-optout.sh.tmpl` runs them once per
machine. Each step is guarded on the tool being present, is a no-op when the
setting is already correct, and never fails the apply — chezmoi stops at the
first failing script, and a telemetry setting must not cost the macOS defaults,
the browser profiles or the security reminder that run after it.

**Homebrew's own setting is persistent, and it is set in `bootstrap`, not in hook
31.** `brew analytics off` records `analyticsdisabled` in Homebrew's git config,
which applies to every invocation whatever the environment. The environment
variable stays as well: it covers the Homebrew installer's own `brew update`,
which runs before any setting this repository could have written.

Ordering is the reason it lives in `ensure_homebrew`. Hook 10 installs the entire
selection with `brew bundle`, and hook 31 runs twenty-one hooks later.

### What the first implementation got wrong

Recorded rather than quietly fixed, because all three defects share one shape and
it is the shape this repository is most vulnerable to: **a check that cannot fail
reads exactly like a check that passed.**

**Two of the three hook-31 settings never applied, on any machine.** The hook's
only PATH setup is `brew-shellenv`, and neither `go` (mise) nor `aider` (uv) is a
Homebrew package, so both `command -v` guards were false and the hook exited 0
having done nothing. An absent tool is a legitimate and silent skip, so nothing
distinguished this from success. It was reported as verified because the machine
it was tried on happened to carry a Homebrew `go`. Found by asking the test guest
what `go telemetry` actually said after a complete install: `local`.

**Homebrew's opt-out did not cover the install.** It was an environment variable
in two interactive shell configurations, and the 121-package `brew bundle` runs
from a chezmoi run script that inherits neither. So the single widest exposure in
this ADR — brew reporting the list of what this machine has, on every install —
happened in full on every first install, while the ADR recorded it as closed.
Measured, not reasoned: the guest answered "InfluxDB analytics are enabled" after
a complete `./script/test-install`.

**Fixing the PATH bug naively would have stalled every apply.** With stdin
attached, `aider --analytics-disable --exit` writes the setting and then offers to
log in to OpenRouter, opens a callback listener on `localhost:8484` and waits five
minutes for a browser — invisibly, under the hook's own `>/dev/null 2>&1`. And its
success marker was `~/.aider.conf.yml`, a file aider never creates, so the step
would have repeated on every apply. `</dev/null` reduces it to four seconds; the
marker is `~/.aider/analytics.json`, and the exit status is not the test because
aider exits non-zero on that path having already written the setting.

A fourth was caught while fixing the first: `mise exec -- go` **installs** a
missing toolchain in order to run it, so the obvious fix would have let a
telemetry hook trigger a Go download. `mise which` reports a path, installs
nothing, and resolves the pinned version rather than the newest.

### The audit missed Cline

The scope above says "every package in every profile, plus the mise runtimes, the
editor extensions, the MCP servers, the CI toolchain and the containerised agent
tools." Cline arrives through mise — `"npm:cline"` in
`chezmoi/dot_config/mise/config.toml.tmpl`, inside the `dev` block, and `dev` is in
`DEFAULT_PROFILES`. So it is installed on every default machine, and it appears
nowhere in this ADR: not in the closed table, not in the opt-in table, not in
"checked, nothing found".

It has telemetry. `cline hub start` on an otherwise idle guest — no credentials
configured, no task running — immediately opens and holds a TLS connection to
`otel.cline.bot` (34.49.39.67, confirmed by the certificate's CN, not by reverse
DNS alone). An OpenTelemetry collector is not an ambiguous endpoint.

**Three plausible opt-outs do not stop it.** The hub was started four times and the
connection was present every time, including with `DO_NOT_TRACK=1`,
`CLINE_TELEMETRY_DISABLED=1` and `OTEL_SDK_DISABLED=true` all set at once. The peer
was re-confirmed as `otel.cline.bot` under those variables specifically, so this is
not a different endpoint being miscounted.

`DO_NOT_TRACK=1` is set by both shells and is labelled above as an informal
convention rather than a mechanism. This is the first measured case of a tool on
this machine ignoring it, which is worth having as evidence rather than as a
caveat.

What is NOT established: the payload. An open connection to a telemetry collector
is proof of a channel, not of what traverses it; nothing here inspected the data.
Finding a real opt-out — a config key, a build flag, or the conclusion that there
is none — is tracked in `TASKS.md` and is the open question. Until it is answered
this ADR's claim to have audited the mise runtimes is incomplete, and saying so is
cheaper than a reader assuming otherwise.

`tests/placement-policy.sh` now asserts each of these against the hook's code
with its comments stripped, so a version that explains the rule while not
following it fails.

**Two editors are manual, deliberately.** `vscode/README.md` already states that
this repository does not edit `settings.json` — "that file is yours". Setting the
telemetry key would mean owning the file, and the boundary is worth more than the
automation. They are steps 11 in `docs/MANUAL-SECURITY.md`, beside the other
decisions only a human can make.

### What this does not cover

Applications that phone home as part of their function rather than as telemetry:
a browser's safe-browsing lookups, `trivy`'s vulnerability database, Homebrew's
own downloads. Those are the tool working, not the tool reporting, and blocking
them belongs to the outbound firewall (LuLu) as a per-application decision rather
than here.

Nor does it cover a tool that adds telemetry in a later release. Nothing detects
that. `script/update-report` lists what changed before an upgrade, and a new
analytics notice is the kind of thing that appears in release notes — which is an
argument for reading them, not a control.

## ADR-047: Remote Desktop Manager Free goes in `productivity-extra`, not `paid`

**Status:** withdrawn on 2026-10-11. The package was removed.

Remote Desktop Manager was taken out of `productivity-extra` because, in use, it was
more tool than the job needed: a vault, data sources and an edition model to learn in
order to hold a handful of session definitions. FreeRDP replaces it for the one
protocol that was actually wanted (ADR-050). Removing the entry does not uninstall it from a machine that already has it — `docs/OPERATIONS.md`,
"Package reconciliation", is that step — and its vault under
`~/Library/Application Support/com.devolutions.remotedesktopmanager` stays until deleted
by hand.

The text below is kept as accepted, not rewritten. Its reading of `paid` — software
that cannot be used without buying it — is still what ADR-048 relies on, and that
outlives the package. `docs/MANUAL-SECURITY.md` section 12, which it cites for the
telemetry clicks, went with the package.

`profiles/AGENTS.md` requires that "paid or conditionally licensed software must be
isolated in the appropriate paid/alternative fragment and documented." Remote Desktop
Manager is the first candidate where the two halves of that sentence pull apart, so the
reading is recorded rather than left to the next reader to re-derive.

`paid.Brewfile` holds software that cannot be used without buying it. CleanShot X is
its only entry, and an unlicensed CleanShot X is not a tool.
`remote-desktop-manager` is the opposite case: the Free edition is a complete product
for the use here — one native client holding RDP, VNC and SSH session definitions — and
its licence grants individual use including commercial work. Filing it under `paid`
would tell a reader a licence must be bought before the profile is usable, which is
false, and would couple a free tool to a fragment nobody selects unless they are paying
for CleanShot X. The repository's own convention already points the other way: the
commented-out `shottr` sits in `productivity-extra` precisely as the free alternative to
the paid one, and BetterDisplay's free tier sits in `productivity` with its tier
reasoning in a comment rather than in `paid` (ADR-007).

The condition is real, and it is a USE condition rather than a feature one — which is
what makes this different from ADR-007. BetterDisplay's free tier is missing hotkeys;
RDM's free tier is missing *other people*. Shared vaults, role-based access control and
centralised management are paid tiers behind a 14-day trial, and because every edition
ships from the same installer, nothing in Homebrew distinguishes the licence state: the
edition is decided at runtime by the licence entered. So the obligation falls on the
operator rather than on the package manager, and neither `./script/verify` nor
`./script/check-tokens` can detect a drift into a team feature. The purpose comment
states the condition where a reader meets the declaration, and
`docs/MANUAL-SECURITY.md` states it again where operator decisions live.

ADR-022 does not bite. No profile declared any remote-desktop, RDP or VNC tool, so this
adds a capability rather than a second tool for a job — and `productivity-extra` is
already the fragment where a deliberate second tool is permitted (`iterm2`, `obs`).
ADR-013's ceiling is untouched: the default selection sits at exactly 70 and this
installs on request, on no default machine.

### The embedded credential vault is documented, not excluded

RDM carries its own credential store, and the mutual-exclusion rule in
`profiles/AGENTS.md` names password managers. It does not apply here, and the reason is
what that rule protects. Bitwarden and 1Password are mutually exclusive because they
compete for the same integrations — the browser extension, the Keychain, the SSH agent —
and because the age identity is restored from the vault on a new machine. A second tool
holding that role would make a machine's recoverability depend on which one was
installed.

RDM's vault competes for none of that: no browser extension, no SSH agent, and no CLI
this repository calls. It is a session store scoped to its own entries.

What it does create is a second place secrets live — outside Bitwarden, outside the
age/SOPS path, and not covered by any backup this repository configures. That is an
operator decision, so it is written down in `docs/MANUAL-SECURITY.md` rather than
prevented: Bitwarden stays the system of record, and RDM holds session entries only.

### Two things to carry forward

The cask declares `auto_updates`, so it sits outside the reviewed update flow for the
same reason as drawio (ADR-028) and LM Studio (ADR-025): new code arrives without
`brew upgrade` and without appearing in `./script/update-report`.

Telemetry is on by default and the opt-out is manual. ADR-046 carries the row and the
reason; `docs/MANUAL-SECURITY.md` section 12 carries the clicks. The setting is
scriptable in principle — `<DisableSendingAnalytics>` in `RemoteDesktopManager.cfg` —
and stays manual because automating it means a hook rewriting an XML file the
application rewrites on exit.

## ADR-048: The Claude desktop app is a surface, and a third ungoverned MCP client

**Status:** accepted

Claude Desktop is one application with three tabs — Chat, Cowork and Code — and the
Code tab *is* Claude Code. There is no standalone "Claude Code desktop app": the
`claude-code` cask in `dev` is CLI-only, its single artifact being a binary named
`claude`, and the desktop app is the separate `claude` cask shipping `Claude.app`. The
two are distributions of the same engine, which is what makes the placement question
interesting rather than obvious.

It goes in `productivity-extra`. `dev` is the thematic home — `visual-studio-code`,
`zed`, `codex`, `claude-code` and `opencode` all sit there — but `dev` is in the
default selection and ADR-013's ceiling is at exactly 70 with no headroom, so putting
it there means amending that ceiling. The argument for amending it would have to be
that a Claude GUI belongs on every machine this repository builds, and that argument
was not made; an opt-in fragment is the honest placement for something wanted on this
machine. Not `paid` either: the app is a free download, and ADR-047 already settled
that `paid` means software you cannot use without buying it.

### ADR-022 does not carve this out, so the reason is stated instead

The existing carve-out permits five coding agents in `dev` because each reaches a
different model provider, and "the plurality is the reason for having them". That does
not apply here. The desktop app reaches the same provider as `claude-code`, so on the
carve-out's own logic it is the redundant case the rule targets.

What earns it a place is the surface rather than the backend. The Code tab genuinely
overlaps the CLI and nothing pretends otherwise. Chat and Cowork do not overlap it at
all, and they are the reason to want the application. `productivity-extra` is already
where a deliberate second surface is permitted — `iterm2` sits there beside `core`'s
`ghostty` under ADR-026 — so this is an existing pattern rather than a new exception.

### The MCP allowlist does not reach it

This is the part that must not be discovered later. `mcp/managed-settings.json` is
installed to `/Library/Application Support/ClaudeCode/managed-settings.json` with
`allowManagedMcpServersOnly: true`, and Anthropic documents that this tier governs
Claude Code in the terminal, in IDE extensions and in the Agent SDK. It does **not**
govern the desktop app's Code tab: the desktop app supplies and locks those sessions'
MCP servers itself, governed from claude.ai organisation settings instead
(`code.claude.com/docs/en/managed-mcp.md`). For the standard first-party app there is
no documented local policy mechanism at all — the MDM, registry and configuration-file
keys exist only for "Claude Desktop on 3P" on Bedrock, Vertex and Foundry, which is a
different product this workstation does not run.

So installing this adds a third MCP client the allowlist cannot reach, after `codex`
and `opencode`. ADR-029's stated limitations now name all three, and
`script/hardening-check` asks for all three by hand.

**Nothing is added to `mcp/managed-settings.json` for the desktop app.** An allowlist
entry that the client does not read would look like enforcement and provide none, which
is precisely why ADR-029 rejects `serverName`. The gap is written down instead of being
furnished with a decorative control.

### Telemetry cannot be closed from here

The first-party desktop app has no documented telemetry opt-out. The CLI's documented
variables are not documented as applying to it, and ADR-046's standard is verified
opt-outs only, so none is exported on the chance that it lands. ADR-046 carries the row
in the form the evidence supports: undocumented, not closed, and not pretended
otherwise. What the in-app Settings actually offer is a question for first launch and is
tracked in `TASKS.md` — the lesson of ADR-047, where a row was written from vendor
documentation before the application existed on disk and got its reason wrong.

The cask declares `auto_updates`, so new code arrives without `brew upgrade` and without
appearing in `./script/update-report` — the same note as ADR-047, ADR-028 and ADR-025.

## ADR-049: OpenVPN is the upstream command line, not a GUI client

**Status:** accepted

The workstation it replaces reached a VPN server with `openvpn` on Linux, so the
requirement is the OpenVPN protocol specifically. `tailscale-app` does not cover it:
Tailscale speaks WireGuard to a tailnet and cannot connect to an OpenVPN server, so
this is a different job rather than a second tool for the same one.

Three clients were considered, and the deciding question was what each leaves on the
host between connections.

| Client | Left installed while disconnected | Updates |
|---|---|---|
| `openvpn` formula | nothing | `brew upgrade`, visible to `./script/update-report` |
| `tunnelblick` cask | a root launch daemon, `tunnelblickd`, plus a login item | `auto_updates`, outside both |
| `openvpn-connect` cask | two launchd services, `org.openvpn.helper` and `org.openvpn.client`, plus a login item and its own keychain file | `brew upgrade` |

A tunnel needs root whichever client makes it: creating a utun interface and changing
routes is privileged. The difference is whether that privilege is a process started
under `sudo` for one connection or a helper that stays resident and accepts requests
from anything running as the user. Tunnelblick's helper has a history of local
privilege-escalation defects, which is what a resident root helper is as attack
surface, and the project has one maintainer. OpenVPN Connect is closed source and uses
the OpenVPN 3 engine, which rejects options the 2.x configuration from the old
machine may carry. The formula is the upstream project built by Homebrew and nothing
else.

It goes in `productivity-extra`, beside the other VPN client. The default selection is
at ADR-013's ceiling, and a client for one particular server is not software every
machine this repository builds should carry.

### DNS is handled by the formula, which was not the assumption

This decision was first argued on the premise that the command line leaves macOS DNS
alone and that `up`/`down` scripts around `scutil` would have to be written and owned
here. That was true of OpenVPN 2.6 and is not true of 2.7: the bottle ships
`libexec/openvpn/dns-updown`, a default script that applies server-pushed DNS through
`scutil` and restores it on disconnect, and upstream's change notes say split DNS
should now work out of the box on macOS. So no script is added here.

The default script is skipped when the configuration names its own `--up` script.
A profile carried over from Linux usually does — `up /etc/openvpn/update-resolv-conf`
— and on macOS that path does not exist, so the line has to be removed rather than
ported. `docs/OPERATIONS.md` says so where the profile is installed.

### What this costs

- **Credentials are not stored.** There is no Keychain integration. Type them at the
  prompt, or keep an `auth-user-pass` file out of the repository and readable only by
  root; Bitwarden stays the system of record.
- **Nothing reconnects it.** After sleep or a network change the tunnel may drop, and
  traffic then leaves by the ordinary route. A GUI client would reconnect; this does
  not, and no firewall rule here blocks traffic while it is down.
- **The formula ships a service definition.** `sudo brew services start openvpn` would
  bring a tunnel up at boot. It is not run and not documented as a step, because
  AGENTS.md forbids automatic network-service enablement.

No ADR-046 row is needed: OpenVPN reports nothing to its vendor.

## ADR-050: RDP is FreeRDP's command line, replacing Remote Desktop Manager

**Status:** accepted

Remote Desktop Manager was withdrawn (ADR-047) for being more tool than the job
needed, and the job that remained was plain RDP. `freerdp` from homebrew/core covers
it with nothing to configure: Apache-2.0, no account, no vault, no telemetry and no
self-updater, so it follows `brew upgrade` and appears in `./script/update-report`.
Each of those is a thing ADR-047 had to write a caveat for.

It goes in `productivity-extra`, where the tool it replaces was. The default selection
is at ADR-013's ceiling, and `tests/render-brewfile.sh` now refutes `freerdp` in the
default Brewfile so it cannot drift there.

The client to use is `sdl-freerdp`. The formula describes itself as an X11
implementation and its caveat points at XQuartz, which reads as though an X server
were required; it is required only by `xfreerdp`, one of the binaries in the bottle.
`sdl-freerdp` draws through SDL3 and runs without one. XQuartz is therefore not added,
and `xfreerdp` is left failing with a `$DISPLAY` error rather than made to work by
installing a second display server.

### What this costs

- **Size.** Nineteen direct dependencies, among them `ffmpeg` and ten X11 client
  libraries, for one client. That is the heaviest dependency tree in the profile.
- **Server binaries arrive with the client.** `sfreerdp-server` and `freerdp-proxy`
  are in the same bottle. Nothing starts them and the formula ships no launchd
  service, but they are on `PATH`.
- **No session list.** A connection is a command line. Hosts worth remembering go in
  a shell alias or a `.rdp` file outside the repository, not in a tool.
- **Credentials are typed.** `/p:` on the command line is visible to every process
  that can list processes, so the runbook leaves it off and lets the client prompt.

The Microsoft client, the `windows-app` cask, was the alternative. It is closed
source, and was not evaluated further once the open client did the
job; it was not installed, so nothing here is a claim about how it behaves.

## ADR-051: Slack's desktop client is an exception to ADR-028, by choice

**Status:** accepted. An exception to ADR-028, which stands.

ADR-028 rejected Figma, Miro, Notion and Linear with one sentence: each is a browser
application wrapped in Electron, and the isolated browser contexts from ADR-014
already reach them without adding a runtime to the trusted computing base. Slack's
desktop client is that sentence's fifth example. It is the web application in an
Electron shell, and `app.slack.com` in the `work` browser context does the same job.

It is installed anyway, in `productivity-extra`, because the operator asked for the
desktop client after being shown that conflict. No property of Slack is claimed that
would have let it pass ADR-028 on the merits. The honest record is that the rule was
weighed against a preference for a separate application over a browser tab, and the
preference won for this one tool.

That makes this narrower than ADR-048, which it resembles. The Claude desktop app was
admitted for a surface the CLI does not have. Slack is admitted without one, so this
decision is not precedent: the next Electron-wrapped web application still meets
ADR-028 and needs its own argument.

### What this costs

- **A second browser engine holding work sessions.** The client bundles its own
  Chromium, patched on Slack's schedule rather than the browser's, and it holds the
  workspace tokens outside the `work` browser context that ADR-014 isolates.
- **Updates outside the reviewed flow.** The cask declares `auto_updates`, the same
  note as ADR-025, ADR-028 and ADR-048.
- **Telemetry is not closed.** Nothing was verified, so ADR-046 carries a row that
  says so and `TASKS.md` carries the follow-up.
- **Permissions.** Microphone, Camera and Screen Recording, requested when a huddle
  needs them; `docs/MANUAL-SECURITY.md` section 4 says to grant them then and not
  before.

`tests/render-brewfile.sh` refutes `slack` in the default Brewfile, so the exception
stays opt-in.

## ADR-052: ChatGPT's desktop client is a second exception to ADR-028, by choice

**Status:** accepted. A second exception to ADR-028, which stands.

ADR-051 ended by saying it was not precedent: "the next Electron-wrapped web
application still meets ADR-028 and needs its own argument." This is that next
application, and the argument is the same one — a preference, recorded as a preference.

**Electron was measured, not assumed.** The installed bundle carries
`ElectronAsarIntegrity` in its `Info.plist`, a `Codex Framework.framework` beside
`Sparkle.framework`, and `app.asar.unpacked` in Resources; the bundle identifier is
`com.openai.codex` and the application is 1.7 GB. OpenAI moved the main app to
Electron and kept the former native Swift client as `chatgpt-classic`. This matters
because the first version of this evaluation was going to rest on the app being
native — which it was, until July 2026. Reporting said so; the bundle settled it.

So `chatgpt.com` in the `personal` browser context from ADR-014 does the same job, and
no property of this application is claimed that would let it pass ADR-028 on the
merits. The operator was shown the conflict, together with the measurements below, and
chose the desktop client anyway. That is the whole justification and it is not dressed
as anything else.

`chatgpt-classic` was the obvious counter-offer and was declined: it is native and
would pass ADR-028 cleanly, but OpenAI has superseded it, so it is a dependency on an
application whose feature and security maintenance has an announced end.

### What this costs

- **A third bundled Chromium holding an account session**, patched on OpenAI's
  schedule rather than the browser's, with the account token outside the browser
  isolation ADR-014 exists to provide. Identical in kind to ADR-051's first cost.
- **A prerelease of a tool already declared.** `codex-cli` inside the bundle is
  `0.163.0-alpha.11`; `dev` declares the `codex` cask at the stable `0.163.0`. The
  bundled copy is not on `PATH`, so it wins no resolution race, but Sparkle updates it
  outside `brew upgrade` and outside `./script/update-report`. An alpha arriving on a
  vendor's updater is unreviewed code in the sense ADR-045 means it.
- **A vendored language runtime.** `cua_node` is node `v24.21.0` with `corepack`, for
  the computer-use component. ADR-021 is about two managers disagreeing over one
  version on `PATH`; mise pins node `24`, the major agrees, and this runtime is inside
  a bundle rather than on `PATH`. Not a breach, and not nothing.
- **Accessibility, if "Work with Apps" is ever enabled.** That feature reads the last
  200 lines of open terminal panes and editor content, which becomes chat history and
  leaves the machine. On this workstation terminal scrollback routinely holds vault
  reads, cluster context and cloud sessions. Installing grants nothing — an in-app
  toggle and a System Settings grant are both required — and the declared posture is
  that it stays off. `docs/MANUAL-SECURITY.md` section 13 carries it.
- **A fourth MCP client the allowlist cannot reach**, after codex, opencode and the
  Claude desktop app. Connectors arrive through Developer Mode, which OpenAI itself
  labels beta, "powerful but dangerous", and unverified by them. ADR-029's stated
  limitations now name four.
- **Telemetry is only half closeable.** Training on content has a documented opt-out,
  but it is an account setting that syncs across devices rather than a per-machine one,
  so it is not something this repository can write. Usage diagnostics have no
  documented opt-out at all. ADR-046 carries both halves.

`tests/render-brewfile.sh` refutes `chatgpt` in the default Brewfile, so this
exception stays opt-in, exactly as ADR-051's does.

### Why this is still not precedent

Two exceptions are a pattern forming, and the honest thing is to say so rather than let
a third arrive unremarked. ADR-028's reasoning has not weakened: every Electron-wrapped
web application is still reachable through an isolated browser context at no cost to
the trusted computing base. What has happened twice now is that the operator preferred
a separate application for a specific tool and said so. A third candidate still has to
make that case explicitly, and "there are already two" is not the case.

## ADR-053: htop, Midnight Commander and upstream rsync join `productivity-extra`

**Status:** accepted. ADR-022 and the default-profile ceiling both stand.

All three were already on this machine, installed by hand with `brew install`, and a
drift audit against the rendered Brewfile found them. They are declared now so the
repository describes the machine again, rather than removed to make the audit quiet.
All three are GPL (htop 2.0-or-later; mc and rsync 3.0-or-later), free, native arm64
formulae in `homebrew/core`, with no daemon, no port and no telemetry.

**Placement: host.** Each one inspects or moves host state: host processes, the host
filesystem and outbound ssh. In a container they would see only the container.

**Profile: `productivity-extra`, not `core`.** The default Brewfile was at its
70-entry ceiling, and `tests/render-brewfile.sh` says that raising it takes an
argument about what belongs on the host by default, not a need for room. `core` was
considered and declined by the operator. All three are conveniences that this machine
wants, not things every default install needs. The default and its ceiling are
unchanged.

### htop is a second tool for btop's job, by choice

ADR-022 removed `htop` from the default because `btop` shows the same process view and
more. That still holds: the default keeps btop alone, and the test that refutes htop
in the default Brewfile is unchanged. ADR-022 governs only the default, so htop is
allowed in an opt-in profile, as `iterm2` sits beside `ghostty`. No capability is
claimed for htop that btop lacks. The case is familiarity: htop is the process viewer
on every Linux host this workstation reaches over ssh, so its keys work the same on
both ends.

### Midnight Commander

A two-pane terminal file manager, with a built-in sftp and shell link to remote hosts.
Nothing declared covers that job. `eza`, `fd` and `zoxide` list, find and navigate, and
`trash` deletes safely, but none of them copies or moves interactively between two
trees. It also installs `mcedit` and `mcdiff`. `neovim` stays the editor; nothing is
configured to use those two.

### Upstream rsync

`/usr/bin/rsync` on current macOS is **openrsync**, which reports protocol 29. Checked
on this machine, it rejects `--mkpath`, `--info=progress2` and `-X` (extended
attributes). Homebrew's rsync is 3.x and comes first on `PATH`. It replaces a weaker
system tool rather than duplicating a declared one.

That is the strongest by-default argument of the three, and it was still not enough
to raise the ceiling. A default install keeps openrsync. `script/sync-to-mac` already
treats rsync as optional and avoids `--mkpath` for that reason, so nothing in the
repository depends on this profile.

## ADR-054: Rosetta is optional, installed by one explicit command

**Status:** accepted. Refines ADR-012 and the Rosetta note in ADR-037; neither is weakened.

Rosetta used to have no home in the repository. The only instruction was a line in a
runbook and in `script/container-substrate`'s error message, so it was installed by
hand and nothing verified the result. It is now optional, installed by
`./script/install-rosetta` (also `just rosetta`).

The rule that matters is still AGENTS.md's: no **automatic** Rosetta installation.
Optional and automatic are different things, and these four properties keep them
apart. `tests/rosetta.sh` asserts each one:

- **Nothing calls it.** `bootstrap`, `script/setup`, `script/test-install` and every
  chezmoi hook must not even mention it. There is no profile flag and no chezmoi data
  key, because either would turn an operator's act into an apply side effect.
- **No `--agree-to-license`.** That flag exists only to make the install unattended.
  `softwareupdate` shows Apple's licence and the operator accepts it. `ASSUME_YES` does
  not apply, because the question is Apple's, not the repository's.
- **A terminal is required.** Without one the licence prompt would wait on input
  nobody can give, the hang `confirm` in `script/lib/common.sh` was written to prevent.
- **The result is verified.** Success means an x86_64 binary runs (`arch -x86_64
  /usr/bin/true`), not that `softwareupdate` exited 0. That check, `rosetta_available`,
  moved from `script/container-substrate` into `script/lib/common.sh`, so the installer
  and the substrate guard cannot define "installed" differently.

The substrate's refusal message now names this command instead of the raw
`softwareupdate` invocation. `--check` reports presence without installing anything.

`script/hardening-check` still asks for a review whenever Rosetta is running. Making it
easy to install does not make it free: it lets x86_64 code run on the host, which is
the attack surface ADR-036 keeps out by refusing any `/usr/local` fallback.

## ADR-055: Xcode and Apple's Developer app stay manual

**Status:** accepted.

Both are on this machine, installed by hand from the App Store, and the same drift
audit as ADR-053 found them. Unlike ADR-053's packages, they are **not** declared.
Installing them stays a deliberate manual step.

- **The repository needs only the Command Line Tools.** `require_developer_tools`
  asks `xcode-select -p`, which either one satisfies, and nothing here builds against
  an Xcode SDK. Full Xcode is for macOS and iOS application work, which is a project
  decision and not a workstation baseline.
- **Declaring them needs `mas`, and `mas` needs an App Store session.** It cannot sign
  in on its own, so an unattended bootstrap would either stall or skip silently, and
  the repository would gain a third package channel to install, pin and report on, for
  two applications.
- **Xcode is a heavy dependency to install implicitly.** It is a multi-gigabyte
  download, it has a licence of its own (`sudo xcodebuild -license`), and on first
  launch it adds components and simulators.

### What installing Xcode changes

On this machine `xcode-select -p` reports `/Applications/Xcode.app/Contents/Developer`,
not `/Library/Developer/CommandLineTools`. `git`, `clang` and the `python3` stub in
`/usr/bin` therefore run from Xcode, and they refuse to run until Xcode's licence is
accepted. If Xcode is ever removed, switch back first, or every `/usr/bin` developer
tool fails:

```bash
sudo xcode-select --switch /Library/Developer/CommandLineTools
```

Apple's Developer app holds documentation and WWDC sessions and installs no toolchain.
It is recorded here only so a future audit knows to expect it.

`brew bundle cleanup` cannot see App Store applications at all, so neither app shows up
in package reconciliation. The audit in `docs/OPERATIONS.md` that does see them lists
both as expected manual installs.

## ADR-056: Parity with setup-dev-linux-wsl: Java 25, git shortcuts, proxy helpers

**Status:** accepted. Amends ADR-042.

The operator uses this repository and `setup-dev-linux-wsl` side by side and decided on
2026-11-26 that three behaviours should not differ between them.

**Java 25 is the default JDK.** `mise` takes the first `java` entry as the default, so
`chezmoi/dot_config/mise/config.toml.tmpl` now reads
`["temurin-25", "temurin-21", "temurin-17"]`. ADR-042 had put 21 first and appended 25 so no
project moved major version unasked; that caution is withdrawn deliberately, and a project
that needs 21 or 17 pins it with `mise use java@temurin-21`. `tests/placement-policy.sh`
asserts the order.

**Git shortcuts under oh-my-zsh's names.** 21 aliases live in
`chezmoi/dot_config/zsh/git-aliases.zsh`, sourced by `~/.zshrc`, and as `abbr -a` entries in
`config.fish.tmpl`. They are separate files rather than inline in `dot_zshrc.tmpl` so a
test can source them without rendering the template. fish uses abbreviations so history and
completion see the real command. oh-my-zsh itself is not installed.

**`proxyon` / `proxyoff`.** `proxy.zsh`, `functions/proxy{on,off}.fish` and
`~/.local/bin/proxy-settings` are ported unchanged in behaviour. The private settings file is
`~/.config/proxy/proxy.local.json` (or `$PROXY_SETTINGS`), the same path and format as on
Linux, and is never tracked. `proxy-settings` validates it (regular file, owner, mode,
size, exactly four string keys, URL schemes) and prints NUL-separated values that the
functions never evaluate; the first `proxyon` snapshots prior state for `proxyoff`. It
reads `jq`, already in `core`, and handles both GNU and BSD `stat`.

`tests/shell-helpers.sh` covers the reader's refusals, the zsh and fish round trips and
that the zsh and fish git sets are identical. fish is therefore needed by the test; CI
installs it, and `REQUIRE_LINTERS=1` makes its absence a failure.

**Amendment, 2026-11-29: the proxy helpers are removed from the Mac.** Reviewing the first
`chezmoi diff` that would have installed them, the operator declined `proxyon` /
`proxyoff` on this machine. `proxy.zsh`, `functions/proxy{on,off}.fish` and
`executable_proxy-settings` are deleted, `~/.zshrc` sources only `git-aliases.zsh`, and
`tests/shell-helpers.sh` keeps the git-set comparison and fails if any of the four files
returns. fish is no longer needed by the test, so CI stops installing it. The helpers stay
in setup-dev-linux-wsl; Java 25 and the git shortcuts are unchanged.

## ADR-057: The terminal palette is Solarized Light on every machine

**Status:** accepted. Supersedes the Catppuccin palette choice recorded earlier.

The operator decided on 2026-11-27 that the terminal is Solarized Light on every machine,
this one and the Windows and WSL setups alike. The theme is fixed. It does not follow the OS
appearance, so the earlier Ghostty `dark:`/`light:` pair is gone.

- Ghostty: `theme = iTerm2 Solarized Light`, the name `ghostty +list-themes` prints.
  `ghostty +validate-config` is the check, since a bad name stops Ghostty starting.
- bat: `--theme="Solarized (light)"`, built in; no theme file or cache build.
- delta and nvim detect the light background themselves; nothing is configured for them.
- `bold-is-bright` stays at Ghostty's default, false. Solarized's bright slots are base
  tones and brightWhite matches the background, so brightening bold text would hide it.

Earlier ADR text that mentions Catppuccin is history and is left as written.

## ADR-058: Two macOS defaults are no longer declared

**Status:** accepted.

On 2026-11-29, reviewing the first `chezmoi diff` after the repository moved, the operator
declined the two settings `script/macos-defaults` would have written on this Mac:

- `/Library/Preferences/com.apple.SoftwareUpdate AutomaticCheckEnabled`. It was unset, and
  unset is macOS's default, which checks for updates automatically (Apple's device
  management reference gives the default as true). Writing it explicitly needed sudo and
  changed nothing in practice. It is no longer declared. `script/hardening-check` treats
  unset as the default and passes it, and still fails an explicit 0. The three other
  SoftwareUpdate keys (automatic download, critical and configuration-data installs) stay
  declared and checked.
- `com.apple.Safari ShowFullURLInSmartSearchField`. A display preference, not a protection,
  so it is the operator's to choose. It is no longer declared.

## ADR-059: Atlassian by URL; mcp-remote removed

**Status:** accepted. Amends the catalogue that ADR-029 governs. ADR-029 does not name the
Atlassian command, so no text of it is superseded; only the fifth catalogue entry changes.

The catalogue reached Jira and Confluence through
`npx -y mcp-remote@0.17.2 https://mcp.atlassian.com/v1/sse`. On 2026-11-30 it became
`{ "serverUrl": "https://mcp.atlassian.com/v2/mcp" }`, and `mcp-remote` is no longer in
`mcp/managed-settings.json`.

**Why.** `mcp-remote` changed maintainer in 2026-08: the repository moved from
`geelen/mcp-remote` to `punkpeye/mcp-remote`. A review of 0.17.2 on 2026-11-30 found no
malicious code and no telemetry. It found one Medium weakness: the proactive token refresh
(`doRefreshTokens` in `src/lib/node-oauth-client-provider.ts`) sends the refresh token to
whichever authorization server the resource currently advertises, without checking it
against the issuer the token came from. It also found two Lows: the config directory is
created 0755, and the OAuth callback does not check Host or the state value (PKCE prevents
code theft). The package keeps the Atlassian OAuth tokens in plaintext under `~/.mcp-auth`.
Claude Code now does remote MCP with OAuth itself, and Atlassian's own setup guidance
configures clients directly, so the proxy only added a third party to the token path.

**Verified on 2026-11-30.**

- `POST https://mcp.atlassian.com/v2/mcp` (MCP `initialize`, no credentials) answers `401`
  with `www-authenticate: Bearer resource_metadata=".../.well-known/oauth-protected-resource/v2/mcp"`.
- The protected-resource metadata names `resource` `https://mcp.atlassian.com/v2/mcp` and
  exactly one authorization server, on `auth.atlassian.com`.
- That server offers dynamic client registration, PKCE `S256` and refresh tokens.
- Claude Code 2.1.326 added the URL as an `http` server, signed in with
  `claude mcp login atlassian` and reported Connected.
- Claude Code's managed policy matches an exact `serverUrl` on that host, port 443
  (code.claude.com/docs/en/managed-mcp). The managed policy file itself was not exercised.

The v1 SSE endpoint is the old one. Atlassian moves remaining v1 usage onto the v2 tools on
2027-03-01, so the move needed to happen before then in any case.

**Approaches.**

- **A. Allow Atlassian's exact URL; the client connects and signs in itself (chosen).** The
  package, its token store and the refresh weakness are gone. An exact HTTPS URL is as
  specific as the exact command it replaces. Cost: one sign-in, and `./script/update-report`
  has no version to report for the entry.
- **B. Keep `mcp-remote` 0.17.2 and harden around it.** Make `~/.mcp-auth` 0700 and report
  the refresh issue upstream. Rejected: a third party stays in the token path, on the old
  endpoint.
- **C. Provide the server to every session through `managedMcpServers`.** Rejected: the
  catalogue says what may run and the operator adds what they use. This can be revisited on
  its own.

**The wildcard rule.** `tests/mcp-policy.sh` now rejects `*` anywhere in a non-loopback
`serverUrl`, with a message containing "wildcard". The loopback wildcard-port rule is
unchanged. Two single-entry negative fixtures prove it. A URL entry is also reported by
`./script/update-report` as `not checked: https://mcp.atlassian.com/v2/mcp (remote URL, no
version pin)`, with no network request, so it does not look as if it was checked.

**Acceptance (operator).** On a machine where the managed policy is installed, run
`claude mcp get atlassian` and confirm Connected. If Claude Code refuses the URL entry,
revert that one line to the `mcp-remote` command. The repository deletes nothing in the
operator's home: the old server entry and `~/.mcp-auth` are removed by the steps in
`docs/OPERATIONS.md`.

## ADR-060: The mcp command, a named catalogue, machine-local servers and suspend

**Status:** accepted. Extends ADR-029 and ADR-059. Their rules are unchanged: every package
spec carries an explicit version, entries match by `serverCommand` or `serverUrl` and never by
`serverName`, and no wildcard is allowed in a non-loopback URL. The final review tightened two
of them: a URL may carry no `*` at all, loopback included, and no userinfo (`@` before the
host); its scheme is literally `http` or `https`. A resolver's `--package`, `-p` or `--from`
value is a package spec and must be pinned too, and before the package spec a resolver
command allows only `-y`, `--yes`, `-q`, `--quiet` and those pinned flags: `--with`, `--registry`
and similar flags let a pinned spec run unpinned code or fetch from another registry, so any
other flag is refused. `tests/mcp-policy.sh` imports these rules from
`script/lib/mcp_catalogue.py`, so the policy check and the catalogue check are one
implementation.

**Why.** With the managed policy installed on the Mac (2026-12-02), a new Claude Code
session loaded only Atlassian and printed "claude.ai MCP servers blocked by enterprise
policy". The operator uses more than six servers. Three needs followed: allow the public
servers and claude.ai connectors in use, each by the narrowest entry that works; allow
project servers that name private hosts or machine paths without those values entering a
tracked file; and set the policy aside briefly and put it back without a hand-typed
`sudo mv`. The operator also expects to handle MCP servers often, so one command owns it.

**Approaches.**

- **A. A named catalogue for public entries, an untracked per-machine file installed as a
  `managed-settings.d` drop-in for local ones, and `suspend`/`resume` (chosen).** Claude Code
  merges `managed-settings.json` and `managed-settings.d/*.json` as one managed source and
  combines their lists (managed-settings docs, read 2026-12-02), so the drop-in widens the
  allowlist on one machine without touching the reviewed catalogue.
- **B. Everything in the catalogue.** Rejected: private hosts and absolute paths in a tracked
  file break a standing rule, and every machine would allow every project's servers.
- **C. Drop `allowManagedMcpServersOnly` and let user settings add entries.** Rejected: any
  config file could then widen the allowlist, which is what the policy exists to prevent.

**The catalogue.** `mcp/catalogue.json` is the source of truth: 19 entries, each
`{ name, source, command }` or `{ name, source, url }`. `mcp/managed-settings.json` is its
render, still committed, and `tests/mcp-policy.sh` and `tests/mcp.sh` fail when the two
differ. The render is byte for byte what setup-dev-linux-wsl's `script/agent-policy`
produces, and the catalogue is meant to stay identical in setup-dev-win and
setup-dev-linux-wsl. `source` says who brings the server:

- `user`: the operator registers it, and `script/mcp install` can.
- `plugin`: a Claude Code plugin brings it, and its pin follows the plugin.
- `connector`: claude.ai brings it. It has a URL, is never installed or repinned, and
  the policy had no entry for any of them, which is what hid them all.
- `project`: a project's `.mcp.json` brings it. This fourth value was not in the spec, which
  listed context7's hosted URL as a catalogue entry without a source for it. `install` and
  `repin` skip it as they skip `plugin`.

Thirteen entries were added to the six that existed, from what the operator's sessions
actually load. The connector URLs were read with `claude mcp list` with the policy set
aside. Not allowed, by decision: Canva, which stays blocked, and CodeRabbit, whose plugin
was uninstalled at the operator's request. The GitHub plugin is allowed but fails to
connect until `GITHUB_PERSONAL_ACCESS_TOKEN` is set, a separate operator step.

**Machine-local servers.** `~/.config/setup-dev-mac/mcp-local.json` (override
`MCP_LOCAL_FILE`) is a JSON array in the catalogue's shape; `source` may be omitted and means
`user`. The catalogue's rules apply, and a name must not equal a catalogue name. Absolute
paths and private hosts are allowed, which is the file's purpose. `http` is allowed only on
loopback with an explicit numeric port. `policy apply` renders it to
`managed-settings.d/50-local.json` beside the managed file. An invalid file fails closed:
nothing is written and the command names the entry. No local file means no drop-in, and a
stale drop-in is removed. The file is untracked, so no private value reaches the repository.

The drop-in widens the allowlist as root, so the file is treated as policy input. It must be
owned by the operator and not writable by group or others. It is validated and rendered from
one read. `apply` and `resume` print the entries it allows, and a diff against the installed
drop-in (on resume, against the suspended copy), before the sudo prompt. The render is staged
as a root-owned `50-local.json.new`, re-read, and renamed into place only when it hashes to
what was shown and is exactly `{"allowedMcpServers": [...]}`; otherwise it is removed and
nothing is installed. `policy verify` fails on any other `*.json` in `managed-settings.d`,
which could widen the allowlist or turn `allowManagedMcpServersOnly` off.

**Suspend and resume.** `script/mcp policy suspend` asks for confirmation, then moves the
managed file and any drop-in into `suspended/` with a UTC stamp. Claude Code then loads any
MCP server. `resume` installs the declared render and the local file, not the moved copies,
so an edit to a moved copy is not carried back. The local file, however, is reinstalled as it
stands: anything running as the operator could have edited it while the policy was off. That
is why `resume` shows its entries and their diff against the suspended drop-in before the sudo
prompt, and why the file must be the operator's alone. `policy apply` also clears a suspension.
While suspended, `policy verify` exits 1
with "Claude Code MCP policy SUSPENDED since <time>; run script/mcp policy resume", so
`script/hardening-check` shows it. There is no automatic resume timer: the policy stays off
until the operator puts it back.

**The command.** `script/mcp list | install | versions | repin | policy`. `script/mcp-policy`
is gone and no wrapper is kept; the `just mcp-policy` and `just mcp-verify` recipes now call
`script/mcp policy`. `install` refuses an entry the installed policy does not allow and
names `policy apply`; `install --all` covers the local file's user entries as well as the
catalogue's. `repin` rewrites only the version of a pin, re-renders, runs
`tests/mcp-policy.sh`, rolls back on failure, never commits, and prints the same change
for the other two repositories.

**context7 has two URLs.** Whether the policy's URL match includes the query string is not
documented, so both `https://mcp.context7.com/mcp` and
`https://mcp.context7.com/mcp?client=claude-code-plugin` are listed. Both are in use (acceptance, 2026-12-03): the context7 plugin connects with the
query-string URL and a project's `.mcp.json` names the hosted one, so both stay.

**Acceptance (operator).** Four checks on each machine: a new session lists every allowed
server and connector while Canva stays blocked; a local-file server loads and stops loading
once the file is removed and the policy re-applied; suspend fails verify and loads the
connectors, resume passes it again; and `claude mcp add --transport http probe
https://example.com/mcp` is still refused. They are open items in `TASKS.md`.

## ADR-061: The MCP allowlist is a soft one; projects allow their own servers

**Status:** accepted, 2026-12-11, at the operator's explicit request. Reverses approach C of
ADR-060 and the "cannot be widened from a config file" property of ADR-029. The entry rules
of both are unchanged for the catalogue and the machine-local file.

**Why.** A project server such as blindfold is started by an absolute command with the
project's own path as an argument. Under ADR-060 each one needed an entry in the
machine-local file and a `sudo` apply, on every machine, for every project. The operator
wants a project to declare its own servers in its own settings.

**Decision.** `mcp/managed-settings.json` renders `"allowManagedMcpServersOnly": false`.
Anthropic calls this the soft allowlist: "Allowlist entries from every settings scope
combine", and with the flag off "users can broaden your allowlist from any settings file"
(`code.claude.com/docs/en/managed-mcp.md`, read 2026-12-11). A project adds an
`allowedMcpServers` entry to `.claude/settings.json` or `.claude/settings.local.json`.
The value is written out, not omitted, and `tests/mcp-policy.sh` fails on `true` and on a
missing key, so the render states the decision.

**What is given up.** The allowlist is no longer a boundary. Any settings file Claude Code
reads can add an entry, including the `.claude/settings.json` of a cloned repository, which
can therefore allow whatever its own `.mcp.json` defines. ADR-060 rejected this for that
reason and the reason still holds; the operator accepts it. Nothing here validates a
project's entry, so the pinning rule (ADR-006) binds only the catalogue and the local file.

**What is kept.**

- The catalogue is still the reviewed baseline, and a server that no entry anywhere matches
  still does not load: `claude mcp add` of an unlisted server is still refused.
- `serverName` is still rejected in the catalogue and the local file. It would also do
  nothing in a project: the managed list has `serverCommand` and `serverUrl` entries, and
  the same page says a name match counts for a stdio server "only when the allowlist
  contains no `serverCommand` entries", and likewise for remote servers and `serverUrl`.
  So a project entry has to name the exact command or URL.
- A `deniedMcpServers` entry in managed or user settings blocks a server whatever allows it.
- The machine-local file and its drop-in remain, for a server wanted in every project on
  one machine. `policy verify` still fails on any other drop-in.

**Not verified.** That project-scope entries merge as the page says has been read, not
observed; the acceptance check is in `TASKS.md`. setup-dev-linux-wsl (its ADR-028) and
setup-dev-win (its ADR-035) made the same change on the same day, so the three renders still
agree. The Windows change was written on the Mac, where its Pester gate cannot run.

## ADR-062: Tilt is the Kubernetes inner loop; the default ceiling rises to 75

**Status:** accepted, 2026-12-16, at the operator's request. Amends ADR-013's ceiling a
third time, after ADR-037 (55) and ADR-038 (70).

**Why.** The `kubernetes` profile could create a cluster (k3d, kind), inspect it (k9s,
stern) and render and ship manifests (helm, kustomize, helmfile, argocd). It could not
close the loop that runs dozens of times an hour: edit, rebuild the image, redeploy, read
the logs. Without a tool for that, each project writes its own shell loop around
`docker build`, `k3d image import` and `kubectl rollout restart`.

**Decision.** `brew "tilt"` joins `profiles/kubernetes.Brewfile`. It comes from
homebrew/core, is Apache-2.0 and has no Homebrew dependencies. ADR-026 checks were run on
2026-12-16: 0.38.0 was released 2026-12-05, releases have come roughly monthly through
2026, and several humans have meaningful commit counts.

**Placement: host.** Tilt watches the project tree on the host filesystem, which the
placement matrix assigns to the host, and it drives `docker` and `kubectl` against the
local cluster. A containerised Tilt would need the Docker socket, the kubeconfig and a
read-write source mount. The security invariants refuse all three to a general-purpose
container. The Tiltfile and the cluster definition belong to the project. This repository
installs only the binary, the same line ADR-037 draws for `k3d.yaml`.

**Conflicts (ADR-022).** Nothing installed does this job. `docker compose watch` covers
Compose and stops there. Skaffold, DevSpace and Garden overlap Tilt and are not installed;
adding one of them later would be the drift ADR-022 forbids.

**Security posture, checked in source rather than assumed:**

- The web UI and every port-forward bind `localhost` by default (`defaultWebHost` in
  `internal/cli/flags.go`). `--host` and `TILT_HOST` widen this, and the runbook says not
  to use them.
- Tilt deploys only to contexts it recognises as dev clusters (`IsDevCluster` in the
  vendored `clusterid` package: `k3d-*`, `kind-*`, Colima, OrbStack, Rancher Desktop and
  others). Any other context fails with "Stop! … might be production" unless the
  Tiltfile calls `allow_k8s_contexts`. This repository adds no such call.
- Telemetry is pinned off with `TILT_DISABLE_ANALYTICS=1` in both shells. See the
  ADR-046 table.
- **A Tiltfile is code, and that is the trust boundary to keep in mind.** It is Starlark
  whose `local()` runs shell commands, and `load('ext://…')` fetches extension code from
  `github.com/tilt-dev/tilt-extensions` at run time, unpinned unless the project passes a
  `ref`. This is remote code execution that a project opts into, in the same category as a
  Makefile that curls a script. It is not something this repository runs: nothing here
  invokes `tilt up`. The runbook tells the operator to read a cloned project's Tiltfile
  first, and to pin extensions with `v1alpha1.extension_repo(..., ref=...)`.

**The ceiling.** The default selection was exactly 70, so this addition failed
`tests/render-brewfile.sh`, as intended. The operator chose 75 over 71. A ceiling of 71
would have kept the "next addition fails" property, at the cost of an ADR for every
single entry. At 75 there are four free slots, which is enough room that the brake does
not become paperwork. Each of those four still needs a purpose comment, a placement, a
conflict check and, where relevant, a telemetry entry; the cap limits how many there can
be and does not excuse any of those checks. The default is now 71 with zsh and 70 with
fish.

**Not verified.** No cluster ran when this was written, because the M1 Pro build machine
cannot nest a container runtime inside the test VM. That `tilt up` works against a k3d
cluster on the substrate, and that Tilt finds the shared registry by itself through the
`local-registry-hosting` ConfigMap, are tracked in `TASKS.md`.

## ADR-063: A second local inference application, for media, in its own opt-in profile

**Status:** accepted

ADR-025 permits one local inference runtime, LM Studio. This decision permits a second
application, Comfy Desktop (ComfyUI), in a new opt-in `local-media` profile. The default
selection is unchanged.

**Why.** The operator makes video and animation — text to video, video to video — for
business presentations, chess explanation videos and training material. That is
diffusion-model work on the GPU, which LM Studio does not do. The execution boundary is
the macOS host for the reason MLX is on the host: a Linux container on macOS has no
access to the Apple GPU, so containerising this would remove the capability it exists for.

**ADR-025's reasoning carries over.** That exclusion was never about local inference
being unwanted. It was about a model runtime becoming an always-present, self-updating
part of the baseline. An opt-in profile preserves that here exactly as it does there.

**A separate profile, not a second line in `local-llm`.** ComfyUI is not an LLM runtime,
and the two are selected independently: `tests/render-brewfile.sh` renders
`core,local-media` and refutes `lm-studio` in the result. The name avoids the bare `ai`
token that `tests/placement-policy.sh` refuses under ADR-004.

**What it shares with LM Studio:**

- It self-updates. The cask carries `auto_updates`, so new code arrives without
  `brew upgrade` and never appears in `./script/update-report`.
- Its server must remain on loopback. Upstream's `DEFAULT_SERVER_ARGS` in
  `src/constants.ts` of `Comfy-Org/desktop` is `listen: '127.0.0.1'`, `port: '8000'`.
  That is read from source, not observed on a running app; the observation is tracked
  in `TASKS.md`. The ComfyUI API is unauthenticated and can queue arbitrary workflows,
  so a non-loopback listen address would be a real exposure. Two things follow from the
  same source file, `src/main-process/comfyDesktopApp.ts`. The port is a starting point:
  `findAvailablePort` scans up to 1000 above it, and `script/ai-agent` already publishes
  OpenHands on `127.0.0.1:8000`, so the two collide and ComfyUI moves. And the listen
  address has two inputs besides the default: the `Comfy.Server.LaunchArgs` setting and
  a `COMFY_HOST` override whose origin was not traced. A non-loopback bind can therefore
  come from outside the settings screen.
- The weights are a trust surface. safetensors is data; pickle-backed `.ckpt`, `.pt`
  and `.bin` checkpoints execute code on load.

**What is worse than LM Studio, and is accepted knowingly:**

- Custom nodes are arbitrary Python fetched from GitHub and run with the user's
  privileges. Upstream's default server arguments include `enable-manager`, so the node
  manager is expected to be on; that too is read from source. Nothing in this
  repository reviews a node; the operator does, before installing it.
- The app bundles its own Python environment and PyTorch. `profiles/AGENTS.md` names
  PyTorch in its exclusion, and the placement test matches literal tokens, so it cannot
  see a bundled copy. This is the recorded exception. The repository creates and
  maintains no Python environment for it, so ADR-004's rule that there is no shared
  workstation AI environment built here still holds.

**Telemetry (ADR-046).** Upstream's README states that usage metrics are an opt-in
question at onboarding and can be turned off afterwards in settings; the source gates
them on the `Comfy-Desktop.SendStatistics` setting. The row is in ADR-046's opt-in
category and the clicks are in `docs/MANUAL-SECURITY.md` section 14. Not yet confirmed
against the installed application; tracked in `TASKS.md`.

**Licence.** Free: `Comfy-Org/desktop` is GPL-3.0, as is ComfyUI itself. Individual
model weights carry their own licences, several of which restrict commercial use. That
matters for business presentations and is the operator's check per model.

**Not chosen.** A source install managed by `comfy-cli`: pinned and scriptable, but it
is a PyTorch environment the operator maintains, and the operator asked for this to work
like LM Studio. `comfy-cli` and driving ComfyUI from Claude are postponed, not rejected;
they need their own placement decision. A container: loses the Apple GPU.

**Not verified.** The app was not installed when this was written. The bind address and
port on a running app, whether it adds anything to `PATH`, and which video models run
acceptably on Apple silicon are all unobserved. The last is a capacity question as well:
this is built on an M1 Pro with 32 GB and targets an M5 Max with 128 GB, and a video
model that fits one will not necessarily fit the other.
