# MCP catalogue additions, machine-local servers, suspend and resume — design

Date: 2026-12-02. Repositories: setup-dev-mac, setup-dev-win, setup-dev-linux-wsl. Follows
ADR-029/ADR-059 (Mac), ADR-030/ADR-032 (Windows), ADR-019/ADR-023 (WSL). Asked for by the
operator on 2026-12-02 after installing the managed policy on the Mac; approved the same day,
with Claude Docs allowed and the `mcp` command (section 4) added at review.

## Why

With the policy installed, a new Claude Code session on the Mac loads only Atlassian. The
operator uses more, and wants all of it allowed, each by the narrowest entry that works:

- public servers and claude.ai connectors, in the shared catalogue;
- project servers that name private hosts or machine paths, which must never enter a tracked
  file, on the machine that uses them only;
- a supported way to set the policy aside briefly and put it back (needed today to read the
  connector URLs, which the policy hides), instead of a hand-typed `sudo mv`.

## Approaches

- **A. Catalogue for public entries; an untracked per-machine file installed as a
  `managed-settings.d` drop-in for local ones; `suspend`/`resume` in each repo's policy
  command (chosen).** Claude Code merges `managed-settings.json` and `managed-settings.d/*.json`
  as one managed source and combines their lists ("the two lists combine, with duplicates
  removed", managed-settings docs, read 2026-12-02), so a drop-in widens the allowlist on one
  machine without touching the reviewed catalogue.
- **B. Everything in the catalogue.** Rejected: private hosts and absolute paths in a tracked
  file break a standing rule, and every machine would allow every project's servers.
- **C. Drop `allowManagedMcpServersOnly`, let user settings add entries.** Rejected: any config
  file could then widen the allowlist, which is what the policy exists to prevent.

## Design

### 1. Catalogue additions (all three repositories, same entries, same order)

Appended after the six existing entries:

| Entry | Why this form |
| --- | --- |
| `{ "serverUrl": "https://mcp.context7.com/mcp" }` | context7's hosted server, as a project `.mcp.json` names it |
| `{ "serverUrl": "https://mcp.context7.com/mcp?client=claude-code-plugin" }` | the exact URL the context7 plugin uses |
| `{ "serverCommand": ["npx", "chrome-devtools-mcp@1.11.0"] }` | the chrome-devtools plugin's exact command (pinned by the plugin) |
| `{ "serverCommand": ["npx", "-y", "@playwright/mcp@0.0.86"] }` | Playwright pinned; added by the operator in user scope (the plugin's `@latest` stays refused) |
| `{ "serverUrl": "https://api.githubcopilot.com/mcp/" }` | the GitHub plugin's URL |
| `{ "serverUrl": "https://gmailmcp.googleapis.com/mcp/v1" }` | claude.ai Gmail |
| `{ "serverUrl": "https://calendarmcp.googleapis.com/mcp/v1" }` | claude.ai Google Calendar |
| `{ "serverUrl": "https://drivemcp.googleapis.com/mcp/v1" }` | claude.ai Google Drive |
| `{ "serverUrl": "https://docsmcp.googleapis.com/mcp/v1" }` | claude.ai Google Docs |
| `{ "serverUrl": "https://sheetsmcp.googleapis.com/mcp/v1" }` | claude.ai Google Sheets |
| `{ "serverUrl": "https://slidesmcp.googleapis.com/mcp/v1" }` | claude.ai Google Slides |
| `{ "serverUrl": "https://mcp.excalidraw.com/mcp" }` | claude.ai Excalidraw |
| `{ "serverUrl": "https://api.anthropic.com/v1/pages/mcp" }` | claude.ai Claude Docs (allowed at review) |

The connector URLs were read with `claude mcp list` on the Mac on 2026-12-02 with the policy
set aside. Not allowed, by operator decision: CodeRabbit (plugin uninstalled) and Canva.

Names, used by the catalogue in all three repositories (section 4): `context7-remote`,
`context7-plugin`, `chrome-devtools`, `playwright`, `github`, `gmail`, `google-calendar`,
`google-drive`, `google-docs`, `google-sheets`, `google-slides`, `excalidraw`, `claude-docs`.
The Codex render on WSL gains them too (a URL a Codex user never configures is inert).

Pins and their owners: chrome-devtools follows its plugin's version, so a plugin update that
moves it needs a catalogue bump in all three repos (update-report covers it as an npm pin);
Playwright is bumped like any other pin.

Operator steps on each machine (records, not automation): `claude plugin disable
playwright@claude-plugins-official`, then
`claude mcp add -s user playwright -- npx -y @playwright/mcp@0.0.86`.

### 2. Machine-local servers

- **File.** One untracked JSON file per machine, owned by the operator:
  - Mac: `~/.config/setup-dev-mac/mcp-local.json`
  - Windows: `%USERPROFILE%\.config\setup-dev-win\mcp-local.json`
  - WSL: `~/.config/setup-dev-linux-wsl/mcp-local.json`

  In all three: a JSON array in the catalogue's form (section 4), `{ name, source, command }`
  or `{ name, source, url }`; `source` defaults to `user`. Names must not collide with
  catalogue names.
- **Rules.** The catalogue's validator runs on it, with two differences: absolute paths and
  private hosts are allowed (that is the file's purpose); and `http://` is allowed only on
  loopback with a fixed port, as in the catalogue. No wildcards, no `serverName`, pinned
  npx/uvx specs. An invalid file fails closed: nothing is installed and the command names the
  entry.
- **Install.** The policy command renders the file to a drop-in beside the managed file,
  root-owned, mode 0644:
  - Mac: `/Library/Application Support/ClaudeCode/managed-settings.d/50-local.json`
  - Windows: `C:\Program Files\ClaudeCode\managed-settings.d\50-local.json`, in the dotfiles
    stage's existing elevated step (one UAC prompt, only when it differs)
  - WSL: `/etc/claude-code/managed-settings.d/50-local.json`, and the Codex entries appended
    to `/etc/codex/requirements.toml` under a `# machine-local` comment.

  No local file means no drop-in; a stale drop-in left by a removed file is deleted (with a
  backup, like the managed file).
- **WSL and Windows.** Claude Code in WSL follows the Windows documents
  (`wslInheritsWindowsSettings: true`). Whether that includes the Windows `managed-settings.d`
  is not documented; acceptance checks it. A server used only in WSL goes in the Windows local
  file (the entries are strings, valid on either side) and, for Codex, in the WSL one.
- **Verify.** Each repo's verify reports the drop-in: absent, in place, or drifted from the
  local file.

First use on the Mac: bi-toolbox (`http://127.0.0.1:5055/mcp`), metabase (its company URL),
blindfold (its absolute command and arguments), and the atlas project's Playwright once that
project pins its version. These values live only in the local file.

### 3. Suspend and resume

- Mac and WSL: `script/mcp policy suspend` and `script/mcp policy resume`.
- Windows: `pwsh -File script\mcp.ps1 policy suspend` and `policy resume`.

`suspend` moves the managed file and the local drop-in into `<dir>/suspended/` (root-owned)
with a UTC timestamp, after a confirmation that says what stops being enforced and prints
the resume command. It needs the same elevation as an install (sudo on Mac and WSL, one UAC
prompt on Windows). `resume` re-installs from the declared catalogue and the local file (the
reviewed state, not the moved copy) and then deletes `suspended/`.

While suspended, verify fails with "Claude Code MCP policy SUSPENDED since <time>; run
<resume command>", so `hardening-check` (Mac) and `verify.ps1` (Windows) show it. Suspend
covers Claude Code only; Codex's requirements file stays in place. On Windows, suspending
also releases WSL's Claude Code, which then falls back to `/etc/claude-code` if WSL's own
policy is installed; the Windows runbook says to suspend both when a WSL session needs it.

### 4. One `mcp` command and a named catalogue

The operator expects to work with MCP servers a lot, so each repository gets one command with
subcommands, replacing `script/mcp-policy` (Mac) and becoming the entry point to
`script/agent-policy` (WSL) and the Windows policy module:

- Mac and WSL: `script/mcp <subcommand>`. Windows: `pwsh -File script\mcp.ps1 <subcommand>`.

| Subcommand | Does |
| --- | --- |
| `list` | Every catalogue and local entry: name, source, pinned command or URL, and whether it is registered in Claude Code (and Codex on WSL) |
| `versions` | For each pinned npm/PyPI entry: pinned, latest stable, and whether the pin is behind; read-only, needs network |
| `repin [NAME...] [--all] [--dry-run]` | Moves the named pins (or every `user`-source pin) to the latest stable release in this repository's catalogue, re-renders the policy file, runs the repository's policy tests, and prints the identical change for the other two repositories. Never commits |
| `install [NAME...] [--all]` | Registers `user`-source entries in Claude Code at user scope (`claude mcp add -s user`), replacing a registration whose command differs; on WSL also Codex (`~/.codex/config.toml` via `codex mcp add`). Refuses an entry the installed policy does not allow, naming `mcp policy apply` |
| `policy apply` / `verify` / `diff` / `suspend` / `resume` | The policy, as sections 2 and 3 describe |

**Named catalogue.** `mcp/catalogue.json` becomes the source of truth in all three
repositories: an array of `{ name, source, command }` or `{ name, source, url }`. `source` is:
- `user`: the operator registers it (`mcp install` can);
- `plugin`: a Claude Code plugin brings it; `repin` skips it and says the plugin owns the pin;
- `connector`: claude.ai brings it; never installed or repinned.

The Mac's and Windows's `mcp/managed-settings.json` become renders of the catalogue, still
committed, and a test fails when the committed file differs from the render; WSL already
renders this way and gains the `source` field. The rendered Claude Code file stays byte for
byte identical across the three repositories, and the catalogues stay identical too (update-report's
Mac comparison now compares catalogues).

**Callers move.** `hardening-check`, the justfile, `script/update-report`, the runbooks and the
Windows dotfiles stage call the new command; no `mcp-policy` wrapper is kept.

**Typical flow.** `script/mcp versions` → `script/mcp repin --all` → commit and PR (and the
printed change in the other repositories) → `script/mcp policy apply` → `script/mcp install
--all`.

## Non-goals

- An automatic resume timer.
- Allowing CodeRabbit or Canva.
- Fixing the GitHub plugin's token header (`GITHUB_PERSONAL_ACCESS_TOKEN` unset); a separate
  operator step.

## Open, decided at review

- Whether the URL match includes the query string. Ruling: both context7 URLs are listed;
  acceptance shows which one Claude Code needs, and an unused entry is removed then.

## Acceptance (operator, per machine)

1. A new session's `/mcp` lists every allowed server and connector; Canva stays blocked.
2. A server in the local file loads; the same server with the local file removed and the
   policy re-applied does not.
3. `suspend`: verify fails naming the suspension, and a new session loads the claude.ai
   connectors' URLs in `claude mcp list`; `resume`: verify passes again.
4. `claude mcp add --transport http probe https://example.com/mcp` is still refused.
