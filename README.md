<p align="center">
  <img src="logo.svg" alt="Egomat" width="120" />
</p>

<h1 align="center">Egomat</h1>

<p align="center">
  A friendly Bash image converter and optimizer for Linux with a CLI and right-click actions for KDE Dolphin and other file managers.
  <br />
  <a href="docs/installation.md"><strong>Install</strong></a>
  ·
  <a href="docs/usage.md"><strong>Usage</strong></a>
  ·
  <a href="docs/optimization.md"><strong>Optimization</strong></a>
  ·
  <a href="docs/desktop-and-gui.md"><strong>Desktop &amp; GUI</strong></a>
  ·
  <a href="docs/README.md"><strong>All docs</strong></a>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/License-MIT-blue" /></a>
  <a href="https://github.com/alptekinege/egomat/issues"><img alt="Issues" src="https://img.shields.io/github/issues/alptekinege/egomat" /></a>
  <img alt="Platform" src="https://img.shields.io/badge/Platform-Linux-lightgrey" />
  <img alt="Bash" src="https://img.shields.io/badge/Bash-4.2%2B-4EAA8A" />
</p>

Convert, resize, optimize, and inspect images from the terminal or from your
file manager. Egomat is plain Bash (no build step) and delegates the actual
image work to the tools you already have (ImageMagick, FFmpeg, `cwebp`,
`jpegoptim`, and friends), so it never overwrites your originals by accident.
An optional Go companion, [`egomat-gui`](https://github.com/EgoOSS/egomat-gui),
adds a small window and system-tray app on top of the same commands. The
application-menu entry runs `egomat gui`, which opens `egomat-gui` when it is
installed and falls back to the built-in assistant dialog otherwise.

## Features

- **Convert** between PNG, JPEG, WebP, AVIF, GIF, BMP, TIFF, ICO, and PDF,
  refusing up front when this machine has no backend for the target.
- **Resize** with ImageMagick-style geometry, in place or to a new file.
- **Optimize** at `light`, `balanced`, or `aggressive` levels, with backups.
- **Inspect** any image with `egomat info`: format, dimensions, megapixels,
  aspect ratio, color space, bit depth, alpha, orientation, frames, metadata
  presence (EXIF, ICC, location), and size, as far as the installed readers
  can see. Values stay private: only presence is reported. Several files
  are listed as one compact table with a total; errors stay on stderr.
  `egomat info --json` reports the same facts as one versioned JSON object
  per input, for scripts.
- **Identify** every input by its contents: a misleading name is warned
  about and never trusted.
- **Batch** whole folders or file lists, with a live progress display, clear
  per-file messages, and a summary of what was converted, skipped, or failed.
- **Configurable defaults**: keep format, quality, optimization level, resize
  geometry, file-name suffix, output directory, conflict policy, backups, and
  metadata choices in `~/.config/egomat/config`, bundle whole workflows
  (conversion, resizing, metadata, naming, and output options) as named
  presets in `~/.config/egomat/presets/` and apply one with `--preset NAME`;
  the precedence is fixed — command-line flags override the preset, which
  overrides the configuration file, which overrides the built-in defaults.
  Example presets (`web`, `sharing`, `archive`, `lossless`) ship with egomat
  and are never applied without `--preset`. `egomat preset list`, `show`,
  `create`, `edit`, and `remove` manage the user files; creating or editing
  a shipped name copies the example into the user directory first.
- **Dependency helper**: `egomat deps check` reports which readers, encoders,
  and optimizers are installed (with `--json` for scripts), while
  `egomat deps install` and `egomat deps download` turn missing tools into
  package-manager commands for pacman, apt-get, dnf, zypper, or apk — printing
  the exact packages and asking before running anything.
- **Right-click actions** for Dolphin, Nautilus, Nemo, Thunar, and Caja.

## Quick start

Requires Bash 4.2+ [and ImageMagick or FFmpeg](docs/dependencies.md).

Copy the line below (use the copy button on the code block) and run it in a
terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/alptekinege/egomat/main/setup.sh | bash
```

The setup script checks prerequisites, downloads Egomat into a temporary
directory, installs a missing image reader (ImageMagick) and Egomat itself,
prepares the user config and preset directories, and verifies the result with
`egomat doctor`. Run in a terminal, it first shows a short guided setup in
English for install location, image tools, and desktop integration, with an
explanation and a recommended default for each choice; press Enter to accept.
It is safe to re-run and never overwrites your configuration or presets. Pass
options after `bash -s --`, for example `--yes` for unattended package
installation and to skip the guide, `--all-deps` for every optional tool, or
`--dry-run` to preview:

```sh
curl -fsSL https://raw.githubusercontent.com/alptekinege/egomat/main/setup.sh | bash -s -- --yes
```

From a checkout, run the local setup or installer directly (preview first with
`--dry-run`):

```sh
bash ./setup.sh                # prerequisites, dependencies, install, verify
bash ./install.sh --dry-run    # preview the installer only
bash ./install.sh              # user install (~/.local/bin/egomat)
```

Then:

```sh
egomat convert -f webp -q 80 -- *.png
egomat optimize -l balanced --backup -- photo.jpg
egomat resize 1600 -- photo.jpg
egomat info -- shot.png
egomat formats                # see which backends you have
egomat formats --from jpg --to avif   # check one exact conversion
egomat doctor                 # check the setup, with suggested fixes
egomat deps check             # check or install the image-tool dependencies
egomat deps install --all     # install missing packages (asks first)
egomat preset list            # user presets and shipped examples
egomat convert --preset web -- photo.jpg
```

For a system install, the GUI build, updating, and uninstalling, see
[Installation](docs/installation.md).

> Full command reference: run `egomat help` (or `egomat help convert`) in the
> terminal.

## Documentation

| Guide | What it covers |
| --- | --- |
| [Installation](docs/installation.md) | Prerequisites, user/system installs, `--gui`, updating, uninstalling. |
| [Usage](docs/usage.md) | `convert`, `optimize`, `resize`, `info`, named presets, folders, file lists, JSON output, exit codes. |
| [Optimization](docs/optimization.md) | How it decides to keep a result and what each level does. |
| [Desktop and GUI](docs/desktop-and-gui.md) | File-manager actions and the optional tray app. |
| [Dependencies](docs/dependencies.md) | Which encoder/optimizer tools do what. |
| [Safety](docs/safety.md) | How unusual file names are handled safely. |
| [Development](docs/development.md) | Repository layout and how to run the tests. |

See also the [roadmap](ROADMAP.md) for planned improvements.

## Contributing

Clone, run the smoke test, and keep the existing safety behavior in mind
(never destroy a source on failure, never silently overwrite outputs):

```sh
git clone https://github.com/alptekinege/egomat.git
cd egomat
bash ./tests/smoke.sh
```

See [Development](docs/development.md) for details, and open an
[issue](https://github.com/alptekinege/egomat/issues) for bugs or feature
requests.

## License

MIT. See [LICENSE](LICENSE).
