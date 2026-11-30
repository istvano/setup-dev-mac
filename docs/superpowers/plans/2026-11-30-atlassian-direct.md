# Atlassian by URL (setup-dev-mac) — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The catalogue allows Atlassian by its exact URL instead of through `mcp-remote`. The
validator refuses any wildcard URL, and update-report says it did not check the URL entry.

**Architecture:** This is a one-entry change to `mcp/managed-settings.json`, plus:
- one new rule in the policy validator inside `tests/mcp-policy.sh`;
- one new branch in the "Pinned packages" loop of `script/update-report`;
- the records.

**Tech Stack:** Bash 5, the Python 3 validator embedded in `tests/mcp-policy.sh`, `./script/test`.

**Spec:** `docs/superpowers/specs/2026-11-30-atlassian-direct-design.md`

## Global Constraints

- The URL is exactly `https://mcp.atlassian.com/v2/mcp`. The entry is
  `{ "serverUrl": "https://mcp.atlassian.com/v2/mcp" }`.
- The entry is the fifth in `allowedMcpServers`: after
  `@modelcontextprotocol/server-sequential-thinking@2.2.0` and before
  `slack-mcp-server@1.3.0`. The other five entries are unchanged.
- Keep the file's existing one-entry-per-line formatting.
- `allowManagedMcpServersOnly: true` and `deniedMcpServers: []` are unchanged.
- No `mcp-remote` string remains anywhere outside `docs/superpowers/` and the new ADR's history
  paragraph.
- The update-report line, exactly: `not checked: https://mcp.atlassian.com/v2/mcp (remote URL, no version pin)`.
- Repository rules apply: AGENTS.md shell standards, shfmt `-i 2 -ci`, and
  `REQUIRE_LINTERS=1 REQUIRE_CHEZMOI=1 ./script/test` before every commit.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Push to
  `atlassian-direct` only.

## Review Focus

1. **A wildcard sneaks into a URL entry.** For example `https://*.atlassian.com/*` or
   `https://mcp.atlassian.com/*`: either would let any Atlassian-hosted path or subdomain load.
   The validator must reject a `*` anywhere in a non-loopback `serverUrl`. Test in Task 1.
2. **The validator's rejection proof stops proving the new rule.** The existing must-reject
   fixture already fails for other reasons, so a new bad entry added to it proves nothing. The
   wildcard rule needs its own single-entry fixture. Test in Task 1.
3. **update-report goes silent on the URL entry.** Today an entry with no `serverCommand` is
   skipped with no output. It must print the `not checked:` line instead. Verified in Task 1
   by a run on this Mac.
4. **The declared policy no longer passes.** `https://mcp.atlassian.com/v2/mcp` must pass the
   existing rules: https and not loopback. Test in Task 1 (the real-file check).

---

### Task 1: The URL entry, the wildcard rule, update-report

**Files:**
- Modify `mcp/managed-settings.json` (line 8).
- Modify `tests/mcp-policy.sh`:
  - the validator's `serverUrl` branch;
  - a new negative fixture after the existing self-test;
  - a declared-entry assertion after the real-file check.
- Modify `script/update-report`:
  - the Python generator emits a row for each `serverUrl` entry;
  - the `while` loop handles that row.

**Interfaces:**
- Produces: the generator's new row is `url<TAB><the URL><TAB>` (empty third field). The loop's
  `case` gains `url)`, which prints the Global Constraints line with
  `printf 'not checked: %s (%s)\n'` and `continue`s. It makes no network request.

- [ ] **Step 1: Write the failing tests** in `tests/mcp-policy.sh`.
  - After the existing must-reject block, run the validator against a fixture holding exactly
    `{"allowManagedMcpServersOnly": true, "allowedMcpServers": [{"serverUrl": "https://*.atlassian.com/*"}], "deniedMcpServers": []}`.
    It must exit non-zero, and its stderr must contain `wildcard`.
  - Do the same for `[{"serverUrl": "https://mcp.atlassian.com/*"}]`.
  - Add an assertion on the real file: `allowedMcpServers[4]` is exactly
    `{"serverUrl": "https://mcp.atlassian.com/v2/mcp"}`, and `mcp/managed-settings.json` does
    not contain `mcp-remote`. Use python3 or jq, whichever the file already uses.
