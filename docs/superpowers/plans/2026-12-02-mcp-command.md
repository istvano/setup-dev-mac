# The `mcp` command, catalogue additions, local servers, suspend (setup-dev-mac) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A named `mcp/catalogue.json` renders the policy; `script/mcp` replaces
`script/mcp-policy` with `list`, `versions`, `repin`, `install` and `policy
apply|verify|diff|dry-run|suspend|resume`; a machine-local file is installed as a
`managed-settings.d` drop-in.

**Architecture:** `script/lib/mcp_catalogue.py` (python3, standard library) owns the
catalogue: validation, rendering, canonical formatting, rows for listing, and rewriting a pin.
`script/mcp` (bash) is the command: it calls the Python module, `sudo`, `claude` and `curl`.
`tests/mcp-policy.sh` keeps validating the rendered policy and gains catalogue checks;
`tests/mcp.sh` drives `script/mcp` against a temporary policy directory with fake `sudo`,
`claude` and `curl` on PATH.

**Tech Stack:** Bash 5, python3 (json, re, argparse), `tests/lib.sh`, `./script/test`.

**Spec:** `docs/superpowers/specs/2026-12-02-mcp-catalogue-local-suspend-design.md`

## Global Constraints

- **The catalogue**, `mcp/catalogue.json`, exactly this (19 entries, this order, this
  formatting: one entry per line, two-space indent, keys in the order name, source,
  command|url, trailing newline):
  ```json
  [
    { "name": "context7", "source": "user", "command": ["npx", "-y", "@upstash/context7-mcp@4.9.1"] },
    { "name": "fetch", "source": "user", "command": ["uvx", "mcp-server-fetch@2026.11.27"] },
    { "name": "git", "source": "user", "command": ["uvx", "mcp-server-git@2026.11.27"] },
    { "name": "sequential-thinking", "source": "user", "command": ["npx", "-y", "@modelcontextprotocol/server-sequential-thinking@2.2.0"] },
    { "name": "atlassian", "source": "user", "url": "https://mcp.atlassian.com/v2/mcp" },
    { "name": "slack", "source": "user", "command": ["npx", "-y", "slack-mcp-server@1.3.0"] },
    { "name": "context7-remote", "source": "project", "url": "https://mcp.context7.com/mcp" },
    { "name": "context7-plugin", "source": "plugin", "url": "https://mcp.context7.com/mcp?client=claude-code-plugin" },
    { "name": "chrome-devtools", "source": "plugin", "command": ["npx", "chrome-devtools-mcp@1.11.0"] },
    { "name": "playwright", "source": "user", "command": ["npx", "-y", "@playwright/mcp@0.0.86"] },
    { "name": "github", "source": "plugin", "url": "https://api.githubcopilot.com/mcp/" },
    { "name": "gmail", "source": "connector", "url": "https://gmailmcp.googleapis.com/mcp/v1" },
    { "name": "google-calendar", "source": "connector", "url": "https://calendarmcp.googleapis.com/mcp/v1" },
    { "name": "google-drive", "source": "connector", "url": "https://drivemcp.googleapis.com/mcp/v1" },
    { "name": "google-docs", "source": "connector", "url": "https://docsmcp.googleapis.com/mcp/v1" },
    { "name": "google-sheets", "source": "connector", "url": "https://sheetsmcp.googleapis.com/mcp/v1" },
    { "name": "google-slides", "source": "connector", "url": "https://slidesmcp.googleapis.com/mcp/v1" },
    { "name": "excalidraw", "source": "connector", "url": "https://mcp.excalidraw.com/mcp" },
    { "name": "claude-docs", "source": "connector", "url": "https://api.anthropic.com/v1/pages/mcp" }
  ]
  ```
  Ruling: `source` gains a fourth value, `project` (a project's `.mcp.json` brings it), for
  context7's hosted URL; `install` and `repin` skip it like `plugin`. The spec named three
  values and listed this entry as a catalogue entry; cost if wrong: one word in the catalogue.
- **The rendered policy**, `mcp/managed-settings.json`: the existing format, one line per
  catalogue entry in catalogue order (`    { "serverCommand": ["npx", "-y", "…"] }` or
  `    { "serverUrl": "…" }`, values JSON-encoded ASCII), between
  `"allowManagedMcpServersOnly": true,` and `"deniedMcpServers": []`. This is byte for byte the
  render setup-dev-linux-wsl's `script/agent-policy` produces.
- **Catalogue rules** (in addition to the existing ones on the rendered policy):
  - top level is a list; each entry's keys are exactly `{name, source, command}` or
    `{name, source, url}`;
  - `name` matches `^[a-z0-9][a-z0-9-]*$` and is unique;
  - `source` is one of `user`, `plugin`, `connector`, `project`; a `connector` has a `url`;
  - command and URL rules are the existing ones (pinned npx/uvx specs; no `*` in a non-loopback
    URL; plaintext `http` only on loopback; no wildcard loopback port).
- **Local file:** `${MCP_LOCAL_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/setup-dev-mac/mcp-local.json}`,
  a JSON array in the catalogue's shape; `source` may be omitted and means `user`. Same rules,
  plus: a name must not equal a catalogue name; a loopback `http` URL needs an explicit numeric
  port. Absent file: nothing local.
- **Policy directory:** `${MCP_POLICY_DIR:-/Library/Application Support/ClaudeCode}`.
  Managed file `managed-settings.json`; drop-in `managed-settings.d/50-local.json`; suspension
  directory `suspended/`. `MCP_POLICY_DIR` is a test override; when it is set, the macOS check
  is skipped.
- **Drop-in content:** `{`, `  "allowedMcpServers": [`, the local entries in the policy line
  format joined by `,\n`, `  ]`, `}`, trailing newline.
- **Suspension files:** `suspended/managed-settings.json.<UTC yyyymmddThhmmssZ>` and, when a
  drop-in was installed, `suspended/50-local.json.<same stamp>`.
- **Exact messages:**
  - suspended verify (exit 1): `Claude Code MCP policy SUSPENDED since <yyyy-mm-ddThh:mm:ssZ>; run script/mcp policy resume`
  - suspend confirmation: `Suspend the MCP policy? Claude Code will load any MCP server until you run script/mcp policy resume.`
  - install refused: `<name> is not in the installed policy; run script/mcp policy apply first.`
  - not installable: `<name> is brought by <its plugin|claude.ai|a project's .mcp.json>; there is nothing to install.`
  - not repinnable: `<name> has no version to pin` (URL entries), `<name>'s pin follows its plugin`
    (plugin), `<name> is machine-local; edit <local file>` (local entries).
  - repin footer: `Make the same change in setup-dev-win (mcp\catalogue.json) and setup-dev-linux-wsl (mcp/catalogue.json):`
    then one `  <name> <old> -> <new>` line each.
- **`versions` lines** (one per entry, read-only, exit 0):
  `current  <name> <version>` / `behind   <name> <pinned> -> <latest>` /
  `unknown  <name> <pinned> (registry unreachable)` / `no pin   <name> (url)`; plugin entries
  end with ` (pin follows the plugin)`. Registries: npm `https://registry.npmjs.org/<package>`
  (`dist-tags.latest`), PyPI `https://pypi.org/pypi/<package>/json` (`info.version`).
- **`list` columns** (tab-separated, header line `NAME	SOURCE	ORIGIN	ENTRY	REGISTERED`):
  ORIGIN `catalogue|local`; ENTRY the command joined by spaces or the URL; REGISTERED
  `yes|differs|no` for `user` entries (from `mcpServers` in `${CLAUDE_CONFIG_FILE:-$HOME/.claude.json}`),
  `-` otherwise.
- **Repository rules:** `#!/usr/bin/env bash`, `set -Eeuo pipefail`, shfmt `-i 2 -ci`,
  `((!x))`; `./script/test` passes before every commit (run with `REQUIRE_LINTERS=1
  REQUIRE_CHEZMOI=1` before the final commit of each task); commits end with
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; push to `mcp-catalogue-local` only.

## Review Focus

1. **The rendered policy drifts from the catalogue** (a hand edit to one file). A test fails
   when `mcp/managed-settings.json` differs from the render. Task 1.
2. **A bad local file installs anyway** (wildcard, unpinned npx, name colliding with the
   catalogue, `http://` to a non-loopback host). `policy apply` refuses, names the entry, and
   writes nothing. Task 2.
3. **Suspend leaves a half state** (managed file moved, drop-in not, or the reverse), or
   `resume` restores the moved copy instead of the reviewed state. Task 2 tests both files
   and that `resume` installs the declared render.
4. **`repin` rewrites the wrong argument or the formatting** (e.g. `@scope/name@1` → scope
   mangled). Task 3: a scoped package repins only its version and the file stays canonical.
5. **`install` registers a server the installed policy refuses**, leaving a silently blocked
   entry. Task 3: refused with the exact message, and fake `claude` is never called.

---

### Task 1: The named catalogue renders the policy

**Files:**
- Create: `mcp/catalogue.json`, `script/lib/mcp_catalogue.py`
- Modify: `mcp/managed-settings.json` (the render), `tests/mcp-policy.sh`, `script/update-report`
  (its MCP rows read the catalogue)

**Interfaces:**
- Produces, `python3 script/lib/mcp_catalogue.py <subcommand>`:
  - `validate FILE [--local --catalogue CAT]` → exit 0, or exit 1 with
    `FILE: catalogue validation failed` and `  - <entry>: <problem>` lines on stderr;
  - `render-policy FILE` → the managed file text on stdout;
  - `render-dropin FILE` → the drop-in text on stdout;
  - `canonical FILE` → the file re-serialised in the catalogue formatting on stdout;
  - `rows FILE [--origin catalogue|local]` → one TSV line per entry:
    `name, source, kind (command|url), entry, registry (npm|pypi|-), package, version, origin`;
  - `set-version FILE NAME VERSION` → rewrites FILE in place, replacing only the version of the
    pinned package spec of NAME, in canonical formatting.

- [ ] **Step 1: Write the failing tests** in `tests/mcp-policy.sh`:
  - `render-policy mcp/catalogue.json` equals `mcp/managed-settings.json` byte for byte;
  - `canonical mcp/catalogue.json` equals the file byte for byte;
  - the catalogue has the 19 names of Global Constraints, in order;
  - one-defect fixtures, each refused with its word in the message: duplicate name
    (`duplicate`), bad name `Bad_Name` (`name`), source `cli` (`source`), connector with a
    command (`connector`), entry with both command and url (`keys`), `npx -y pkg@latest`
    (`unpinned`), `https://*.example.com/mcp` (`wildcard`);
  - `rows` on the catalogue prints `playwright	user	command	npx -y @playwright/mcp@0.0.86	npm	@playwright/mcp	0.0.86	catalogue`;
  - the existing policy validator still runs on the rendered file (unchanged checks).
- [ ] **Step 2:** `bash tests/mcp-policy.sh` FAILS.
- [ ] **Step 3: Implement** `script/lib/mcp_catalogue.py`, the catalogue, and the render.
  `script/update-report`'s MCP block reads `mcp/catalogue.json` (`command` → registry rows as
  now; `url` → the existing `url` row).
