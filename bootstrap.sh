#!/usr/bin/env bash

# Exit on error, but handle errors gracefully where needed
set -eo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_success() { echo -e "${GREEN}✅ $1${NC}"; }
log_warning() { echo -e "${YELLOW}⚠️  $1${NC}"; }
log_error() { echo -e "${RED}❌ $1${NC}"; }
log_info() { echo -e "ℹ️  $1"; }

# Install Xcode Command Line Tools if not already installed
if ! xcode-select -p &>/dev/null; then
  echo "Installing Xcode Command Line Tools..."
  xcode-select --install
  echo "Waiting for Xcode Command Line Tools installation..."
  until xcode-select -p &>/dev/null; do
    sleep 5
  done
  log_success "Xcode Command Line Tools installed"
else
  log_success "Xcode Command Line Tools already installed"
fi

# Install Homebrew if not already installed
if ! command -v brew &>/dev/null; then
  echo "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  log_success "Homebrew installed"
fi

# Resolve the Homebrew prefix for both Apple Silicon (/opt/homebrew) and Intel (/usr/local)
BREW_BIN="$(command -v brew || true)"
if [[ -z "$BREW_BIN" ]]; then
  for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$candidate" ]]; then
      BREW_BIN="$candidate"
      break
    fi
  done
fi
if [[ -z "$BREW_BIN" ]]; then
  log_error "Homebrew not found after installation"
  exit 1
fi

# Persist shellenv once, without duplicating the line on re-runs
if ! grep -qF "$BREW_BIN shellenv" "$HOME/.zprofile" 2>/dev/null; then
  printf 'eval "$(%s shellenv)"\n' "$BREW_BIN" >> "$HOME/.zprofile"
fi

# Always ensure Homebrew is in PATH for this session
eval "$("$BREW_BIN" shellenv)"

# Update Homebrew before installing packages
echo "Updating Homebrew..."
brew update

# Install applications via Brewfile
if [[ -f ./Brewfile ]]; then
  echo "Installing applications from Brewfile..."
  echo "(Already installed packages will be skipped)"

  # Continue on errors (some packages may fail if not signed into App Store, etc.)
  if ! brew bundle --file=./Brewfile; then
    log_warning "Some Brewfile packages failed to install"
    log_info "This is often due to: Mac App Store sign-in required, or packages already installed differently"
    log_info "You can re-run this script safely - it will skip already installed packages"
  else
    log_success "Brewfile packages installed"
  fi
else
  log_error "Brewfile not found in current directory"
  exit 1
fi

# Install Pi coding agent (https://pi.dev) - no Homebrew formula
if command -v pi &>/dev/null; then
  log_success "Pi coding agent already installed"
elif command -v npm &>/dev/null; then
  echo "Installing Pi coding agent..."
  if npm install -g @earendil-works/pi-coding-agent; then
    log_success "Pi coding agent installed"
  else
    log_warning "Failed to install Pi coding agent"
    log_info "Install manually: curl -fsSL https://pi.dev/install.sh | sh"
  fi
else
  log_warning "npm not available - skipping Pi coding agent"
  log_info "After Node is installed, run: npm install -g @earendil-works/pi-coding-agent"
fi

# Install Oh My Zsh if not already installed
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  echo "Installing Oh My Zsh..."
  sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended
  echo "Removing default .zshrc so stow can manage it..."
  rm -f ~/.zshrc
  log_success "Oh My Zsh installed"
else
  log_success "Oh My Zsh already installed"
fi

# Install Powerlevel10k theme for Oh My Zsh
if [[ ! -d "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k" ]]; then
  echo "Installing Powerlevel10k theme..."
  git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k"
  log_success "Powerlevel10k installed"
else
  log_success "Powerlevel10k already installed"
fi

# Ensure pipx binaries are in PATH
export PATH="$HOME/.local/bin:$PATH"

# Install SuperClaude Framework
if command -v superclaude &>/dev/null; then
  log_success "SuperClaude already installed, checking for updates..."
  pipx upgrade superclaude 2>/dev/null || true
elif command -v pipx &>/dev/null; then
  echo "Installing SuperClaude Framework..."
  if pipx install superclaude; then

    if command -v superclaude &>/dev/null; then
      echo "Running SuperClaude installation..."
      superclaude install
      echo "Running SuperClaude doctor to verify installation..."
      superclaude doctor
      log_success "SuperClaude installed"
    else
      log_warning "SuperClaude installed but not in PATH yet"
      log_info "Run 'pipx ensurepath' and restart your terminal, then run 'superclaude install'"
    fi
  else
    log_warning "Failed to install SuperClaude"
  fi
else
  log_warning "pipx not available - skipping SuperClaude installation"
  log_info "After brew bundle completes, run: pipx install superclaude && superclaude install"
fi

