# Burnt Tickle

A lightweight screenshot and annotation tool written in Tcl/Tk (with tkpath).

## Goals

- Very low dependency footprint (no Qt)
- Pure X11 focus (no Wayland requirements)
- Useful annotation tools (arrows, rectangles, text, etc.)
- Designed with FVWM 3.x in mind, but usable elsewhere
- Inspired by the feature set of Flameshot 12.1.0 (before the heavier Qt6 era)

## Status

Early development. The interactive annotation canvas and export paths are still being built.

## Requirements

- Tcl/Tk 8.6 or 9.x
- tkpath (will be vendored)
- Optional: ImageMagick, scrot, Ghostscript (for higher-quality capture/export)

## License

BSD-2-Clause (see LICENSE)
