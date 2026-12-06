#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/nvim"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/nvim"
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/nvim"
REPO_URL="https://github.com/opbnq-q/my-nvim-config"

MODE_REINSTALL=0
MODE_CLEAN=0
MODE_YES=0

for arg in "$@"; do
  case "$arg" in
    --reinstall)
      MODE_REINSTALL=1
      MODE_YES=1
      ;;
    --clean)
      MODE_CLEAN=1
      MODE_YES=1
      ;;
    -y|--yes)
      MODE_YES=1
      ;;
    -h|--help)
      cat <<EOF
Usage: ./install.sh [OPTIONS]
  -y, --yes       Non-interactive mode (keep existing data, overwrite/link config)
  --clean         Remove old config/data/state/cache before installing
  --reinstall     Reinstall config cleanly (used by :Update inside Neovim)
EOF
      exit 0
      ;;
  esac
done

if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_RED=$'\033[38;5;203m'
  C_GREEN=$'\033[38;5;114m'
  C_YELLOW=$'\033[38;5;221m'
  C_BLUE=$'\033[38;5;111m'
  C_PURPLE=$'\033[38;5;176m'
  C_CYAN=$'\033[38;5;117m'
else
  C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_BLUE="" C_PURPLE="" C_CYAN=""
fi

SPINNER_PID=""

cleanup() {
  if [[ -n "${SPINNER_PID:-}" ]]; then
    kill "$SPINNER_PID" >/dev/null 2>&1 || true
    wait "$SPINNER_PID" 2>/dev/null || true
    SPINNER_PID=""
  fi
  if [[ -t 1 ]]; then
    printf "\033[?25h%s\n" "$C_RESET"
  fi
}
trap cleanup EXIT INT TERM

print_banner() {
  printf "%s" "$C_PURPLE$C_BOLD"
  cat <<'EOF'
  _   _                 _           ____       _               
 | \ | | ___  _____   _(_)_ __ ___ / ___|  ___| |_ _   _ _ __  
 |  \| |/ _ \/ _ \ \ / / | '_ ` _ \\___ \ / _ \ __| | | | '_ \ 
 | |\  |  __/ (_) \ V /| | | | | | |___) |  __/ |_| |_| | |_) |
 |_| \_|\___|\___/ \_/ |_|_| |_| |_|____/ \___|\__|\__,_| .__/ 
                                                        |_|    
EOF
  printf "%s\n" "$C_CYAN  Neovim 0.12+ Config Installer  $C_DIM|  $REPO_URL$C_RESET"
  printf "\n"
}

progress_bar() {
  local step="$1"
  local total="$2"
  local label="$3"
  local width=26
  local filled=$((step * width / total))
  local empty=$((width - filled))
  local pct=$((step * 100 / total))
  local bar_fill=""
  local bar_empty=""
  local i
  for ((i = 0; i < filled; i++)); do bar_fill+="█"; done
  for ((i = 0; i < empty; i++)); do bar_empty+="░"; done
  printf "%s[%s%s%s]%s %s%3d%%%s %s[%d/%d]%s %s%s%s\n" \
    "$C_DIM" "$C_CYAN" "$bar_fill" "$C_DIM$bar_empty" "$C_RESET" \
    "$C_BLUE" "$pct" "$C_RESET" \
    "$C_PURPLE" "$step" "$total" "$C_RESET" \
    "$C_BOLD" "$label" "$C_RESET"
}

