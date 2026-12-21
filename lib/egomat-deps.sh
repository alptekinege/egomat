# shellcheck shell=bash
# egomat — dependency registry and the "egomat deps" command.
#
# One table holds every known dependency, the commands that satisfy it, the
# task group it belongs to, and its package name per distribution family.
# "deps check" reports presence, "deps install" installs missing packages
# through the system package manager, and "deps download" fetches package
# files without installing them. Every action prints the exact package names
# and command before it runs, so a package name that differs on a particular
# distribution can be seen (and corrected) before anything is changed.

# id|probe commands (any one present means installed)|group|description|arch|debian|fedora|suse|alpine
# shellcheck disable=SC2016
_EGOMAT_DEPS_TABLE='
imagemagick|magick convert|reader|ImageMagick (read/convert/optimize)|imagemagick|imagemagick|ImageMagick|ImageMagick|imagemagick
ffmpeg|ffmpeg ffprobe|reader|FFmpeg (convert/ffprobe reader)|ffmpeg|ffmpeg|ffmpeg-free|ffmpeg|ffmpeg
cwebp|cwebp|webp|WebP encoder|libwebp-utils|webp|libwebp-tools|libwebp-tools|libwebp-tools
dwebp|dwebp|webp|WebP decoder (optimize)|libwebp-utils|webp|libwebp-tools|libwebp-tools|libwebp-tools
webpmux|webpmux|webp|WebP metadata (optimize)|libwebp-utils|webp|libwebp-tools|libwebp-tools|libwebp-tools
avifenc|avifenc|avif|AVIF encoder|libavif|libavif-bin|libavif-tools|avif-tools|libavif-apps
img2pdf|img2pdf|pdf|PDF from JPEG/PNG|img2pdf|img2pdf|python3-img2pdf|img2pdf|py3-img2pdf
rsvg-convert|rsvg-convert|svg|SVG renderer (librsvg)|librsvg|librsvg2-bin|librsvg2-tools|rsvg-convert|rsvg-convert
inkscape|inkscape|svg|SVG renderer (Inkscape)|inkscape|inkscape|inkscape|inkscape|inkscape
resvg|resvg|svg|SVG renderer (resvg)|resvg|resvg|resvg|resvg|resvg
oxipng|oxipng|optimize|PNG, lossless|oxipng|oxipng|oxipng|oxipng|oxipng
optipng|optipng|optimize|PNG, lossless|optipng|optipng|optipng|optipng|optipng
zopflipng|zopflipng|optimize|PNG, lossless (Zopfli)|zopfli|zopfli|zopfli|zopfli|zopfli
pngquant|pngquant|optimize|PNG, lossy quantiser|pngquant|pngquant|pngquant|pngquant|pngquant
jpegoptim|jpegoptim|optimize|JPEG|jpegoptim|jpegoptim|jpegoptim|jpegoptim|jpegoptim
jpegtran|jpegtran|optimize|JPEG, lossless|libjpeg-turbo|libjpeg-turbo-progs|libjpeg-turbo-utils|libjpeg-turbo|libjpeg-turbo-utils
gifsicle|gifsicle|optimize|GIF|gifsicle|gifsicle|gifsicle|gifsicle|gifsicle
svgo|svgo|optimize|SVG|svgo|svgo|svgo|svgo|svgo
kdialog|kdialog|dialog|KDE dialogs|kdialog|kdialog|kdialog|kdialog|kdialog
zenity|zenity|dialog|GTK dialogs|zenity|zenity|zenity|zenity|zenity
notify-send|notify-send|notify|Desktop notifications|libnotify|libnotify-bin|libnotify|libnotify-tools|libnotify
'

# Package-manager state resolved for this run: the manager command
# (pacman, apt-get, dnf, zypper, apk) and its distribution family (arch,
# debian, fedora, suse, alpine). Both stay empty when none was found.
_DEPS_MANAGER=""
_DEPS_FAMILY=""

# Plan state shared by the rest of the command: the selected entries that
# still need action, their unique package names, the numbered command to
# run, and the note to print when nothing is selected.
_DEPS_ACT_IDS=""
_DEPS_PKGS=()
_DEPS_CMD=()
_DEPS_EMPTY_NOTE=""
_DEPS_ROOT=""

# Print the distribution family for package manager $1.
deps_family_of() {
  case $1 in
    pacman)  printf 'arch\n' ;;
    apt-get) printf 'debian\n' ;;
    dnf)     printf 'fedora\n' ;;
    zypper)  printf 'suse\n' ;;
    apk)     printf 'alpine\n' ;;
    *) return 1 ;;
  esac
}

