# Burnt Tickle

A lightweight screenshot and annotation tool written in Tcl/Tk (with tkpath).

## Goals

- Very low dependency footprint (no Qt)
- Pure X11 focus (no Wayland requirements)
- Useful annotation tools (arrows, rectangles, text, etc.)
- Designed with FVWM 3.x in mind, but usable elsewhere
- Inspired by the feature set of Flameshot 12.1.0 (before the heavier Qt6 era)

## Status

- ~~Early development. The interactive annotation canvas and export paths are still being built.~~
- ~~Test canvas annotation with png export works. Captures had worked but final
adjustments seem to have broken it, it seems likely missing capability of tkpath or some other 
unintentionally missing part.~~
- Test canvas removed.
- Captures via fullscreen or region up to fullscreen size function with annotations and export.
- UI is functional but a little clunky, possibly the primary focus for improvements.
- ~~Captures are a bit slow from selection to visible copy in tool.~~
- Captures are faster than previous.
- Config file read + save + examples file with defaults mentioned.
- Colored numeric labels which auto advance, can be reset or set at specific values.
- Checkerboard background for capture space and visible when expanded beyond small captures.
- Open-with chooser to send saved image direct to feh or gimp or something else.
- \-\-testing, \-\-quiet, and \-\-help options
- Blur functions: selective region pixelate blur, spotlight area Gaussian blur around a clear oval or rectangle

## Requirements

- Tcl/Tk 9.x
- tkpath is vendored
- Optional: ImageMagick, scrot, slop ~~Ghostscript (for higher-quality capture/export)~~

## License

BSD-2-Clause (see LICENSE)

## FreeBSD port
Obtain leaf from: https://github.com/tigersharke/freebsd-burnt-tickle

Adoption as an official port is encouraged while the above will remain following my own port philosophy.
Once this is feature complete as envisioned, it is unlikely to have many further updates except for any
tcl/tk changes.