run_step() {
  local title="$1"
  shift
  local log_file
  log_file="$(mktemp)"

  if [[ -t 1 ]]; then
    printf "\033[?25l"
    (
      local frames=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
      local idx=0
      while true; do
        printf "\r  %s%s%s %s" "$C_CYAN" "${frames[$idx]}" "$C_RESET" "$title"
        idx=$(( (idx + 1) % ${#frames[@]} ))
        sleep 0.08
      done
    ) &
    SPINNER_PID=$!
  else
    printf "  -> %s...\n" "$title"
  fi

  local rc=0
  "$@" >"$log_file" 2>&1 || rc=$?

  if [[ -n "${SPINNER_PID:-}" ]]; then
    kill "$SPINNER_PID" >/dev/null 2>&1 || true
    wait "$SPINNER_PID" 2>/dev/null || true
    SPINNER_PID=""
    printf "\r\033[K\033[?25h"
  fi

  if [[ "$rc" -eq 0 ]]; then
    printf "  %s✓%s %s\n" "$C_GREEN$C_BOLD" "$C_RESET" "$title"
    rm -f "$log_file"
  else
    printf "  %s✗%s %s\n" "$C_RED$C_BOLD" "$C_RESET" "$title"
    printf "%s" "$C_DIM"
    tail -n 30 "$log_file" || true
    printf "%s\n" "$C_RESET"
    rm -f "$log_file"
    exit "$rc"
  fi
}

run_priv() {
  if [[ "$(id -u)" -eq 0 ]]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    printf "  %s✗%s Root privileges or sudo required for: %s\n" "$C_RED$C_BOLD" "$C_RESET" "$*"
    exit 1
  fi
}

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

install_homebrew() {
  if [[ -t 0 ]]; then
    sudo -v
  fi
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ensure_brew_in_path
}

check_nvim_min_version() {
  if ! command -v nvim >/dev/null 2>&1; then
    return 1
  fi
  local ver
  ver="$(nvim --version | head -n1 | sed -E 's/^NVIM v([0-9]+\.[0-9]+).*/\1/')"
  local major="${ver%%.*}"
  local minor="${ver#*.}"
  if [[ -z "$major" || -z "$minor" ]]; then
    return 1
  fi
  (( major > 0 || minor >= 12 ))
}

check_treesitter_min_version() {
  if ! command -v tree-sitter >/dev/null 2>&1; then
    return 1
  fi
  local ver
  ver="$(tree-sitter --version 2>/dev/null | head -n1 | sed -E 's/^tree-sitter ([0-9]+\.[0-9]+\.[0-9]+).*/\1/')"
  if [[ -z "$ver" ]]; then
    return 1
  fi
  local major="${ver%%.*}"
  local rest="${ver#*.}"
  local minor="${rest%%.*}"
  local patch="${rest#*.}"
  if (( major > 0 || minor > 26 || (minor == 26 && patch >= 1) )); then
    return 0
  fi
  return 1
}

install_nvim_tarball_linux() {
  local arch
  arch="$(uname -m)"
  local asset=""
  case "$arch" in
    x86_64|amd64) asset="nvim-linux-x86_64.tar.gz" ;;
    aarch64|arm64) asset="nvim-linux-arm64.tar.gz" ;;
    *)
      printf "  %s✗%s Unsupported Linux architecture for Neovim binary: %s\n" "$C_RED$C_BOLD" "$C_RESET" "$arch"
      exit 1
      ;;
  esac
  local url="https://github.com/neovim/neovim/releases/latest/download/$asset"
  local tmp_tgz
  tmp_tgz="$(mktemp /tmp/nvim-XXXXXX.tar.gz)"
  curl -fL "$url" -o "$tmp_tgz"
  local dest="$HOME/.local/share/neovim-dist"
  rm -rf "$dest"
  mkdir -p "$dest" "$HOME/.local/bin"
  tar -xzf "$tmp_tgz" -C "$dest" --strip-components=1
  rm -f "$tmp_tgz"
  ln -sfn "$dest/bin/nvim" "$HOME/.local/bin/nvim"
  export PATH="$HOME/.local/bin:$PATH"
}

install_treesitter_linux() {
  local arch
  arch="$(uname -m)"
  local asset=""
  case "$arch" in
    x86_64|amd64) asset="tree-sitter-linux-x64.gz" ;;
    aarch64|arm64) asset="tree-sitter-linux-arm64.gz" ;;
    *)
      printf "  %s✗%s Unsupported Linux architecture for tree-sitter-cli: %s\n" "$C_RED$C_BOLD" "$C_RESET" "$arch"
      exit 1
      ;;
  esac
  local url="https://github.com/tree-sitter/tree-sitter/releases/latest/download/$asset"
  local tmp_gz
  tmp_gz="$(mktemp /tmp/ts-XXXXXX.gz)"
  curl -fL "$url" -o "$tmp_gz"
  mkdir -p "$HOME/.local/bin"
  gzip -dc "$tmp_gz" > "$HOME/.local/bin/tree-sitter"
  chmod +x "$HOME/.local/bin/tree-sitter"
  rm -f "$tmp_gz"
  export PATH="$HOME/.local/bin:$PATH"
}