- [ ] **Step 2: Run** `bash tests/mcp-policy.sh`. **Expected:** FAIL. The wildcard fixtures are
  accepted, and entry 4 is still the mcp-remote command.
- [ ] **Step 3: Implement.**
  - In the validator's `serverUrl` branch, append an error containing the word `wildcard` when
    `*` is in the value and the host is not loopback. Keep the existing loopback-port message
    for the loopback case.
  - Replace line 8 of `mcp/managed-settings.json` with the Global Constraints entry.
  - In `script/update-report`, emit and handle the `url` row as in Interfaces.
- [ ] **Step 4: Run** `REQUIRE_LINTERS=1 REQUIRE_CHEZMOI=1 ./script/test`. **Expected:** PASS.
  Then run `./script/update-report 2>&1 | grep -F 'not checked: https://mcp.atlassian.com/v2/mcp (remote URL, no version pin)'`.
  **Expected:** one line. It needs network, and this machine is macOS.
- [ ] **Step 5: Commit**
  `feat: allow Atlassian by URL; drop mcp-remote from the MCP catalogue` and push.

### Task 2: Records

**Files:**
- Modify `docs/DECISIONS.md`: a new `## ADR-059: Atlassian by URL; mcp-remote removed`.
- Modify `mcp/README.md`:
  - the trust table row;
  - the "Jira goes through…" paragraph;
  - the "Versions were checked…" date line, which stays 2026-11-30.
- Modify `docs/OPERATIONS.md`, the MCP section: step 3 names a first-party remote server as
  the other `serverUrl` case; add the operator migration steps.
- Modify `TASKS.md`: only if it lists MCP work this changes.

- [ ] **Step 1: Write the records** from the spec and the code as built. Quote the exact strings.
  - **ADR-059:**
    - The 2026-11-30 review of mcp-remote 0.17.2, in one paragraph: no malicious code, no
      telemetry. One Medium: the proactive refresh does not check the issuer
      (`src/lib/node-oauth-client-provider.ts` `doRefreshTokens`). Lows: the config
      directory is 0755, and the callback has no Host check.
    - The 2026-08 change of maintainer.
    - The v2 endpoint facts from the spec's "Verified" section.
    - The 2027-03-01 date.
    - Approaches A, B and C, with A chosen.
    - The new wildcard rule.
    - The acceptance steps.
    - It supersedes ADR-029 only where ADR-029 lists the Atlassian command.
  - **README table row:** `https://mcp.atlassian.com/v2/mcp` | Atlassian, direct (`serverUrl`) |
    Jira and Confluence; Claude Code signs in itself.
  - **README paragraph:**
    - Claude Code connects and signs in itself: OAuth with dynamic registration and PKCE S256.
    - Tokens are held by Claude Code, not by a third-party package.
    - The exact URL is the match. A wildcard is refused.
  - **OPERATIONS migration steps:**
    - `claude mcp remove atlassian` for any old `mcp-remote` entry, in the scope it was added.
    - `claude mcp add --transport http -s user atlassian https://mcp.atlassian.com/v2/mcp`
    - `claude mcp login atlassian`
    - `rm -rf ~/.mcp-auth`, after the login works.
- [ ] **Step 2: Run** `REQUIRE_LINTERS=1 REQUIRE_CHEZMOI=1 ./script/test`. **Expected:** PASS.
  Then run `git grep -n mcp-remote -- ':!docs/superpowers'`. **Expected:** only ADR-059's
  history lines.
- [ ] **Step 3: Commit** `docs: ADR-059, Atlassian by URL` and push.
