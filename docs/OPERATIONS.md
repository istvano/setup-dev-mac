# Operations

This runbook covers installation, application, verification, hardening and
package reconciliation. Architecture belongs in `ARCHITECTURE.md`; durable
rationale belongs in `DECISIONS.md`; unfinished work belongs in `TASKS.md`.

## Before first installation

**On a brand-new Mac, follow [New machine](NEW-MACHINE.md) instead.** It is the ordered
runbook from a boxed machine to a working environment, including what to export from the old
Mac *before* wiping it. This section is for reviewing a change on a machine that is already
set up — step 2 in particular cannot run on a fresh Mac, because `./script/test` requires the
Xcode Command Line Tools and `REQUIRE_LINTERS=1` requires tools that the install itself
provides.

1. Read the selected Brewfile fragments and all `chezmoi/run_*` scripts.
2. Run the static validation suite, requiring every check. Without the `REQUIRE_*`
   variables, five checks skip when their tool is absent and the suite still reports
   success — three of them printing "OK" as they do it:

   ```bash
   REQUIRE_LINTERS=1 REQUIRE_CHEZMOI=1 ./script/test
   ```

3. Preview the default choices:

   ```bash
   ./bootstrap plan
   ```

4. Render the intended package state and review every entry:

   ```bash
   ./script/render-brewfile --output /tmp/workstation.Brewfile
   ```

5. On macOS, verify the current Homebrew formula and cask tokens.
6. Rehearse the install in the disposable macOS VM, so the first run on real
   hardware is not the first run at all:

   ```bash
   ./script/install-tart && ./script/vm build && ./script/vm seal
   ./script/test-install
   ```

   See [Testing a real install](TESTING.md) and ADR-036. Note what the VM cannot
   prove on the machine you are using: nested virtualization needs M3 or later, so
   a container runtime cannot start in the guest on the M1 Pro build machine,
   though it can on the M5 Max target. `script/test-install` reports which case
   applies.
7. Decide where the FileVault recovery key will be stored offline.
8. Confirm Apple account recovery and two hardware security keys.

## Install

The interactive path is:

```bash
./bootstrap install
```

An explicit installation using the free defaults is:

```bash
./bootstrap install \
  --profiles core,dev,security,productivity,backup,kubernetes \
  --shell zsh \
  --runtime colima \
  --password-manager bitwarden \
  --firewall lulu \
  --git-name "Your Name" \
  --git-email "you@example.com"
```

The bootstrap validates Apple Silicon macOS, establishes the documented trust
set, writes the reviewed choices to chezmoi data and applies the source state.
It applies the declared macOS defaults and enables the application firewall with
stealth mode; both are reversible and both can be declined with
`--no-macos-defaults` and `--no-hardening`. It does not enable FileVault, install
Rosetta (optional, via `./script/install-rosetta`; ADR-054), modify Touch ID PAM, enable network services or install a major macOS
upgrade — those stay opt-in because each is either irreversible or can reboot.

Add only the specialist profiles required by current work. For example:

```bash
./bootstrap plan \
  --profiles core,dev,security,productivity,cloud,cloud-aws,kubernetes
```

Provider profiles are separate so selecting one cloud does not install
credentials and control-plane clients for all three.

## First-install verification

Review the apply boundary and validate the resulting workstation:

```bash
chezmoi diff
./script/verify
./script/hardening-check
```

`docs/MANUAL-SECURITY.md` covers the work that stays manual, with the reason and
a verification step for each item.

Also verify manually:

- The container substrate is present: `./script/container-substrate --verify`
- BetterDisplay works with the intended monitors and has only required
  permissions.
- A representative Apple Silicon project can run `uv add mlx` and its
  workload.
- Full Disk Access, Accessibility, Screen Recording and Login Items contain
  only reviewed applications.
- Remote Login, Screen Sharing, Remote Management and other sharing services
  match the intended state.

Record reproducible first-run defects in `TASKS.md` or an architectural
decision when the resolution changes a durable boundary.

## Apply repository changes

Preview and apply the current checkout:

```bash
chezmoi diff
./script/setup
```

Pull a fast-forward update, review it and apply:

```bash
./script/update
```

Neither command should be used when the repository diff or security state is
ambiguous.

`./script/verify` reads the configured chezmoi profile and alternative choices,
renders that exact Brewfile and checks it with Homebrew Bundle before running
`chezmoi doctor`.

To change which packages are installed rather than to apply an existing checkout,
see "Adding a package" and "Package reconciliation" below.

### Migrating an older configuration

Configurations created before the current data keys existed need `shell`,
`gitSigningMethod`, `gitSigningKey`, `workGitDir` and `workGitEmail` added to
`data` in `~/.config/chezmoi/chezmoi.toml`. `shell` is `zsh` or `fish`; it has no
default on purpose, so a stale configuration fails loudly in `./script/verify`
rather than being checked against a shell fragment nobody selected. `gitSigningMethod` is one of `gpg`,
`ssh` or `none`; an empty `gitSigningKey` disables signing regardless, and an
empty `workGitEmail` disables the work identity split.

If the data predates removal of the empty `ai` profile, remove `ai` from
`data.profiles`, along with the obsolete `syncNativeAi` and `pythonVersion`
keys; MLX and Python versions are entirely project-owned.

## Container substrate

Colima is the default runtime (ADR-037), and this section is about *using* containers on the
host.

Two different substrates are easy to confuse. The **host** substrate is the one this section
creates. The **guest** substrate is what `script/test-install` exercises inside the test VM:
it defaults to `--runtime colima` and runs `container-substrate --verify` there, so it has
its own Colima. `script/vm` is the only piece that mentions neither Docker nor Colima.

They are independent, and both are VMs, so **shut the host substrate down before a
destructive VM run** — `colima stop`. Two live VMs on a 32 GB machine over-commit memory, and
`script/test-install` warns when they would. `docs/TESTING.md` verifies the host substrate as
a separate step precisely because it is a separate capability, not a prerequisite.

The layer beneath project containers and clusters is declared rather than rebuilt by
hand:

```bash
./script/container-substrate --dry-run   # exact commands, nothing changes
./script/container-substrate             # create or reconcile; idempotent
./script/container-substrate --status
./script/container-substrate --verify    # non-zero when missing or drifted
```

It owns four things: the Colima VM, one Docker network on a pinned subnet, a shared
image registry and a persistent BuildKit builder. Nothing else — services with data
stay in the project that owns them, which is the boundary ADR-010 draws and ADR-037
refines.

**Nothing is started by `chezmoi apply`.** The VM commits several GiB of standing memory and
takes minutes to create, so hook 25 reports its state and names this command instead.

**Sizing is derived from the machine, not configured.** `detect_memory_gb` takes 45% of
`hw.memsize` (floor 4 GiB) and `detect_cpus` takes `hw.ncpu` minus two (floor 2), so the
32 GB build machine yields 14 GiB / 8 CPUs and a 128 GB machine yields 57 GiB / 14 without
anyone editing anything. `SUBSTRATE_VM_MEMORY_GB` and `SUBSTRATE_VM_CPUS` remain as
overrides for a machine that needs a deliberate number — they are no longer the mechanism.

**Stop it when you are not using it.** The VM never gives memory back to macOS, so its
allocation stays committed until `colima stop`. Measured on the build machine: running it
alongside a test guest put 22 GiB of 32 GB in use and 5 GB into swap. The network,
registry and build cache all survive a stop/start, so stopping costs only the ~10
second restart.

**The disk defaults to 300 GiB** and is sparse, so it reserves capacity rather than
consuming it. Raising it is the safe direction — a profile already at Colima's 100 GiB
default grows in place on the next start, losing nothing. Declaring *less* than a
profile already has is the dangerous one, and the script says so rather than acting.

Sizing is compared against `colima list --json`, not assumed. An existing profile
keeps what it was created with: CPU and memory apply on the next start, but a disk
can only grow, so shrinking one means `colima delete` — which destroys every image,
volume and cluster in it.

Every published port binds `127.0.0.1`. A Docker port mapping without a host part
binds `0.0.0.0`, so `--port 5000` would put an unauthenticated image registry on
every network this laptop joins. Give cluster ports the same treatment in a project's
`k3d.yaml`: `127.0.0.1:8080:80`, not `8080:80`.

Clusters are project-owned. Keep a `k3d.yaml` in the project repository and point it
at the substrate:

