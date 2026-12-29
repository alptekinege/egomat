#compdef egomat
# zsh completion for egomat
#
# install.sh installs this as _egomat in zsh's site-functions directory
# (${XDG_DATA_HOME:-~/.local/share}/zsh/site-functions or
# /usr/local/share/zsh/site-functions). For a manual install, put the
# directory on your $fpath before running compinit, e.g. in ~/.zshrc:
#
#   fpath=(/path/to/egomat/share/completions $fpath)
#   autoload -Uz compinit && compinit

_egomat() {
  local cmd cmd_i word want i p
  local -a commands formats levels pos opts preset_names

  commands=(
    'convert:convert images to a different format'
    'optimize:shrink images in place or into new files'
    'resize:resize images into new files'
    'info:show image properties'
    'formats:list installed image tools and target formats'
    'doctor:check this machine and suggest fixes'
    'deps:check, install, or download image dependencies'
    'preset:list, show, create, edit, or remove named presets'
    'assistant:interactive wizard for file-manager use'
    'gui:open the graphical companion or assistant dialog'
    'menu:entry point used by the desktop actions'
    'install:install the command and desktop actions'
    'uninstall:remove an install recorded by install.sh'
    'completion:print shell completion for Bash, Zsh, or Fish'
    'version:print the Egomat version'
    'help:show help for Egomat or for one command'
  )
  formats=(png jpg jpeg webp avif gif bmp tiff tif ico pdf)
  levels=(light lossless fast balanced normal default mid aggressive max maximum strong heavy)
  conflicts=(rename skip overwrite ask)

  # The command is the first word that is not a global option. The help
  # flag before the command means "help" ("egomat --help convert").
  for (( i = 2; i < CURRENT; i++ )); do
    word=${words[i]}
    case $word in
      --quiet|--verbose|--no-ui|--ui|--ui=*) ;;
      -h|--help) cmd=help; cmd_i=$i; break ;;
      *)         cmd=$word; cmd_i=$i; break ;;
    esac
  done

  # The previous word is an option that expects a value: complete that.
  case ${words[CURRENT-1]} in
    -f|--format) _values 'format' $formats; return ;;
    --to)
      if [[ $cmd == deps ]]; then
        _files -/
      else
        _values 'format' $formats
      fi
      return ;;
    --from) _values 'format' $formats svg svgz; return ;;
    -l|--level)  _values 'level' $levels; return ;;
    --on-conflict) _values 'conflict policy' $conflicts; return ;;
    --manager) _values 'package manager' pacman apt-get dnf zypper apk; return ;;
    -o|--outdir|--output-dir|--prefix) _files -/; return ;;
    --files-from|--files-from0|--config) _files; return ;;
    --preset)
      # User files first; shipped examples fill in names the user has not copied.
      for p in "${XDG_CONFIG_HOME:-$HOME/.config}/egomat/presets"/*(N.); do
        preset_names+=("${p:t}")
      done
      for p in \
        "${XDG_DATA_HOME:-$HOME/.local/share}/egomat/share/presets"/*(N.) \
        "$HOME/.local/lib/egomat/share/presets"/*(N.) \
        /usr/local/lib/egomat/share/presets/*(N.) \
        /usr/lib/egomat/share/presets/*(N.); do
        [[ " ${preset_names[*]} " == *" ${p:t} "* ]] || preset_names+=("${p:t}")
      done
      _values 'preset' $preset_names
      return ;;
    -q|--quality|-r|--resize|--size|-s|--suffix) return ;;
  esac

  # Positional words already typed after the command. Options and their
  # values do not count; "--" ends option parsing.
  want=0
  local end_opts=0
  for (( i = cmd_i + 1; i < CURRENT; i++ )); do
    word=${words[i]}
    if (( want )); then want=0; continue; fi
    if (( end_opts )); then pos+=("$word"); continue; fi
    case $word in
      --) end_opts=1 ;;
      --*=*) ;;
      -f|--format|-q|--quality|-r|--resize|--size|-o|--outdir|--output-dir|-s|--suffix|-l|--level|--on-conflict|--prefix|--files-from|--files-from0|--from|--to|--preset|--manager)
        want=1 ;;
      -*) ;;
      *) pos+=("$word") ;;
    esac
  done

  if (( ! end_opts )) && [[ ${words[CURRENT]} == -* ]]; then
    case $cmd in
      "")      opts=(-h --help --quiet --verbose --no-ui --ui --config) ;;
      convert)
        opts=(-f --format -q --quality -r --resize --size -o --outdir
              --output-dir -s --suffix --on-conflict --overwrite
              --keep-metadata --delete-source --preset --recursive
              --files-from --files-from0 --dry-run --fail-fast --no-progress
              --quiet --verbose -h --help) ;;
      optimize)
        opts=(-l --level -o --outdir --output-dir -s --suffix --on-conflict
              --backup --force --preset --recursive
              --files-from --files-from0 --dry-run --fail-fast --no-progress --quiet --verbose
              -h --help) ;;
      resize)
        opts=(-q --quality -o --outdir --output-dir -s --suffix --on-conflict --overwrite
              --preset --recursive --files-from --files-from0 --dry-run --fail-fast --no-progress
              --quiet --verbose -h --help) ;;
      info)
        opts=(--recursive --files-from --files-from0 --json --quiet --verbose
              -h --help) ;;
      formats)
        opts=(--from --to -h --help) ;;
      deps)
        opts=(--json --missing --all --dry-run --yes --to --manager
              -n -y -h --help) ;;
      install)
        opts=(--user --system --prefix --no-kde --no-freedesktop --no-app
              --no-completions --gui --no-gui -n --dry-run -h --help) ;;
      uninstall)
        opts=(--user --system --prefix -n --dry-run -h --help) ;;
      *)       opts=(-h --help) ;;
    esac
    _describe 'option' opts
    return
  fi

  case $cmd in
    "")
      _describe -t commands 'egomat command' commands
      ;;
    help)
      (( ${#pos} )) || _describe -t commands 'egomat command' commands
      ;;
    completion)
      (( ${#pos} )) || _values 'shell' bash zsh fish
      ;;
    deps)
      if (( ! ${#pos} )); then
        _values 'command' check install setup download
      elif [[ ${pos[1]} == (install|setup|add|download|fetch|get) ]]; then
        _values 'dependency' reader webp avif pdf svg optimize dialog notify \
          imagemagick ffmpeg cwebp dwebp webpmux avifenc img2pdf \
          rsvg-convert inkscape resvg oxipng optipng zopflipng pngquant \
          jpegoptim jpegtran gifsicle svgo kdialog zenity notify-send
      fi
      ;;
    preset)
      if (( ! ${#pos} )); then
        _values 'command' list show create edit remove
      elif [[ ${pos[1]} == (show|cat|create|new|edit|remove|rm|delete) ]]; then
        for p in "${XDG_CONFIG_HOME:-$HOME/.config}/egomat/presets"/*(N.); do
          preset_names+=("${p:t}")
        done
        for p in \
          "${XDG_DATA_HOME:-$HOME/.local/share}/egomat/share/presets"/*(N.) \
          "$HOME/.local/lib/egomat/share/presets"/*(N.) \
          /usr/local/lib/egomat/share/presets/*(N.) \
          /usr/lib/egomat/share/presets/*(N.); do
          [[ " ${preset_names[*]} " == *" ${p:t} "* ]] || preset_names+=("${p:t}")
        done
        _values 'preset' $preset_names
      fi
      ;;
    menu)
      if (( ! ${#pos} )); then
        _values 'action' convert optimize resize info
      elif (( ${#pos} == 1 )); then
        case ${pos[1]} in
          convert)  _values 'format' $formats custom ;;
          optimize) _values 'level' $levels ask ;;
          resize)   _values 'geometry' ask ;;
        esac
      else
        _files
      fi
      ;;
    resize)
      # The first positional word is the geometry; files follow it.
      (( ${#pos} )) && _files
      ;;
    formats|doctor|version|install|uninstall|preset) ;;
    *)
      _files
      ;;
  esac
}

_egomat "$@"