# Resolve the package manager: $1 is an explicit --manager value (empty to
# detect from /etc/os-release and PATH). Sets _DEPS_MANAGER and _DEPS_FAMILY;
# returns 1 when no supported manager is available.
deps_resolve_manager() {
  local want=${1-} id="" like="" key val families cand
  _DEPS_MANAGER=""
  _DEPS_FAMILY=""
  if [ -n "$want" ]; then
    case $want in
      apt) want=apt-get ;;
      pacman|apt-get|dnf|zypper|apk) ;;
      *) return 1 ;;
    esac
    _DEPS_MANAGER=$want
    _DEPS_FAMILY=$(deps_family_of "$want")
    return 0
  fi
  if [ -r /etc/os-release ]; then
    while IFS='=' read -r key val; do
      val=${val#\"}
      val=${val%\"}
      case $key in
        ID) id=${val,,} ;;
        ID_LIKE) like=${val,,} ;;
      esac
    done < /etc/os-release
  fi
  families=" $id $like "
  case $families in
    *arch*|*cachyos*|*manjaro*|*endeavouros*|*garuda*|*artix*|*arcolinux*)
      cand=pacman ;;
    *debian*|*ubuntu*|*mint*|*pop*|*kali*|*raspbian*|*elementary*|*zorin*|*devuan*)
      cand=apt-get ;;
    *fedora*|*rhel*|*centos*|*rocky*|*almalinux*|*nobara*)
      cand=dnf ;;
    *suse*|*sles*)
      cand=zypper ;;
    *alpine*|*postmarketos*)
      cand=apk ;;
    *) cand="" ;;
  esac
  if [ -n "$cand" ] && have "$cand"; then
    _DEPS_MANAGER=$cand
  else
    for cand in pacman apt-get dnf zypper apk; do
      if have "$cand"; then
        _DEPS_MANAGER=$cand
        break
      fi
    done
  fi
  if [ -n "$_DEPS_MANAGER" ]; then
    _DEPS_FAMILY=$(deps_family_of "$_DEPS_MANAGER")
  fi
  [ -n "$_DEPS_MANAGER" ]
}

# Apply an explicit --manager value (empty detects from the system). An
# unsupported value is a usage error; no manager found is not.
deps_apply_manager() {
  local want=${1-}
  if [ -n "$want" ]; then
    case $want in
      apt|pacman|apt-get|dnf|zypper|apk) ;;
      *)
        die_usage "deps: unsupported package manager: $want (use pacman, apt-get, dnf, zypper, or apk)"
        ;;
    esac
  fi
  deps_resolve_manager "$want" || true
}

# Look up registered entry $1. Sets _DEPS_ID, _DEPS_CMDS, _DEPS_GROUP and
# _DEPS_DESC; returns 1 when the entry is unknown.
deps_lookup() {
  local want=$1 id cmds grp desc rest
  while IFS='|' read -r id cmds grp desc rest; do
    [ -n "$id" ] || continue
    if [ "$id" = "$want" ]; then
      _DEPS_ID=$id
      _DEPS_CMDS=$cmds
      _DEPS_GROUP=$grp
      _DEPS_DESC=$desc
      return 0
    fi
  done <<EOF
$_EGOMAT_DEPS_TABLE
EOF
  return 1
}

# Print the package name of entry $1 for family $2, or the current family
# when $2 is empty. Returns 1 when the entry or family has no mapping.
deps_package_for() {
  local want=$1 family=${2-${_DEPS_FAMILY-}}
  local id cmds grp desc a d f s al
  while IFS='|' read -r id cmds grp desc a d f s al; do
    [ -n "$id" ] || continue
    [ "$id" = "$want" ] || continue
    case $family in
      arch)   printf '%s\n' "$a" ;;
      debian) printf '%s\n' "$d" ;;
      fedora) printf '%s\n' "$f" ;;
      suse)   printf '%s\n' "$s" ;;
      alpine) printf '%s\n' "$al" ;;
      *) return 1 ;;
    esac
    return 0
  done <<EOF
$_EGOMAT_DEPS_TABLE
EOF
  return 1
}

# Find the first installed command of entry $1. Sets _DEPS_FOUND_CMD and
# _DEPS_FOUND_PATH; returns 0 when one of its commands is on PATH.
deps_find_present() {
  local id=$1 c path=""
  deps_lookup "$id" || return 1
  for c in $_DEPS_CMDS; do
    if have "$c"; then
      path=$(command -v -- "$c" 2>/dev/null) || path=""
      _DEPS_FOUND_CMD=$c
      _DEPS_FOUND_PATH=$path
      return 0
    fi
  done
  _DEPS_FOUND_CMD=""
  _DEPS_FOUND_PATH=""
  return 1
}

# Print the entry ids that word $1 names: an id, a group, or an alias.
# Prints nothing and returns 1 when the word names nothing.
deps_expand_target() {
  local want=$1 id cmds grp desc rest found=0
  case $want in
    magick)  want=imagemagick ;;
    ffprobe) want=ffmpeg ;;
    zopfli)  want=zopflipng ;;
  esac
  while IFS='|' read -r id cmds grp desc rest; do
    [ -n "$id" ] || continue
    if [ "$id" = "$want" ] || [ "$grp" = "$want" ]; then
      printf '%s\n' "$id"
      found=1
    fi
  done <<EOF