```yaml
network: k3d-lan
registries:
  use:
    - k3d-shared-registry:5000
```

Pin the k3s image to the production minor version, and set non-default
`--cluster-cidr` and `--service-cidr` before creation — every k3s cluster otherwise
defaults to the same ranges, two clusters on one bridge then share an address space,
and CIDRs cannot be changed on a running cluster. Check for VPN collisions first with
`netstat -rn -f inet | grep '^10\.'`.

With ServiceLB kept, exactly one service per cluster can own ports 80 and 443. That
service is Traefik, and workloads are reached through Ingress — which is how
production works, so it is parity rather than a limitation. A second `LoadBalancer`
asking for port 80 stays `<pending>` by design.

### amd64 images and Rosetta

`--vz-rosetta` is enabled by default. Without it, an amd64-only image runs under QEMU
user-mode emulation inside the guest, which is several times slower than Rosetta's
translation — and this workstation runs amd64 scanner and CI-equivalent images
routinely, so the flag is the largest performance difference the substrate can make.

Rosetta itself is **optional and not installed automatically**. `AGENTS.md` forbids
an automatic install. If it is absent, `./script/container-substrate` refuses to build
rather than quietly dropping the flag and leaving every amd64 image slow for an
unremembered reason. Install it yourself, once (ADR-054):

```bash
./script/install-rosetta --check        # is it installed? exit 1 when not
./script/install-rosetta                # shows Apple's licence; you accept it
```

`just rosetta` is the same command. The script needs a terminal, never accepts the
licence for you, and confirms that an x86_64 binary actually runs before it reports
success. Nothing in bootstrap or chezmoi calls it.

To build without amd64 translation instead, opt out explicitly:

```bash
SUBSTRATE_VM_ROSETTA=false ./script/container-substrate
```

Prefer a native arm64 image where one exists. Rosetta narrows the gap; it does not
close it, and an `arm64` tag beats a translated `amd64` one every time.

### File I/O: named volumes, not bind mounts

This is the setting that matters most for throughput, and no Colima flag can fix it.

`virtiofs` is the fastest host mount available and it is what the substrate uses, but a
bind mount still crosses the host/guest boundary on every file operation. A dependency
tree or a build cache does thousands of small reads, and that is exactly the workload
the boundary punishes. A **named volume lives inside the VM's disk** and never crosses
it.

The rule: source code on a bind mount, so your editor sees it. Everything the container
generates in a named volume.

```yaml
# compose.yaml — a project service, owned by the project (ADR-010)
services:
  api:
    image: node:26-alpine
    working_dir: /app
    volumes:
      # Source: bind-mounted, because you edit it on the host.
      # Keep it under ~/workspace — that is the only path the substrate mounts.
      - ~/workspace/myproject:/app
      # Build output and dependencies: named volumes, INSIDE the VM.
      # Each one also shadows the bind mount at that path, so the host directory
      # is not written to and a Linux node_modules cannot collide with a macOS one.
      - api_node_modules:/app/node_modules
      - api_build_cache:/app/.next
    ports:
      # Loopback, like every other published port here.
      - "127.0.0.1:3000:3000"

  db:
    image: postgres:18-alpine
    volumes:
      # Database files must never be on a bind mount: slow, and fsync semantics
      # across virtiofs are not what Postgres expects.
      - db_data:/var/lib/postgresql/data
    environment:
      POSTGRES_PASSWORD_FILE: /run/secrets/pg
    secrets:
      - pg

volumes:
  api_node_modules:
  api_build_cache:
  db_data:

secrets:
  pg:
    file: ./.secrets/pg          # git-ignored; never an inline password
```

Three things that example encodes:

- **A named volume mounted over a bind-mounted subdirectory wins.** That is what makes
  `- api_node_modules:/app/node_modules` work: the host directory stays untouched and
  the container gets a fast, Linux-native tree.
- **Stateful services belong to the project, not the substrate.** ADR-037 keeps
  `script/container-substrate` to the runtime VM, one network, an image cache and a
  build cache — nothing with data. A database in a project's `compose.yaml` is correct;
  the same database added to the substrate is the boundary ADR-010 refuses.
- **`~/workspace` is the only mounted path.** `SUBSTRATE_VM_MOUNT` defaults there
  deliberately, because every bind mount is a virtiofs path to traverse and mounting
  all of `$HOME` taxes every lookup in every container. A project outside it will not
  be visible to a container at all.

The persistent buildx builder the substrate creates (`docker buildx create --name dev`)
keeps layer cache across restarts, so a rebuild after `colima stop` does not start cold.

### Migrating from Rancher Desktop

Rancher remains selectable, but two runtimes competing for the Docker socket is a
correctness problem before it is a performance one. Switch deliberately:

```bash
# 1. Stop Rancher and stop it starting again.
#    Quit the app, then System Settings > General > Login Items.

# 2. Re-select the runtime and re-apply.
sed -i '' 's/^runtime = "rancher"/runtime = "colima"/' ~/.config/chezmoi/chezmoi.toml
./script/setup

# 3. Confirm no second docker client remains on PATH.
exec zsh
which -a docker kubectl        # nothing under ~/.rd/bin

# 4. Create the substrate.
./script/container-substrate
```

Step 3 matters. The shell configuration only adds `~/.rd/bin` to `PATH` when Rancher
is the selected runtime, so re-applying removes the entry — but the directory and its
`docker` binary survive on disk until Rancher is uninstalled. Leave the cask
installed if a GUI fallback is wanted; just never run both at once.

## Browser profiles

Selecting `productivity-extra` installs Chrome and Firefox Developer Edition.
Chezmoi then creates private `personal` and `work` data roots for both browsers
and installs the `browser-profile` command in `~/.local/bin`.

The provisioning gate must name every profile that declares a browser cask.
`tests/browser-profiles.sh` derives that set from `profiles/`, so moving a
browser to another profile fails the suite until the gate is updated.

List the available contexts:

```bash
browser-profile list
```

Launch a context:

```bash
browser-profile open chrome personal
browser-profile open chrome work
browser-profile open firefox personal
browser-profile open firefox work
```

Add another lowercase context when a workflow needs stronger separation:

```bash
browser-profile add cloud-admin
browser-profile add security-testing
```

The command accepts lowercase letters, numbers, dots, underscores and hyphens.
It never removes profiles or edits browser-owned registries.

Each Chrome context uses a distinct `--user-data-dir`. Firefox uses a distinct
profile path with `-no-remote` so contexts can run concurrently. Firefox
instances launched this way do not receive links opened by other applications;
open or paste those links in the intended context manually.

Treat browser sync as crossing the isolation boundary. Do not sign personal,
work, administration and security-testing contexts into the same sync account
unless that sharing is deliberate. Review extensions, downloads, password
storage, client certificates and proxy settings independently in every context.

## macOS defaults

`script/macos-defaults` declares every setting once and drives application and
read-back from the same table, because macOS silently ignores keys it no longer
honours. Always work through the modes in order:

```bash
./script/macos-defaults --dry-run   # exact commands, nothing changes
./script/macos-defaults --diff      # current versus declared
./script/macos-defaults apply       # lists sudo commands, then confirms
./script/macos-defaults --verify    # read back; non-zero on drift
```

Restrict to one area while iterating:

```bash
./script/macos-defaults --diff --section security
```

`apply` records the previous value of every declared key under
`~/.config/security-ai-workstation/` before its first write, so changes can be
reversed.

Keys reported by `--verify` as mismatched after a successful `apply` are keys
this macOS version ignores. Record them in `TASKS.md`: the set changes between
releases and cannot be predicted from the repository.

Settings in the Safari domain are protected by TCC. They are reported as
unreadable unless the terminal has Full Disk Access, and this is a warning
rather than a failure.

## VS Code extensions

`vscode/extensions.list` is the declared state; every entry carries an exact
version. Applied automatically on `chezmoi apply` when the `dev` profile is
selected, and by hand with:

```bash
./script/vscode-extensions --dry-run   # print the commands, change nothing
./script/vscode-extensions apply
./script/vscode-extensions --diff      # installed versus declared
./script/vscode-extensions --verify    # non-zero on drift
./script/check-extensions              # network: are the pins still latest?
```

### Turn off VS Code's own extension updates

Pinning is defeated by VS Code updating extensions behind it. Set this in
`~/Library/Application Support/Code/User/settings.json`:

