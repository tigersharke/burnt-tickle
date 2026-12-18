# Burnt Tickle

Lightweight screenshot capture and annotation for X11, in Tcl/Tk (+ vendored tkpath).
Inspired by classic Flameshot-style workflows without Qt/Wayland requirements.

## Goals
- Very low dependency footprint (no Qt)
- Pure X11 focus (no Wayland requirements)
- Useful annotation tools (arrows, rectangles, text, etc.)
- Designed with FVWM 3.x in mind, but usable elsewhere

## Features
- Fullscreen and region capture
- Annotations: arrows, rectangles and ovals (outline/filled), highlight
  (yellow / green / pink), text, numbered markers
- Privacy blur (pixelate inside a rect or oval)
- Spotlight (Gaussian blur outside a clear rect or oval)
- PNG export and Open with (for example feh or gimp)
- User config, optional extra fonts, capture delay, Shift constraints
- User config under ~/.burnt-tickle or ~/.config/burnt-tickle
- Developer triage: `--testing`, `--without-*`, `-q`

## Requirements
**Required (runtime)**

- Tcl/Tk 9.x
- scrot
- ImageMagick (`magick` and/or `import`)

**Optional (runtime)**

- slop — preferred region geometry
- xrectsel — geometry fallback if present on PATH

**Build (vendored tkpath from this tree)**

- Tk source tree with `generic/tkInt.h` (see `configure.tcl` / FreeBSD port)

## Quick start
- tclsh9.1 src/burnt.tcl
- or installed: burnt-tickle

## Capture tips
- Region: drag a rectangle (slop); double-click a window for that window (incl. frame);
  double-click desktop for a large/fullscreen-style grab (tool-dependent)
- Delay spinbox: wait before fullscreen grab, or after region geometry before the shot

## Capture helpers

Region and fullscreen capture use external tools when present on the
system (or bundled helpers such as xrectsel). Availability is detected
**each time Burnt Tickle starts**, not only when the package was built.
Installing or removing scrot, slop, ImageMagick, or xrectsel later
changes the startup banner and the capture order without reinstalling
Burnt Tickle. Optional `--without-*` flags force a tool to be ignored
for testing.

## CLI
- `-q` / `--quiet` — less terminal logging
- `--testing` — cycle capture backends (developer triage)
- `-h` / `--help`

## Config
See share/burnt-tickle.conf.example (installed under share/burnt-tickle/).

## FreeBSD
Port leaf: https://github.com/tigersharke/freebsd-burnt-tickle

## License
BSD-2-Clause