$_EGOMAT_DEPS_TABLE
EOF
  [ "$found" -eq 1 ]
}

# Add id $2 to the space-separated list $1 unless it is already there;
# prints the resulting list.
deps_list_add() {
  case " $1 " in
    *" $2 "*) printf '%s' "$1" ;;
    *)        printf '%s' "${1:+$1 }$2" ;;
  esac
}

# Print $1 quoted for a shell command line when it needs quoting.
deps_shell_quote() {
  local s=${1-}
  case $s in
    ''|*[!A-Za-z0-9_@%+=:,./-]*)
      printf "'%s'" "${s//\'/\'\\\'\'}"
      ;;
    *) printf '%s' "$s" ;;
  esac
}

# Print arguments joined with spaces, quoting the ones that need it.
deps_print_words() {
  local first=1 arg
  for arg in "$@"; do
    [ "$first" -eq 1 ] || printf ' '
    deps_shell_quote "$arg"
    first=0
  done
}

# Print one command line with a closing newline.
deps_print_cmd() {
  deps_print_words "$@"
  printf '\n'
}

# Set _DEPS_ROOT to the privilege tool ("sudo" or "doas") to prefix the
# package-manager command when not root; an empty value when already root.
# Returns 1 when not root and neither tool is installed.
deps_root_prefix() {
  _DEPS_ROOT=""
  if [ "${EUID:-0}" -eq 0 ]; then
    return 0
  fi
  if have sudo; then
    _DEPS_ROOT=sudo
    return 0
  fi
  if have doas; then
    _DEPS_ROOT=doas
    return 0
  fi
  return 1
}

# Print one row of the check report. $1 present (0/1), $2 id, $3 description,
# $4 package name (empty when no package manager is known).
_deps_check_row() {
  local present=$1 id=$2 desc=$3 pkg=$4 status
  if [ "$present" -eq 1 ]; then status=ok; else status=missing; fi
  if [ -n "$pkg" ]; then
    printf '  %-7s %-14s %-33s %s\n' "$status" "$id" "$desc" "$pkg"
  else
    printf '  %-7s %-14s %s\n' "$status" "$id" "$desc"
  fi
}

# Print the selected entries with their descriptions and, when a package
# manager was resolved, the package name.
_deps_print_selection() {
  local id desc pkg
  for id in $_DEPS_ACT_IDS; do
    deps_lookup "$id" || continue
    desc=$_DEPS_DESC
    if [ -n "$_DEPS_FAMILY" ]; then
      pkg=$(deps_package_for "$id") || pkg="-"
      printf '  %-14s %-33s %s\n' "$id" "$desc" "$pkg"
    else
      printf '  %-14s %s\n' "$id" "$desc"
    fi
  done
}

# ---------------------------------------------------------------------------
# deps check
# ---------------------------------------------------------------------------
_deps_cmd_check() {
  local json=0 only_missing=0 manager_opt=""
  while [ $# -gt 0 ]; do
    case $1 in
      --json) json=1; shift ;;
      --missing) only_missing=1; shift ;;
      --manager)
        [ $# -ge 2 ] && [ -n "$2" ] || die_usage "option --manager needs a value"
        manager_opt=$2; shift 2 ;;
      --manager=*)
        [ -n "${1#*=}" ] || die_usage "option --manager needs a value"
        manager_opt=${1#*=}; shift ;;
      --) die_usage "deps check: unexpected argument: --" ;;
      -*) die_usage "deps check: unknown option: $1" ;;
      *)  die_usage "deps check: unexpected argument: $1" ;;
    esac
  done
  deps_apply_manager "$manager_opt"
  if [ "$json" -eq 1 ] && [ "$only_missing" -eq 1 ]; then
    die_usage "deps check: --json and --missing cannot be combined"
  fi

  local -a ids=() groups=() descs=() cmdsets=() pkgs=() founds=() paths=() presents=()
  local id cmds grp desc a d f s al pkg found path c i n total=0 missing=0 required_ok=0
  while IFS='|' read -r id cmds grp desc a d f s al; do
    [ -n "$id" ] || continue
    pkg=""
    case $_DEPS_FAMILY in
      arch) pkg=$a ;;
      debian) pkg=$d ;;
      fedora) pkg=$f ;;
      suse) pkg=$s ;;
      alpine) pkg=$al ;;
    esac
    found=""
    path=""
    for c in $cmds; do
      if have "$c"; then
        found=$c
        path=$(command -v -- "$c" 2>/dev/null) || path=""
        break
      fi
    done
    ids+=("$id")
    groups+=("$grp")
    descs+=("$desc")
    cmdsets+=("$cmds")
    pkgs+=("$pkg")
    founds+=("$found")
    paths+=("$path")
    if [ -n "$found" ]; then
      presents+=(1)
    else
      presents+=(0)
    fi
  done <<EOF
