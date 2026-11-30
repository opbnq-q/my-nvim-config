#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"

ensure_brew_in_path() {
  if command -v brew >/dev/null 2>&1; then
    return 0
  fi
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
}

install_macos_deps() {
  ensure_brew_in_path
  if ! command -v brew >/dev/null 2>&1; then
    echo "Homebrew is required. Install it from https://brew.sh and re-run this script."
    exit 1
  fi

  local packages=(neovim git curl tree-sitter-cli ripgrep imagemagick)
  for pkg in "${packages[@]}"; do
    if brew list --formula "$pkg" >/dev/null 2>&1; then
      echo "Already installed: $pkg"
    else
      echo "Installing: $pkg"
      brew install "$pkg"
    fi
  done
}

install_linux_deps() {
  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get update
    sudo apt-get install -y neovim git curl tar ripgrep imagemagick
  elif command -v pacman >/dev/null 2>&1; then
    sudo pacman -S --needed --noconfirm neovim git curl tar ripgrep imagemagick tree-sitter-cli
  elif command -v dnf >/dev/null 2>&1; then
    sudo dnf install -y neovim git curl tar ripgrep ImageMagick
  else
    echo "Unsupported Linux package manager. Install neovim, git, curl, tar, ripgrep, imagemagick, and tree-sitter-cli manually."
    exit 1
  fi
}

link_config() {
  mkdir -p "$(dirname "$TARGET_DIR")"
  if [[ "$SCRIPT_DIR" == "$TARGET_DIR" ]]; then
    echo "Config already at $TARGET_DIR"
    return 0
  fi

  if [[ -L "$TARGET_DIR" ]] && [[ "$(readlink "$TARGET_DIR")" == "$SCRIPT_DIR" ]]; then
    echo "Symlink already configured: $TARGET_DIR -> $SCRIPT_DIR"
    return 0
  fi

  if [[ -e "$TARGET_DIR" || -L "$TARGET_DIR" ]]; then
    local backup="${TARGET_DIR}.backup.$(date +%Y%m%d%H%M%S)"
    echo "Backing up existing config to $backup"
    mv "$TARGET_DIR" "$backup"
  fi

  ln -s "$SCRIPT_DIR" "$TARGET_DIR"
  echo "Linked $TARGET_DIR -> $SCRIPT_DIR"
}

sync_nvim() {
  if ! command -v nvim >/dev/null 2>&1; then
    echo "nvim binary not found in PATH"
    exit 1
  fi

  echo "Syncing lazy.nvim plugins..."
  nvim --headless "+Lazy! sync" +qa

  echo "Installing Treesitter parsers..."
  nvim --headless -c 'lua require("nvim-treesitter").install({ "lua", "vim", "vimdoc", "python", "javascript", "typescript", "html", "css", "markdown", "markdown_inline" }):wait(300000)' +qa

  echo "Done. Neovim version:"
  nvim --version | head -n 2
  echo "Run 'nvim' and use ':help' for the built-in Helpdesk or ':Mason' to check LSP servers."
}

case "$(uname -s)" in
  Darwin)
    install_macos_deps
    ;;
  Linux)
    install_linux_deps
    ;;
  *)
    echo "Unsupported OS: $(uname -s)"
    exit 1
    ;;
esac

link_config
sync_nvim