- [ ] **Step 4:** `./script/test` PASSES.
- [ ] **Step 5: Commit** `feat: mcp/catalogue.json names the MCP servers and renders the policy`; push.

### Task 2: `script/mcp policy`, local drop-in, suspend and resume

**Files:**
- Create: `script/mcp`, `tests/mcp.sh`
- Delete: `script/mcp-policy`
- Modify: `script/hardening-check` (calls `script/mcp policy verify`; fail text `MCP policy is
  missing, drifted or suspended; run script/mcp policy verify.`), `justfile` (recipes
  `mcp-policy` and `mcp-verify` call `script/mcp policy apply` / `policy verify`),
  `script/test` (adds `mcp`)

**Interfaces:**
- Consumes: Task 1's `validate`, `render-policy`, `render-dropin`.
- Produces: `script/mcp policy apply|verify|diff|dry-run|suspend|resume`, behaviour per the
  spec section 2 and 3 and Global Constraints. `apply` also clears a suspension; `resume`
  refuses when not suspended (`The MCP policy is not suspended.`); `suspend` refuses when
  nothing is installed (`No MCP policy is installed; nothing to suspend.`) or when already
  suspended. Writes use `sudo install -m 644 -o root -g wheel`, `sudo mv`, `sudo rm`.
  Snapshots of a replaced or removed file go to the existing state directory as now.