$_EGOMAT_DEPS_TABLE
EOF

  n=${#ids[@]}
  for ((i = 0; i < n; i++)); do
    total=$((total + 1))
    if [ "${presents[$i]}" -eq 0 ]; then
      missing=$((missing + 1))
    elif [ "${groups[$i]}" = reader ]; then
      required_ok=1
    fi
  done

  if [ "$json" -eq 1 ]; then
    local q="" cc first
    printf '{\n'
    printf '  "schema": "egomat.deps/1",\n'
    json_quote_to q "$EGOMAT_VERSION"
    printf '  "egomat_version": %s,\n' "$q"
    json_opt_to q "$_DEPS_MANAGER"
    printf '  "package_manager": %s,\n' "$q"
    json_opt_to q "$_DEPS_FAMILY"
    printf '  "package_family": %s,\n' "$q"
    if [ "$required_ok" -eq 1 ]; then
      printf '  "required_ok": true,\n'
    else
      printf '  "required_ok": false,\n'
    fi
    printf '  "dependencies": [\n'
    for ((i = 0; i < n; i++)); do
      [ "$i" -eq 0 ] || printf ',\n'
      printf '    {\n'
      json_quote_to q "${ids[$i]}"
      printf '      "id": %s,\n' "$q"
      printf '      "commands": ['
      first=1
      for cc in ${cmdsets[$i]}; do
        [ "$first" -eq 1 ] || printf ', '
        json_quote_to q "$cc"
        printf '%s' "$q"
        first=0
      done
      printf '],\n'
      json_quote_to q "${groups[$i]}"
      printf '      "group": %s,\n' "$q"
      json_quote_to q "${descs[$i]}"
      printf '      "description": %s,\n' "$q"
      if [ "${groups[$i]}" = reader ]; then
        printf '      "required": true,\n'
      else
        printf '      "required": false,\n'
      fi
      if [ "${presents[$i]}" -eq 1 ]; then
        printf '      "present": true,\n'
      else
        printf '      "present": false,\n'
      fi
      json_opt_to q "${founds[$i]}"
      printf '      "found": %s,\n' "$q"
      json_opt_to q "${paths[$i]}"
      printf '      "path": %s,\n' "$q"
      json_opt_to q "${pkgs[$i]}"
      printf '      "package": %s\n' "$q"
      printf '    }'
    done
    printf '\n  ]\n}\n'
    if [ "$required_ok" -eq 1 ]; then
      return "$EGOMAT_EXIT_SUCCESS"
    fi
    return "$EGOMAT_EXIT_DEPENDENCY"
  fi

  printf '%s %s dependency check' "$EGOMAT_NAME" "$EGOMAT_VERSION"
  if [ -n "$_DEPS_MANAGER" ]; then
    printf ' - package manager: %s (%s)' "$_DEPS_MANAGER" "$_DEPS_FAMILY"
  else
    printf ' - no package manager detected'
  fi
  printf '\n\n'

  local showed=0
  printf 'Image readers (at least one required):\n'
  for ((i = 0; i < n; i++)); do
    [ "${groups[$i]}" = reader ] || continue
    if [ "$only_missing" -eq 1 ] && [ "${presents[$i]}" -eq 1 ]; then continue; fi
    _deps_check_row "${presents[$i]}" "${ids[$i]}" "${descs[$i]}" "${pkgs[$i]}"
    showed=1
  done
  if [ "$showed" -eq 0 ]; then
    printf '  (none missing)\n'
  fi

  printf '\nOptional tools:\n'
  showed=0
  for ((i = 0; i < n; i++)); do
    [ "${groups[$i]}" = reader ] && continue
    if [ "$only_missing" -eq 1 ] && [ "${presents[$i]}" -eq 1 ]; then continue; fi
    _deps_check_row "${presents[$i]}" "${ids[$i]}" "${descs[$i]}" "${pkgs[$i]}"
    showed=1
  done
  if [ "$showed" -eq 0 ]; then
    printf '  (none missing)\n'
  fi

  printf '\n'
  if [ "$required_ok" -eq 0 ]; then
    local reader_pkg=""
    if [ -n "$_DEPS_FAMILY" ]; then
      reader_pkg=$(deps_package_for imagemagick) || reader_pkg=""
    fi
    [ -n "$reader_pkg" ] || reader_pkg=imagemagick
    printf 'No image reader is installed: ImageMagick or FFmpeg is required.\n'
    if [ -n "$_DEPS_MANAGER" ]; then
      printf "next: run '%s deps install' to install %s with %s\n" \
        "$EGOMAT_NAME" "$reader_pkg" "$_DEPS_MANAGER"
    else
      printf "next: install ImageMagick or FFmpeg with your system package manager, or pass --manager NAME\n"
    fi
    return "$EGOMAT_EXIT_DEPENDENCY"
  fi
  if [ "$missing" -eq 0 ]; then
    printf 'All %d dependencies are present.\n' "$total"
    return "$EGOMAT_EXIT_SUCCESS"
  fi
  printf '%d of %d dependencies are missing; an image reader is present.\n' \
    "$missing" "$total"
  if [ -n "$_DEPS_MANAGER" ]; then
    printf "next: run '%s deps install --all' to install them with %s, or '%s deps install TOOL...' for a subset\n" \
      "$EGOMAT_NAME" "$_DEPS_MANAGER" "$EGOMAT_NAME"
  else
    printf 'next: install the missing packages with your system package manager, or pass --manager NAME\n'
  fi
  return "$EGOMAT_EXIT_SUCCESS"
}

