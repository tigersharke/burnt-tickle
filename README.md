# Burnt Tickle

Lightweight screenshot capture and annotation for X11, in Tcl/Tk (+ vendored tkpath).
Inspired by classic Flameshot-style workflows without Qt/Wayland requirements.

## Goals
- Very low dependency footprint (no Qt)
- Pure X11 focus (no Wayland requirements)
- Useful annotation tools (arrows, rectangles, text, etc.)
- Designed with FVWM 3.x in mind, but usable elsewhere

## Features
- Fullscreen and region capture (scrot; slop for region geometry when available)
- Annotations: arrows, rects/ovals, fill, highlight (yellow/green/pink), text, numbered markers
- Privacy blur (pixelate) and spotlight (Gaussian outside a clear rect/oval)
- PNG export, Open with (e.g. feh, gimp)
- User config under ~/.burnt-tickle or ~/.config/burnt-tickle

## Requirements
**Required:** Tcl/Tk 9.x, scrot, ImageMagick (magick/import)  
**Optional:** slop (region geometry), xrectsel (fallback)  
**Build:** Tk sources only if building vendored tkpath from this tree  

## Quick start
- tclsh9.1 src/burnt.tcl
- or installed: burnt-tickle

## Capture tips
- Region: drag a rectangle (slop); double-click a window for that window (incl. frame);
  double-click desktop for a large/fullscreen-style grab (tool-dependent)
- Delay spinbox: wait before fullscreen grab, or after region geometry before the shot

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
