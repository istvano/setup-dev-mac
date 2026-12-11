# MCP policy

`catalogue.json` is the source of truth: a named list of every allowed server, each with a
`source` (`user`, `plugin`, `connector` or `project`) saying who brings it.
`managed-settings.json` is its render, committed so the reviewed policy is visible, and a test
fails when the two differ. Do not edit the render by hand. `script/mcp policy apply` installs it
verbatim to `/Library/Application Support/ClaudeCode/managed-settings.json` — the managed
settings tier, which no user, project or local setting can override. Servers that exist on one
machine only go in an untracked `~/.config/setup-dev-mac/mcp-local.json`, installed as a
`managed-settings.d` drop-in. See ADR-060 and [Operations](../docs/OPERATIONS.md#mcp-servers).

It contains no comments on purpose. Claude Code validates this file, and an
unrecognised key risks being rejected, so the explanation lives here instead.

## Why this file exists

An MCP server is arbitrary code with tool access to the machine. The usual way
to run one is `npx -y some-package@latest`, which downloads and executes
unpinned remote code with full user privileges every time an agent starts. That
contradicts ADR-006 and the rule in `AGENTS.md` against unreviewed remote-script
execution. See ADR-029.

## The rules this file follows

`allowManagedMcpServersOnly` is `false`, written out (ADR-061). The allowlist is a
soft one: Claude Code merges `allowedMcpServers` entries from user, project and local
settings into it, which is how a project allows its own server (see
[Operations](../docs/OPERATIONS.md#project-servers)). The cost is stated in the ADR:
any settings file Claude Code reads can widen the list, so this file is the reviewed
baseline, not a boundary. A `deniedMcpServers` entry in managed or user settings still
blocks a server whatever allows it.

The rules below are checked for this file and for the machine-local file. Nothing
checks an entry a project adds in its own settings.

**Use `serverCommand` or `serverUrl` only.** `serverName` is not a security
control — it is a label the user assigns, so any server can be called `github`.
`tests/mcp-policy.sh` rejects a `serverName` entry in the allowlist because
accepting one would give false assurance.

**`serverCommand` matches exactly**, every argument in order:
`["npx","-y","server"]` does not match `["npx","-y","server","--flag"]`. That
exactness is the lever. Allowlist a pinned command and every unpinned variant
fails the policy, which turns ADR-006 from a principle into a check.

An empty `allowedMcpServers` array means no servers are permitted, and that was the starting
point — the array is no longer empty. Nineteen entries are allowlisted; see the table below for
what each is and how far it is trusted. Adding one remains a deliberate act, and removing
them all is a valid fail-closed state rather than a broken file.

Because an empty array also makes the validation loop in `tests/mcp-policy.sh` execute zero
times, that test additionally runs against a fixture that must be rejected — otherwise
emptying this file would silently retire every rule it enforces.

## Two kinds of entry

A server run directly is a stdio command, so it is allowlisted by
`serverCommand` with an explicit version.

A server run under ToolHive is exposed over HTTP on loopback, so it is
allowlisted by `serverUrl`. Give it a fixed port with `thv run --proxy-port`;
a wildcard port would permit any local listener and is rejected. Use
`127.0.0.1` rather than `localhost`, because URL matching is on the literal
host.

## What is allowlisted, and how far each one is trusted

Versions were checked against npm and PyPI on 2026-11-30. Every entry is pinned, so
`npx`/`uvx` fetch that exact release rather than whatever upstream publishes next.

| Entry | Provenance | Notes |
|---|---|---|
| `@upstash/context7-mcp@4.9.1` | Upstash | Library documentation lookup. Read-only. |
| `mcp-server-fetch@2026.11.27` | Anthropic reference (PyPI) | URL retrieval. Read-only. |
| `mcp-server-git@2026.11.27` | Anthropic reference (PyPI) | Launched with no `--repository`, so the repository is chosen per call rather than pinned into this file. Adding `--repository <path>` here would scope it to one checkout, at the cost of a machine-specific absolute path in a committed file. |
| `@modelcontextprotocol/server-sequential-thinking@2.2.0` | Anthropic reference | Reasoning aid. No I/O. |
| `https://mcp.atlassian.com/v2/mcp` | Atlassian, direct (`serverUrl`) | Jira and Confluence; Claude Code signs in itself. |
| `slack-mcp-server@1.3.0` | **Third party** | See the warning below. |
| `https://mcp.context7.com/mcp` | Upstash, hosted (`project`) | The URL a project's `.mcp.json` names. |
| `https://mcp.context7.com/mcp?client=claude-code-plugin` | Upstash, hosted (`plugin`) | The URL the context7 plugin uses. One of the two context7 URLs goes once acceptance shows which one Claude Code matches. |
| `chrome-devtools-mcp@1.11.0` | Google Chrome DevTools (`plugin`) | The plugin's exact command; its pin follows the plugin. |
| `@playwright/mcp@0.0.86` | Microsoft | Browser automation, registered by `script/mcp install playwright`. The plugin's `@latest` stays refused. |
| `https://api.githubcopilot.com/mcp/` | GitHub (`plugin`) | Needs `GITHUB_PERSONAL_ACCESS_TOKEN` to connect. |
| Gmail, Google Calendar, Drive, Docs, Sheets, Slides | Google, via claude.ai (`connector`) | `https://<service>mcp.googleapis.com/mcp/v1`, read with `claude mcp list` on 2026-12-02. |
| `https://mcp.excalidraw.com/mcp` | Excalidraw, via claude.ai (`connector`) | Diagrams. |
| `https://api.anthropic.com/v1/pages/mcp` | Anthropic, via claude.ai (`connector`) | Claude Docs. |

Canva stays blocked and CodeRabbit is not allowed, both by decision (ADR-060).

**Jira goes through Atlassian's own remote server.** Claude Code connects and signs in
itself: OAuth with dynamic client registration and PKCE S256. The tokens are held by Claude
Code, not by a third-party package. The exact URL is the match, and a wildcard in it is
refused. See ADR-059 for the review that led here.

**Slack is the weak entry, deliberately recorded as such.** There is no official Slack
remote MCP endpoint that could be verified — `slack.com/api/mcp` answers
`{"ok":false,"error":"unknown_method"}` and `mcp.slack.com` merely redirects to a workspace
subdomain — and the former official package, `@modelcontextprotocol/server-slack`, is
marked on npm as *"Package no longer supported"*. So `slack-mcp-server` is community code
that will hold a Slack token and can read workspace history. It is pinned, which bounds
*which* code runs, but pinning is not review. Read its source at the pinned version before
authenticating it, or drop the entry and keep Slack on the claude.ai connector instead.

`@modelcontextprotocol/server-github` is deliberately absent for the same reason: npm marks
it no longer supported.

**The claude.ai connectors are governed too.** With the policy installed, a new session
printed "claude.ai MCP servers blocked by enterprise policy" and loaded only Atlassian, so a
connector must be in the catalogue (`source` `connector`) to load. That is why the Google
connectors, Excalidraw and Claude Docs are listed above.

## Adding a server

The full workflow, including inspection and pinning, is in
[Operations](../docs/OPERATIONS.md#mcp-servers). In short: inspect it, pin it,
add it to `catalogue.json` (or the local file), apply the policy, then point the client at it.

Apply the policy *before* registering the client. A server that no allowlist entry
matches (here, in the local file or in a settings file) will not load even once the
client is configured to use it.

## toolhive.lock

ToolHive is optional and is not installed by default. This file pins the release
that `script/install-toolhive` will fetch if you choose to run it, and nothing
else depends on it: `script/update-report` skips its version check unless `thv`
is actually installed, and the test suite treats a missing lock as valid.

It is deliberately not installed through Homebrew, so this file is the only
record of which build is trusted and `brew upgrade` will never move it.