# ---------------------------------------------------------------------------
# Target selection shared by install and download
# ---------------------------------------------------------------------------
# Resolve the requested targets into _DEPS_ACT_IDS and _DEPS_PKGS.
# Arguments: mode (install|download), all flag (0|1), then target words.
_deps_plan_selection() {
  local mode=$1 all=$2
  shift 2
  local -a words=("$@")
  local want_ids="" w id rest present pkg p dup=0 had_reader=0
  local -a expanded=()

  if deps_find_present imagemagick || deps_find_present ffmpeg; then
    had_reader=1
  fi
  _DEPS_ACT_IDS=""
  _DEPS_PKGS=()
  _DEPS_EMPTY_NOTE=""

  if [ ${#words[@]} -gt 0 ] && [ "$all" -eq 1 ]; then
    die_usage "deps $mode: --all cannot be combined with target names"
  fi

  if [ ${#words[@]} -gt 0 ]; then
    for w in "${words[@]}"; do
      expanded=()
      while IFS= read -r id; do
        [ -n "$id" ] || continue
        expanded+=("$id")
      done <<EOF
$(deps_expand_target "$w")
EOF
      if [ ${#expanded[@]} -eq 0 ]; then
        die_usage "deps $mode: unknown dependency: $w (use a tool name, a group like optimize, or --all)"
      fi
      for id in "${expanded[@]}"; do
        want_ids=$(deps_list_add "$want_ids" "$id")
      done
    done
  elif [ "$all" -eq 1 ]; then
    while IFS='|' read -r id rest; do
      [ -n "$id" ] || continue
      want_ids=$(deps_list_add "$want_ids" "$id")
    done <<EOF
$_EGOMAT_DEPS_TABLE
EOF
  elif [ "$had_reader" -eq 0 ]; then
    want_ids=imagemagick
  fi

  for id in $want_ids; do
    present=0
    if deps_find_present "$id"; then present=1; fi
    if [ "$mode" = install ] && [ "$present" -eq 1 ]; then
      printf 'already installed: %s (%s)\n' "$id" "$_DEPS_FOUND_PATH"
      continue
    fi
    _DEPS_ACT_IDS=$(deps_list_add "$_DEPS_ACT_IDS" "$id")
  done

  if [ -z "$_DEPS_ACT_IDS" ]; then
    if [ ${#words[@]} -eq 0 ] && [ "$all" -eq 0 ]; then
      if [ "$mode" = install ]; then
        _DEPS_EMPTY_NOTE="Nothing to install: an image reader is already installed."
      else
        _DEPS_EMPTY_NOTE="Nothing to download: an image reader is already installed (name a tool or use --all)."
      fi
    elif [ "$mode" = install ]; then
      _DEPS_EMPTY_NOTE="Nothing to install: the selected dependencies are already installed."
    else
      _DEPS_EMPTY_NOTE="Nothing to download: no dependency was selected."
    fi
    return 0
  fi

  if [ -n "$_DEPS_FAMILY" ]; then
    for id in $_DEPS_ACT_IDS; do
      if ! pkg=$(deps_package_for "$id"); then pkg=""; fi
      if [ -z "$pkg" ]; then
        log_warn "no package name is known for $id on $_DEPS_FAMILY"
        continue
      fi
      dup=0
      for p in "${_DEPS_PKGS[@]}"; do
        if [ "$p" = "$pkg" ]; then dup=1; break; fi
      done
      [ "$dup" -eq 1 ] || _DEPS_PKGS+=("$pkg")
    done
  fi
  return 0
}

# Print the header line for the selected entries. $1 is the action title
# ("Dependencies to install" or "Packages to download").
_deps_plan_header() {
  if [ -n "$_DEPS_MANAGER" ]; then
    printf '%s (%s):\n' "$1" "$_DEPS_MANAGER"
  else
    printf '%s:\n' "$1"
  fi
}

# Ask before running a command; returns non-zero when not confirmed or not
# reached from a terminal. --yes bypasses this in the caller.
_deps_confirm() {
  local reply=""
  if [ ! -t 0 ]; then
    printf 'Not a terminal: re-run with --yes to run this command.\n' >&2
    return 1
  fi
  printf 'Run it? [y/N] '
  IFS= read -r reply || reply=""
  case $reply in
    y|Y|yes|YES|Yes) return 0 ;;
  esac
  printf 'Aborted; nothing was changed.\n' >&2
  return 1
}

# ---------------------------------------------------------------------------
# deps install
# ---------------------------------------------------------------------------
_deps_run_install() {
  local dry=$1 yes=$2 rc=0 id p

  if [ -z "$_DEPS_ACT_IDS" ]; then
    printf '%s\n' "$_DEPS_EMPTY_NOTE"
    return 0
  fi
  _deps_plan_header "Dependencies to install"
  _deps_print_selection

  if [ -z "$_DEPS_MANAGER" ]; then
    printf '\n'
    printf 'No supported package manager found (tried pacman, apt-get, dnf, zypper, apk).\n'
    printf 'next: install them with your system package manager, or pass --manager NAME\n'
    return "$EGOMAT_EXIT_DEPENDENCY"
  fi

  if [ ${#_DEPS_PKGS[@]} -eq 0 ]; then
    log_error "deps install: no installable package name for the selection on $_DEPS_FAMILY"
    return "$EGOMAT_EXIT_DEPENDENCY"
  fi

  _DEPS_CMD=()
  if ! deps_root_prefix; then
    if [ "$dry" -eq 1 ]; then
      printf 'note: not root and neither sudo nor doas is installed; run the command as root\n'
    else
      log_error "deps install: installing packages needs root privileges (run as root or install sudo/doas)"
      return "$EGOMAT_EXIT_DEPENDENCY"
    fi
  fi
  [ -n "$_DEPS_ROOT" ] && _DEPS_CMD+=("$_DEPS_ROOT")
  case $_DEPS_MANAGER in
    pacman)  _DEPS_CMD+=(pacman -S --needed --noconfirm "${_DEPS_PKGS[@]}") ;;
    apt-get) _DEPS_CMD+=(apt-get install -y --no-install-recommends "${_DEPS_PKGS[@]}") ;;
    dnf)     _DEPS_CMD+=(dnf install -y "${_DEPS_PKGS[@]}") ;;
    zypper)  _DEPS_CMD+=(zypper --non-interactive install "${_DEPS_PKGS[@]}") ;;
    apk)     _DEPS_CMD+=(apk add "${_DEPS_PKGS[@]}") ;;
  esac
  printf '\nCommand:\n  '
  deps_print_cmd "${_DEPS_CMD[@]}"

  if [ "$dry" -eq 1 ]; then
    return 0
  fi
  if ! have "$_DEPS_MANAGER"; then
    log_error "deps install: package manager not found: $_DEPS_MANAGER"
    return "$EGOMAT_EXIT_DEPENDENCY"
  fi
  if [ "$yes" -ne 1 ]; then
    _deps_confirm || return 1
  fi

  "${_DEPS_CMD[@]}"
  rc=$?
  if [ "$rc" -ne 0 ]; then
    log_error "$_DEPS_MANAGER failed (exit $rc)"
    return 1
  fi

  printf '\nInstalled:\n'
  local still=""
  for id in $_DEPS_ACT_IDS; do
    if deps_find_present "$id"; then
      printf '  %-7s %-14s %s\n' ok "$id" "$_DEPS_FOUND_PATH"
    else
      printf '  %-7s %-14s not found on PATH after install\n' missing "$id"
      still="${still:+$still }$id"
    fi
  done
  if [ -n "$still" ]; then
    log_error "package manager finished but these tools are still missing: $still"
    return 1
  fi
  return 0
}

_deps_cmd_install() {
  local dry=0 yes=0 all=0 manager_opt=""
  local -a words=()
  while [ $# -gt 0 ]; do
    case $1 in
      -n|--dry-run) dry=1; shift ;;
      -y|--yes) yes=1; shift ;;
      --all) all=1; shift ;;
      --manager)
        [ $# -ge 2 ] && [ -n "$2" ] || die_usage "option --manager needs a value"
        manager_opt=$2; shift 2 ;;
      --manager=*)
        [ -n "${1#*=}" ] || die_usage "option --manager needs a value"
        manager_opt=${1#*=}; shift ;;
      --)
        shift
        while [ $# -gt 0 ]; do words+=("$1"); shift; done ;;
      -*) die_usage "deps install: unknown option: $1" ;;
      *) words+=("$1"); shift ;;
    esac
  done
  deps_apply_manager "$manager_opt"
  _deps_plan_selection install "$all" "${words[@]}"
  _deps_run_install "$dry" "$yes"
}

