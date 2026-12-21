#!/usr/bin/env bash
# egomat — curl-friendly setup script.
#
# Verifies prerequisites, fetches a checkout (or a GitHub archive into a
# temporary directory), installs Egomat through install.sh, installs a
# required image reader when it is missing, prepares user configuration
# directories, and verifies the result. Safe to re-run.
#
# SPDX-License-Identifier: MIT

set -o pipefail

# Resolve paths with cd below; a CDPATH entry must not redirect the lookup.
unset CDPATH

# Match the installer: created files and directories get fixed modes.
umask 022

REPO=${EGOMAT_REPO:-alptekinege/egomat}
REF=main
REF_EXPLICIT=0
MODE=user
PREFIX_ARG=""
PREFIX_EXPLICIT=0
DRY=0
ASSUME_YES=0
DEP_TARGET=required
INSTALL_ARGS=()
DEP_ARGS=()
DEP_ACTION=0
LOCAL_SRC=""
SRC_DIR=""
WORKDIR=""
ORIGINAL_PATH=${PATH:-}
PRIV=()
PREFIX=""
BIN=""
LIB=""
DATA_HOME=""
CONFIG_HOME=""
EGOMAT_BIN=""
CONFIG_PREPARED=0

say() { printf '%s\n' "$*"; }
info() { printf 'egomat-setup: %s\n' "$*"; }
step() { printf '\n==> %s\n' "$*"; }
warn() { printf 'egomat-setup: warning: %s\n' "$*" >&2; }
die() { printf 'egomat-setup: error: %s\n' "$*" >&2; exit 1; }
die_dep() { printf 'egomat-setup: error: %s\n' "$*" >&2; exit 4; }
die_usage() {
  printf 'egomat-setup: %s\n' "$*" >&2
  printf "Try 'setup.sh --help' for usage.\n" >&2
  exit 2
}

have() { command -v -- "$1" >/dev/null 2>&1; }