```json
"extensions.autoUpdate": false
```

The repository does not write this for you — `settings.json` is a personal file
and merging into it would be a destructive edit. `--verify` warns when the setting
is not `false` and reports the drift regardless, so a machine that ignores this
advice is noisy rather than silently wrong.

### Only roots are declared

Extension packs install their own children. `ms-python.python` brings Pylance,
the debugger and the environments extension; `ms-toolsai.jupyter` brings four
more; `ms-vscode-remote.remote-ssh` brings two; `ms-azuretools.vscode-docker`
depends on Container Tools. Those children are not declared and not pinned.

`--diff` resolves pack membership from each installed extension's own
`package.json`, so it separates three cases:

```text
== Declared but not installed at the declared version ==
== Installed but not declared ==            # things added by hand
== Arriving as a pack or dependency child ==
```

Nothing is ever uninstalled. An extension in the second list is left alone;
removing it is a decision, the same treatment `./script/update-report` gives
Homebrew cleanup candidates.

### Updating a pinned version

An extension update is new third-party code inside the editor, so it is reviewed
rather than applied automatically:

```bash
./script/check-extensions       # reports pinned versus latest for each entry
# edit vscode/extensions.list
./script/test
./script/vscode-extensions apply
```

## Fonts

`core` installs JetBrainsMono Nerd Font because `dot_config/ghostty/config`
selects it by name. An unknown font name is not an error in Ghostty — it falls
back silently, and the only symptom is prompt and `eza --icons` glyphs turning
into replacement boxes, so `tests/placement-policy.sh` asserts that the configured
font-family and the `core` cask stay paired.

