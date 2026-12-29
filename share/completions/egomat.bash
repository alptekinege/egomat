# bash completion for egomat
#
# install.sh installs this into bash-completion's completions directory
# (${XDG_DATA_HOME:-~/.local/share}/bash-completion/completions/egomat or
# /usr/share/bash-completion/completions/egomat). For a manual install,
# source it from ~/.bashrc:
#
#   source /path/to/egomat/share/completions/egomat.bash

# Preset names matching the prefix $1: user files in
# ~/.config/egomat/presets (or under XDG_CONFIG_HOME), plus the shipped
# examples from the standard install locations when no user file of
# that name exists.
_egomat_preset_names() {
  local dir="${XDG_CONFIG_HOME:-$HOME/.config}/egomat/presets" p name
  local shipped
  {
    for p in "$dir"/*; do
      [ -f "$p" ] || continue
      name=${p##*/}
      case $name in
        "$1"*) printf '%s\n' "$name" ;;
      esac
    done
    for shipped in \
      "${XDG_DATA_HOME:-$HOME/.local/share}/egomat/share/presets" \
      "$HOME/.local/lib/egomat/share/presets" \
      /usr/local/lib/egomat/share/presets \
      /usr/lib/egomat/share/presets; do
      [ -d "$shipped" ] || continue
      for p in "$shipped"/*; do
        [ -f "$p" ] || continue
        name=${p##*/}
        [ -f "$dir/$name" ] && continue
        case $name in
          "$1"*) printf '%s\n' "$name" ;;
        esac
      done
    done
  } | LC_ALL=C sort -u
}

