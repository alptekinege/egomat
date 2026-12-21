# Dependencies

[Back to documentation](README.md) · [Main README](../README.md)

Egomat requires Bash 4.2+ and common GNU/Linux command-line utilities. It does
not bundle image encoders. Install only the backends you need; `egomat formats`
shows which known commands are present. The optional
[`egomat-gui`](https://github.com/EgoOSS/egomat-gui) app requires Go 1.23+ to
build and the [Fyne](https://fyne.io) toolkit, which Go fetches when building.

| Task | Optional tools |
| --- | --- |
| Read and re-encode images | ImageMagick 6 (`convert`) or 7 (`magick`) |
| Additional conversion | FFmpeg, `cwebp`, `avifenc`, `img2pdf` |
| Rasterize SVG input | `rsvg-convert`, Inkscape, or `resvg` |
| Optimize PNG | `oxipng`, `optipng`, `zopflipng`, `pngquant` |
| Optimize JPEG, WebP, GIF, SVG | `jpegoptim`, `jpegtran`, `dwebp`/`cwebp`, `webpmux`, `gifsicle`, `svgo` |
| Desktop dialogs | `kdialog` (KDE) or `zenity` (GTK) |

The `assistant` command needs `kdialog` or `zenity`. `egomat gui` uses the
optional `egomat-gui` app when it is installed and otherwise falls back to
`assistant`. The `formats` report probes codec support from the tools' own
capability lists (ImageMagick's
coder list and FFmpeg's encoder/muxer lists) rather than treating tool
presence as proof that every listed target works, and
`egomat formats --from jpg --to avif` narrows it to one exact conversion.
A probe is not a trial encode.
`egomat doctor` checks what is present and suggests what to install for every
problem it finds.

## Checking, installing, and downloading

`egomat deps` is the focused dependency interface. It knows every tool in the
table above, which task group it belongs to, and its package name for the
major distribution families.

```sh
egomat deps check                  # report what is present, grouped by task
egomat deps check --missing        # list only the missing dependencies
egomat deps check --json           # one JSON document (schema egomat.deps/1)
egomat deps install --dry-run      # show the package command for a missing reader
egomat deps install --all          # install every missing dependency
egomat deps install svg optimize   # install selected tools or groups
egomat deps download --all --to ./packages   # fetch packages, do not install
```

`egomat deps` is the same as `egomat deps check`; `setup` and `add` are aliases
for `install`, and `fetch` and `get` are aliases for `download`.

### check

`egomat deps check` lists the image readers (ImageMagick or FFmpeg; at least
one is required) and the optional conversion, WebP, AVIF, PDF, SVG,
optimization, and desktop tools, with the package name for the detected
system. It is a presence check, not a codec probe: use
`egomat formats --from FMT --to FMT` for one exact conversion. The exit status
is 0 when an image reader is present and 4 when none is, so scripts can gate
on it.

`--json` prints one document instead of the table. Its schema is
`egomat.deps/1` and it does not change within version 1:

```json
{
  "schema": "egomat.deps/1",
  "egomat_version": "1.0.0",
  "package_manager": "pacman",
  "package_family": "arch",
  "required_ok": true,
  "dependencies": [
    {
      "id": "imagemagick",
      "commands": ["magick", "convert"],
      "group": "reader",
      "description": "ImageMagick (read/convert/optimize)",
      "required": true,
      "present": true,
      "found": "magick",
      "path": "/usr/bin/magick",
      "package": "imagemagick"
    }
  ]
}
```

`found` is the command that satisfied the entry and `path` its location on
PATH; both are `null` when the entry is missing. `package` is `null` when no
package manager was detected (or `--manager` did not name a family). The two
`required` entries (`imagemagick` and `ffmpeg`) are alternatives: at least one
must be present for `required_ok` to be true.

### install

`egomat deps install` resolves the selected tools to packages, prints the
exact package-manager command, and asks before running it. `--dry-run` prints
the plan and command without asking or running anything; `--yes` skips the
question for scripts. When not running as root, `sudo` or `doas` is used.

Targets are tool names (`oxipng`, `imagemagick`, `cwebp`, `kdialog`, ...),
group names (`reader`, `webp`, `avif`, `pdf`, `svg`, `optimize`, `dialog`,
`notify`), or `--all` for every missing dependency. With no target, `install`
selects the missing required dependency (an image reader) and does nothing
when one is already installed. A selected dependency that is already present
is skipped with a note.

After the package manager finishes, the selected tools are checked again and
any that are still not on PATH are reported as an error (exit status 1).
Declining the confirmation, or running without `--yes` on a terminal-less
stream, changes nothing and exits 1.

### download

`egomat deps download` fetches package files without installing them, into
`--to DIR` (default: the current directory), and prints the command to install
them offline. Explicit targets are downloaded whether or not the tool is
installed, `--all` downloads every known dependency, and with no target only
the missing required dependency is fetched. Like `install`, it asks before
running unless `--dry-run` or `--yes` is given.

### Package managers and package names

| Manager | Family | Install command | Download command |
| --- | --- | --- | --- |
| `pacman` | Arch, CachyOS, Manjaro | `pacman -S --needed --noconfirm` | `pacman -Sw --cachedir DIR` |
| `apt-get` | Debian, Ubuntu, Mint | `apt-get install -y --no-install-recommends` | `apt-get download` inside DIR |
| `dnf` | Fedora, RHEL | `dnf install -y` | `dnf download --resolve --destdir DIR` |
| `zypper` | openSUSE, SLES | `zypper --non-interactive install` | `zypper --pkg-cache-dir DIR download` |
| `apk` | Alpine | `apk add` | `apk fetch --output DIR` |

The manager is detected from `/etc/os-release` and PATH; `--manager NAME`
overrides it (`apt` is accepted as an alias for `apt-get`). Package names are
best-effort per family; the plan always prints the exact packages before
anything runs, so a name that differs on a particular system can be seen and
corrected before the command is confirmed. `download` pulls in uninstalled
dependencies where the package manager supports it (pacman, dnf, zypper);
`apt-get download` fetches the named packages only.
