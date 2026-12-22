# Burnt Tickle

Lightweight screenshot capture and annotation for X11, in Tcl/Tk (+ vendored tkpath).
Inspired by classic Flameshot-style workflows without Qt/Wayland requirements.

## Goals
- Very low dependency footprint (no Qt)
- Pure X11 focus (no Wayland requirements)
- Useful annotation tools (arrows, shapes, text, markers, privacy blur)
- Designed with FVWM 3.x in mind, but usable elsewhere

## Features
- Fullscreen and region capture (scrot; region geometry via slop or xrectsel)
- Capture delay; CLI autograb (`--region`, `--fullscreen`)
- Annotations: arrows; rectangles and ovals (outline, filled, highlight, blur, spotlight)
- Text with live ghost preview (click to place)
- Numbered markers with contrast-aware fill, label, and ring
- PNG save; **Copy** to clipboard (xclip preferred)
- **Open with** cascades: current view (with annotations) or initial capture file
- Working image size matches the capture by default (full resolution when possible)
- User config under `~/.burnt-tickle` or `~/.config/burnt-tickle`
- Entry guards (invalid values restored on leave)
- Developer triage: `--testing`, `--without-*`, `-q` / `--quiet`

### Image size (0.2.8)

Large captures are loaded at **full resolution** into the editor when possible.
Save, Copy, and Open → *Added annotations* use that same working size.

Optional config keys `capture_max_width` / `capture_max_height` can still limit
the working size (set to `0` for no cap; the default). If a full-resolution load
fails, Burnt Tickle may fall back to a smaller working size and report that in
the status/log.

Open → *Initial capture* opens the original grab file on disk (useful when you
want the file scrot wrote, independent of the editor view).

Earlier builds often downscaled large grabs toward 1920×1080 on load; that is
no longer automatic.

## Requirements

**Required (runtime)**
- Tcl/Tk 9.x
- scrot
- ImageMagick (`magick`; used for conveert/load and some effects)

**Optional (runtime)**
- slop — preferred region geometry
- xrectsel — geometry fallback (PATH or vendored under `vendor/xrectsel`)
- xclip — clipboard image copy (xsel is a weaker fallback)
- ImageMagick `import` — only if built with X11 screen-grab support
- xwd — extra export/grab path when available

**Build (vendored tkpath)**
- Tk source tree with `generic/tkInt.h` (see `configure.tcl` / FreeBSD port)

## Quick start
```text
tclsh9.1 src/burnt.tcl
tclsh9.1 src/burnt.tcl --region
tclsh9.1 src/burnt.tcl --fullscreen
```

## Capture tips
- Region: drag a rectangle (slop); double-click a window for that window (incl. frame);
  double-click desktop for a large/fullscreen-style grab (tool-dependent)
- Delay spinbox: wait before fullscreen grab, or after region geometry before the shot
- Startup banner lists detected tools and capture order (runtime, not build-time)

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
- `--region` — Autograb region after UI is ready
- `--fullscreen` — Autograb fullscreen after UI is ready
- `--sample` — Load built-in test image (no capture)
- `--testing` — cycle capture backends (developer triage)
- `--without-scrot, --without-slop, --without-xrectsel, 
	--without-imagemagick, --without-xwd` — Pretend tool absent
- `-h` / `--help`

## Config
Example: share/burnt-tickle.conf.example (installed under share/burnt-tickle/
when packaged). On first run a user config is created under the preferred config
directory as burnt-tickle.conf.

Useful keys include fonts, open_with, export_dir, capture delay, and optional
capture_max_width / capture_max_height (use 0 for full-resolution working images).

## FreeBSD
Port leaf: https://github.com/tigersharke/freebsd-burnt-tickle

## License
BSD-2-Clause