# ---------------------------------------------------------------------------
# deps download
# ---------------------------------------------------------------------------
_deps_run_download() {
  local dry=$1 yes=$2 to=$3 rc=0 apt_mode=0 count=0 to_disp=""

  if [ -z "$_DEPS_ACT_IDS" ]; then
    printf '%s\n' "$_DEPS_EMPTY_NOTE"
    return 0
  fi
  _deps_plan_header "Packages to download"
  _deps_print_selection

  if [ -z "$_DEPS_MANAGER" ]; then
    printf '\n'
    printf 'No supported package manager found (tried pacman, apt-get, dnf, zypper, apk).\n'
    printf 'next: install them with your system package manager, or pass --manager NAME\n'
    return "$EGOMAT_EXIT_DEPENDENCY"
  fi
  if [ ${#_DEPS_PKGS[@]} -eq 0 ]; then
    log_error "deps download: no package name for the selection on $_DEPS_FAMILY"
    return "$EGOMAT_EXIT_DEPENDENCY"
  fi

  if [ -e "$to" ] && [ ! -d "$to" ]; then
    log_error "deps download: not a directory: $to"
    return 1
  fi
  if [ "$dry" -eq 0 ]; then
    if ! mkdir -p -- "$to"; then
      log_error "deps download: cannot create directory: $to"
      return 1
    fi
    if [ ! -w "$to" ]; then
      log_error "deps download: directory is not writable: $to"
      return 1
    fi
  fi

  _DEPS_CMD=()
  case $_DEPS_MANAGER in
    pacman)
      if ! deps_root_prefix; then
        if [ "$dry" -eq 1 ]; then
          printf 'note: not root and neither sudo nor doas is installed; run the command as root\n'
        else
          log_error "deps download: pacman needs root privileges to download (run as root or install sudo/doas)"
          return "$EGOMAT_EXIT_DEPENDENCY"
        fi
      fi
      [ -n "$_DEPS_ROOT" ] && _DEPS_CMD+=("$_DEPS_ROOT")
      _DEPS_CMD+=(pacman -Sw --noconfirm --cachedir "$to" "${_DEPS_PKGS[@]}")
      ;;
    apt-get)
      apt_mode=1
      ;;
    dnf)
      _DEPS_CMD=(dnf download --resolve --destdir "$to" "${_DEPS_PKGS[@]}")
      ;;
    zypper)
      _DEPS_CMD=(zypper --non-interactive --pkg-cache-dir "$to" download "${_DEPS_PKGS[@]}")
      ;;
    apk)
      _DEPS_CMD=(apk fetch --output "$to" "${_DEPS_PKGS[@]}")
      ;;
  esac

  printf '\nCommand:\n  '
  if [ "$apt_mode" -eq 1 ]; then
    printf '(cd '
    deps_shell_quote "$to"
    printf ' && '
    deps_print_words apt-get download "${_DEPS_PKGS[@]}"
    printf ')\n'
  else
    deps_print_cmd "${_DEPS_CMD[@]}"
  fi

  if [ "$dry" -eq 1 ]; then
    return 0
  fi
  if ! have "$_DEPS_MANAGER"; then
    log_error "deps download: package manager not found: $_DEPS_MANAGER"
    return "$EGOMAT_EXIT_DEPENDENCY"
  fi
  if [ "$yes" -ne 1 ]; then
    _deps_confirm || return 1
  fi

  if [ "$apt_mode" -eq 1 ]; then
    ( cd -- "$to" && apt-get download "${_DEPS_PKGS[@]}" )
    rc=$?
  else
    "${_DEPS_CMD[@]}"
    rc=$?
  fi
  if [ "$rc" -ne 0 ]; then
    log_error "$_DEPS_MANAGER failed (exit $rc)"
    return 1
  fi

  if [ -d "$to" ]; then
    count=$(find "$to" -type f 2>/dev/null | wc -l | tr -d ' ')
  fi
  to_disp=$(sanitize_display "$to")
  if [ "${count:-0}" -eq 0 ]; then
    log_warn "deps download: no package files appeared in $to_disp"
    return 1
  fi
  printf '\nDownloaded %d file(s) into %s.\n' "$count" "$to_disp"
  printf 'next: install them offline:\n  '
  case $_DEPS_MANAGER in
    pacman)  printf 'sudo pacman -U %s/*.pkg.tar.*\n' "$(deps_shell_quote "$to")" ;;
    apt-get) printf 'sudo apt-get install %s/*.deb\n' "$(deps_shell_quote "$to")" ;;
    dnf)     printf 'sudo dnf install %s/*.rpm\n' "$(deps_shell_quote "$to")" ;;
    zypper)  printf 'sudo zypper install %s/*.rpm\n' "$(deps_shell_quote "$to")" ;;
    apk)     printf 'sudo apk add --allow-untrusted %s/*.apk\n' "$(deps_shell_quote "$to")" ;;
  esac
  return 0
}

