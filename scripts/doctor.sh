#!/usr/bin/env bash
# Local health check: reports missing prerequisites, Brewfile drift, dotfiles,
# and the private agent-skills library. Exits non-zero only on hard failures.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR" || exit
HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
SKILLS_REPO="${SKILLS_REPO:-$HOME/Projects/BWO-AgentSkills}"

fail=0
warn=0

ok()   { printf '  ✅ %s\n' "$*"; }
bad()  { printf '  ❌ %s\n' "$*"; fail=$((fail + 1)); }
note() { printf '  ⚠️  %s\n' "$*"; warn=$((warn + 1)); }

echo "== Prerequisites"
[[ "$(uname -s)" == "Darwin" ]] && ok "macOS" || bad "macOS required"
if xcode-select -p >/dev/null 2>&1; then
  ok "Xcode Command Line Tools"
else
  bad "Xcode Command Line Tools missing: xcode-select --install"
fi
if command -v brew >/dev/null 2>&1; then
  ok "Homebrew ($(brew --prefix))"
else
  bad "Homebrew missing"
fi
for tool in git stow; do
  if command -v "$tool" >/dev/null 2>&1; then ok "$tool"; else bad "$tool missing"; fi
done
for tool in shellcheck gh direnv; do
  if command -v "$tool" >/dev/null 2>&1; then ok "$tool"; else note "$tool missing (optional)"; fi
done

echo "== Brewfile"
if command -v brew >/dev/null 2>&1; then
  for kind in brews casks mas; do
    if brew bundle list --file=./Brewfile --"$kind" >/dev/null 2>&1; then
      ok "Brewfile parses ($kind)"
    else
      bad "Brewfile failed to parse ($kind)"
    fi
  done
  missing="$(brew bundle check --file=./Brewfile --verbose 2>&1 | grep -c 'needs to be installed' || true)"
  if [[ "${missing:-0}" -gt 0 ]]; then
    note "$missing Brewfile entries missing or outdated (run: brew bundle --file=./Brewfile)"
  else
    ok "Brewfile satisfied"
  fi
fi

echo "== Dotfiles"
for rel in .zshrc .vimrc .gitconfig .config/nvim .config/aerospace .config/ghostty; do
  path="$HOME/$rel"
  if [[ -L "$path" ]]; then
    ok "$rel linked"
  elif [[ -e "$path" ]]; then
    note "$rel exists but is not stow-managed"
  else
    note "$rel missing"
  fi
done

echo "== Agent skills"
if [[ -x "$SKILLS_REPO/scripts/install.sh" ]]; then
  count="$(find "$SKILLS_REPO/skills" -maxdepth 2 -name SKILL.md 2>/dev/null | wc -l | tr -d ' ')"
  ok "library at $SKILLS_REPO ($count skills)"
  for root in "$HERMES_HOME/skills" "$HOME/.claude/skills" "$HOME/.pi/agent/skills"; do
    if [[ -d "$root" ]]; then
      count="$(find -L "$root" -name SKILL.md 2>/dev/null | wc -l | tr -d ' ')"
      links="$(find "$root" -type l 2>/dev/null | wc -l | tr -d ' ')"
      ok "${root/#$HOME/~}: $count skills ($links linked)"
    else
      note "$root not created yet"
    fi
  done
else
  note "private library missing: gh repo clone BenWaraiotoko/BWO-AgentSkills \"$SKILLS_REPO\""
fi

echo
echo "$fail failure(s), $warn warning(s)"
[[ $fail -eq 0 ]]