- [ ] **Step 1: Write the failing tests** in `tests/mcp.sh` (fake `sudo` that drops `-o/-g`
  and runs the rest; `MCP_POLICY_DIR`, `MCP_LOCAL_FILE`, `XDG_CONFIG_HOME` in a temp dir;
  `ASSUME_YES=1`):
  - `apply` with no local file: managed file equals the render, no drop-in; `verify` exit 0;
  - `apply` with a local file (`bi-toolbox` at `http://127.0.0.1:5055/mcp`): drop-in equals
    `render-dropin`; `verify` exit 0; local file then deleted → `verify` exit 1 naming the
    drop-in; `apply` removes it;
  - bad local files (wildcard; unpinned npx; name `atlassian`; `http://example.com/mcp`;
    `http://127.0.0.1/mcp` with no port): `apply` exits non-zero, names the entry, and the
    policy directory is unchanged;
  - `suspend`: managed file and drop-in moved to `suspended/` with one shared stamp; `verify`
    exit 1 with the exact SUSPENDED message; a second `suspend` refuses;
  - `resume`: managed file equals the declared render (not the moved copy: the test edits the
    moved copy first), drop-in restored from the local file, `suspended/` gone, `verify` exit 0;
  - `resume` when not suspended refuses; `suspend` with nothing installed refuses;
  - `git grep -n 'script/mcp-policy' -- ':!docs/superpowers' ':!docs/DECISIONS.md'` is empty.