install_macos() {
  if ! xcode-select -p >/dev/null 2>&1; then
    printf "  %s!%s Xcode Command Line Tools are required. Installing...\n" "$C_YELLOW$C_BOLD" "$C_RESET"
    xcode-select --install || true
    printf "  %s!%s Complete the Xcode Command Line Tools popup, then press Enter to continue..." "$C_YELLOW" "$C_RESET"
    if [[ -t 0 ]]; then
      read -r
    fi
    if ! xcode-select -p >/dev/null 2>&1; then
      printf "  %s✗%s Xcode Command Line Tools not installed yet.\n" "$C_RED$C_BOLD" "$C_RESET"
      exit 1
    fi
  fi

  ensure_brew_in_path
  if ! command -v brew >/dev/null 2>&1; then
    printf "  %s→%s Installing Homebrew...\n" "$C_CYAN" "$C_RESET"
    install_homebrew
  fi
  if ! command -v brew >/dev/null 2>&1; then
    printf "  %s✗%s Homebrew installation failed\n" "$C_RED$C_BOLD" "$C_RESET"
    exit 1
  fi

  export HOMEBREW_NO_AUTO_UPDATE=1
  export HOMEBREW_NO_INSTALL_CLEANUP=1
  export HOMEBREW_NO_ENV_HINTS=1

  local missing_pkgs=()
  if ! check_nvim_min_version; then missing_pkgs+=(neovim); fi
  if ! command -v git >/dev/null 2>&1; then missing_pkgs+=(git); fi
  if ! command -v curl >/dev/null 2>&1; then missing_pkgs+=(curl); fi
  if ! command -v unzip >/dev/null 2>&1; then missing_pkgs+=(unzip); fi
  if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then missing_pkgs+=(node); fi
  if ! check_treesitter_min_version; then missing_pkgs+=(tree-sitter-cli); fi
  if ! command -v rg >/dev/null 2>&1; then missing_pkgs+=(ripgrep); fi
  if ! command -v magick >/dev/null 2>&1 && ! command -v convert >/dev/null 2>&1; then missing_pkgs+=(imagemagick); fi
  if ! command -v latexmk >/dev/null 2>&1 && ! command -v tectonic >/dev/null 2>&1; then missing_pkgs+=(tectonic); fi
  if ! command -v pdftoppm >/dev/null 2>&1; then missing_pkgs+=(poppler); fi

  if [[ ${#missing_pkgs[@]} -eq 0 ]]; then
    printf "  %s✓%s All macOS packages already installed\n" "$C_GREEN" "$C_RESET"
  else
    run_step "Installing via Homebrew: ${missing_pkgs[*]}" brew install "${missing_pkgs[@]}"
  fi
}

install_linux() {
  export PATH="$HOME/.local/bin:$PATH"
  if [[ "$(id -u)" -ne 0 ]] && command -v sudo >/dev/null 2>&1 && [[ -t 0 ]]; then
    sudo -v
  fi
  if command -v apt-get >/dev/null 2>&1; then
    run_step "Updating apt index" run_priv apt-get update
    run_step "Installing dependencies via apt" run_priv apt-get install -y git curl tar gzip unzip ripgrep imagemagick gcc g++ nodejs npm latexmk texlive-latex-base poppler-utils
  elif command -v pacman >/dev/null 2>&1; then
    run_step "Installing dependencies via pacman" run_priv pacman -Sy --needed --noconfirm neovim git curl tar gzip unzip ripgrep imagemagick tree-sitter-cli gcc nodejs npm tectonic poppler
  elif command -v dnf >/dev/null 2>&1; then
    run_step "Installing dependencies via dnf" run_priv dnf install -y neovim git curl tar gzip unzip ripgrep ImageMagick gcc gcc-c++ nodejs npm texlive-latexmk texlive-scheme-basic poppler-utils
  elif command -v zypper >/dev/null 2>&1; then
    run_step "Installing dependencies via zypper" run_priv zypper --non-interactive install neovim git curl tar gzip unzip ripgrep ImageMagick gcc gcc-c++ nodejs npm texlive-latexmk texlive-scheme-basic poppler-tools
  elif command -v apk >/dev/null 2>&1; then
    run_step "Installing dependencies via apk" run_priv apk add --no-cache neovim git curl tar gzip unzip ripgrep imagemagick build-base nodejs npm texmf-dist-latex poppler-utils
  elif command -v xbps-install >/dev/null 2>&1; then
    run_step "Installing dependencies via xbps" run_priv xbps-install -Sy neovim git curl tar gzip unzip ripgrep ImageMagick gcc nodejs texlive-bin poppler-utils
  else
    printf "  %s!%s Unknown distro package manager, verifying required tools...\n" "$C_YELLOW" "$C_RESET"
  fi

  if ! check_nvim_min_version; then
    run_step "Installing Neovim >= 0.12 release binary" install_nvim_tarball_linux
  else
    printf "  %s✓%s neovim >= 0.12 %s(already installed)%s\n" "$C_GREEN" "$C_RESET" "$C_DIM" "$C_RESET"
  fi

  if ! check_treesitter_min_version; then
    run_step "Installing tree-sitter-cli >= 0.26.1 binary" install_treesitter_linux
  else
    printf "  %s✓%s tree-sitter-cli >= 0.26.1 %s(already installed)%s\n" "$C_GREEN" "$C_RESET" "$C_DIM" "$C_RESET"
  fi
}

install_freebsd() {
  run_step "Installing dependencies via pkg" run_priv pkg install -y neovim git curl unzip ripgrep ImageMagick7 tree-sitter-cli node npm
}

install_windows_shell() {
  if [[ -n "${LOCALAPPDATA:-}" ]]; then
    TARGET_DIR="$(cygpath -u "$LOCALAPPDATA")/nvim"
    DATA_DIR="$(cygpath -u "$LOCALAPPDATA")/nvim-data"
  fi
  if command -v scoop >/dev/null 2>&1; then
    run_step "Installing dependencies via scoop" scoop install neovim git curl unzip ripgrep imagemagick tree-sitter nodejs
  elif command -v winget.exe >/dev/null 2>&1; then
    local ids=(Neovim.Neovim Git.Git BurntSushi.ripgrep.MSVC ImageMagick.ImageMagick tree-sitter.tree-sitter-cli OpenJS.NodeJS.LTS)
    for id in "${ids[@]}"; do
      run_step "Installing $id via winget" winget.exe install --id "$id" -e --accept-source-agreements --accept-package-agreements
    done
  elif command -v choco.exe >/dev/null 2>&1; then
    run_step "Installing dependencies via chocolatey" choco.exe install -y neovim git ripgrep imagemagick tree-sitter nodejs unzip
  else
    printf "  %s✗%s Install scoop, winget, or chocolatey so dependencies can be installed.\n" "$C_RED$C_BOLD" "$C_RESET"
    exit 1
  fi
}

verify_required_tools() {
  export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
  local missing=()
  for tool in nvim git curl tar unzip rg node npm; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      missing+=("$tool")
    fi
  done
  if ! command -v magick >/dev/null 2>&1 && ! command -v convert >/dev/null 2>&1; then
    missing+=("imagemagick")
  fi
  if ! check_nvim_min_version; then
    missing+=("neovim>=0.12")
  fi
  if [[ ${#missing[@]} -gt 0 ]]; then
    printf "  %s✗%s Missing mandatory dependencies: %s\n" "$C_RED$C_BOLD" "$C_RESET" "${missing[*]}"
    exit 1
  fi
  printf "  %s✓%s All mandatory tools verified\n" "$C_GREEN" "$C_RESET"
}

handle_existing_install() {
  local found=()
  if [[ "$SCRIPT_DIR" != "$TARGET_DIR" ]] && [[ -e "$TARGET_DIR" || -L "$TARGET_DIR" ]]; then
    found+=("$TARGET_DIR")
  fi
  for dir in "$DATA_DIR" "$STATE_DIR" "$CACHE_DIR"; do
    if [[ -e "$dir" ]]; then
      found+=("$dir")
    fi
  done

  if [[ ${#found[@]} -eq 0 ]]; then
    printf "  %s✓%s Clean environment detected\n" "$C_GREEN" "$C_RESET"
    return 0
  fi

  if [[ "$MODE_CLEAN" -eq 1 ]]; then
    for dir in "${found[@]}"; do
      run_step "Removing old $dir" rm -rf "$dir"
    done
    return 0
  fi

  if [[ "$MODE_REINSTALL" -eq 1 || "$MODE_YES" -eq 1 ]]; then
    if [[ "$SCRIPT_DIR" != "$TARGET_DIR" ]] && [[ -e "$TARGET_DIR" || -L "$TARGET_DIR" ]]; then
      run_step "Replacing config $TARGET_DIR" rm -rf "$TARGET_DIR"
    fi
    return 0
  fi

  printf "\n  %sFound existing Neovim files:%s\n" "$C_YELLOW$C_BOLD" "$C_RESET"
  for dir in "${found[@]}"; do
    printf "    %s•%s %s\n" "$C_YELLOW" "$C_RESET" "$dir"
  done
  printf "\n  %sChoose an action:%s\n" "$C_BOLD" "$C_RESET"
  printf "    %s[1]%s Remove all listed old files and do a clean install\n" "$C_RED$C_BOLD" "$C_RESET"
  printf "    %s[2]%s Keep data/cache, replace only config (if needed) and continue\n" "$C_BLUE$C_BOLD" "$C_RESET"
  printf "    %s[3]%s Stop installation\n" "$C_DIM$C_BOLD" "$C_RESET"

  local choice=""
  read -r -p "  Enter choice [1/2/3]: " choice
  case "$choice" in
    1)
      for dir in "${found[@]}"; do
        run_step "Removing $dir" rm -rf "$dir"
      done
      ;;
    2)
      if [[ "$SCRIPT_DIR" != "$TARGET_DIR" ]] && [[ -e "$TARGET_DIR" || -L "$TARGET_DIR" ]]; then
        run_step "Removing old config $TARGET_DIR" rm -rf "$TARGET_DIR"
      fi
      ;;
    *)
      printf "\n  %sInstallation stopped by user.%s\n" "$C_YELLOW" "$C_RESET"
      exit 0
      ;;
  esac
}

place_config() {
  mkdir -p "$(dirname "$TARGET_DIR")"
  if [[ "$SCRIPT_DIR" == "$TARGET_DIR" ]]; then
    printf "  %s✓%s Config already at %s\n" "$C_GREEN" "$C_RESET" "$TARGET_DIR"
    return 0
  fi
  if [[ -L "$TARGET_DIR" ]] && [[ "$(readlink "$TARGET_DIR")" == "$SCRIPT_DIR" ]]; then
    printf "  %s✓%s Symlink active: %s -> %s\n" "$C_GREEN" "$C_RESET" "$TARGET_DIR" "$SCRIPT_DIR"
    return 0
  fi
  run_step "Linking $TARGET_DIR -> $SCRIPT_DIR" ln -sfn "$SCRIPT_DIR" "$TARGET_DIR"
}

sync_plugins_and_parsers() {
  export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
  run_step "Syncing lazy.nvim plugins" nvim --headless "+Lazy! sync" +qa
  run_step "Installing Treesitter parsers" nvim --headless -c 'lua require("nvim-treesitter").install({ "c", "cpp", "lua", "vim", "vimdoc", "python", "javascript", "typescript", "tsx", "vue", "html", "css", "scss", "json", "markdown", "markdown_inline", "cmake" }):wait(300000)' +qa
  run_step "Installing Mason LSP servers" nvim --headless -c 'lua require("lazy").load({ plugins = { "mason.nvim" } }); local mr = require("mason-registry"); local pkgs = { "pyright", "vtsls", "vue-language-server", "html-lsp", "css-lsp", "tailwindcss-language-server", "json-lsp", "lua-language-server", "clangd", "neocmakelsp" }; local missing = {}; for _, n in ipairs(pkgs) do if not mr.is_installed(n) then table.insert(missing, n) end end; if #missing > 0 then vim.cmd("MasonInstall " .. table.concat(missing, " ")) end' +qa
}

main() {
  print_banner

  progress_bar 1 5 "Installing mandatory dependencies"
  case "$(uname -s)" in
    Darwin) install_macos ;;
    Linux) install_linux ;;
    FreeBSD) install_freebsd ;;
    MINGW*|MSYS*|CYGWIN*) install_windows_shell ;;
    *)
      printf "  %s✗%s Unsupported OS: %s\n" "$C_RED$C_BOLD" "$C_RESET" "$(uname -s)"
      exit 1
      ;;
  esac
  verify_required_tools
  printf "\n"

  progress_bar 2 5 "Checking existing installation"
  handle_existing_install
  printf "\n"

  progress_bar 3 5 "Configuring $TARGET_DIR"
  place_config
  printf "\n"

  progress_bar 4 5 "Installing plugins & Treesitter parsers"
  sync_plugins_and_parsers
  printf "\n"

  progress_bar 5 5 "Finalizing"
  local ver
  ver="$(nvim --version | head -n1)"
  printf "  %s✓%s Installed: %s%s%s\n\n" "$C_GREEN$C_BOLD" "$C_RESET" "$C_CYAN" "$ver" "$C_RESET"
  printf "  %sNext steps:%s\n" "$C_BOLD" "$C_RESET"
  printf "    • Run %snvim%s to start editing\n" "$C_GREEN" "$C_RESET"
  printf "    • Type %s:help%s inside Neovim for the Russian Helpdesk book\n" "$C_CYAN" "$C_RESET"
  printf "    • Type %s:update%s inside Neovim to re-clone and reinstall anytime\n\n" "$C_PURPLE" "$C_RESET"
}

main