cleanup() {
  if [ -n "$WORKDIR" ] && [ -d "$WORKDIR" ]; then
    rm -rf -- "$WORKDIR"
  fi
  WORKDIR=""
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

usage() {
  cat <<'EOF'
Usage: setup.sh [options]

Install egomat from a checkout, or directly with curl:

  bash ./setup.sh
  curl -fsSL https://raw.githubusercontent.com/alptekinege/egomat/main/setup.sh | bash
  curl -fsSL https://raw.githubusercontent.com/alptekinege/egomat/main/setup.sh | bash -s -- --all-deps --yes

What it does:
  1. verifies Linux, Bash 4.2+, the core utilities, and curl/tar when needed
  2. uses the local checkout or downloads the selected GitHub ref into a
     temporary directory that is removed when the script exits
  3. installs a required image reader (ImageMagick) when none is present,
     or all missing optional tools with --all-deps
  4. runs install.sh (re-running repairs or updates an existing install)
  5. prepares the user configuration directories and verifies the install
     with 'egomat deps check' and 'egomat doctor'

Options:
  --user              install for the current user (default)
  --system            install into /usr/local (uses sudo or doas when needed)
  --prefix DIR        install under DIR (DIR/bin, DIR/lib, DIR/share)
  --ref REF           download REF from GitHub instead of using a local checkout
                      (default branch: main)
  --no-deps           do not install packages; require an image reader already
  --all-deps          install every missing optional image tool as well
  --dry-run, -n       show the dependency and installer plan, change nothing
  --yes, -y           do not ask before installing system packages
  --gui               pass --gui to install.sh (needs ../egomat-gui and Go 1.23+)
  --no-gui            pass --no-gui to install.sh
  --no-kde            pass to install.sh: skip the KDE/Dolphin service menu
  --no-freedesktop    pass to install.sh: skip other file-manager actions
  --no-app            pass to install.sh: skip the app entry and icon
  --no-completions    pass to install.sh: skip shell completions
  -h, --help          show this help and exit

Environment:
  EGOMAT_REPO         GitHub OWNER/REPO to download
                      (default: alptekinege/egomat)
  TMPDIR              directory for the temporary download (default: /tmp)

Notes:
  The setup script never edits PATH or shell startup files. It uses the
  installed bin directory for its own verification commands and prints the
  line to add to your shell when that directory is not already on PATH.
  Existing configuration and preset files are never overwritten.

Exit status:
  0 success, 1 install/download/verification failure, 2 usage error,
  4 missing prerequisite or dependency.
EOF
}

check_shell_version() {
  local major=${BASH_VERSINFO[0]:-0} minor=${BASH_VERSINFO[1]:-0}
  if [ "$major" -lt 4 ] || { [ "$major" -eq 4 ] && [ "$minor" -lt 2 ]; }; then
    die_dep "Bash 4.2 or newer is required (found ${BASH_VERSION:-unknown})"
  fi
}

parse_args() {
  while [ $# -gt 0 ]; do
    case $1 in
      --user)
        MODE=user
        INSTALL_ARGS+=(--user)
        shift
        ;;
      --system)
        MODE=system
        INSTALL_ARGS+=(--system)
        shift
        ;;
      --prefix)
        [ $# -ge 2 ] && [ -n "$2" ] || die_usage "--prefix needs a value"
        PREFIX_ARG=$2
        PREFIX_EXPLICIT=1
        INSTALL_ARGS+=(--prefix "$2")
        shift 2
        ;;
      --prefix=*)
        [ -n "${1#*=}" ] || die_usage "--prefix needs a value"
        PREFIX_ARG=${1#*=}
        PREFIX_EXPLICIT=1
        INSTALL_ARGS+=("$1")
        shift
        ;;
      --ref)
        [ $# -ge 2 ] && [ -n "$2" ] || die_usage "--ref needs a value"
        REF=$2
        REF_EXPLICIT=1
        shift 2
        ;;
      --ref=*)
        [ -n "${1#*=}" ] || die_usage "--ref needs a value"
        REF=${1#*=}
        REF_EXPLICIT=1
        shift
        ;;
      --no-deps)
        DEP_TARGET=none
        shift
        ;;
      --all-deps)
        DEP_TARGET=all
        shift
        ;;
      -n|--dry-run)
        DRY=1
        shift
        ;;
      -y|--yes)
        ASSUME_YES=1
        shift
        ;;
      --no-kde|--no-freedesktop|--no-app|--no-completions|--no-gui|--gui)
        INSTALL_ARGS+=("$1")
        shift
        ;;
      -h|--help)
        usage
        exit 0
        ;;
      --)
        shift
        [ $# -eq 0 ] || die_usage "unexpected argument: $1"
        ;;
      -*)
        die_usage "unknown option: $1"
        ;;
      *)
        die_usage "unexpected argument: $1"
        ;;
    esac
  done
}