- [ ] **Step 2:** `bash tests/mcp.sh` FAILS.
- [ ] **Step 3: Implement.**
- [ ] **Step 4:** `./script/test` PASSES.
- [ ] **Step 5: Commit** `feat: script/mcp policy replaces mcp-policy; local drop-in; suspend and resume`; push.

### Task 3: `list`, `install`, `versions`, `repin`

**Files:**
- Modify: `script/mcp`, `tests/mcp.sh`

**Interfaces:**
- Consumes: Task 1's `rows`, `set-version`, `render-policy`; Task 2's policy paths.
- Produces: `script/mcp list`, `script/mcp install NAME...|--all`,
  `script/mcp versions`, `script/mcp repin NAME...|--all [--dry-run]`. `--all` means every
  `user`-source entry (install: catalogue and local; repin: catalogue npx/uvx only). An unknown
  NAME dies `Unknown MCP server: <name>`. `install` adds with
  `claude mcp add -s user NAME -- <command...>` or
  `claude mcp add --transport http -s user NAME URL`, and first runs
  `claude mcp remove -s user NAME` when the registration differs. `repin` runs
  `tests/mcp-policy.sh` after rewriting and re-rendering, prints the footer and
  `Next: commit, then script/mcp policy apply && script/mcp install <names>`; it never commits.

- [ ] **Step 1: Write the failing tests** (fake `claude` logs argv to a file; a fake
  `~/.claude.json` via `CLAUDE_CONFIG_FILE`; fake `curl` answers from fixture JSON per URL;
  the catalogue copied to a temp repo copy so `repin` never edits the real one):
  - `list`: header, 19 catalogue rows, a local row with ORIGIN `local`; `playwright`
    REGISTERED `no`, `atlassian` `yes` when the fake config has it with the same URL, `differs`
    with another URL; `gmail` REGISTERED `-`;
  - `install playwright` with the policy applied: one `claude mcp add -s user playwright -- npx -y @playwright/mcp@0.0.86`;
    registered with another command → a `remove` then the `add`; already equal → no call;
  - `install playwright` with no policy installed → the exact refusal, no `claude` call;
  - `install gmail` → the "brought by claude.ai" message; `install chrome-devtools` → "its plugin";
  - `versions`: `behind   playwright 0.0.86 -> 0.0.90` when npm answers 0.0.90; `current`
    when equal; `unknown` when curl fails; `no pin   atlassian (url)`; chrome-devtools line
    ends `(pin follows the plugin)`;
  - `repin playwright`: catalogue line now `@playwright/mcp@0.0.90`, file canonical,
    `managed-settings.json` re-rendered, footer printed; `repin context7` keeps the scope
    `@upstash/context7-mcp@` and changes only the version; `--dry-run` changes nothing;
    `repin chrome-devtools` and `repin atlassian` refuse with their messages.
- [ ] **Step 2:** `bash tests/mcp.sh` FAILS.
- [ ] **Step 3: Implement.**
- [ ] **Step 4:** `./script/test` PASSES.
- [ ] **Step 5: Commit** `feat: script/mcp list, install, versions and repin`; push.

### Task 4: Records

**Files:**
- Modify: `docs/DECISIONS.md` (new `## ADR-060: The mcp command, a named catalogue,
  machine-local servers and suspend`), `docs/OPERATIONS.md` (the MCP section: every command,
  the local file, suspend/resume, the typical flow, the operator steps for Playwright),
  `mcp/README.md` (catalogue.json is the source; managed-settings.json is its render; the
  table gains the 13 entries), `docs/NEW-MACHINE.md`, `AGENTS.md` (Sources of truth:
  `mcp/catalogue.json`; the security invariant line keeps ADR-029's rule), `TASKS.md`
  (acceptance items: the spec's four acceptance checks on this Mac, and the context7 query
  string ruling to settle).

- [ ] **Step 1: Write the records.** ADR-060: why (spec), the three approaches, the catalogue
  shape and the `project` ruling, the local file and drop-in, suspend semantics and that
  verify fails while suspended, the command surface, that ADR-029's pinning and no-wildcard
  rules are unchanged, and that the two context7 URLs stay until acceptance shows which one
  Claude Code matches.
- [ ] **Step 2:** `REQUIRE_LINTERS=1 REQUIRE_CHEZMOI=1 ./script/test` PASSES, and
  `git grep -n 'mcp-policy' -- ':!docs/superpowers' ':!docs/DECISIONS.md' ':!tests/mcp-policy.sh'`
  shows only `just mcp-policy` recipe mentions and `tests/mcp-policy.sh` references.
- [ ] **Step 3: Commit** `docs: ADR-060, the mcp command`; push.