The opt-in `fonts` profile adds more from
[ryanoasis/nerd-fonts](https://github.com/ryanoasis/nerd-fonts):

```bash
./bootstrap plan --profiles core,dev,security,productivity,backup,kubernetes,fonts
```

To use an unpatched font and still get every Nerd Font glyph, name the real font
first and the symbols-only font second — Ghostty tries them in order:

```text
font-family = Your Preferred Font
font-family = Symbols Nerd Font Mono
```

That second line requires the `fonts` profile, so add it only once
`font-symbols-only-nerd-font` is installed.

Fonts install to `~/Library/Fonts` per user. Confirm what the terminal actually
resolved rather than what was requested:

```bash
ghostty +show-config | grep font
ghostty +list-fonts | grep -i nerd
```

## Git diff and merge tools

Two tools, deliberately, for two different jobs. `delta` is `core.pager`, so
`git diff`, `git log -p` and `git show` stay in the terminal — the common case.
VS Code is registered as `diff.tool` and `merge.tool`, which only `git difftool`
and `git mergetool` invoke:

```bash
git difftool HEAD~1             # side-by-side
git difftool --dir-diff HEAD~1  # the whole changeset in one window
git mergetool                   # three-way editor, per conflicted file
```

`mergetool.keepBackup` is false, so a resolved conflict leaves no `.orig` file,
and `prompt` is false on both so they do not ask before launching each file.

The block is emitted only when `code` is on PATH at apply time, and records its
absolute path: a GUI Git client does not inherit the shell PATH. Neither tool
works over a plain SSH session, where `code --wait` has nothing to open.

`merge.conflictstyle` is `zdiff3`, so conflict markers include the common
ancestor. That is what makes a three-way merge readable whichever tool opens it.

## Interactive shell

`--shell` selects zsh (default) or fish. The choice is a mutually exclusive
Brewfile fragment, so fish replaces the two zsh plugin formulae rather than
adding to them:

```bash
./bootstrap plan --shell fish
```

On an already-installed machine, edit `shell` in
`~/.config/chezmoi/chezmoi.toml` and run `./script/setup`. Chezmoi then installs
the other fragment, writes or removes `~/.config/fish`, and re-renders the
Ghostty configuration.

### Git shortcuts

Both shells carry the same shortcuts (ADR-056). The git shortcuts use oh-my-zsh's names
(`g`, `ga`, `gaa`, `gb`, `gc`, `gcmsg`, `gco`, `gcb`, `gsw`, `gd`, `gds`, `gf`, `gl`, `gp`,
`gpf`, `glog`, `grb`, `grbi`, `gst`, `gsta`, `gstp`): aliases in
`~/.config/zsh/git-aliases.zsh`, abbreviations in `config.fish`. Run `alias` (zsh) or
`abbr` (fish) to list them.

The `proxyon` / `proxyoff` helpers from setup-dev-linux-wsl are deliberately not on the Mac
(ADR-056 amendment).

### The login shell is not changed

Selecting fish configures Ghostty to run it (`command = <brew prefix>/bin/fish
--login`, resolved at apply time). The account login shell stays zsh,
deliberately:

- A fish configuration that fails to parse costs a terminal tab, not the ability
  to log in.
- `chsh` requires editing `/etc/shells` with sudo. Privileged, hard-to-reverse
  account changes stay manual here, like FileVault and the Touch ID PAM entry.
- Anything reading `$SHELL` — `git`, editors, `ssh <host> <command>` — keeps
  getting a shell that is always present on macOS.

`--login` is not cosmetic. fish applies `/etc/paths` and `/etc/paths.d` only when
it is a login shell, and those are how macOS installers put themselves on `PATH`.
Without it fish starts normally and quietly has a shorter `PATH` than zsh.

Every apply reports the current state and changes nothing:

```text
[INFO] Login shell is /bin/zsh; the selected interactive shell is fish.
```

To change it anyway, both steps are required, because `chsh` refuses a shell that
is not listed in `/etc/shells`:

```bash
echo "$(brew --prefix)/bin/fish" | sudo tee -a /etc/shells
chsh -s "$(brew --prefix)/bin/fish"
```

Reverse it with `chsh -s /bin/zsh`. Keep a second terminal open until a new
window has started successfully.

### Verifying the shell configuration

Upstream resolvers report effective values after parsing (ADR-030):

```bash
ghostty +show-config | grep -E 'shell-integration|^command'
dscl . -read "/Users/$USER" UserShell   # the login shell, not $SHELL
fish -n ~/.config/fish/config.fish      # parse without executing
fish -c 'echo $fish_key_bindings'       # must be fish_default_key_bindings
bind ctrl-w                             # backward-kill-path-component
starship explain                        # same prompt modules under either shell
```

`$SHELL` names the shell that happens to be running, so it cannot confirm either
the selection or the login shell.

## Commit signing

OpenPGP is the default method. Signing stays inactive until `gitSigningKey` is
set, so nothing changes until you supply a key.

Generate a key. Choose ed25519, set an expiry rather than "does not expire", and
use the same address as `user.email`:

```bash
gpg --full-generate-key
gpg --list-secret-keys --keyid-format=long
```

Take the long key ID from the `sec` line, after the algorithm and slash, then
record it in the chezmoi data and apply:

```bash
./bootstrap install --git-signing-key 0xYOURKEYID
# or, on an already-installed machine, edit gitSigningKey in
# ~/.config/chezmoi/chezmoi.toml and run ./script/setup
```

Publish the public key to the forge so signatures verify:

```bash
gpg --armor --export 0xYOURKEYID | gh gpg-key add --title "$(scutil --get ComputerName)" -
```

Or copy it to the clipboard and paste it into the forge's web UI instead:

```bash
gpg --armor --export 0xYOURKEYID | pbcopy
```

Verify end to end. The commit must report a good signature, not merely succeed:

```bash
git commit --allow-empty -m 'signing check'
git log --show-signature -1
```

`gpg-agent` prompts through `pinentry-mac` and can store the passphrase in the
Keychain. The cache is 30 minutes idle and 8 hours maximum, so an unattended
unlocked machine cannot sign indefinitely. If a commit fails with
`Inappropriate ioctl for device`, `GPG_TTY` is unset; `~/.zshrc` exports it, so
open a new shell.

Back up the secret key and a revocation certificate offline, alongside the
FileVault recovery key. Losing the secret key means every future commit needs a
new identity; losing the revocation certificate means a compromised key cannot
be retired.

To use a key held by 1Password, Secretive or a YubiKey resident key instead, set
`gitSigningMethod = "ssh"` and put the SSH public key in `gitSigningKey`. The
`allowedSignersFile` is generated only for that method.

## Lab virtual machines

The `lab` profile provides the isolated Linux VM that `docs/ARCHITECTURE.md`
names as an execution domain. Anything hostile, kernel-sensitive or
architecture-specific belongs here rather than on the host or in a container:
exploit development, malware analysis, untrusted binaries, ptrace and GDB work.

Lima handles the common case — scriptable, disposable, declared in YAML:

```bash
limactl start --name=lab template://ubuntu-lts
limactl shell lab
limactl stop lab && limactl delete lab      # disposable by design
```

Reach for UTM when Lima cannot help: a GUI is needed, a non-Linux guest is
involved, or the work is **x86-specific**. Lima runs arm64 guests under
Virtualization.framework, so x86_64 emulation is UTM's job, and it is slow
enough that it should be a deliberate choice rather than a default.

Provision with Ansible over SSH rather than by hand, so a compromised or broken
lab VM can be destroyed and rebuilt instead of repaired:

```bash
ansible -i lab, -m ping all
ansible-playbook -i lab, lab.yml
```

Two rules make the boundary real rather than nominal:

- Do not mount the home directory, SSH directory or credential stores into a lab
  VM. Share a single scratch directory if something must cross.
- Snapshot before running anything untrusted, and revert afterwards. A VM you
  keep patching is no longer isolated from what it has run.

## SSH hosts

`conn` (in `~/.local/bin`, managed by chezmoi) is an fzf picker over the `Host` aliases
in `~/.ssh/config.d`. That directory is included by the managed `~/.ssh/config` and is
deliberately unmanaged, so private hostnames stay out of the repository.

```bash
conn                 # pick a host, then ssh to it
conn sftp            # same picker, sftp instead
conn web             # connect straight away when exactly one alias matches "web"
conn -n scp          # print the scp command rather than running it
```

In the picker, Enter uses the chosen mode, Ctrl-F switches to sftp and Ctrl-S to scp.
scp prompts for both sides, with the remote side already filled in. Each row is
resolved through `ssh -G`, so it shows the user, host and port ssh will actually use.

It is a zsh script on purpose: the prefilled scp prompts use `vared`, which bash 3.2
lacks. `/bin/zsh` ships with macOS, so it works under either interactive shell.
`tests/shell-syntax.sh` checks it with `zsh -n`, because shellcheck cannot parse zsh.

## OpenVPN

`productivity-extra` installs the OpenVPN 2.x command line (ADR-049). There is no
menu-bar application and nothing runs until you start it.

Profiles are not part of this repository. Keep them in one directory outside it,
readable only by you:

```bash
install -d -m 700 ~/.config/openvpn
install -m 600 /path/to/work.ovpn ~/.config/openvpn/work.ovpn
```

A profile carried over from Linux needs one edit before it works. Remove any `up`,
`down` and `plugin` lines that point at Linux paths — `update-resolv-conf`,
`update-systemd-resolved`, `openvpn-plugin-down-root.so` under `/usr/lib` — and the
`script-security 2` line that existed only to permit them. OpenVPN 2.7 applies
server-pushed DNS on macOS through its own bundled script, and it SKIPS that script
whenever the profile names an `up` script of its own, so a leftover line both fails
and disables the thing that would have worked.

Check for a route collision before the first connection. The container substrate
owns `172.30.0.0/16`, and a VPN that pushes an overlapping route takes the cluster
network with it:

```bash
netstat -rn -f inet | grep -E '^(10|172|192\.168)\.'
```

Connect in a terminal you keep open, and disconnect with Ctrl-C so the DNS settings
are restored:

```bash
sudo openvpn --config ~/.config/openvpn/work.ovpn
```

Then, from a second terminal, confirm what the tunnel changed rather than assuming:

```bash
netstat -rn -f inet | grep utun     # the pushed routes
scutil --dns | grep -A4 'resolver'  # the pushed resolvers, if the server sends any
```

Three things this does not do, each a consequence of having no resident helper:

- It does not store credentials. Type them at the prompt.
- It does not reconnect after sleep or a network change. When the tunnel drops,
  traffic leaves by the ordinary route and nothing here blocks it.
- It does not start at boot. The formula ships a launchd service and
  `brew services start openvpn` is deliberately not a step: AGENTS.md forbids
  automatic network-service enablement.

LuLu will ask about `openvpn` on the first connection. Allow it for the server's
address and port rather than for any destination.

## RDP

`productivity-extra` installs FreeRDP (ADR-050). Use `sdl-freerdp`; the `xfreerdp`
binary beside it needs an X server this repository does not install.

```bash
sdl-freerdp /v:host.example.com /u:username /dynamic-resolution +clipboard
```

Leave `/p:` off and type the password at the prompt. A password on the command line
is readable by any process that can list processes, and it lands in shell history.

The first connection to a host shows its certificate and asks whether to trust it.
Check the fingerprint against the server before accepting; the answer is remembered
under `~/.config/freerdp/`. Do not reach for `/cert:ignore` to make the question go
away — it turns off the only check that the machine answering is the one you meant.

For a host on the VPN, connect the tunnel first (see "OpenVPN" above). For a host
reachable only through a bastion, forward the port over SSH and point the client at
loopback:

```bash
ssh -N -L 127.0.0.1:13389:windows-host:3389 bastion
sdl-freerdp /v:127.0.0.1:13389 /u:username
```

The bottle also contains `sfreerdp-server` and `freerdp-proxy`. Neither is used here
and neither should be started on a laptop that joins untrusted networks.

## Intercepting proxies

`security-extra` installs Burp Suite and mitmproxy. Both read HTTPS by
terminating TLS, which requires a root CA in the keychain. While that
certificate is trusted, anything holding its private key can decrypt every TLS
session the machine makes — not only the traffic being debugged.

Changing interception tool does not change this: the root CA is inherent to the
technique, not to any one implementation. What it changes is who maintains the
code holding that privilege, which is why mitmproxy is preferred here.

Treat the CA as a temporary grant, not a setup step:

```bash
# Confirm what is currently trusted before and after a debugging session.
security dump-trust-settings -d 2>/dev/null | grep -iE 'rockxy|portswigger|burp'
```

Remove the certificate from the login and System keychains when the session
ends, and re-add it next time. Leave system-wide proxy settings off when not in
use; a proxy left configured silently routes traffic through a stopped listener
or, worse, a running one.

mitmproxy runs three ways from one install: `mitmproxy` (terminal UI),
`mitmweb` (browser UI) and `mitmdump` (scriptable, non-interactive). Its CA is
generated on first run into `~/.mitmproxy`; trust it deliberately and remove it
afterwards.

```bash
mitmproxy --listen-host 127.0.0.1 --listen-port 8080
```

Bind to `127.0.0.1` explicitly. mitmproxy listens on all interfaces by default,
which would turn the machine into an open proxy on any network it joins.

## MCP servers

An MCP server is arbitrary code with tool access to this machine. The default
way to run one, `npx -y package@latest`, fetches and executes unpinned remote
code every time an agent starts. Two controls apply instead (ADR-029): an
approved catalogue that Claude Code enforces, and container isolation that
applies to every agent.

The command is `script/mcp` (ADR-060). `mcp/catalogue.json` is the source of truth; the
committed `mcp/managed-settings.json` is its render, and a test fails when they differ.

```bash
./script/mcp list                       # catalogue and local servers, and whether each is registered
./script/mcp install NAME...|--all      # register user-source servers with Claude Code
./script/mcp versions                   # each pin against the latest release; changes nothing
./script/mcp repin NAME...|--all [--dry-run]   # move catalogue pins; never commits
./script/mcp policy apply | dry-run | diff | verify | suspend | resume
```

### Install the policy

```bash
./script/mcp policy dry-run    # the exact privileged commands
./script/mcp policy diff       # installed versus declared
./script/mcp policy apply      # confirms before writing the system path
./script/mcp policy verify     # non-zero on drift, a missing policy or a suspension
```

`script/hardening-check` runs `verify`, so a drifted, missing or suspended policy fails
the audit.

Prove it is in force. The second command must be refused by policy before
anything is contacted, so the URL does not need to be real:

```bash
claude mcp list
claude mcp add --transport http probe https://example.com/mcp
```

### Project servers

A project allows its own MCP server from its own settings (ADR-061). The managed
allowlist is a soft one, so Claude Code merges the project's entries into it. No `sudo`
and no `policy apply` is involved. In the project:

1. Define the server in `.mcp.json` as usual.
2. Add a matching entry under `allowedMcpServers` in `.claude/settings.json`, or in
   `.claude/settings.local.json` when the command holds a path that differs per machine:

   ```json
   {
     "allowedMcpServers": [
       { "serverCommand": ["/path/to/server", "serve", "--workspace", "/path/to/project"] }
     ]
   }
   ```

The entry must be `serverCommand` (the exact command and every argument, in order) or
`serverUrl`. A `serverName` entry does nothing here: the managed list has command and URL
entries, and once it does Claude Code matches stdio servers by command only and remote
servers by URL only (managed-mcp docs, read 2026-12-11).

Nothing in this repository validates a project's entry, so pin a resolver spec there
yourself. Read the `allowedMcpServers` block of a repository you did not write before
you start a session in it: that file can now allow any server its `.mcp.json` defines.

### Machine-local servers

A project server that names a private host or a machine path does not belong in the
catalogue. Put it in `~/.config/setup-dev-mac/mcp-local.json` (override with
`MCP_LOCAL_FILE`). The file is untracked and the shape is the catalogue's; `source` may be
omitted and means `user`. The values below are examples only:

```json
[
  { "name": "my-project-api", "url": "http://127.0.0.1:5055/mcp" },
  { "name": "my-local-tool", "source": "user", "command": ["/path/to/server", "--stdio"] }
]
```

The catalogue's rules apply: pinned `npx` and `uvx` specs, no wildcard, no `serverName`. A
name must not equal a catalogue name, and plaintext `http` is accepted only on loopback with
an explicit numeric port. `policy apply` writes the file as
`/Library/Application Support/ClaudeCode/managed-settings.d/50-local.json`. An invalid file
fails closed: nothing is written and the entry is named. Remove the file and apply again to
remove the drop-in. Then register the server with `./script/mcp install NAME`;
`./script/mcp install --all` includes the local entries.

The drop-in widens the allowlist on this machine, so the file must be yours and not writable
by group or others (`chmod 600` is fine). Before the sudo prompt, `apply` and `resume` print
the entries it allows and a diff against the installed drop-in, or on resume the suspended
one: read it. The render is checked again after the root-owned copy is made and is renamed
into place only if it is exactly what was shown. `policy verify` fails on any other `*.json`
in `managed-settings.d` and names it; review and remove it.

### Suspend and resume

Set the policy aside to read what a session would otherwise hide, such as the claude.ai
connector URLs, and put it back afterwards:

```bash
./script/mcp policy suspend    # confirms; moves the policy and drop-in into suspended/
claude mcp list                # Claude Code now loads any MCP server
./script/mcp policy resume     # installs the declared policy and local file
```

While suspended, `./script/mcp policy verify` exits 1 and says since when. Resume installs
the declared render, not the moved copies, and the local file as it stands now, so check the
diff it prints. `policy apply` also clears a suspension. Nothing resumes by itself, so do not
leave it.

### Updating pins

```bash
./script/mcp versions                 # which pins are behind
./script/mcp repin --all              # or NAME...; --dry-run shows the change
git diff                              # review, then commit and open the PR
./script/mcp policy apply
./script/mcp install --all
```

`repin` prints the same change to make in setup-dev-win (`mcp\catalogue.json`) and
setup-dev-linux-wsl (`mcp/catalogue.json`). A `plugin` pin follows its plugin, so a plugin
update that moves chrome-devtools needs a catalogue edit by hand.

### Playwright

The Playwright plugin starts `@playwright/mcp@latest`, which the policy refuses. Once per
machine, disable the plugin and register the pinned server instead:

```bash
claude plugin disable playwright@claude-plugins-official
./script/mcp install playwright
```

### The GitHub plugin

The plugin is allowed but connects only when `GITHUB_PERSONAL_ACCESS_TOKEN` is set in the
environment Claude Code starts from. Create a fine-grained token with the access you want it
to have and store it where your shell reads secrets from; never put it in a tracked file.

### Add a server

1. **Inspect it before trusting it.** `mcp-inspector` shows the tools it
   actually exposes, which is often broader than its README suggests:

   ```bash
   npx @modelcontextprotocol/inspector npx -y <package>@<version>
   ```

2. **Pin it.** Resolve the version; never `@latest`.
3. **Catalogue it** in `mcp/catalogue.json` with a `source`, then render
   `mcp/managed-settings.json` from it. A direct stdio server has a `command` with the
   exact pinned command; a ToolHive-managed server has a `url` with its fixed loopback
   port; a first-party remote server has a `url` with its exact HTTPS URL (Atlassian).
   Never `serverName` — it is a label the user assigns, so any server can
   claim it. `tests/mcp-policy.sh` rejects an unpinned spec (a `--package`, `-p` or
   `--from` value included), a `serverName` allowlist entry, a `*` anywhere in a URL and
   a URL with userinfo (`@` before the host). A server
   for one machine goes in the local file instead.
4. **Apply and verify**, then restart the agent.

**Moving Atlassian off `mcp-remote` (ADR-059).** The repository deletes nothing in your
home, so do this once per machine:

```bash
claude mcp remove atlassian        # the old mcp-remote entry, in the scope it was added
claude mcp add --transport http -s user atlassian https://mcp.atlassian.com/v2/mcp
claude mcp login atlassian
rm -rf ~/.mcp-auth                 # only after the login works
```

`~/.mcp-auth` also holds the sign-ins of any other client that uses mcp-remote, such as
Claude Desktop or Cursor, so delete it only if nothing else on this machine uses mcp-remote.
Deleting the files does not revoke the old grant at Atlassian: revoke the old mcp-remote
authorization under Connected apps in your Atlassian account settings.

Because `serverCommand` matches every argument in order, the pinned command is
the only form that will load. A bumped version is a deliberate edit to a file
that is reviewed in git.

### Optional: run servers in containers with ToolHive

ToolHive is **not installed by default and nothing depends on it**. The policy
above works without it. Install it when a server is not fully trusted, needs
credentials, or came from someone else — it is the only control that limits what
a server can reach once loaded, and the only one that applies to Codex and
opencode as well as Claude Code.

Without it, a server runs as your user, with your environment, your credentials
and your network access. The allowlist decides *which* servers load in Claude
Code; it does not constrain them afterwards.

ToolHive does not run servers as stdio commands. It runs each one in its own
container and exposes it over HTTP on loopback, so the allowlist entry is a
**`serverUrl`, not a `serverCommand`**.

It also assigns a random proxy port unless told otherwise. A random port cannot
be pinned, and the only allowlist entry that would match it is a wildcard like
`http://127.0.0.1:*/*` — which permits any process listening on loopback to load
as an MCP server. Always fix the port; `tests/mcp-policy.sh` rejects a wildcard
loopback port for this reason.

Start the container runtime first, then:

```bash
./script/install-toolhive          # pinned release, verified against the lock file
thv run --proxy-port 8123 \
        --isolate-network \
        --permission-profile none \
        <server>
thv list                           # shows each server and its URL
```

`--isolate-network` cuts the container off from the host network and
`--permission-profile none` grants nothing by default; widen only what a
specific server demonstrably needs.

Order matters. A server that no allowlist entry matches will not load even after
ToolHive registers it:

```bash
# 1. add the URL http://127.0.0.1:8123/mcp to mcp-local.json (or the catalogue)
./script/mcp policy apply          # 2. policy first
thv client register claude-code    # 3. then point the client at the URL
                                   # 4. restart the agent
claude mcp list                    # 5. confirm it loaded
```

Use `127.0.0.1`, not `localhost`: allowlist URLs match the literal host, so a
`localhost` pattern will not match a `127.0.0.1` URL.

Pass credentials with `--secret`, which pulls from ToolHive's secrets manager
into the container's environment. Never put them in the policy file or a client
config, both of which any user on the machine can read.

### What pinning means under ToolHive

With a direct stdio server, the allowlist pins the exact package and version.
With ToolHive, the allowlist pins a loopback URL, and the version pinning moves
into the container image ToolHive runs. That is a deliberate trade: the
allowlist becomes less specific, and in exchange the server holds no host
credentials and cannot reach the host network. Review the image reference
ToolHive resolves with `thv list` and treat it as you would any other image
under ADR-006.

`thv` is deliberately outside Homebrew, so `brew upgrade` will not move it.
`./script/update-report` reports when a newer release exists; bumping means
editing `mcp/toolhive.lock` with the published digests and re-running the
installer.

### What is not enforced

Only Claude Code enforces the allowlist. Codex and opencode read their own
configuration, and no equivalent mechanism could be confirmed for either, so
review those two by hand after adding any server.

Container isolation is the only control covering all three, and it is optional,
so by default the enforced surface is one agent. Weigh that when adding a server
you did not write.

## Local AI models

Two separate things, with different placements.

### MLX: project-local, nothing installed on the host

MLX is a Python dependency, not a workstation package (ADR-004). Nothing is
installed globally, and `tests/placement-policy.sh` fails the suite if an `mlx`
token appears in any profile. Everything MLX needs is already present: `uv` from
`core`, the Xcode Command Line Tools from the bootstrap, and Apple Silicon.

Per project:

```bash
uv init
uv add mlx mlx-lm
```

Add `mlx-vlm`, notebooks and serving dependencies only to the projects that use
them. A development server must bind to loopback and must not be presented as
production-safe.

There is no `huggingface-cli` Homebrew formula. The CLI ships inside the
`huggingface_hub` package, so install it as an isolated uv tool rather than
adding it to a profile:

```bash
uv tool install "huggingface_hub[cli]"
hf download mlx-community/<model> --local-dir ./models/<model>
```

Crawl4AI is the same shape: a Python crawler for LLM pipelines, with no Homebrew
package. It belongs in the project that uses it, or as an isolated tool, never in
a profile (ADR-004):

```bash
uv add crawl4ai            # in the project that needs it
uv tool install crawl4ai   # or standalone, isolated from every project
```

Crawling fetches and renders untrusted pages. Treat it as a network-facing
dependency: pin the version in the project, and prefer running it in that
project's container when a run is unattended or scheduled.

### LM Studio: opt-in `local-llm` profile

```bash
./bootstrap plan --profiles core,dev,security,productivity,local-llm
```

Operating constraints, all of which differ from the rest of the workstation:

- **It updates itself.** The cask carries `auto_updates`, so new versions arrive
  without `brew upgrade` and without appearing in `./script/update-report`.
  Treat it as outside the reviewed update flow and read its release notes.
- **Keep the server on loopback.** The OpenAI-compatible server defaults to
  `localhost:1234`. Leave "Serve on Local Network" off; enabling it exposes an
  unauthenticated inference endpoint to the network.
- **The weights are the trust surface, not the app.** Prefer GGUF and
  safetensors. Avoid pickle-backed `.bin` checkpoints, which execute code when
  loaded. Model publishers are as much a supply-chain dependency as any package.

### ComfyUI: opt-in `local-media` profile

```bash
./bootstrap plan --profiles core,dev,security,productivity,local-media
```

Comfy Desktop, for image, video and animation generation on the Apple GPU. It is
independent of `local-llm`; select either or both. Operating constraints (ADR-063):

- **It updates itself.** Same as LM Studio: outside `brew upgrade` and
  `./script/update-report`. Read its release notes.
- **Decline usage metrics at first launch.** Onboarding asks. The switch afterwards
  is in the app's settings; see `docs/MANUAL-SECURITY.md` section 14.
- **Keep the server on loopback.** Upstream source sets `127.0.0.1` and a starting
  port of 8000; neither has been observed on a running app here. The API is
  unauthenticated and can queue any workflow, so do not change the listen address
  in the app's server settings, and do not set `COMFY_HOST`.
- **The port is not fixed, and 8000 is taken.** `./script/ai-agent` publishes
  OpenHands on `127.0.0.1:8000`. The app scans upward from its starting port, so
  with OpenHands running it lands on 8001 or higher. Check by process, not port:
  `lsof -nP -iTCP -sTCP:LISTEN` and read every row, because a `grep 8000` would
  show Docker's loopback listener and look fine.
- **The cask is arm64-only**, which both supported Macs satisfy.
- **Read a custom node before installing it.** A node is arbitrary Python from
  GitHub that runs as you. Install few, from maintainers you can name.
- **Prefer safetensors.** Avoid pickle-backed `.ckpt`, `.pt` and `.bin` checkpoints.
- **Check a model's licence before business use.** Several video models restrict
  commercial use.
- **It brings its own Python and PyTorch.** Nothing is added to mise, uv or the
  host Python, and nothing here manages that environment.

First launch asks where to keep models, inputs, outputs and custom nodes. Choose a
directory outside `~/workspace` and outside any backed-up tree.

### Model storage and backup

Weights are large and re-downloadable, so they do not belong in an off-site
backup. LM Studio stores under `~/.lmstudio`, and Hugging Face caches under
`~/.cache/huggingface`. Exclude both from restic:

```bash
restic backup ~/workspace ~/Documents \
  --exclude-caches \
  --exclude "$HOME/.lmstudio" \
  --exclude "$HOME/.cache/huggingface" \
  --exclude '**/.venv' --exclude '**/node_modules' --exclude '**/target'
```

Keep a note of which models a project depends on in that project's own
repository. That is the reproducible artefact; the weights themselves are not.

## AI coding agents

Six of them, arriving by five different channels because their packaging differs.
ADR-022 explains why more than one is not a duplicate; ADR-044 and ADR-043 explain
the channels.

| Tool | Channel | Declared in |
|---|---|---|
| `codex`, `claude-code` | Homebrew cask | `profiles/dev.Brewfile` |
| `opencode` | Homebrew formula | `profiles/dev.Brewfile` |
| `cline` (CLI) | mise `npm:` backend | `chezmoi/dot_config/mise/config.toml.tmpl` |
| Cline (editor) | VS Code extension | `vscode/extensions.list` |
| `aider` | `uv` tool, pinned | `chezmoi/run_onchange_after_29_uv-tools.sh.tmpl` |
| OpenHands | container, pinned by digest | `agent-tools/openhands.lock` |

### aider

Installed by chezmoi hook 29 when the `dev` profile is selected, at the version
pinned in that hook. It is deliberately not a Homebrew formula: `aider-chat` needs
Python `<3.13` while mise pins 3.13, and Homebrew would compile numpy and scipy from
source. `uv` fetches its own CPython 3.12 for this one virtualenv, which never becomes
`python3` on `PATH`.

```bash
uv tool list              # aider-chat and its version
aider --version
```

To bump it, edit the `list` call in the hook — the version appears in the script body
on purpose, because `run_onchange` hashes the rendered script — then `chezmoi apply`.
The hook passes `--force`, so a pin change reinstalls over the previous version.

### Cline

Two halves that are installed separately and share nothing but a name. The editor
extension is in `vscode/extensions.list`; the CLI comes from mise:

```bash
mise install              # after a pin change
cline --version
```

The Homebrew formula is deprecated upstream and must not be used — `script/check-tokens`
fails on it. See ADR-044.

Two things to check on a machine where the CLI is new, because neither could be
verified from the published package:

```bash
lsof -nP -iTCP -sTCP:LISTEN | grep -i cline   # the local hub daemon must bind 127.0.0.1
cline --help                                  # look for an auto-update switch
```

If the CLI updates itself in the background, the mise pin describes the version
installed once rather than the version running — the same caveat
`profiles/local-llm.Brewfile` records for LM Studio. Turn it off if there is a setting
for it.

### OpenHands

Runs as a container from the digest in `agent-tools/openhands.lock` (ADR-043). It needs
the container substrate up:

```bash
just substrate
just openhands-plan    # print the docker command, change nothing
just openhands         # then open http://127.0.0.1:8000
```

The agent sees one directory: `OPENHANDS_PROJECTS_PATH`, default `~/projects`. It must
already exist — the launcher refuses rather than creating an empty one — and everything
under it is **read-write** for the agent, so keep it to the projects you want an agent
in rather than pointing it at `~`. State lives in `~/.openhands`.

Three limits are structural, not bugs:

- **The toolchain is the container's.** Python and Node are in the image; Go, Java and
  Rust are not. For those projects the agent can edit but cannot build or test.
- **No Git identity reaches it.** Its commits are unsigned and carry a container-local
  identity. Review and push from the host.
- **No Docker socket.** OpenHands can run agents in containers of its own, which needs
  `/var/run/docker.sock`; that mount is refused, so the in-container local backend is
  what this supports.

The frontend carries a baked-in PostHog key, so the web UI reports usage unless told
not to. Find the opt-out in its settings on first run.

Confirm the bind after starting it:

```bash
lsof -nP -iTCP:8000 -sTCP:LISTEN   # 127.0.0.1 only, never *:8000
lsof -nP -iTCP:8002 -sTCP:LISTEN   # empty: no VNC console (removed from the image in 1.54.0)
```

`script/update-report` reports when a newer OpenHands release exists. Bumping means
resolving the new tag to its multi-arch **index** digest and moving `version` and
`digest` together:

```bash
docker buildx imagetools inspect ghcr.io/openhands/agent-canvas:<version>
```

## Backup

Selecting the `backup` profile installs `restic` and `rclone`. This supplements
encrypted Time Machine; it does not replace it. Nothing is scheduled
automatically.

Store the repository password in the password manager before creating the
repository. Losing it makes every backup unrecoverable.

```bash
rclone config                                   # configure the off-site backend
export RESTIC_REPOSITORY="rclone:remote:workstation"
restic init
```

Back up, then verify:

```bash
restic backup ~/workspace ~/Documents \
  --exclude-caches \
  --exclude "$HOME/.lmstudio" \
  --exclude "$HOME/.cache/huggingface" \
  --exclude '**/.venv' --exclude '**/node_modules' --exclude '**/target'
restic check --read-data-subset=5%
```

Run a restore drill into a scratch directory before relying on the repository,
and repeat it periodically. An untested backup is not a backup.

```bash
restic restore latest --target /tmp/restore-drill
```

Schedule with a launchd agent only after the manual workflow is proven, and keep
the agent under your own control rather than adding it to this repository.

## Short-lived cloud credentials

Selecting `cloud-aws` installs `granted` alongside the AWS CLI. Use it rather
than long-lived access keys, and never before running cloud scans.

```bash
granted sso populate --sso-region <region> <start-url>
assume <profile>            # issues a short-lived session
assume -c <profile>         # opens the console in an isolated browser profile
```

`granted`'s per-profile browser containers and the `browser-profile` contexts
serve the same purpose: keep administrative sessions out of the browser context
used for everything else.

## Kubernetes and GitOps

The `kubernetes` profile is client-side only. No cluster runs on the host until you start
one: `k3d` is the daily driver and `kind` is also installed, and both create clusters on the
container runtime rather than on the host directly.

**kubectl plugins come from krew**, installed by apply hook 28 and living in `~/.krew/bin`,
which both shells add to PATH when the `kubernetes` profile is selected. Without that PATH
entry krew reports a successful install and the plugin still cannot be invoked, which is the
state this profile shipped in for some time.

Declared plugins, all pinned by the kubernetes-sigs index and all native arm64:

```bash
kubectl images       # container images used across the cluster
kubectl tree         # object hierarchy through ownerReferences
kubectl neat         # strip clutter from a manifest before reading or committing it
kubectl view-secret  # decode a secret without a base64 pipeline
kubectl whoami       # which subject you are actually authenticated as
kubectl sniff        # remote packet capture on a pod, via tcpdump
kubectl krew install <name>   # anything else, deliberately and per machine
```

`popeye` is deliberately not among them: `profiles/kubernetes.Brewfile` records it as
rejected under ADR-026 for being unmaintained, and installing it through krew would
reintroduce by another route what was declined by the first.

**For network debugging inside a cluster, no plugin is needed.** `netshoot` is a container
image rather than a krew plugin, so it is used on demand and nothing is installed:

```bash
kubectl debug -it <pod> --image=nicolaka/netshoot          # attach to an existing pod
kubectl run tmp --rm -it --image nicolaka/netshoot -- bash  # a throwaway toolbox pod
```

```bash
kubectx                      # choose a cluster, then confirm it before acting
kubeconform -strict -summary manifests/     # schema check, no cluster needed
kustomize build overlays/prod | kubeconform -strict -
helmfile diff                # what a release change would do
argocd app diff <app>        # what the cluster and Git disagree about
```

Diff before sync, always. `argocd app sync` against the wrong context is the
failure mode these tools exist to prevent, and `kubectx` makes the current
context cheap to check.

**The inner loop is Tilt** (ADR-062). The `Tiltfile` belongs to the project, like its
`k3d.yaml`; this repository installs only the binary.

```bash
kubectx k3d-<project>    # Tilt deploys to the CURRENT context, so set it first
tilt up                  # watch, rebuild, redeploy; UI at http://localhost:10350
tilt down                # remove what tilt up applied
```

- **Context.** Tilt refuses to deploy to a context it does not recognise as local unless
  the Tiltfile calls `allow_k8s_contexts()`. Do not add a remote context there to save a
  step. That guard is the only thing between `tilt up` and a shared cluster.
- **Loopback.** The UI and every port-forward bind `localhost` by default. Do not pass
  `--host 0.0.0.0` or set `TILT_HOST`: the UI can trigger rebuilds and shows logs that
  may contain secrets.
- **A Tiltfile is code.** It is Starlark, and `local()` runs arbitrary shell commands, so
  read a cloned project's Tiltfile before `tilt up`, as you would read its Makefile.
  `load('ext://…')` fetches extension code from `github.com/tilt-dev/tilt-extensions` at
  run time, with no ref unless the Tiltfile sets one. To pin it, use
  `v1alpha1.extension_repo(name='default', url=..., ref=<tag or commit>)`.
- **Telemetry** is off: both shells set `TILT_DISABLE_ANALYTICS=1` (ADR-046), and that
  overrides a Tiltfile's `analytics_settings()`.

Commit secrets only as SealedSecrets:

```bash
kubeseal --controller-namespace kube-system <secret.yaml >sealed-secret.yaml
```

The sealed output is safe to commit; the input is not. Keep the plaintext out of
the repository entirely — `gitleaks` runs in `./script/test`, but do not rely on
a scanner to catch what should never have been staged.

## Package updates

Review before upgrading. `script/update-report` changes nothing:

```bash
./script/update-report
```

It reports declared-but-missing packages, everything with an update available,
and Homebrew's cleanup candidates — and then, in four further sections, every
version this repository pins by hand:

| Section | Covers | Compared against |
|---|---|---|
| Pinned tools outside Homebrew | ToolHive, tart, OpenHands | GitHub releases |
| Pinned runtimes (mise) | the mise `[tools]` pins | `mise latest`, plus go.dev, nodejs.org and Adoptium |
| Pinned packages | the six MCP servers, the Cline CLI, aider | npm and PyPI |
| Pinned CI toolchain | shfmt, actionlint, gitleaks, chezmoi | the Go module proxy |
| Pinned GitHub Actions | the SHA-pinned `uses:` lines | the GitHub releases and tags API |

GitHub lookups use your token when there is one: `GITHUB_TOKEN`, or else `gh`'s login. It
is sent only to `api.github.com`, never on a command line, and to mise only for
`mise latest`. Without one, GitHub allows 60 lookups an hour from your address, and the
report alone can use them up; past that, every GitHub check says "Could not reach", which
is the rate limit and not the network. Log in with `gh auth login` before trusting a run
that says it.

Three runtimes are compared against something other than "the newest release",
because that is not what their pin means:

- **Go** against go.dev's stable list, which *is* the supported set. Go supports
  the two most recent majors and nothing older, so the report distinguishes "a
  newer one exists" from `OUT OF SUPPORT`. The second is not a suggestion.
- **Node** against the current active LTS, which the pin tracks deliberately.
  Comparing it to the newest release would warn every run about a version the
  policy forbids.
- **Java** against Adoptium's newest LTS. The pins are ordered, and the first is
  the default (Temurin 25, ADR-056), so a new LTS becomes the default only by an
  edit that puts it first.

The actions check asks two questions, and the second matters more: whether the
pinned version is still current, and whether the pinned SHA actually resolves to
the tag its comment claims. A comment naming a version the SHA is not is worse
than no comment — review reads the comment while CI runs the SHA, and nothing
else compares them.

Dependabot also opens a pull request for a stale action and is left enabled for
that. It is not set to auto-merge: these actions run with the repository's own
token, and a merge nobody read is a version change nobody reviewed, which is what
ADR-006 exists to prevent. The reasoning is in `.github/dependabot.yml`.

An unreachable API always warns and never fails, so a network problem cannot be
mistaken for a stale pin.

Upgrade deliberately, one package at a time:

```bash
brew upgrade <name>
```

Casks containing system extensions or kernel components deserve extra scrutiny,
because upgrading them changes privileged code.

Upgrades are also when telemetry comes back: a tool can add it in a release, and
nothing detects that. ADR-046 lists what was opted out of and how; release notes
are the only place a new analytics notice appears.

Homebrew renames and deprecates tokens continuously. Check the declared set
against upstream before an install, and on a schedule from CI:

```bash
./script/check-tokens
```

## Recording machine state

```bash
./script/snapshot
```

Writes installed formulae, casks, taps and the macOS defaults read-back to a
timestamped file under `~/.config/security-ai-workstation/snapshots/`. The
repository declares intent; snapshots record what is actually present, which is
what an incident review needs.

## Adding a package

Packages are declared, not installed by hand. Add the entry to the right profile
fragment and apply; `brew install` on its own leaves the machine holding software
the declared state does not mention, which `./script/verify` will not notice and
the next machine will not have.

Choose the fragment first. `profiles/AGENTS.md` holds the placement rules — the
short version is that mutually exclusive tools live in separate fragments, cloud
providers and privileged security tools are opt-in rather than default, language
runtimes belong to mise and never to a Brewfile, and ADR-022 allows one tool per
job in the default profile. Check whether something installed already covers the
use case before adding a second.

**The default selection is capped.** ADR-013 caps it, ADR-062 set the cap at 75, and
it sits at 71. The four free slots are not a quota: an addition to `core`, `dev`,
`security`, `productivity`, `backup` or `kubernetes` still needs the full placement
argument, and the fifth fails `./script/test` with
`Default Brewfile exceeds 75 entries: 76`. That brake is the intended behaviour,
not an obstacle to route around: every default entry is software that runs on the
host on every machine. When it is reached, three ways forward, in order of preference —

1. Put it in an opt-in fragment instead. Nothing is capped there, and most tools
   do not need to be on every machine.
2. Displace something. If the new tool replaces an installed one, remove that
   entry in the same change and the count holds.
3. Raise the ceiling, which means amending ADR-013 with the reason. A reviewed
   decision, not routine maintenance.

Read the comment above the check in `tests/render-brewfile.sh` before choosing
option 3. It records why the number is a brake on casual additions and why it
cannot be read as a security metric on its own — replacing Rancher Desktop with
Colima raised the count by three while reducing what was actually installed.

```bash
# 1. Declare it. The purpose comment is REQUIRED, not a convention:
#    tests/render-brewfile.sh rejects a bare entry with
#    "dependency needs a purpose comment".
$EDITOR profiles/dev.Brewfile        # brew "foo"  # What it does, and why on the host.

# 2. Confirm the token exists. Homebrew renames continuously — mitmproxy became a
#    cask, wireshark became wireshark-app. Needs network.
./script/check-tokens

# 3. Regenerate the tool inventory. docs/TOOLS.md is generated FROM those purpose
#    comments and ./script/test fails while it is stale.
./script/tools --write

# 4. Validate, then apply.
./script/test
./script/setup
```

`./script/setup` shows a `chezmoi diff`, asks for confirmation, then applies.
`./bootstrap install` is not needed again — it is the first-install path.

### Why editing a Brewfile is enough to trigger an install

`run_onchange_before_10_install-packages.sh.tmpl` re-runs only when its own
rendered content changes, and nothing in it names an individual package — it calls
`script/render-brewfile` and `brew bundle`. A Brewfile edit would therefore change
nothing about the hook, and the new package would never install.

The hook carries a line that closes that gap:

```
# profile digest: {{ output (joinPath $repo "script/profile-digest") | trim }}
```

`script/profile-digest` hashes every `profiles/*.Brewfile` into one value at render
time, so any fragment change — an addition, a removal, or an edit to an
alternative — alters the rendered script and chezmoi re-runs it. Do not delete that
comment; without it, adding a package silently does nothing.

### What the apply does and does not do

It **installs what is missing**. It does **not upgrade what is present**: the hook
sets `HOMEBREW_BUNDLE_NO_UPGRADE=1` and passes `--no-upgrade`, so an existing
package stays at its current version and upgrades remain a reviewed decision
through "Package updates" above.

A package that fails to install is reported but does not abort the apply. This is
deliberate — the hook runs `before`, and a non-zero exit once left a machine with
195 packages and no configuration files at all. `./script/verify` keeps failing
until the package is resolved, so nothing is swallowed.

Adding a whole new profile is more than a Brewfile edit: register it in
`VALID_PROFILES` in `script/lib/profiles.sh` and in the choices in
`chezmoi/.chezmoi.toml.tmpl` (`tests/profiles.sh` enforces the correspondence),
then select it, which means `chezmoi init` rather than an apply.

## Package reconciliation

This is the removal half of "Adding a package" above, and it is deliberately not
symmetric with it.

Removing an entry from a profile changes the declared state but does not
automatically uninstall the existing package. This separation prevents a
chezmoi apply from unexpectedly deleting applications or data.

Render the selected state:

```bash
./script/render-brewfile --output /tmp/workstation.Brewfile
```

Preview Homebrew's cleanup candidates:

```bash
brew bundle cleanup --file=/tmp/workstation.Brewfile
```

Review every candidate, its dependants, application data and replacement
workflow. Only after explicit approval should cleanup be executed:

```bash
brew bundle cleanup --force --file=/tmp/workstation.Brewfile
```

Do not add forced cleanup to bootstrap, chezmoi hooks or routine update
automation.

### Finding manual installs

`brew bundle cleanup` covers only Homebrew. To find software installed by hand,
compare `/Applications` against the casks and check App Store receipts. Also look
at the non-Homebrew channels: `mise ls` against the declared config, `uv tool list`,
`~/.local/bin` against `chezmoi managed`, `pkgutil --pkgs` for non-Apple receipts,
and `systemextensionsctl list`.

Some manual installs are expected, and are decided rather than drift:

| Item | Why it is manual |
|---|---|
| Xcode (App Store) | Only the Command Line Tools are required; see ADR-055 before removing it |
| Developer (App Store) | Apple documentation and WWDC sessions; no toolchain (ADR-055) |
| Rosetta 2 | Optional, installed only by `./script/install-rosetta` (ADR-054) |
| GarageBand, iMovie, Keynote, Numbers, Pages | Apple's bundled applications |

Anything else found this way should either be declared in a profile with a purpose
comment ("Adding a package") or removed.

### A cask reports "It seems there is already an App at …"

This happens when the app was installed outside Homebrew, or when a self-updating app
left the cask's Caskroom entry without a version directory. `brew bundle check` then
reports the cask as missing, `./script/verify` stops on it, and `brew reinstall` refuses
to overwrite the app.

`brew reinstall --cask --adopt <cask>` looks like the fix, and fails with a wall of
`chgrp: ... Operation not permitted`. Adopting means changing the bundle's file group,
and macOS's App Management protection blocks a terminal from modifying another
vendor's signed app. The failure leaves the app intact. Granting the terminal App
Management would let anything running in it modify every installed app, which is too
broad to grant for a one-off fix.

What works, without extra permissions:

1. Quit the app, including any menu-bar item.
2. Drag it from `/Applications` to the Trash in Finder.
3. `brew install --cask <cask>`. It is `install`, not `reinstall`, because Homebrew
   now considers the cask uninstalled.

Application data in `~/Library/Application Support` is untouched, so the app keeps
its sign-ins and settings.

## Hardening and recovery

Run the audit; it exits non-zero under `--strict` so it can gate work:

```bash
./script/hardening-check --strict
```

It checks FileVault, SIP, Gatekeeper, Secure Boot policy, the application
firewall including logging, Remote Login, the guest account, automatic security
updates, loaded system and kernel extensions, Rosetta, and the declared macOS
defaults. Items requiring human judgement are reported for review and never
silently pass.

- Enable FileVault manually and store its recovery key offline.
- Maintain encrypted Time Machine and an off-site restic repository.
- Keep personal and work browser contexts separate; add cloud-administration
  and security-testing contexts only when required.
- Use short-lived, least-privilege cloud credentials.
- Review privacy permissions and background/login items after installing or
  removing security and productivity applications.

Chezmoi and bootstrap back up user-owned configuration before replacement where
the implementation supports it. Before recovering configuration, inspect Git
history and the timestamped backup rather than overwriting current state
blindly.
