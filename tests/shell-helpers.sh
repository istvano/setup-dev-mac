#!/usr/bin/env bash
# Git shortcut parity between the two shells: the zsh aliases and the fish abbreviations
# are the same set (ADR-056).
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/lib.sh
source "$ROOT/tests/lib.sh"

ZSH_ALIASES="$ROOT/chezmoi/dot_config/zsh/git-aliases.zsh"
FISHRC="$ROOT/chezmoi/dot_config/fish/config.fish.tmpl"

zsh_set="$(sed -nE "s/^alias ([a-z]+)='(.*)'$/\1=\2/p" "$ZSH_ALIASES" | sort)"
fish_set="$(sed -nE "s/^[[:space:]]*abbr -a ([a-z]+) '(.*)'$/\1=\2/p" "$FISHRC" | sort)"
[[ -n "$zsh_set" && "$zsh_set" == "$fish_set" ]] || {
  printf 'Git shortcuts differ between shells.\nzsh:\n%s\nfish:\n%s\n' "$zsh_set" "$fish_set" >&2
  exit 1
}
assert_match '^alias gst=' "$ZSH_ALIASES"

# proxyon/proxyoff are not part of this repository (ADR-056 amendment, 2026-11-29).
for removed in chezmoi/dot_config/zsh/proxy.zsh chezmoi/dot_local/bin/executable_proxy-settings \
  chezmoi/dot_config/fish/functions/proxyon.fish chezmoi/dot_config/fish/functions/proxyoff.fish; do
  [[ ! -e "$ROOT/$removed" ]] || {
    printf 'shell-helpers test: %s is back; ADR-056 removed the proxy helpers.\n' "$removed" >&2
    exit 1
  }
done

echo 'shell-helpers tests passed.'