_deps_cmd_download() {
  local dry=0 yes=0 all=0 manager_opt="" to=""
  local -a words=()
  while [ $# -gt 0 ]; do
    case $1 in
      -n|--dry-run) dry=1; shift ;;
      -y|--yes) yes=1; shift ;;
      --all) all=1; shift ;;
      --to)
        [ $# -ge 2 ] && [ -n "$2" ] || die_usage "option --to needs a value"
        to=$2; shift 2 ;;
      --to=*)
        [ -n "${1#*=}" ] || die_usage "option --to needs a value"
        to=${1#*=}; shift ;;
      --manager)
        [ $# -ge 2 ] && [ -n "$2" ] || die_usage "option --manager needs a value"
        manager_opt=$2; shift 2 ;;
      --manager=*)
        [ -n "${1#*=}" ] || die_usage "option --manager needs a value"
        manager_opt=${1#*=}; shift ;;
      --)
        shift
        while [ $# -gt 0 ]; do words+=("$1"); shift; done ;;
      -*) die_usage "deps download: unknown option: $1" ;;
      *) words+=("$1"); shift ;;
    esac
  done
  [ -n "$to" ] || to=$PWD
  case $to in
    /*) ;;
    ./*) to=$PWD/${to#./} ;;
    *) to=$PWD/$to ;;
  esac
  if [ "$to" != "$(printf '%s' "$to" | LC_ALL=C tr -d '\000-\037\177')" ]; then
    die_usage "deps download: --to path must not contain control characters"
  fi
  deps_apply_manager "$manager_opt"
  _deps_plan_selection download "$all" "${words[@]}"
  _deps_run_download "$dry" "$yes" "$to"
}

# ---------------------------------------------------------------------------
# cmd_deps — subcommand entry point and help
# ---------------------------------------------------------------------------
usage_deps() {
  cat <<EOF
$EGOMAT_NAME deps — check, install, or download image dependencies.

Usage:
  $EGOMAT_NAME deps [check] [options]
  $EGOMAT_NAME deps install [options] [TOOL|GROUP]...
  $EGOMAT_NAME deps download [options] [TOOL|GROUP]...

Commands:
  check       report which known tools are present (the default)
  install     install missing packages with the system package manager
              ("setup" and "add" are aliases)
  download    download package files for offline installation
              ("fetch" and "get" are aliases)

Targets:
  A TOOL name (imagemagick, ffmpeg, cwebp, dwebp, webpmux, avifenc,
  img2pdf, rsvg-convert, inkscape, resvg, oxipng, optipng, zopflipng,
  pngquant, jpegoptim, jpegtran, gifsicle, svgo, kdialog, zenity,
  notify-send), a GROUP name (reader, webp, avif, pdf, svg, optimize,
  dialog, notify), or --all for every dependency. With no target, install
  and download select the missing required dependency (an image reader)
  and do nothing when one is already present.

Options:
  --json           check: print the report as one JSON document
                   (schema "egomat.deps/1")
  --missing        check: list only missing dependencies
                   (not together with --json)
  --all            install: every missing dependency;
                   download: every known dependency
  -n, --dry-run    print the plan and command, run nothing
  -y, --yes        run without asking for confirmation
  --to DIR         download: write package files into DIR (default: .)
  --manager NAME   package manager to use: pacman, apt-get, dnf,
                   zypper, or apk (default: detect from the system)
  -h, --help       show this help and exit

Behaviour:
  check lists the image readers (ImageMagick or FFmpeg; at least one is
  required) and the optional conversion, WebP, AVIF, PDF, SVG,
  optimization, and desktop tools, with the package name for the
  detected system. It is a presence check, not a codec probe ("formats"
  probes codecs). The exit status is 0 when an image reader is present
  and 4 when none is, so scripts can gate on it.

  install turns the selected tools into packages, prints the exact
  package-manager command, and asks before running it. --dry-run prints
  the plan and command without asking or running anything; --yes skips
  the question for scripts. When not root, sudo or doas is used. After
  the package manager finishes, the selected tools are checked again and
  any that are still not on PATH are reported as an error. A dependency
  that is already installed is skipped with a note.

  download fetches package files with the system package manager
  without installing them, into DIR (--to, default the current
  directory), and prints the command to install them offline. Explicit
  targets are downloaded whether or not the tool is installed; --all
  downloads every known dependency; with no target it downloads only
  the missing required dependency. It asks before running unless
  --dry-run or --yes is given.

  Package names are mapped per distribution family of the selected
  manager (Arch, Debian/Ubuntu, Fedora, openSUSE, Alpine), best-effort.
  Every plan prints the exact package names before anything runs, so a
  name that differs on a particular system can be seen first. Supported
  managers: pacman, apt-get (or apt), dnf, zypper, apk.

Examples:
  $EGOMAT_NAME deps check
  $EGOMAT_NAME deps check --missing
  $EGOMAT_NAME deps check --json >deps.json
  $EGOMAT_NAME deps install --dry-run --all
  $EGOMAT_NAME deps install imagemagick
  $EGOMAT_NAME deps install --yes optimize
  $EGOMAT_NAME deps download --all --to ./packages
  $EGOMAT_NAME help deps
EOF
}

cmd_deps() {
  if args_have_help_flag "$@"; then
    usage_deps
    return 0
  fi
  local verb=check
  if [ $# -gt 0 ]; then
    case $1 in
      check|list|status) verb=check; shift ;;
      install|setup|add) verb=install; shift ;;
      download|fetch|get) verb=download; shift ;;
      --*) ;;
      *) die_usage "deps: unknown subcommand: $1 (use check, install, or download)" ;;
    esac
  fi
  case $verb in
    check)    _deps_cmd_check "$@" ;;
    install)  _deps_cmd_install "$@" ;;
    download) _deps_cmd_download "$@" ;;
  esac
}