# Use GNU Stow to symlink dotfiles
echo "Setting up dotfiles with GNU Stow..."
if command -v stow &>/dev/null; then
  # Back up existing configs instead of deleting them (stow needs the paths free)
  BACKUP_DIR="$HOME/.macsetup-backup-$(date +%Y%m%d-%H%M%S)"
  backup_existing() {
    local path="$1" rel
    rel="${path#$HOME/}"
    if [[ -L "$path" ]]; then
      rm -f "$path"
    elif [[ -e "$path" ]]; then
      mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
      mv "$path" "$BACKUP_DIR/$rel"
      log_info "Backed up $path"
    fi
  }
  backup_existing "$HOME/.zshrc"
  backup_existing "$HOME/.vimrc"
  backup_existing "$HOME/.gitconfig"
  backup_existing "$HOME/.config/nvim"
  backup_existing "$HOME/.config/ghostty"
  backup_existing "$HOME/Library/Application Support/Sublime Text/Packages/User"
  backup_existing "$HOME/.config/zed"
  backup_existing "$HOME/.config/fastfetch"

  # Claude Code writes auth, config, and skills into ~/.claude. Keep it a real
  # directory and only move the SuperClaude files that stow would conflict with.
  mkdir -p "$HOME/.claude"
  for entry in ./dotfiles/superclaude/.claude/* ./dotfiles/superclaude/.claude/.[!.]*; do
    [[ -e "$entry" ]] || continue
    rel="${entry#./dotfiles/superclaude/.claude/}"
    backup_existing "$HOME/.claude/$rel"
  done

  stow --target="$HOME" --dir=./dotfiles zsh vim nvim ghostty superclaude sublime-text zed git fastfetch

  if [[ -d "$BACKUP_DIR" ]]; then
    log_success "Existing configs backed up to $BACKUP_DIR"
  fi

  # Link the private agent-skills library (Hermes, Claude Code, Pi)
  SKILLS_REPO="${SKILLS_REPO:-$HOME/Projects/BWO-AgentSkills}"
  if [[ -x "$SKILLS_REPO/scripts/install.sh" ]]; then
    echo "Linking agent skills..."
    "$SKILLS_REPO/scripts/install.sh" || log_warning "Agent skills install reported errors"
  elif command -v gh &>/dev/null && gh auth status &>/dev/null; then
    echo "Cloning private agent-skills library..."
    if gh repo clone BenWaraiotoko/BWO-AgentSkills "$SKILLS_REPO"; then
      "$SKILLS_REPO/scripts/install.sh" || log_warning "Agent skills install reported errors"
    else
      log_warning "Could not clone agent-skills library"
    fi
  else
    log_info "Agent skills library not found at $SKILLS_REPO"
    log_info "After 'gh auth login': gh repo clone BenWaraiotoko/BWO-AgentSkills \"$SKILLS_REPO\""
  fi

  # Obsidian config lives inside the vault, not HOME — copy instead of stow
  OBSIDIAN_VAULT="$HOME/Documents/bwo-second-brain"
  if [[ -d "$OBSIDIAN_VAULT" ]]; then
    echo "Restoring Obsidian vault config..."
    cp -R ./dotfiles/obsidian/.obsidian "$OBSIDIAN_VAULT/"
    log_success "Obsidian config restored (open Obsidian to install community plugins)"
  else
    log_warning "Obsidian vault not found at $OBSIDIAN_VAULT — skipping config restore"
    log_info "Create the vault first, then run: cp -r dotfiles/obsidian/.obsidian ~/Documents/bwo-second-brain/"
  fi
  log_success "Dotfiles linked with stow"
else
  log_warning "stow not found - skipping dotfiles setup"
  log_info "Run this script again after brew bundle completes"
fi

# Install Sublime Text Catppuccin theme via Package Control
SUBLIME_PACKAGES="$HOME/Library/Application Support/Sublime Text/Packages"
if [[ -d "$SUBLIME_PACKAGES" ]]; then
  if [[ ! -d "$SUBLIME_PACKAGES/Catppuccin" ]]; then
    echo "Installing Catppuccin theme for Sublime Text..."
    git clone --depth=1 https://github.com/catppuccin/sublime-text.git "$SUBLIME_PACKAGES/Catppuccin"
    log_success "Catppuccin theme installed for Sublime Text"
  else
    log_success "Catppuccin theme already installed for Sublime Text"
  fi
else
  log_info "Sublime Text not yet configured - Catppuccin will be installed on first launch"
  log_info "After opening Sublime Text once, re-run this script or manually install Catppuccin"
fi

# macOS System Preferences
echo "Configuring macOS settings..."

# Finder: Show hidden files
defaults write com.apple.finder AppleShowAllFiles -bool true

# Finder: Show file extensions
defaults write NSGlobalDomain AppleShowAllExtensions -bool true

# Finder: Show path bar at bottom
defaults write com.apple.finder ShowPathbar -bool true

# Finder: Show status bar
defaults write com.apple.finder ShowStatusBar -bool true

# Finder: Default to column view
defaults write com.apple.finder FXPreferredViewStyle -string "clmv"

# Restart Finder to apply changes
killall Finder 2>/dev/null || true

log_success "macOS settings configured"

# Note about Neovim setup
echo ""
echo "✅ Setup complete!"
echo ""
echo "📝 Next steps:"
echo "1. Sign into Mac App Store if you want mas apps to install"
echo "2. Restart your terminal or run: source ~/.zshrc"
echo "3. Restart Claude Code to access SuperClaude commands (type '/sc:' to see available)"
echo "4. Powerlevel10k: Run 'p10k configure' if you want to customize your prompt"
echo "5. If you're new to Vim, start with basic vim first: vimtutor"
echo "6. When ready for LazyVim: launch 'nvim' (first launch installs plugins)"
echo ""
echo "🎓 Vim Learning Path:"
echo "   Stage 1: Use 'vim' for basic editing + run 'vimtutor'"
echo "   Stage 2: Use 'nvim' for full IDE experience (after learning basics)"
echo ""
echo "⚡ SuperClaude Framework:"
echo "   - 30 slash commands available (type '/sc:' in Claude Code)"
echo "   - Run 'superclaude --help' for CLI commands"
echo "   - Optional MCP servers: 'superclaude mcp --list'"
echo ""

# Final health check (informational; does not block setup)
if [[ -x ./scripts/doctor.sh ]]; then
  ./scripts/doctor.sh || log_warning "Doctor reported issues (see above)"
fi

# Optionally restart the shell
exec zsh -l