_egomat_complete() {
  local cur prev cmd cmd_i word i want f
  local commands="convert optimize resize info formats doctor deps preset assistant gui menu install uninstall version help completion"
  local formats="png jpg jpeg webp avif gif bmp tiff tif ico pdf"
  local levels="light lossless fast balanced normal default mid aggressive max maximum strong heavy"
  local conflicts="rename skip overwrite ask"
  local depnames="reader webp avif pdf svg optimize dialog notify imagemagick ffmpeg cwebp dwebp webpmux avifenc img2pdf rsvg-convert inkscape resvg oxipng optipng zopflipng pngquant jpegoptim jpegtran gifsicle svgo kdialog zenity notify-send"
  local opts
  local -a pos=()
  COMPREPLY=()
  cur=${COMP_WORDS[COMP_CWORD]}
  prev=${COMP_WORDS[COMP_CWORD-1]}

  # The command is the first word that is not a global option. The help
  # flag before the command means "help" ("egomat --help convert").
  cmd=""
  cmd_i=0
  for ((i = 1; i < COMP_CWORD; i++)); do
    word=${COMP_WORDS[i]}
    case $word in
      --quiet|--verbose|--no-ui|--ui|--ui=*) ;;
      -h|--help) cmd=help; cmd_i=$i; break ;;
      *)         cmd=$word; cmd_i=$i; break ;;
    esac
  done

  # The previous word is an option that expects a value: complete that.
  case $prev in
    -f|--format)
      COMPREPLY=( $(compgen -W "$formats" -- "$cur") )
      return 0 ;;
    --to)
      if [ "$cmd" = deps ]; then
        COMPREPLY=( $(compgen -d -- "$cur") )
      else
        COMPREPLY=( $(compgen -W "$formats" -- "$cur") )
      fi
      return 0 ;;
    --from)
      COMPREPLY=( $(compgen -W "$formats svg svgz" -- "$cur") )
      return 0 ;;
    -l|--level)
      COMPREPLY=( $(compgen -W "$levels" -- "$cur") )
      return 0 ;;
    --on-conflict)
      COMPREPLY=( $(compgen -W "$conflicts" -- "$cur") )
      return 0 ;;
    --manager)
      COMPREPLY=( $(compgen -W "pacman apt-get dnf zypper apk" -- "$cur") )
      return 0 ;;
    -o|--outdir|--output-dir|--prefix)
      COMPREPLY=( $(compgen -d -- "$cur") )
      return 0 ;;
    --files-from|--files-from0|--config)
      COMPREPLY=( $(compgen -f -- "$cur") )
      return 0 ;;
    --preset)
      mapfile -t COMPREPLY < <(_egomat_preset_names "$cur")
      return 0 ;;
    -q|--quality|-r|--resize|--size|-s|--suffix)
      return 0 ;;
  esac

  # --files-from=FILE completes the file name after the equals sign.
  case $cur in
    --files-from=*|--files-from0=*)
      COMPREPLY=( $(compgen -f -- "${cur#*=}") )
      return 0 ;;
    --preset=*)
      mapfile -t COMPREPLY < <(_egomat_preset_names "${cur#*=}")
      return 0 ;;
    --manager=*)
      COMPREPLY=( $(compgen -W "pacman apt-get dnf zypper apk" -- "${cur#*=}") )
      return 0 ;;
    --to=*)
      COMPREPLY=( $(compgen -d -- "${cur#*=}") )
      return 0 ;;
  esac

  # Positional words already typed after the command. Options and their
  # values do not count; "--" ends option parsing.
  want=0
  local end_opts=0
  for ((i = cmd_i + 1; i < COMP_CWORD; i++)); do
    word=${COMP_WORDS[i]}
    if [ "$want" -eq 1 ]; then want=0; continue; fi
    if [ "$end_opts" -eq 1 ]; then pos+=("$word"); continue; fi
    case $word in
      --) end_opts=1 ;;
      --*=*) ;;
      -f|--format|-q|--quality|-r|--resize|--size|-o|--outdir|--output-dir|-s|--suffix|-l|--level|--on-conflict|--prefix|--files-from|--files-from0|--from|--to|--preset|--manager)
        want=1 ;;
      -*) ;;
      *) pos+=("$word") ;;
    esac
  done

  if [ "$end_opts" -eq 0 ] && [[ $cur == -* ]]; then
    case $cmd in
      "")
        opts="-h --help --quiet --verbose --no-ui --ui --config" ;;
      convert)
        opts="-f --format -q --quality -r --resize --size -o --outdir --output-dir -s --suffix --on-conflict --overwrite --keep-metadata --delete-source --preset --recursive --files-from --files-from0 --dry-run --fail-fast --no-progress --quiet --verbose -h --help" ;;
      optimize)
        opts="-l --level -o --outdir --output-dir -s --suffix --on-conflict --backup --force --preset --recursive --files-from --files-from0 --dry-run --fail-fast --no-progress --quiet --verbose -h --help" ;;
      resize)
        opts="-q --quality -o --outdir --output-dir -s --suffix --on-conflict --overwrite --preset --recursive --files-from --files-from0 --dry-run --fail-fast --no-progress --quiet --verbose -h --help" ;;
      info)
        opts="--recursive --files-from --files-from0 --json --quiet --verbose -h --help" ;;
      formats)
        opts="--from --to -h --help" ;;
      deps)
        opts="--json --missing --all --dry-run --yes --to --manager -n -y -h --help" ;;
      install)
        opts="--user --system --prefix --no-kde --no-freedesktop --no-app --no-completions --gui --no-gui -n --dry-run -h --help" ;;
      uninstall)
        opts="--user --system --prefix -n --dry-run -h --help" ;;
      *)
        opts="-h --help" ;;
    esac
    COMPREPLY=( $(compgen -W "$opts" -- "$cur") )
    return 0
  fi

  # Non-option words: commands, option values, then files.
  case $cmd in
    "")
      COMPREPLY=( $(compgen -W "$commands" -- "$cur") )
      return 0 ;;
    help)
      [ ${#pos[@]} -eq 0 ] && COMPREPLY=( $(compgen -W "$commands" -- "$cur") )
      return 0 ;;
    completion)
      [ ${#pos[@]} -eq 0 ] && COMPREPLY=( $(compgen -W "bash zsh fish" -- "$cur") )
      return 0 ;;
    deps)
      if [ ${#pos[@]} -eq 0 ]; then
        COMPREPLY=( $(compgen -W "check install setup download" -- "$cur") )
        return 0
      fi
      case ${pos[0]} in
        install|setup|add|download|fetch|get)
          COMPREPLY=( $(compgen -W "$depnames" -- "$cur") ) ;;
      esac
      return 0 ;;
    preset)
      if [ ${#pos[@]} -eq 0 ]; then
        COMPREPLY=( $(compgen -W "list show create edit remove" -- "$cur") )
        return 0
      fi
      case ${pos[0]} in
        show|cat|create|new|edit|remove|rm|delete)
          mapfile -t COMPREPLY < <(_egomat_preset_names "$cur") ;;
      esac
      return 0 ;;
    menu)
      if [ ${#pos[@]} -eq 0 ]; then
        COMPREPLY=( $(compgen -W "convert optimize resize info" -- "$cur") )
      elif [ ${#pos[@]} -eq 1 ]; then
        case ${pos[0]} in
          convert)  COMPREPLY=( $(compgen -W "$formats custom" -- "$cur") ) ;;
          optimize) COMPREPLY=( $(compgen -W "$levels ask" -- "$cur") ) ;;
          resize)   COMPREPLY=( $(compgen -W "ask" -- "$cur") ) ;;
        esac
      fi
      [ ${#pos[@]} -lt 2 ] && return 0 ;;
    resize)
      # The first positional word is the geometry; files follow it.
      [ ${#pos[@]} -lt 1 ] && return 0 ;;
    formats|doctor|version|install|uninstall|preset)
      return 0 ;;
  esac

  while IFS= read -r f; do
    [ -d "$f" ] && f="$f/"
    COMPREPLY+=("$f")
  done < <(compgen -f -- "$cur")
  return 0
}

complete -F _egomat_complete egomat