# Find a checkout next to this file, if there is one. When the script is
# piped from curl, BASH_SOURCE is empty or /dev/fd/N and no checkout is found.
detect_local_source() {
  local script=${BASH_SOURCE[0]:-} dir=""
  LOCAL_SRC=""
  [ -n "$script" ] || return 0
  case $script in
    */*)
      dir=${script%/*}
      [ -n "$dir" ] || dir=/
      ;;
    *)
      dir=.
      ;;
  esac
  [ -d "$dir" ] || return 0
  dir=$(cd -P -- "$dir" 2>/dev/null && pwd) || return 0
  if [ -f "$dir/install.sh" ] && [ -f "$dir/bin/egomat" ] &&
     [ -f "$dir/lib/egomat-common.sh" ] && [ -f "$dir/lib/egomat-deps.sh" ]; then
    LOCAL_SRC=$dir
  fi
}

validate_repo_ref() {
  case $REPO in
    */*/*|/*|*/|*[!A-Za-z0-9._/-]*)
      die_usage "invalid EGOMAT_REPO: $REPO (expected OWNER/REPO)"
      ;;
    */*) ;;
    *)
      die_usage "invalid EGOMAT_REPO: $REPO (expected OWNER/REPO)"
      ;;
  esac
  case $REF in
    ''|-*|*..*|*[!A-Za-z0-9._/+~-]*)
      die_usage "invalid --ref value: $REF"
      ;;
  esac
}

check_prereqs() {
  local remote=0 cmd missing=""
  for cmd in basename chmod cp dirname find head id mkdir mktemp mv readlink \
             realpath rm sed stat tr uname; do
    have "$cmd" || missing="$missing $cmd"
  done
  if [ -z "$LOCAL_SRC" ] || [ "$REF_EXPLICIT" -eq 1 ]; then
    remote=1
    for cmd in curl tar gzip; do
      have "$cmd" || missing="$missing $cmd"
    done
  fi
  if [ -n "$missing" ]; then
    die_dep "missing required command(s):$missing (install them and re-run)"
  fi
  if [ "$(uname -s 2>/dev/null)" != Linux ]; then
    die_dep "this setup script supports Linux only"
  fi
  if [ "$MODE" = user ] && [ "$PREFIX_EXPLICIT" -eq 0 ] && [ -z "${HOME:-}" ]; then
    die_dep "HOME is not set; pass --prefix DIR or run as a user with a home directory"
  fi
  if [ "$MODE" = system ] && [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    if have sudo; then
      PRIV=(sudo)
    elif have doas; then
      PRIV=(doas)
    else
      die_dep "--system needs root, sudo, or doas"
    fi
  fi
  if [ "$remote" -eq 1 ]; then
    validate_repo_ref
    info "Bash $BASH_VERSION on Linux; curl/tar available"
    info "Source: GitHub $REPO at ref '$REF'"
  else
    info "Bash $BASH_VERSION on Linux; local checkout found"
    info "Source: $LOCAL_SRC"
  fi
}

capture_path_to() {
  local _capture_var=$1 _capture_value
  shift
  _capture_value=$("$@" && printf '\001') || return 1
  _capture_value=${_capture_value%$'\001'}
  _capture_value=${_capture_value%$'\n'}
  printf -v "$_capture_var" '%s' "$_capture_value"
}

# Mirror install.sh's prefix, data, and config resolution so the launcher,
# manifest, and configuration paths checked after the install match it.
resolve_paths() {
  local raw p
  if [ -n "$PREFIX_ARG" ]; then
    raw=$PREFIX_ARG
  elif [ "$MODE" = system ]; then
    raw=/usr/local
  else
    raw="$HOME/.local"
  fi
  raw=${raw%/}
  [ -n "$raw" ] || raw=/
  capture_path_to PREFIX realpath -m -- "$raw" ||
    die "could not resolve install prefix: $raw"
  if [ "$MODE" = system ] || [ "$PREFIX_EXPLICIT" -eq 1 ]; then
    DATA_HOME="$PREFIX/share"
  else
    DATA_HOME="${XDG_DATA_HOME:-$PREFIX/share}"
  fi
  if [ -z "${XDG_CONFIG_HOME:-}" ] && [ -z "${HOME:-}" ]; then
    CONFIG_HOME="$PREFIX/config"
  else
    CONFIG_HOME="${XDG_CONFIG_HOME:-${HOME:-}/.config}"
  fi
  capture_path_to DATA_HOME realpath -m -- "$DATA_HOME" ||
    die "could not resolve data directory: $DATA_HOME"
  capture_path_to CONFIG_HOME realpath -m -- "$CONFIG_HOME" ||
    die "could not resolve config directory: $CONFIG_HOME"
  for p in "$PREFIX" "$DATA_HOME" "$CONFIG_HOME"; do
    if [ "$(printf '%s' "$p" | LC_ALL=C tr -d '\000-\037\177')" != "$p" ]; then
      die "install path must not contain control characters"
    fi
  done
  BIN="$PREFIX/bin"
  LIB="$PREFIX/lib/egomat"
  EGOMAT_BIN="$BIN/egomat"
}

validate_source() {
  local dir=$1 f
  for f in install.sh bin/egomat README.md LICENSE \
           lib/egomat-common.sh lib/egomat-tools.sh lib/egomat-ui.sh \
           lib/egomat-convert.sh lib/egomat-optimize.sh lib/egomat-menu.sh \
           lib/egomat-deps.sh; do
    if [ ! -f "$dir/$f" ]; then
      warn "source is missing required file: $dir/$f"
      return 1
    fi
  done
  return 0
}

prepare_source() {
  if [ -n "$LOCAL_SRC" ] && [ "$REF_EXPLICIT" -eq 0 ]; then
    step "Using local checkout"
    SRC_DIR=$LOCAL_SRC
    validate_source "$SRC_DIR" ||
      die "local checkout is incomplete: $SRC_DIR (run setup.sh --ref REF to download a fresh copy)"
    info "Source directory: $SRC_DIR"
    return 0
  fi

  step "Downloading egomat"
  WORKDIR=$(mktemp -d "${TMPDIR:-/tmp}/egomat-setup.XXXXXXXX") ||
    die "could not create a temporary directory"
  local archive="$WORKDIR/egomat.tar.gz"
  local url="https://codeload.github.com/${REPO}/tar.gz/${REF}"
  SRC_DIR="$WORKDIR/egomat"
  mkdir -p -- "$SRC_DIR" || die "could not create temporary source directory"
  info "Fetching $url"
  if ! curl -fsSL --proto '=https' --proto-redir '=https' \
       --retry 3 --retry-delay 1 --connect-timeout 15 --max-time 180 \
       -o "$archive" "$url"; then
    die "could not download $url (check network access and --ref)"
  fi
  if [ ! -s "$archive" ]; then
    die "downloaded archive is empty: $url"
  fi
  info "Extracting source archive..."
  if ! tar --strip-components=1 -C "$SRC_DIR" -xzf "$archive"; then
    die "could not extract the downloaded archive"
  fi
  validate_source "$SRC_DIR" || die "downloaded archive is incomplete: $url"
  info "Source ready in temporary directory (removed on exit)."
}

have_reader() {
  have magick || have convert || have ffmpeg || have ffprobe
}

plan_dependencies() {
  if [ "$DEP_TARGET" = none ]; then
    step "Checking image dependencies"
    if ! have_reader; then
      die_dep "--no-deps was given but no image reader is installed; install ImageMagick or FFmpeg first, or run setup.sh without --no-deps"
    fi
    info "An image reader is already installed; skipping package installation (--no-deps)."
    return 0
  fi

  step "Planning image dependencies"
  if [ "$DEP_TARGET" = all ]; then
    DEP_ARGS=(--all)
  fi
  local out rc
  out=$(EGOMAT_UI=none bash "$SRC_DIR/bin/egomat" deps install --dry-run "${DEP_ARGS[@]}" 2>&1)
  rc=$?
  if [ "$rc" -ne 0 ]; then
    printf '%s\n' "$out" >&2
    die_dep "could not plan dependency installation; install a supported package manager and an image reader first, or pass --no-deps"
  fi
  if [ -n "$out" ]; then
    printf '%s\n' "$out"
  fi
  case $out in
    *"Nothing to install"*)
      DEP_ACTION=0
      info "No packages need to be installed."
      ;;
    *)
      DEP_ACTION=1
      if [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ] &&
         ! have sudo && ! have doas; then
        die_dep "installing packages needs root, sudo, or doas; install the packages shown above manually or re-run as root"
      fi
      info "Package installation is required (plan shown above)."
      ;;
  esac
}

confirm_packages() {
  local reply=""
  if [ "$ASSUME_YES" -eq 1 ]; then
    return 0
  fi
  if { exec 9<>/dev/tty; } 2>/dev/null; then
    printf 'Install these packages now? [y/N] ' >&9
    IFS= read -r reply <&9 || reply=""
    exec 9<&- 9>&- 2>/dev/null || :
    case $reply in
      y|Y|yes|YES|Yes) return 0 ;;
    esac
    return 1
  fi
  return 1
}

run_install() {
  step "Installing egomat"
  local -a cmd=() args=("${INSTALL_ARGS[@]}")
  if [ "$MODE" = system ] && [ "$DRY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
    cmd=("${PRIV[@]}" bash "$SRC_DIR/install.sh")
  else
    cmd=(bash "$SRC_DIR/install.sh")
  fi
  if [ "$DRY" -eq 1 ]; then
    args+=(--dry-run)
  fi
  if ! "${cmd[@]}" "${args[@]}"; then
    die "install.sh failed; see the messages above"
  fi
  if [ "$DRY" -eq 0 ] && [ ! -x "$EGOMAT_BIN" ]; then
    die "install.sh finished but the launcher is missing or not executable: $EGOMAT_BIN"
  fi
}

configure_environment() {
  step "Configuring environment"
  if [ "$MODE" = user ]; then
    if [ -d "$CONFIG_HOME/egomat" ] && [ -d "$CONFIG_HOME/egomat/presets" ]; then
      info "User configuration directories already exist: $CONFIG_HOME/egomat"
    else
      mkdir -p -- "$CONFIG_HOME/egomat/presets" ||
        die "could not create configuration directories under $CONFIG_HOME"
      CONFIG_PREPARED=1
      info "Prepared user configuration directories: $CONFIG_HOME/egomat"
    fi
  fi
  export PATH="$BIN:$PATH"
  info "Using $BIN for verification commands."
}

install_dependencies() {
  if [ "$DEP_TARGET" = none ] || [ "$DEP_ACTION" -eq 0 ]; then
    return 0
  fi
  step "Installing image dependencies"
  local rc
  "$EGOMAT_BIN" deps install --yes "${DEP_ARGS[@]}"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    if [ "$rc" -eq 4 ]; then
      die_dep "dependency installation failed (exit $rc); see the messages above"
    fi
    die "dependency installation failed (exit $rc); see the messages above"
  fi
}

verify_install() {
  step "Verifying installation"
  local out rc
  if [ ! -x "$EGOMAT_BIN" ]; then
    die "installed command not found or not executable: $EGOMAT_BIN"
  fi
  out=$("$EGOMAT_BIN" version 2>&1)
  rc=$?
  if [ "$rc" -ne 0 ]; then
    printf '%s\n' "$out" >&2
    die "installed egomat failed to run 'version' (exit $rc)"
  fi
  info "Installed command: $out"
  out=$("$EGOMAT_BIN" deps check 2>&1)
  rc=$?
  if [ "$rc" -ne 0 ]; then
    printf '%s\n' "$out" >&2
    die_dep "dependency check failed: an image reader (ImageMagick or FFmpeg) is still missing"
  fi
  info "Dependency check passed: an image reader is available."
  "$EGOMAT_BIN" doctor
  rc=$?
  if [ "$rc" -ne 0 ]; then
    if [ "$rc" -eq 4 ]; then
      die_dep "egomat doctor reported a missing required component (see above)"
    fi
    die "egomat doctor failed (exit $rc)"
  fi
}

print_summary() {
  say ""
  if [ "$DRY" -eq 1 ]; then
    say "Dry run complete — no changes were made."
    return 0
  fi
  say "Egomat setup complete."
  say "  command : $EGOMAT_BIN"
  say "  library : $LIB"
  if [ "$MODE" = user ]; then
    if [ "$CONFIG_PREPARED" -eq 1 ]; then
      say "  config  : $CONFIG_HOME/egomat (prepared)"
    else
      say "  config  : $CONFIG_HOME/egomat"
    fi
  fi
  case ":${ORIGINAL_PATH}:" in
    *:"$BIN":*) ;;
    *)
      say ""
      say "Note: $BIN is not in your current PATH. Add it with:"
      printf '  export PATH=%q:"$PATH"\n' "$BIN"
      say "Put that line in your shell startup file (for example ~/.profile) to keep it."
      ;;
  esac
  say ""
  say "Next: open a new shell and run 'egomat help' or 'egomat doctor'."
  say "PATH and shell startup files were not edited."
}

main() {
  check_shell_version
  parse_args "$@"
  detect_local_source
  step "Checking prerequisites"
  check_prereqs
  resolve_paths
  prepare_source
  plan_dependencies
  if [ "$DRY" -eq 1 ]; then
    run_install
    print_summary
    return 0
  fi
  if [ "$DEP_ACTION" -eq 1 ] && [ "$ASSUME_YES" -ne 1 ]; then
    if ! confirm_packages; then
      die "package installation was not confirmed (or no terminal is available); no changes were made. Re-run with --yes to install non-interactively."
    fi
  fi
  run_install
  configure_environment
  install_dependencies
  verify_install
  print_summary
}

main "$@"
