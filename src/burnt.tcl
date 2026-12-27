#!/usr/bin/env tclsh
# ============================================================
# Burnt Tickle – annotation skeleton with PNG export
# Complete working file – 2026-12-03
# ============================================================

package require Tk

# Vendored tkpath: dev tree (src/../vendor) or install (…/lib/burnt-tickle/vendor)
set scriptDir [file dirname [file normalize [info script]]]
foreach vendorDir [list \
        [file join $scriptDir vendor tkpath] \
        [file join $scriptDir .. vendor tkpath] \
    ] {
    if {[file isdirectory $vendorDir]} {
        if {$vendorDir ni $::auto_path} {
            lappend auto_path $vendorDir
        }
    }
}
# Wrapper may already set TCLLIBPATH; still safe to require

package require tkpath

set appDir [file dirname [file normalize [info script]]]
set rootDir [file normalize [file join $appDir ..]]
if {[file readable [file join $rootDir config.tcl]]} {
    source [file join $rootDir config.tcl]
}

# ------------------------------------------------------------
# Global state
# ------------------------------------------------------------
set ::app(name)        "Burnt Tickle"
set ::app(version)     "0.3.0.1"

set ::tool        "arrow"     ;# effective id used by draw code
set ::shape_kind  "arrow"     ;# arrow | rect | oval | text | marker
set ::shape_style "outline"   ;# outline | filled | highlight | blur | spotlight
set ::color           "#ff3333"
set ::thickness        3
set ::undo_stack       {}
set ::drawing          0
set ::start_x          0
set ::start_y          0
set ::temp_item        ""

set ::text_size 14
set ::text_font "DejaVu Sans"
set ::text_fonts_from_conf {}

set ::text_fonts_default {Bangers Chewy Times "DejaVu Sans"}

set ::pending_text_x {}
set ::pending_text_y {}
set ::text_entry_value ""
set ::text_preview_id {}
set ::text_preview_suppressed 0

set ::highlight_color "#FFFF00"   ;# yellow
set ::highlight_opacity 0.35

set ::img_width  0
set ::img_height 0

set ::status_text "Ready."

set ::marker_next 1
set ::marker_radius_pad 1.15

set ::marker_border       1          ;# 0 = off, 1 = on
set ::marker_border_color "#000000"  ;# ring color; empty = auto contrast
set ::marker_border_width 2          ;# stroke width in canvas units

set ::checker_tile ""     ;# small photo
set ::checker_bg   ""     ;# full-size (or viewport-size) photo
set ::checker_cell 16
set ::checker_c1   "#909090"
set ::checker_c2   "#646464"

set ::last_export_path ""
set ::last_capture_path ""
set ::export_history {}          ;# session list of saved PNGs (most recent first)
set ::export_history_max 8
set ::open_with_list {feh gimp}
set ::open_with_app ""

set ::capture_delay 0

set ::bt(quiet) 0
set ::bt(testing) 0
set ::bt(test_index_region) 0
set ::bt(test_index_full) 0

set ::bt(sample) 0

set ::bt(without_scrot) 0
set ::bt(without_slop) 0
set ::bt(without_xrectsel) 0
set ::bt(without_imagemagick) 0
set ::bt(without_xwd) 0

set ::bt(autograb) ""          ;# "" | region | fullscreen
# 0 = unknown, 1 = X11 grab OK, -1 = no X11 grab (typical FreeBSD IM without X11 delegate)
set ::bt(im_x11) 0

# Region backends exercised under --testing (in order)
# Preferred → fallback. Built at runtime from tools that bt_have.
# Region: geometry tool + grab, or one-shot select+grab.
set ::bt(region_matrix) {
    slop+scrot-a
    slop+import
    slop+magick
    xrectsel+scrot-a
    xrectsel+import
    xrectsel+magick
    scrot-s
    import
}

# Fullscreen backends under --testing
set ::bt(full_matrix) {
    scrot
    import-root
}

# Filled by bt_rebuild_capture_lists
set ::bt(test_region_methods) {}
set ::bt(test_full_methods) {}

set ::bt(test_times_region) {}
set ::bt(test_times_full) {}

set ::blur_block 12
set ::spotlight_sigma 8

set ::highlight_color   "#FFFF00"
set ::highlight_opacity 0.35
set ::highlight_palette {
    yellow #FFFF00
    green  #39FF14
    pink   #FF69B4
}
set ::highlight_name yellow

set ::text_entry_max 2000

set ::rf(active) 0
set ::rf(mode)   ""      ;# create | move | resize
set ::rf(edge)   ""      ;# n s e w ne nw se sw
set ::rf(x1) 0
set ::rf(y1) 0
set ::rf(x2) 0
set ::rf(y2) 0
set ::rf(ox) 0
set ::rf(oy) 0
set ::rf(result) ""      ;# "x y w h" or ""

# ------------------------------------------------------------
# Utility
# ------------------------------------------------------------
proc bt_tool_hotkey {key} {
    # Do not steal keys while typing or editing a spinbox/entry
    set w [focus]
    if {$w ne ""} {
        set cls ""
        catch {set cls [winfo class $w]}
        if {$cls in {Entry TEntry Spinbox TSpinbox Text}} {
            return
        }
        # Also: any widget under the text row that is an entry
        if {[string match ".style.textgrp.entry*" $w]} {
            return
        }
    }
    switch -exact -- $key {
        a { set_tool arrow }
        r { set_tool rect }
        o { set_tool oval }
        t { set_tool text }
        m { set_tool marker }
    }
}

# --- logging / argv / testing ---
# bt_log, parse_argv, test_* here


# --- open with ---
# rebuild_open_with_menu, update_open_with_state, mark_export_done, open_with_file

# --- checkerboard ---
# make_checker_tile, refresh_checker

# --- config paths & files ---
# load_extra_fonts, example_conf_path, ensure_user_config, config_*, load_user_config

# --- capture helpers ---
proc sample_path {} {
    return [file join [config_dir] burnt-tickle-sample.png]
}

# Build a simple test card as a photo and write PNG via magick if needed,
# or keep only the photo in memory if write fails.
proc make_sample_photo {{w 960} {h 540}} {
    set p [image create photo -width $w -height $h]

    # Background
    $p put #1a1a2e -to 0 0 $w $h

    # Color bars (top 40%)
    set bars {
        #c0c0c0 #ffff00 #00ffff #00ff00
        #ff00ff #ff0000 #0000ff #000000
    }
    set bw [expr {max(1, $w / [llength $bars])}]
    set bh [expr {$h * 2 / 5}]
    set x 0
    foreach c $bars {
        set x2 [expr {min($w, $x + $bw)}]
        $p put $c -to $x 0 $x2 $bh
        set x $x2
    }

    # Mid gray ramp
    set y0 $bh
    set y1 [expr {$bh + $h / 5}]
    for {set x 0} {$x < $w} {incr x} {
        set g [expr {int(255.0 * $x / max(1, $w - 1))}]
        set hex [format "#%02x%02x%02x" $g $g $g]
        $p put $hex -to $x $y0 [expr {$x + 1}] $y1
    }

    # Lower panel: alternating blocks for blur/spotlight practice
    set colors {#e74c3c #3498db #2ecc71 #f1c40f #9b59b6 #ecf0f1}
    set rows 2
    set cols 3
    set panelTop $y1
    set cellW [expr {max(1, $w / $cols)}]
    set cellH [expr {max(1, ($h - $panelTop) / $rows)}]
    set i 0
    for {set r 0} {$r < $rows} {incr r} {
        for {set c 0} {$c < $cols} {incr c} {
            set x0 [expr {$c * $cellW}]
            set y0 [expr {$panelTop + $r * $cellH}]
            set x1 [expr {min($w, $x0 + $cellW)}]
            set y1b [expr {min($h, $y0 + $cellH)}]
            set col [lindex $colors [expr {$i % [llength $colors]}]]
            $p put $col -to $x0 $y0 $x1 $y1b
            incr i
        }
    }

    # Corner markers (high contrast)
    set m 24
    $p put #ffffff -to 0 0 $m $m
    $p put #000000 -to [expr {$w - $m}] 0 $w $m
    $p put #000000 -to 0 [expr {$h - $m}] $m $h
    $p put #ffffff -to [expr {$w - $m}] [expr {$h - $m}] $w $h

    return $p
}

proc ensure_sample_file {} {
    set path [sample_path]
    if {[file exists $path] && [file size $path] > 100} {
        return $path
    }
    file mkdir [config_dir]
    set p [make_sample_photo 960 540]
    # Prefer writing via Tk; if unsupported, try magick from PPM stream
    if {![catch {$p write $path -format png}]} {
        image delete $p
        bt_log "Wrote sample test card: $path"
        return $path
    }
    # Fallback: write PPM then magick → PNG
    set ppm [file join [config_dir] burnt-tickle-sample.ppm]
    if {![catch {
        # Tk may not write ppm either on some builds; use magick solid if needed
        $p write $ppm -format ppm
    }]} {
        if {![catch {exec magick $ppm $path}]} {
            catch {file delete -force $ppm}
            image delete $p
            bt_log "Wrote sample via magick: $path"
            return $path
        }
    }
    # Last resort: keep photo only; caller can copy onto canvas without file
    bt_log "Sample file not written; using in-memory photo only"
    # Stash name for load_sample
    set ::bt(sample_photo) $p
    return ""
}

proc load_sample {} {
    set path [ensure_sample_file]
    if {$path ne "" && [file exists $path]} {
        load_image_file $path
        set_status "Sample test card loaded (use Capture anytime to replace)"
        return
    }
    if {[info exists ::bt(sample_photo)] && $::bt(sample_photo) ne ""} {
        # Direct canvas load without going through PNG
        set img $::bt(sample_photo)
        set ::bt(sample_photo) ""
        set w [$img cget -width]
        set h [$img cget -height]
        set ::img_width $w
        set ::img_height $h
        .c delete baseimage
        .c create image 0 0 -image $img -anchor nw -tags baseimage
        .c configure -scrollregion [list 0 0 $w $h]
        # If load_image_file does more (scale, export state), prefer calling a shared helper
        if {[llength [info procs update_export_state]]} {
            update_export_state
        }
        set_status "Sample test card loaded (in-memory)"
        bt_log "Loaded in-memory sample ${w}x${h}"
        return
    }
    set_status "Could not create sample image"
    bt_log "load_sample failed"
}

proc save_full_base_undo {} {
    set base [get_base_photo]
    if {$base eq ""} { return 0 }
    set patch [image create photo]
    $patch copy $base
    push_undo [list blur_patch 0 0 $patch]
    return 1
}

# Write Tk photo to PNG via ppm + magick if needed
proc photo_to_png {photo path} {
    if {![catch {$photo write $path -format png}]} {
        return 1
    }
    # Fallback: not all builds write png; use magick from ppm stream is heavy—
    # prefer: write via exec after $photo write -format ppm
    set ppm $path.ppm
    if {[catch {$photo write $ppm -format ppm} err]} {
        bt_log "photo_to_png write ppm failed: $err"
        return 0
    }
    if {[catch {exec -ignorestderr magick $ppm $path} err2]} {
        bt_log "photo_to_png magick failed: $err2"
        catch {file delete -force $ppm}
        return 0
    }
    catch {file delete -force $ppm}
    return 1
}

proc apply_spotlight_rect {xa ya xb yb} {
    set base [get_base_photo]
    if {$base eq ""} {
        set_status "No image for spotlight."
        return
    }

    set x1 [expr {int(min($xa, $xb))}]
    set y1 [expr {int(min($ya, $yb))}]
    set x2 [expr {int(max($xa, $xb))}]
    set y2 [expr {int(max($ya, $yb))}]
    if {$x1 < 0} { set x1 0 }
    if {$y1 < 0} { set y1 0 }
    if {$x2 > $::img_width}  { set x2 $::img_width }
    if {$y2 > $::img_height} { set y2 $::img_height }
    if {$x2 <= $x1 || $y2 <= $y1} { return }

    if {![save_full_base_undo]} { return }

    set cfgdir [config_dir]
    file mkdir $cfgdir
    set src [file join $cfgdir bt-spot-src.png]
    set blurred [file join $cfgdir bt-spot-blur.png]
    set sigma $::spotlight_sigma
    if {![string is double -strict $sigma] || $sigma < 1} { set sigma 8 }

    if {[photo_to_png $base $src] &&
        ![catch {exec -ignorestderr magick $src -blur 0x$sigma $blurred} err] &&
        [file exists $blurred]} {

        # Load blurred full image into base, then restore sharp hole
        if {[load_png_into_photo $base $blurred]} {
            set sharp [image create photo]
            # undo stack top is full pre-blur; copy hole from that patch
            set top [lindex $::undo_stack end]
            set full [lindex $top 3]
            $base copy $full -from $x1 $y1 $x2 $y2 -to $x1 $y1
            catch {image delete $sharp}
            set_status "Spotlight rect applied."
            bt_log "spotlight rect Gaussian sigma=$sigma hole ${x1},${y1}–${x2},${y2}"
        } else {
            bt_log "spotlight: failed to reload blurred image"
            undo_last
        }
    } else {
        bt_log "spotlight: magick blur failed ($err); pixelate outside fallback"
        apply_pixelate_outside_rect $x1 $y1 $x2 $y2
    }

    catch {file delete -force $src $blurred}
}

proc apply_pixelate_outside_rect {x1 y1 x2 y2} {
# This is a fallback for the Gaussian blur tool, same type of altered frame with clear center.
    catch {sanitize_thickness}
    catch {sanitize_color}
    set base [get_base_photo]
    if {$base eq ""} return
    # undo already pushed by caller
    set block $::blur_block
    if {$block < 4} { set block 8 }
    set W $::img_width
    set H $::img_height
    for {set y 0} {$y < $H} {incr y $block} {
        set yb [expr {min($y + $block, $H)}]
        for {set x 0} {$x < $W} {incr x $block} {
            set xb [expr {min($x + $block, $W)}]
            set mx [expr {($x + $xb) / 2}]
            set my [expr {($y + $yb) / 2}]
            # skip blocks whose center lies inside the clear rect
            if {$mx >= $x1 && $mx < $x2 && $my >= $y1 && $my < $y2} {
                continue
            }
            if {[catch {set rgb [$base get $mx $my]}]} continue
            lassign $rgb r g b
            set color [format "#%02x%02x%02x" $r $g $b]
            $base put $color -to $x $y $xb $yb
        }
        if {($y % ($block * 16)) == 0} { update idletasks }
    }
    set_status "Spotlight rect (pixelate fallback)."
}

proc apply_spotlight_oval {xa ya xb yb} {
    set base [get_base_photo]
    if {$base eq ""} {
        set_status "No image for spotlight."
        return
    }

    set x1 [expr {int(min($xa, $xb))}]
    set y1 [expr {int(min($ya, $yb))}]
    set x2 [expr {int(max($xa, $xb))}]
    set y2 [expr {int(max($ya, $yb))}]
    if {$x1 < 0} { set x1 0 }
    if {$y1 < 0} { set y1 0 }
    if {$x2 > $::img_width}  { set x2 $::img_width }
    if {$y2 > $::img_height} { set y2 $::img_height }
    if {$x2 <= $x1 || $y2 <= $y1} { return }

    set cx [expr {($x1 + $x2) / 2.0}]
    set cy [expr {($y1 + $y2) / 2.0}]
    set rx [expr {($x2 - $x1) / 2.0}]
    set ry [expr {($y2 - $y1) / 2.0}]
    if {$rx < 1} { set rx 1 }
    if {$ry < 1} { set ry 1 }

    if {![save_full_base_undo]} { return }

    set cfgdir [config_dir]
    file mkdir $cfgdir
    set src [file join $cfgdir bt-spot-src.png]
    set blurred [file join $cfgdir bt-spot-blur.png]
    set sigma $::spotlight_sigma
    if {![string is double -strict $sigma] || $sigma < 1} { set sigma 8 }

    if {[photo_to_png $base $src] &&
        ![catch {exec -ignorestderr magick $src -blur 0x$sigma $blurred} err] &&
        [file exists $blurred] &&
        [load_png_into_photo $base $blurred]} {

        set top [lindex $::undo_stack end]
        set full [lindex $top 3]
        # restore original pixels inside ellipse only
        for {set y $y1} {$y < $y2} {incr y} {
            for {set x $x1} {$x < $x2} {incr x} {
                set nx [expr {($x - $cx) / $rx}]
                set ny [expr {($y - $cy) / $ry}]
                if {($nx*$nx + $ny*$ny) <= 1.0} {
                    set rgb [$full get $x $y]
                    lassign $rgb r g b
                    set color [format "#%02x%02x%02x" $r $g $b]
                    $base put $color -to $x $y
                }
            }
            if {(($y - $y1) % 32) == 0} { update idletasks }
        }
        set_status "Spotlight oval applied."
        bt_log "spotlight oval Gaussian sigma=$sigma"
    } else {
        bt_log "spotlight oval: magick failed ($err)"
        undo_last
        set_status "Spotlight oval failed (need ImageMagick)."
    }
    catch {file delete -force $src $blurred}
}
proc load_png_into_photo {photo path} {
    if {$photo eq "" || $path eq "" || ![file exists $path]} {
        return 0
    }
    set img [load_photo_any $path]
    if {$img eq ""} {
        bt_log "load_png_into_photo: load_photo_any failed for $path"
        return 0
    }
    set w [$img cget -width]
    set h [$img cget -height]
    if {$w < 1 || $h < 1} {
        catch {image delete $img}
        return 0
    }
    # Resize target if needed, then copy
    if {[$photo cget -width] != $w || [$photo cget -height] != $h} {
        $photo configure -width $w -height $h
    }
    $photo copy $img -to 0 0
    catch {image delete $img}
    return 1
}
proc get_base_photo {} {
    set id [lindex [.c find withtag baseimage] 0]
    if {$id eq ""} {
        return ""
    }
    return [.c itemcget $id -image]
}

# Block-pixelate a rectangle on the base photo (privacy-style blur)
proc apply_blur_rect {xa ya xb yb} {
    set base [get_base_photo]
    if {$base eq ""} {
        set_status "No image to blur."
        bt_log "blur: no baseimage"
        return
    }

    set x1 [expr {int(min($xa, $xb))}]
    set y1 [expr {int(min($ya, $yb))}]
    set x2 [expr {int(max($xa, $xb))}]
    set y2 [expr {int(max($ya, $yb))}]

    if {$x2 <= $x1 || $y2 <= $y1} {
        return
    }

    # clip to image
    if {$x1 < 0} { set x1 0 }
    if {$y1 < 0} { set y1 0 }
    if {$x2 > $::img_width}  { set x2 $::img_width }
    if {$y2 > $::img_height} { set y2 $::img_height }
    if {$x2 <= $x1 || $y2 <= $y1} {
        return
    }

    set block $::blur_block
    if {![string is integer -strict $block] || $block < 2} {
        set block 8
    }
    if {$block > 64} {
        set block 64
    }

    # Save patch for undo
    set patch [image create photo]
    $patch copy $base -from $x1 $y1 $x2 $y2
    push_undo [list blur_patch $x1 $y1 $patch]

    set bw [expr {$x2 - $x1}]
    set bh [expr {$y2 - $y1}]
    bt_log "blur rect ${bw}x${bh} at +${x1}+${y1} block=$block"

    for {set y $y1} {$y < $y2} {incr y $block} {
        set yb [expr {min($y + $block, $y2)}]
        for {set x $x1} {$x < $x2} {incr x $block} {
            set xb [expr {min($x + $block, $x2)}]
            set cx [expr {($x + $xb) / 2}]
            set cy [expr {($y + $yb) / 2}]
            if {[catch {set rgb [$base get $cx $cy]}]} {
                continue
            }
            lassign $rgb r g b
            set color [format "#%02x%02x%02x" $r $g $b]
            $base put $color -to $x $y $xb $yb
        }
        # keep UI alive on large regions
        if {(($y - $y1) % ($block * 8)) == 0} {
            update idletasks
        }
    }
    set_status "Blur applied."
}
proc apply_blur_oval {xa ya xb yb} {
    set base [get_base_photo]
    if {$base eq ""} {
        set_status "No image to blur."
        return
    }

    set x1 [expr {int(min($xa, $xb))}]
    set y1 [expr {int(min($ya, $yb))}]
    set x2 [expr {int(max($xa, $xb))}]
    set y2 [expr {int(max($ya, $yb))}]

    if {$x1 < 0} { set x1 0 }
    if {$y1 < 0} { set y1 0 }
    if {$x2 > $::img_width}  { set x2 $::img_width }
    if {$y2 > $::img_height} { set y2 $::img_height }
    if {$x2 <= $x1 || $y2 <= $y1} {
        return
    }

    set block $::blur_block
    if {![string is integer -strict $block] || $block < 2} { set block 8 }
    if {$block > 64} { set block 64 }

    set cx [expr {($x1 + $x2) / 2.0}]
    set cy [expr {($y1 + $y2) / 2.0}]
    set rx [expr {($x2 - $x1) / 2.0}]
    set ry [expr {($y2 - $y1) / 2.0}]
    if {$rx < 1} { set rx 1 }
    if {$ry < 1} { set ry 1 }

    set patch [image create photo]
    $patch copy $base -from $x1 $y1 $x2 $y2
    push_undo [list blur_patch $x1 $y1 $patch]

    bt_log "blur oval bbox ${x1},${y1}–${x2},${y2} block=$block"

    for {set y $y1} {$y < $y2} {incr y $block} {
        set yb [expr {min($y + $block, $y2)}]
        for {set x $x1} {$x < $x2} {incr x $block} {
            set xb [expr {min($x + $block, $x2)}]
            set mx [expr {($x + $xb) / 2.0}]
            set my [expr {($y + $yb) / 2.0}]
            set nx [expr {($mx - $cx) / $rx}]
            set ny [expr {($my - $cy) / $ry}]
            if {($nx*$nx + $ny*$ny) > 1.0} {
                continue
            }
            set ix [expr {int($mx)}]
            set iy [expr {int($my)}]
            if {[catch {set rgb [$base get $ix $iy]}]} continue
            lassign $rgb r g b
            set color [format "#%02x%02x%02x" $r $g $b]
            $base put $color -to $x $y $xb $yb
        }
        if {(($y - $y1) % ($block * 8)) == 0} {
            update idletasks
        }
    }
    set_status "Blur oval applied."
}
# capture_delay_wait, parse_geom
# (capture_fullscreen / capture_region stay nearby or under "Capture")
proc bt_log {msg} {
    if {[info exists ::bt(quiet)] && $::bt(quiet)} return
    puts $msg
}
# Dev tree or installed helper (not necessarily on PATH)
proc bt_bundled_xrectsel {} {
    set candidates {}
    if {[info exists ::appDir]} {
        lappend candidates [file join $::appDir .. vendor xrectsel xrectsel]
    }
    if {[info exists ::rootDir]} {
        lappend candidates [file join $::rootDir vendor xrectsel xrectsel]
    }
    if {[info exists ::env(PREFIX)] && $::env(PREFIX) ne ""} {
        lappend candidates [file join $::env(PREFIX) lib burnt-tickle bin xrectsel]
    }
    lappend candidates [file join /usr/local lib burnt-tickle bin xrectsel]
    foreach c $candidates {
        set c [file normalize $c]
        if {[file exists $c] && [file executable $c]} {
            return $c
        }
    }
    return ""
}

# --without-X and missing binary are the same for capture decisions.
proc bt_have {name} {
    switch -exact -- $name {
        scrot {
            if {$::bt(without_scrot)} { return 0 }
            return [expr {[auto_execok scrot] ne ""}]
        }
        slop {
            if {$::bt(without_slop)} { return 0 }
            return [expr {[auto_execok slop] ne ""}]
        }
        xrectsel {
            if {$::bt(without_xrectsel)} { return 0 }
            return [expr {[bt_tool_path xrectsel] ne ""}]
        }
        import {
            if {$::bt(without_imagemagick)} { return 0 }
            if {[auto_execok import] eq "" && [auto_execok magick] eq ""} { return 0 }
            return [bt_probe_im_x11]
        }
        magick {
            if {$::bt(without_imagemagick)} { return 0 }
            return [expr {[auto_execok magick] ne "" || [auto_execok convert] ne ""}]
        }
        magick-x11 {
            if {$::bt(without_imagemagick)} { return 0 }
            if {[auto_execok magick] eq ""} { return 0 }
            return [bt_probe_im_x11]
        }
        xwd {
            if {$::bt(without_xwd)} { return 0 }
            return [expr {[auto_execok xwd] ne ""}]
        }
        xclip {
            return [expr {[auto_execok xclip] ne ""}]
        }
        xsel {
            return [expr {[auto_execok xsel] ne ""}]
        }
        default {
            return [expr {[auto_execok $name] ne ""}]
        }
    }
}

proc bt_probe_im_x11 {} {
    if {$::bt(im_x11) != 0} {
        return [expr {$::bt(im_x11) > 0}]
    }
    if {$::bt(without_imagemagick)} {
        set ::bt(im_x11) -1
        return 0
    }
    if {[auto_execok import] eq "" && [auto_execok magick] eq ""} {
        set ::bt(im_x11) -1
        return 0
    }

    # Writable temp under home (config_dir may not exist yet)
    set dir [file join $::env(HOME) .config burnt-tickle]
    catch {file mkdir $dir}
    set tmp [file join $dir bt-im-x11-probe.png]
    catch {file delete -force $tmp}

    # Swallow ImageMagick's "delegate ... X11" on stderr (FreeBSD-safe)
    set err ""
    catch {
        exec sh -c {
            import -window root -crop 1x1+0+0 "$1" 2>/dev/null
        } sh $tmp
    } err

    set ok 0
    if {[file exists $tmp] && [file size $tmp] >= 8} {
        set ok 1
    }
    catch {file delete -force $tmp}

    set ::bt(im_x11) [expr {$ok ? 1 : -1}]
    if {$::bt(im_x11) < 0} {
        bt_log "ImageMagick: no X11 screen-grab delegate (import/x:root disabled; file magick still OK)"
    } else {
        bt_log "ImageMagick: X11 screen-grab available"
    }
    return $ok
}

proc bt_have_binary {name} {
    return [expr {[auto_execok $name] ne ""}]
}

proc bt_tool_path {name} {
    if {$name eq "xrectsel"} {
        set b [bt_bundled_xrectsel]
        if {$b ne ""} {
            return $b
        }
    }
    set p [auto_execok $name]
    if {$p eq ""} {
        return ""
    }
    return $p
}

# Best-effort version string; never throws.
proc bt_tool_version {name} {
    set p [bt_tool_path $name]
    if {$p eq ""} { return "" }
    switch -exact -- $name {
        scrot {
            if {![catch {exec -ignorestderr $p -v} out]} {
                return [string trim [lindex [split $out \n] 0]]
            }
            if {![catch {exec -ignorestderr $p --version} out]} {
                return [string trim [lindex [split $out \n] 0]]
            }
        }
        slop {
            if {![catch {exec -ignorestderr $p -v} out]} {
                return [string trim [lindex [split $out \n] 0]]
            }
            if {![catch {exec -ignorestderr $p --version} out]} {
                return [string trim [lindex [split $out \n] 0]]
            }
        }
        xrectsel {
            # No --version; -h dumps a long usage page — do not run it for the banner.
            return "gvalkov xrectsel (bundled or PATH)"
            
            if {![catch {exec -ignorestderr $p --version} out]} {
                return [string trim [lindex [split $out \n] 0]]
            }
            return "present (no --version)"
        }
        magick {
            if {![catch {exec -ignorestderr $p -version} out]} {
                return [string trim [lindex [split $out \n] 0]]
            }
        }
        import {
            # Never exec "import" for version — FreeBSD IM may print
            # "delegate library support not built-in (X11)" even for -version.
            return [bt_tool_version magick]
        }
        xwd {
            # typically no useful --version
            return "X11 xwd"
        }
    }
    return "present"
}
proc bt_any_region_backend {} {
    foreach m $::bt(region_matrix) {
        if {[bt_region_method_ok $m]} {
            return 1
        }
    }
    return 0
}

proc bt_any_full_backend {} {
    foreach m $::bt(full_matrix) {
        if {[bt_full_method_ok $m]} {
            return 1
        }
    }
    return 0
}

proc bt_region_method_ok {m} {
    switch -exact -- $m {
        slop+scrot-a      { return [expr {[bt_have slop] && [bt_have scrot]}] }
        slop+import       { return [expr {[bt_have slop] && [bt_have import]}] }
        slop+magick       { return [expr {[bt_have slop] && [bt_have magick-x11]}] }
        xrectsel+scrot-a  { return [expr {[bt_have xrectsel] && [bt_have scrot]}] }
        xrectsel+import   { return [expr {[bt_have xrectsel] && [bt_have import]}] }
        xrectsel+magick   { return [expr {[bt_have xrectsel] && [bt_have magick-x11]}] }
        scrot-s           { return [bt_have scrot] }
        import            { return [bt_have import] }
        default           { return 0 }
    }
}

proc bt_full_method_ok {m} {
    switch -exact -- $m {
        scrot       { return [bt_have scrot] }
        import-root { return [bt_have import] }
        default     { return 0 }
    }
}
proc bt_rebuild_capture_lists {} {
    set reg {}
    foreach m $::bt(region_matrix) {
        if {[bt_region_method_ok $m]} {
            lappend reg $m
        }
    }
    set ::bt(test_region_methods) $reg

    set full {}
    foreach m $::bt(full_matrix) {
        if {[bt_full_method_ok $m]} {
            lappend full $m
        }
    }
    set ::bt(test_full_methods) $full
    set ::bt(test_index_region) 0
    set ::bt(test_index_full) 0
    set ::bt(test_region_done) 0
    set ::bt(test_full_done) 0
    set ::bt(test_times_region) {}
    set ::bt(test_times_full) {}
}

proc bt_tool_status_line {name} {
    set flagMap {
        scrot without_scrot
        slop without_slop
        xrectsel without_xrectsel
        import without_imagemagick
        magick without_imagemagick
    }
    set flag ""
    if {[dict exists $flagMap $name]} {
        set flag [dict get $flagMap $name]
    }
    if {$flag ne "" && $::bt($flag)} {
        return [format "  %-10s absent (--without-%s)" $name \
            [string map {without_ ""} $flag]]
    }
    # without_imagemagick maps to flag name "imagemagick" in argv
    if {$name eq "import" || $name eq "magick"} {
        if {$::bt(without_imagemagick)} {
            return [format "  %-10s absent (--without-imagemagick)" $name]
        }
    }
    if {$name eq "xwd" && [info exists ::bt(without_xwd)] && $::bt(without_xwd)} {
        return [format "  %-10s absent (--without-xwd)" $name]
    }
    set p [bt_tool_path $name]
    if {$p eq ""} {
        return [format "  %-10s absent (not found)" $name]
    }
    set ver [bt_tool_version $name]
    if {$ver eq ""} { set ver "present" }
    return [format "  %-10s %s\n             %s" $name $ver $p]
}

proc bt_startup_banner {} {
    set tkpathVer "?"
    catch { set tkpathVer [package require tkpath] }

    bt_log "============================================================"
    bt_log "$::app(name) $::app(version)"
    bt_log "  Tcl [info patchlevel]   Tk [package require Tk]   tkpath $tkpathVer"
    set flags {}
    if {$::bt(testing)} { lappend flags --testing }
    if {$::bt(sample)}  { lappend flags --sample }
    if {$::bt(quiet)}   { lappend flags --quiet }
    if {$::bt(without_scrot)}       { lappend flags --without-scrot }
    if {$::bt(without_slop)}        { lappend flags --without-slop }
    if {$::bt(without_xrectsel)}    { lappend flags --without-xrectsel }
    if {$::bt(without_imagemagick)} { lappend flags --without-imagemagick }
    if {$::bt(without_xwd)} { lappend flags --without-xwd }
    if {$::bt(autograb) eq "region"}     { lappend flags --region-pick }
    if {$::bt(autograb) eq "fullscreen"} { lappend flags --fullscreen-grab }
    if {[info exists ::capture_delay] && $::capture_delay > 0} {
        lappend flags "--delay $::capture_delay"
    }
    if {[llength $flags]} {
        bt_log "  Flags: $flags"
    } else {
        bt_log "  Flags: (none)"
    }
    bt_log "Tools:"
    foreach t {scrot slop xrectsel import magick xwd xclip xsel} {
        bt_log [bt_tool_status_line $t]
    }
    bt_rebuild_capture_lists
    bt_log "Region order (available):"
    if {[llength $::bt(test_region_methods)] == 0} {
        bt_log "  (none — region capture will fail until a tool is available)"
    } else {
        set i 0
        foreach m $::bt(test_region_methods) {
            incr i
            bt_log [format "  %d. %s" $i $m]
        }
    }
    bt_log "Fullscreen order (available):"
    if {[llength $::bt(test_full_methods)] == 0} {
        bt_log "  (none)"
    } else {
        set i 0
        foreach m $::bt(test_full_methods) {
            incr i
            bt_log [format "  %d. %s" $i $m]
        }
    }
    if {$::bt(testing)} {
        bt_log "TEST mode: each Capture click uses the next method in the list."
        bt_log "  Region methods need a manual selection when the tool prompts."
    }
    if {$::bt(sample)} {
        bt_log "SAMPLE: built-in test card will load after UI is ready."
    }
    bt_log "============================================================"
}

proc bt_busy_show {msg} {
    if {![winfo exists .btbusy]} {
        toplevel .btbusy
        wm title .btbusy "Burnt Tickle"
        wm resizable .btbusy 0 0
        catch {wm attributes .btbusy -topmost 1}
        ttk::label .btbusy.l -textvariable ::bt(busy_msg) -padding 16
        pack .btbusy.l
    }
    set ::bt(busy_msg) $msg
    catch {wm deiconify .btbusy}
    update idletasks

    # Center on the screen that holds the root window
    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    set bw [winfo reqwidth .btbusy]
    set bh [winfo reqheight .btbusy]
    if {$bw < 1} { set bw 200 }
    if {$bh < 1} { set bh 60 }
    set x [expr {($sw - $bw) / 2}]
    set y [expr {($sh - $bh) / 2}]
    if {$x < 0} { set x 0 }
    if {$y < 0} { set y 0 }
    wm geometry .btbusy +${x}+${y}

    catch {raise .btbusy}
    update idletasks
    update
}

proc bt_busy_hide {} {
    if {[winfo exists .btbusy]} {
        catch {destroy .btbusy}
    }
}

proc capture_delay_wait {} {
    set d 0
    if {[info exists ::capture_delay]} {
        set d $::capture_delay
    }
    if {![string is integer -strict $d] || $d <= 0} {
        return
    }
    for {set i $d} {$i > 0} {incr i -1} {
        set msg "Capture in $i…"
        catch {set_status $msg}
        bt_log $msg
        bt_busy_show $msg
        after 1000 {set ::_bt_delay_tick 1}
        vwait ::_bt_delay_tick
    }
    bt_busy_show "Capturing…"
    catch {set_status "Capturing…"}
}

proc parse_argv {} {
    set ::bt(autograb) ""
    set ::bt(quiet) 0
    set ::bt(testing) 0
    set ::bt(sample) 0
    set ::bt(without_scrot) 0
    set ::bt(without_slop) 0
    set ::bt(without_xrectsel) 0
    set ::bt(without_imagemagick) 0
    # capture_delay may already be set from config; CLI overrides below

    set rest {}
    set argv $::argv
    set n [llength $argv]
    for {set i 0} {$i < $n} {incr i} {
        set a [lindex $argv $i]
        switch -glob -- $a {
            -q - --quiet { set ::bt(quiet) 1 }
            --sample { set ::bt(sample) 1 }
            --testing { set ::bt(testing) 1 }
            --without-scrot { set ::bt(without_scrot) 1 }
            --without-slop { set ::bt(without_slop) 1 }
            --without-xrectsel { set ::bt(without_xrectsel) 1 }
            --without-imagemagick { set ::bt(without_imagemagick) 1 }
            --without-xwd { set ::bt(without_xwd) 1 }
            -h - --help {
                puts "Usage: burnt-tickle \[options\]"
                puts "  -q, --quiet              less terminal diagnostics"
                puts "  --sample                 load built-in test image (no capture)"
                puts "  --testing                cycle capture backends one per click"
                puts "  --without-scrot          treat scrot as not installed"
                puts "  --without-slop           treat slop as not installed"
                puts "  --without-xrectsel       treat xrectsel as not installed"
                puts "  --without-imagemagick    treat magick/import as not installed"
                puts "  --without-xwd            treat xwd as not installed"
                puts "  --delay N                wait N seconds before capture (0-30)"
                puts "  --region, --region-pick  start UI then region capture"
                puts "  --fullscreen, --fullscreen-grab  start UI then fullscreen capture"
                puts "  -h, --help               this help"
                exit 0
            }
            --region - --region-pick {
                set ::bt(autograb) region
            }
            --fullscreen - --fullscreen-grab {
                set ::bt(autograb) fullscreen
            }
            --delay {
                incr i
                if {$i >= $n} {
                    puts stderr "burnt-tickle: --delay needs a number"
                    exit 1
                }
                set val [lindex $argv $i]
                if {![string is integer -strict $val] || $val < 0 || $val > 30} {
                    puts stderr "burnt-tickle: --delay expects integer 0..30 (got $val)"
                    exit 1
                }
                set ::capture_delay $val
            }
            --delay=* {
                set val [string range $a 8 end]
                if {![string is integer -strict $val] || $val < 0 || $val > 30} {
                    puts stderr "burnt-tickle: --delay expects integer 0..30 (got $val)"
                    exit 1
                }
                set ::capture_delay $val
            }
            default { lappend rest $a }
        }
    }
    set ::argv $rest
    bt_startup_banner
}
proc test_region_method {} {
    if {!$::bt(testing)} { return "" }
    if {[info exists ::bt(test_region_done)] && $::bt(test_region_done)} {
        return ""
    }
    if {[llength $::bt(test_region_methods)] == 0} { return "" }
    return [lindex $::bt(test_region_methods) $::bt(test_index_region)]
}

proc test_advance_region {{elapsed_ms 0} {result "?"}} {
    if {!$::bt(testing)} return
    if {[info exists ::bt(test_region_done)] && $::bt(test_region_done)} return

    set m [lindex $::bt(test_region_methods) $::bt(test_index_region)]
    if {$m ne ""} {
        lappend ::bt(test_times_region) [list $m $result $elapsed_ms]
        bt_log [format "TEST result: %-20s  %s  %sms" $m $result $elapsed_ms]
    }

    incr ::bt(test_index_region)
    if {$::bt(test_index_region) >= [llength $::bt(test_region_methods)]} {
        bt_log "TEST: region cycle complete. Summary:"
        foreach row $::bt(test_times_region) {
            lassign $row mm rr ms
            bt_log [format "  %-20s  %-6s  %sms" $mm $rr $ms]
        }
        bt_log "Further region captures use the same availability rules (normal order)."
        bt_log ""
        set ::bt(test_region_done) 1
        set ::bt(test_index_region) 0
    }
}

proc test_full_method {} {
    if {!$::bt(testing)} { return "" }
    if {[info exists ::bt(test_full_done)] && $::bt(test_full_done)} {
        return ""
    }
    if {[llength $::bt(test_full_methods)] == 0} { return "" }
    return [lindex $::bt(test_full_methods) $::bt(test_index_full)]
}

proc test_advance_full {{elapsed_ms 0} {result "?"}} {
    if {!$::bt(testing)} return
    if {[info exists ::bt(test_full_done)] && $::bt(test_full_done)} return

    set m [lindex $::bt(test_full_methods) $::bt(test_index_full)]
    if {$m ne ""} {
        lappend ::bt(test_times_full) [list $m $result $elapsed_ms]
        bt_log [format "TEST result: %-20s  %s  %sms" $m $result $elapsed_ms]
    }

    incr ::bt(test_index_full)
    if {$::bt(test_index_full) >= [llength $::bt(test_full_methods)]} {
        bt_log "TEST: fullscreen cycle complete. Summary:"
        foreach row $::bt(test_times_full) {
            lassign $row mm rr ms
            bt_log [format "  %-20s  %-6s  %sms" $mm $rr $ms]
        }
        bt_log "Further fullscreen captures use the same availability rules."
        bt_log ""
        set ::bt(test_full_done) 1
        set ::bt(test_index_full) 0
    }
}
proc update_open_with_state {} {
    set st [expr {[have_capture] ? "!disabled" : "disabled"}]
    foreach w {.outbar.open .outbar.owapp} {
        if {[winfo exists $w]} {
            catch {$w state $st}
        }
    }
}

proc open_with_resolve_path {} {
    if {$::last_export_path ne "" && [file exists $::last_export_path]} {
        return $::last_export_path
    }
    if {[info exists ::last_capture_path] &&
        $::last_capture_path ne "" &&
        [file exists $::last_capture_path]} {
        return $::last_capture_path
    }
    return ""
}

#first
proc rebuild_open_with_menu {} {
    if {![winfo exists .outbar.open.m]} return
    .outbar.open.m delete 0 end

    foreach sub {recent} {
        set w .outbar.open.m.$sub
        if {[winfo exists $w]} { destroy $w }
    }

    .outbar.open.m add command -label "Current view (with annotations)" \
        -command { open_with_target annotated }
    .outbar.open.m add command -label "Initial capture" \
        -command { open_with_target capture }

    menu .outbar.open.m.recent -tearoff 0
    set n 0
    foreach p $::export_history {
        if {![file exists $p]} continue
        incr n
        .outbar.open.m.recent add command \
            -label [file tail $p] \
            -command [list open_with_target saved $p]
    }
    if {$n == 0} {
        .outbar.open.m.recent add command \
            -label "(no saves this session)" -state disabled
    }
    .outbar.open.m add separator
    .outbar.open.m add cascade -label "Recent saves" \
        -menu .outbar.open.m.recent
}

proc rebuild_open_with_apps {} {
    set vals {}
    foreach cmd $::open_with_list {
        set cmd [string trim $cmd]
        if {$cmd ne ""} { lappend vals $cmd }
    }
    if {![winfo exists .outbar.owapp]} return
    .outbar.owapp configure -values $vals
    if {![llength $vals]} {
        set ::open_with_app ""
        return
    }
    if {$::open_with_app eq "" || $::open_with_app ni $vals} {
        set ::open_with_app [lindex $vals 0]
    }
}

proc open_with_app {cmd {mode annotated}} {
    if {![have_capture]} {
        set_status "Capture before opening."
        return
    }
    if {$cmd eq ""} {
        set cmd [lindex $::open_with_list 0]
    }
    if {$cmd eq ""} {
        set_status "No open_with apps configured."
        return
    }

    set path ""
    if {$mode eq "capture"} {
        if {[info exists ::last_capture_path] &&
            $::last_capture_path ne "" &&
            [file exists $::last_capture_path]} {
            set path $::last_capture_path
        }
        if {$path eq ""} {
            set_status "No capture file on disk."
            return
        }
    } elseif {$mode eq "saved"} {
        set path $cmd
        set cmd [lindex $::open_with_list 0]
        if {$cmd eq ""} {
            set_status "No open_with apps configured."
            return
        }
        if {$path eq "" || ![file exists $path]} {
            set_status "Saved file no longer exists."
            return
        }
        open_with_file $path $cmd
        return
    } else {
        # annotated: always current canvas → temp
        set cfg [config_dir]
        file mkdir $cfg
        set path [file join $cfg burnt-tickle-view.png]
        catch {file delete -force $path}
        if {![export_png $path -silent]} {
            set_status "Open with: export failed."
            return
        }
        if {![file exists $path] || [file size $path] < 32} {
            set_status "Open with: empty export."
            return
        }
        bt_log "open_with annotated: temp view $path"
    }

    open_with_file $path $cmd
}

proc open_with_saved {path} {
    set cmd [lindex $::open_with_list 0]
    if {$cmd eq ""} {
        set_status "No open_with apps configured."
        return
    }
    if {$path eq "" || ![file exists $path]} {
        set_status "Saved file no longer exists."
        return
    }
    open_with_file $path $cmd
}
proc update_open_with_state {} {
    if {![winfo exists .outbar.open]} return
    if {[have_capture]} {
        .outbar.open state !disabled
    } else {
        .outbar.open state disabled
    }
}

proc open_with_target {mode {path ""}} {
    if {![have_capture] && $mode ne "saved"} {
        set_status "Capture before opening."
        return
    }
    set cmd [string trim $::open_with_app]
    if {$cmd eq ""} {
        set_status "Choose an Open app (or set open_with in config)."
        return
    }

    if {$mode eq "capture"} {
        set path ""
        if {[info exists ::last_capture_path] &&
            $::last_capture_path ne "" &&
            [file exists $::last_capture_path]} {
            set path $::last_capture_path
        }
        if {$path eq ""} {
            set_status "No capture file on disk."
            return
        }
    } elseif {$mode eq "saved"} {
        if {$path eq "" || ![file exists $path]} {
            set_status "Saved file no longer exists."
            return
        }
    } else {
        # annotated: live canvas
        set cfg [config_dir]
        file mkdir $cfg
        set path [file join $cfg burnt-tickle-view.png]
        catch {file delete -force $path}
        if {![export_png $path -silent]} {
            set_status "Open with: export failed."
            return
        }
        if {![file exists $path] || [file size $path] < 32} {
            set_status "Open with: empty export."
            return
        }
    }

    open_with_file $path $cmd
}

proc bt_clipboard_helper {} {
    if {[auto_execok xclip] ne ""} { return xclip }
    if {[auto_execok xsel] ne ""}  { return xsel }
    return ""
}

proc copy_to_clipboard {} {
    if {![have_capture]} {
        set_status "Capture before copying."
        return
    }
    set helper [bt_clipboard_helper]
    if {$helper eq ""} {
        set_status "Install xclip or xsel to copy images."
        bt_log "clipboard: no xclip/xsel on PATH"
        return
    }

    set cfg [config_dir]
    file mkdir $cfg
    set tmp [file join $cfg burnt-tickle-clipboard.png]
    catch {file delete -force $tmp}

    if {![export_png $tmp -silent]} {
        set_status "Clipboard: export failed."
        return
    }
    if {![file exists $tmp] || [file size $tmp] < 32} {
        set_status "Clipboard: empty export."
        return
    }

    set ok 0
    if {$helper eq "xclip"} {
        if {[catch {
            exec xclip -selection clipboard -t image/png -i $tmp &
        } err] == 0} {
            set ok 1
        } else {
            bt_log "xclip failed: $err"
        }
    } elseif {$helper eq "xsel"} {
        # xsel is weaker for image/png; try anyway
        if {[catch {
            exec xsel --clipboard --input < $tmp &
        } err] == 0} {
            set ok 1
        } else {
            bt_log "xsel failed: $err"
        }
    }

    if {$ok} {
        set_status "Copied image to clipboard."
        bt_log "clipboard: OK via $helper ([file size $tmp] bytes)"
    } else {
        set_status "Clipboard helper failed ($helper)."
    }
}
proc export_png_write_base {filename} {
    set base [lindex [.c find withtag baseimage] 0]
    if {$base eq ""} { return 0 }
    set baseimg [.c itemcget $base -image]
    if {$baseimg eq ""} { return 0 }
    if {[catch {$baseimg write $filename -format png} err]} {
        bt_log "base photo write failed: $err"
        return 0
    }
    return 1
}

proc mark_export_done {path} {
    set path [file normalize $path]
    set ::last_export_path $path

    set hist {}
    lappend hist $path
    foreach p $::export_history {
        if {$p ne $path && [file exists $p]} {
            lappend hist $p
        }
    }
    set ::export_history [lrange $hist 0 [expr {$::export_history_max - 1}]]

    rebuild_open_with_menu
    update_open_with_state
    set_status "Saved: $path"
}
proc open_with_file {path {cmd ""}} {
    if {$path eq "" || ![file exists $path]} {
        set_status "Nothing to open — capture or save a PNG first."
        return
    }
    if {$cmd eq ""} {
        set cmd [lindex $::open_with_list 0]
    }
    if {$cmd eq ""} {
        set_status "No open_with apps configured."
        return
    }
    if {[catch {exec {*}$cmd $path &} err]} {
        puts "open_with failed ($cmd): $err"
        set_status "Open with $cmd failed."
        return
    }
    set_status "Opened with $cmd"
}
proc make_checker_tile {} {
    if {$::checker_tile ne "" && [catch {image inuse $::checker_tile}] == 0} {
        return $::checker_tile
    }
    set s $::checker_cell
    set h [expr {$s / 2}]
    set tile [image create photo -width $s -height $s]
    # Four quadrants
    $tile put $::checker_c1 -to 0 0 $h $h
    $tile put $::checker_c2 -to $h 0 $s $h
    $tile put $::checker_c2 -to 0 $h $h $s
    $tile put $::checker_c1 -to $h $h $s $s
    set ::checker_tile $tile
    return $tile
}

proc refresh_checker {} {
    if {![winfo exists .c]} return

    set tile [make_checker_tile]
    set s $::checker_cell

    # Default board size when there is no capture (do NOT use stale 1920x1080)
    set w 640
    set h 360

    if {[llength [.c find withtag baseimage]]} {
        if {[info exists ::img_width] && $::img_width > 0 &&
            [info exists ::img_height] && $::img_height > 0} {
            set w $::img_width
            set h $::img_height
        }
    } else {
        set cw [winfo width .c]
        set ch [winfo height .c]
        if {$cw >= 32} { set w $cw }
        if {$ch >= 32} { set h $ch }
    }

    # Round up to whole cells
    set w [expr {((int($w) + $s - 1) / $s) * $s}]
    set h [expr {((int($h) + $s - 1) / $s) * $s}]
    if {$w < $s} { set w $s }
    if {$h < $s} { set h $s }

    if {$::checker_bg ne ""} {
        catch {image delete $::checker_bg}
        set ::checker_bg ""
    }
    set bg [image create photo -width $w -height $h]
    set ::checker_bg $bg

    for {set y 0} {$y < $h} {incr y $s} {
        for {set x 0} {$x < $w} {incr x $s} {
            $bg copy $tile -to $x $y
        }
    }

    .c delete checker
    .c create image 0 0 -image $bg -anchor nw -tags checker
    .c lower checker
    if {[llength [.c find withtag baseimage]]} {
        .c raise baseimage checker
    }
}

proc load_extra_fonts {} {
    set extras {}
    set candidates [list \
        [file join [config_dir] fonts.conf] \
        [file join [file dirname [file normalize [info script]]] burnt-tickle-fonts.conf] \
	]
    foreach path $candidates {
        if {![file readable $path]} continue
        set fh [open $path r]
        while {[gets $fh line] >= 0} {
            set line [string trim $line]
            if {$line eq "" || [string match "#*" $line]} continue
            foreach name $line {
                if {$name ne ""} { lappend extras $name }
            }
        }
        close $fh
        break
    }
    return $extras
}

proc example_conf_path {} {
    set scriptDir [file dirname [file normalize [info script]]]
    set candidates [list \
        [file join $scriptDir .. share burnt-tickle.conf.example] \
        [file join $scriptDir share burnt-tickle.conf.example] \
    ]
    if {[info exists ::env(PREFIX)] && $::env(PREFIX) ne ""} {
        lappend candidates \
            [file join $::env(PREFIX) share burnt-tickle burnt-tickle.conf.example]
    }
    # Common install layout without PREFIX
    lappend candidates \
        /usr/local/share/burnt-tickle/burnt-tickle.conf.example

    foreach c $candidates {
        if {[file readable $c]} {
            return $c
        }
    }
    return ""
}

proc ensure_user_config {} {
    set dir [config_dir]
    if {![file isdirectory $dir]} {
        file mkdir $dir
    }
    set conf [config_path]
    if {[file exists $conf]} {
        return $conf
    }
    set ex [example_conf_path]
    if {$ex ne "" && [file readable $ex]} {
        file copy -force $ex $conf
        puts "Created $conf from example"
    } else {
        # Minimal stub if example not packaged
        set fh [open $conf w]
        puts $fh "# Burnt Tickle config — see burnt-tickle.conf.example"
        close $fh
        puts "Created minimal $conf"
    }
    return $conf
}

proc config_apply_defaults {} {
    # Only keys we allow from the file (already set in app; this documents them)
    set ::burnt_conf_keys {
        text_font text_size text_fonts
        color thickness highlight_color highlight_opacity
        marker_next marker_radius_pad
        capture_max_width capture_max_height capture_delay
        export_dir open_with
    }
}

proc config_set_key {key val} {
    switch -- $key {
        text_font {
            if {$val ne ""} { set ::text_font $val }
        }
        text_size {
            if {[string is integer -strict $val] && $val >= 6 && $val <= 128} {
                set ::text_size $val
            } else { puts "config: bad text_size: $val" }
        }
        text_fonts {
            set lst {}
            foreach f [split $val ,] {
                set f [string trim $f]
                if {$f ne ""} { lappend lst $f }
            }
            if {[llength $lst]} { set ::text_fonts_from_conf $lst }
        }
        color {
            if {[regexp {^#[0-9A-Fa-f]{3,8}$} $val] || $val ne ""} {
                set ::color $val
            }
        }
        thickness {
            if {[string is integer -strict $val] && $val >= 1 && $val <= 40} {
                set ::thickness $val
            } else { puts "config: bad thickness: $val" }
        }
        blur_block {
            if {[string is integer -strict $val] && $val >= 4 && $val <= 64} {
                set ::blur_block $val
            } else {
                puts "config: bad blur_block: $val"
            }
        }
        highlight_color {
            if {$val ne ""} { set ::highlight_color $val }
        }
        highlight_opacity {
            if {[string is double -strict $val] && $val >= 0.0 && $val <= 1.0} {
                set ::highlight_opacity $val
            } else { puts "config: bad highlight_opacity: $val" }
        }
        marker_next {
            if {[string is integer -strict $val] && $val >= 1 && $val <= 9999} {
                set ::marker_next $val
            }
        }
        marker_radius_pad {
            if {[string is double -strict $val] && $val >= 1.0 && $val <= 3.0} {
                set ::marker_radius_pad $val
            }
        }
        marker_border {
            if {$val in {0 1 yes no true false on off}} {
                set ::marker_border [expr {$val in {1 yes true on}}]
            }
        }
        marker_border_color {
            if {$val ne ""} { set ::marker_border_color $val }
        }
        marker_border_width {
            if {[string is integer -strict $val] && $val >= 1 && $val <= 8} {
                set ::marker_border_width $val
            }
        }
        capture_max_width {
            if {[string is integer -strict $val] && $val >= 0 && $val <= 10000} {
                set ::capture_max_width $val
            }
        }
        capture_max_height {
            if {[string is integer -strict $val] && $val >= 0 && $val <= 10000} {
                set ::capture_max_height $val
            }
        }
        capture_delay {
            if {[string is integer -strict $val] && $val >= 0 && $val <= 60} {
                set ::capture_delay $val
            } else {
                puts "config: bad capture_delay: $val"
            }
        }
        export_dir {
            set ::export_dir $val
        }
        export_scale {
            set ::export_scale $val
        }
        open_with {
            set lst {}
            foreach f [split $val ,] {
                set f [string trim $f]
                if {$f ne ""} { lappend lst $f }
            }
            if {[llength $lst]} {
                set ::open_with_list $lst
            }
        }
        default {
            puts "config: unknown key '$key' ignored"
        }
    }
}

proc load_user_config {} {
    config_apply_defaults
    set ::text_fonts_from_conf {}
    set ::capture_max_width 0
    set ::capture_max_height 0
    set ::export_dir [config_dir]
    set ::open_with_list {feh gimp}
    set ::last_export_path ""
    set ::blur_block 12
	set ::export_scale "none"
    # DEBUG only — remove after test
    #set ::export_scale 1080p
	# none | 1080p | 720p | x-post | ig-square | ig-portrait | linkedin | max-2048

    ensure_user_config
    set conf [config_path]
    if {![file readable $conf]} { return }

    set fh [open $conf r]
    set lineno 0
    while {[gets $fh line] >= 0} {
        incr lineno
        set line [string trim $line]
        if {$line eq "" || [string match "#*" $line]} { continue }
        # strip inline comment optional: key = val # note
        if {[regexp {^([^#=]+)=(.*)$} $line -> k v]} {
            set k [string trim $k]
            set v [string trim $v]
            # remove trailing comment on value
            if {[regexp {^([^#]+)} $v -> v2]} { set v [string trim $v2] }
            config_set_key $k $v
        } else {
            puts "config: $conf:$lineno: cannot parse: $line"
        }
    }
    close $fh

    # Legacy fonts.conf (deprecated)
    set legacy [file join [config_dir] fonts.conf]
    if {[file readable $legacy]} {
        puts "Note: fonts.conf is deprecated; use text_fonts in burnt-tickle.conf"
        set fh [open $legacy r]
        while {[gets $fh line] >= 0} {
            set line [string trim $line]
            if {$line eq "" || [string match "#*" $line]} { continue }
            lappend ::text_fonts_from_conf $line
        }
        close $fh
    }
}
proc merged_text_fonts {} {
    set out $::text_fonts_default
    set extra {}
    if {[info exists ::text_fonts_from_conf]} {
        set extra $::text_fonts_from_conf
    }
    foreach f [concat $extra [load_extra_fonts]] {
        if {$f ne "" && $f ni $out} {
            lappend out $f
        }
    }
    return $out
}
proc config_dir {} {
    if {[info exists ::env(BURNT_TICKLE_HOME)] &&
        $::env(BURNT_TICKLE_HOME) ne ""} {
        return [file normalize $::env(BURNT_TICKLE_HOME)]
    }
    set home $::env(HOME)
    set classic [file join $home .burnt-tickle]
    if {[file isdirectory $classic]} {
        return $classic
    }
    return [file join $home .config burnt-tickle]
}

proc config_path {} {
    return [file join [config_dir] burnt-tickle.conf]
}

proc canvas_x {x} { .c canvasx $x }
proc canvas_y {y} { .c canvasy $y }

proc get_dpi_scale {} {
    set dpi [tk scaling]
    return [expr {$dpi / 1.333}]
}
proc capture_fullscreen {} {
    update idletasks
    if {![bt_any_full_backend]} {
        set msg "No fullscreen capture backend available (scrot and/or ImageMagick)."
        bt_log $msg
        tk_messageBox -icon error -title "Capture failed" -message $msg
        return
    }

    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    bt_log "Target fullscreen: ${sw}x${sh}"

    set cfgdir [config_dir]
    file mkdir $cfgdir
    set tmp [file join $cfgdir burnt-tickle-capture.png]
    set t0 [clock milliseconds]
    catch {file delete -force $tmp}

    set force [test_full_method]
    if {$force ne ""} {
		bt_log ""
        bt_log "TEST: fullscreen backend -> $force"
    }

    capture_delay_wait

    set oldgeom [wm geometry .]
    wm geometry . +5000+0
    update
    after 30 {set ::_bt_cap_ready 1}
    vwait ::_bt_cap_ready

    set ok 0
    set how ""

    set tryScrot 1
    set tryImport 1
    if {$force eq "scrot"} {
        set tryImport 0
    } elseif {$force eq "import-root"} {
        set tryScrot 0
    }
    if {![bt_have scrot]} { set tryScrot 0 }
    if {![bt_have import]} { set tryImport 0 }

    if {$force ne ""} {
        set n [expr {$::bt(test_index_full) + 1}]
        set tot [llength $::bt(test_full_methods)]
        bt_log ""
        bt_log "--- TEST fullscreen $n/$tot: $force ---"
    }

    if {$tryScrot} {
        if {![catch {exec -ignorestderr scrot -o $tmp} err1] &&
            [file exists $tmp] && [file size $tmp] >= 32} {
            set ok 1
            set how "scrot"
        } else {
            bt_log "scrot failed"
        }
    } else {
        bt_log "skip scrot (unavailable)"
    }

    if {!$ok && $tryImport} {
        if {![catch {exec -ignorestderr import -window root $tmp} err2] &&
            [file exists $tmp] && [file size $tmp] >= 32} {
            set ok 1
            set how "import root"
        } else {
            bt_log "import root failed"
        }
    } elseif {!$ok} {
        bt_log "skip import (unavailable)"
    }

    wm geometry . $oldgeom
    raise .
    update

    set elapsed [expr {[clock milliseconds] - $t0}]
    set result [expr {$ok ? "OK" : "FAIL"}]
    test_advance_full $elapsed $result

    if {!$ok || ![file exists $tmp]} {
        set msg "Could not capture the screen."
        bt_log $msg
        tk_messageBox -icon error -title "Capture failed" -message $msg
        return
    }
    if {[file size $tmp] < 32} {
        set msg "Capture file is empty."
        bt_log $msg
        tk_messageBox -icon error -title "Capture failed" -message $msg
        return
    }

    bt_log "Captured via $how ($tmp)  ${elapsed}ms"
    load_image_file $tmp
    bt_busy_hide
}
# Parse "X Y W H" or "WxH+X+Y" into a list: x y w h
# Returns empty list on failure
proc parse_geom {s} {
    set s [string trim $s]
    set x 0
    set y 0
    set w 0
    set h 0
    if {[scan $s "%d %d %d %d" x y w h] == 4} {
        return [list $x $y $w $h]
    }
    if {[scan $s "%dx%d+%d+%d" w h x y] == 4} {
        return [list $x $y $w $h]
    }
    return {}
}
# ------------------------------------------------------------------
# Region frame overlay (phase 1: free adjust, then confirm)
# ------------------------------------------------------------------
proc rf_norm {} {
    set x1 $::rf(x1)
    set y1 $::rf(y1)
    set x2 $::rf(x2)
    set y2 $::rf(y2)
    if {$x2 < $x1} { set t $x1; set x1 $x2; set x2 $t }
    if {$y2 < $y1} { set t $y1; set y1 $y2; set y2 $t }
    return [list $x1 $y1 $x2 $y2]
}

proc rf_draw {} {
    if {![winfo exists .rf.c]} return
    lassign [rf_norm] x1 y1 x2 y2
    .rf.c delete rf
    .rf.c create rectangle $x1 $y1 $x2 $y2 \
        -outline #00e5ff -width 2 -tags rf
}

proc rf_hit {x y} {
    lassign [rf_norm] x1 y1 x2 y2
    set m 8
    if {$x < $x1 - $m || $x > $x2 + $m || $y < $y1 - $m || $y > $y2 + $m} {
        return [list none]
    }
    set onL [expr {abs($x - $x1) <= $m}]
    set onR [expr {abs($x - $x2) <= $m}]
    set onT [expr {abs($y - $y1) <= $m}]
    set onB [expr {abs($y - $y2) <= $m}]
    if {$onT && $onL} { return [list resize nw] }
    if {$onT && $onR} { return [list resize ne] }
    if {$onB && $onL} { return [list resize sw] }
    if {$onB && $onR} { return [list resize se] }
    if {$onT} { return [list resize n] }
    if {$onB} { return [list resize s] }
    if {$onL} { return [list resize w] }
    if {$onR} { return [list resize e] }
    if {$x >= $x1 && $x <= $x2 && $y >= $y1 && $y <= $y2} {
        return [list move]
    }
    return [list none]
}

proc rf_press {x y} {
    set ::rf(ox) $x
    set ::rf(oy) $y
    lassign [rf_norm] x1 y1 x2 y2
    set has [expr {($x2 - $x1) > 4 && ($y2 - $y1) > 4}]

    if {!$has} {
        set ::rf(mode) create
        set ::rf(x1) $x
        set ::rf(y1) $y
        set ::rf(x2) $x
        set ::rf(y2) $y
        rf_draw
        return
    }

    set hit [rf_hit $x $y]
    set kind [lindex $hit 0]
    if {$kind eq "resize"} {
        set ::rf(mode) resize
        set ::rf(edge) [lindex $hit 1]
    } elseif {$kind eq "move"} {
        set ::rf(mode) move
    } else {
        # New rect from scratch
        set ::rf(mode) create
        set ::rf(x1) $x
        set ::rf(y1) $y
        set ::rf(x2) $x
        set ::rf(y2) $y
    }
    rf_draw
}

proc rf_drag {x y} {
    if {$::rf(mode) eq ""} return
    switch -- $::rf(mode) {
        create {
            set ::rf(x2) $x
            set ::rf(y2) $y
        }
        move {
            set dx [expr {$x - $::rf(ox)}]
            set dy [expr {$y - $::rf(oy)}]
            set ::rf(x1) [expr {$::rf(x1) + $dx}]
            set ::rf(y1) [expr {$::rf(y1) + $dy}]
            set ::rf(x2) [expr {$::rf(x2) + $dx}]
            set ::rf(y2) [expr {$::rf(y2) + $dy}]
            set ::rf(ox) $x
            set ::rf(oy) $y
        }
        resize {
            switch -- $::rf(edge) {
                n  { set ::rf(y1) $y }
                s  { set ::rf(y2) $y }
                w  { set ::rf(x1) $x }
                e  { set ::rf(x2) $x }
                nw { set ::rf(x1) $x; set ::rf(y1) $y }
                ne { set ::rf(x2) $x; set ::rf(y1) $y }
                sw { set ::rf(x1) $x; set ::rf(y2) $y }
                se { set ::rf(x2) $x; set ::rf(y2) $y }
            }
        }
    }
    rf_draw
}

proc rf_release {x y} {
    set ::rf(mode) ""
    set ::rf(edge) ""
    rf_draw
}

proc rf_confirm {} {
    lassign [rf_norm] x1 y1 x2 y2
    set w [expr {$x2 - $x1}]
    set h [expr {$y2 - $y1}]
    if {$w < 4 || $h < 4} {
        set ::rf(result) ""
    } else {
        set ::rf(result) [format "%d %d %d %d" \
            [expr {int($x1)}] [expr {int($y1)}] \
            [expr {int($w)}]  [expr {int($h)}]]
    }
    rf_close
}

proc rf_cancel {} {
    set ::rf(result) ""
    if {[info exists ::rf(shot)] && $::rf(shot) ne ""} {
        catch {file delete -force $::rf(shot)}
        set ::rf(shot) ""
    }
    rf_close
}

proc rf_close {} {
    set ::rf(active) 0
    catch {grab release .rf}
    catch {destroy .rf}
}

proc rf_click {x y} {
    # Click inside existing frame without drag → confirm
    lassign [rf_norm] x1 y1 x2 y2
    if {($x2 - $x1) < 5 || ($y2 - $y1) < 5} return
    set hit [rf_hit $x $y]
    if {[lindex $hit 0] eq "move"} {
        rf_confirm
    }
}

# Returns "x y w h" or "" if cancelled
proc region_frame_pick {} {
    set ::rf(result) ""
    set ::rf(shot) ""
    set ::rf(active) 1
    set ::rf(mode) ""
    set ::rf(x1) 0
    set ::rf(y1) 0
    set ::rf(x2) 0
    set ::rf(y2) 0

    set cfg [config_dir]
    file mkdir $cfg
    set shot [file join $cfg burnt-tickle-rf-bg.png]
    catch {file delete -force $shot}

    # Hide UI so it is not in the snapshot
    set oldgeom ""
    if {[winfo exists .]} {
        set oldgeom [wm geometry .]
        wm withdraw .
        update
        after 50 {set ::_rf_snap 1}
        vwait ::_rf_snap
    }

    set haveBg 0
    if {[bt_have scrot]} {
        if {![catch {exec -ignorestderr scrot -o $shot}] &&
            [file exists $shot] && [file size $shot] >= 32} {
            set haveBg 1
        }
    }
    if {!$haveBg && [bt_have import]} {
        if {![catch {exec -ignorestderr import -window root $shot}] &&
            [file exists $shot] && [file size $shot] >= 32} {
            set haveBg 1
        }
    }

    if {!$haveBg} {
        if {$oldgeom ne ""} {
            catch {wm deiconify .; wm geometry . $oldgeom}
        }
        set ::rf(active) 0
        bt_log "region-frame: no snapshot; caller should fall back to slop"
        return ""
    }
    set ::rf(shot) $shot

    if {[info exists ::rf(bgimg)] && $::rf(bgimg) ne ""} {
        catch {image delete $::rf(bgimg)}
    }
    set ::rf(bgimg) ""
    # Prefer full-res path used elsewhere in the app
    if {[catch {set ::rf(bgimg) [load_photo_any $shot]}] ||
        $::rf(bgimg) eq "" || [$::rf(bgimg) cget -width] < 1} {
        catch {image delete $::rf(bgimg)}
        set ::rf(bgimg) ""
        if {$oldgeom ne ""} {
            catch {wm deiconify .; wm geometry . $oldgeom}
        }
        set ::rf(active) 0
        bt_log "region-frame: snapshot load failed; fall back to slop"
        return ""
    }

    catch {destroy .rf}
    toplevel .rf
    wm withdraw .rf
    wm overrideredirect .rf 1
    wm attributes .rf -topmost 1
    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    wm geometry .rf ${sw}x${sh}+0+0

    canvas .rf.c -highlightthickness 0 -cursor crosshair -borderwidth 0
    pack .rf.c -fill both -expand 1
    .rf.c create image 0 0 -image $::rf(bgimg) -anchor nw -tags rfbg

    bind .rf.c <ButtonPress-1>   { rf_press   %X %Y }
    bind .rf.c <B1-Motion>       { rf_drag    %X %Y }
    bind .rf.c <ButtonRelease-1> { rf_release %X %Y }
    bind .rf.c <Double-Button-1> { rf_confirm }
    bind .rf <Return>            { rf_confirm }
    bind .rf.c <Return>          { rf_confirm }
    bind .rf <Escape>            { rf_cancel; break }
    bind .rf.c <Escape>          { rf_cancel; break }

    wm deiconify .rf
    raise .rf
    focus -force .rf.c
    catch {grab set .rf}
    update

    set_status "Region: drag/move/resize, Enter or double-click inside to capture, Esc cancel"
    tkwait window .rf

    catch {grab release .rf}
    if {[info exists ::rf(bgimg)] && $::rf(bgimg) ne ""} {
        catch {image delete $::rf(bgimg)}
        set ::rf(bgimg) ""
    }
    if {$oldgeom ne ""} {
        catch {wm deiconify .; wm geometry . $oldgeom}
    }
    set_status ""
    return $::rf(result)
}
proc capture_region {} {
    update idletasks
    if {![bt_any_region_backend]} {
        set msg "No region capture backend available.\n"
        append msg "Need a geometry tool (slop or xrectsel) plus a grab tool\n"
        append msg "(scrot and/or ImageMagick), or scrot -s / import alone.\n"
        append msg "Check --without-* flags and installed tools (see startup banner)."
        bt_log $msg
        tk_messageBox -icon error -title "Capture failed" -message $msg
        return
    }

    set cfgdir [config_dir]
    if {[catch {file mkdir $cfgdir} errMk]} {
        set msg "Cannot create config dir:\n$cfgdir\n$errMk"
        bt_log $msg
        tk_messageBox -icon error -title "Capture failed" -message $msg
        return
    }
    set tmp [file join $cfgdir burnt-tickle-region.png]
    catch {file delete -force $tmp}

    set t0 [clock milliseconds]
    set force [test_region_method]
    if {$force ne ""} {
        set n [expr {$::bt(test_index_region) + 1}]
        set tot [llength $::bt(test_region_methods)]
        bt_log ""
        bt_log "--- TEST region $n/$tot: $force ---"
    }

    # If not in a forced test step, pick first available matrix method
    # by running the normal chain (all wants on, gated by bt_have).
    set oldgeom [wm geometry .]
    wm geometry . +5000+0
    update
    after 30 {set ::_bt_cap_ready 1}
    vwait ::_bt_cap_ready

    set ok 0
    set how ""
    set x 0; set y 0; set w 0; set h 0
    set haveGeom 0

    set wantSlop 0
    set wantXrect 0
    set wantScrotA 0
    set wantImport 0
    set wantMagick 0
    set wantScrotS 0
    set wantImportSel 0

    if {$force eq ""} {
        # Normal: enable every stage; bt_have gates exec
        set wantSlop 1
        set wantXrect 1
        set wantScrotA 1
        set wantImport 1
        set wantMagick 1
        set wantScrotS 1
        set wantImportSel 1
    } else {
        switch -exact -- $force {
            slop+scrot-a {
                set wantSlop 1
                set wantScrotA 1
            }
            slop+import {
                set wantSlop 1
                set wantImport 1
            }
            slop+magick {
                set wantSlop 1
                set wantMagick 1
            }
            xrectsel+scrot-a {
                set wantXrect 1
                set wantScrotA 1
            }
            xrectsel+import {
                set wantXrect 1
                set wantImport 1
            }
            xrectsel+magick {
                set wantXrect 1
                set wantMagick 1
            }
            scrot-s {
                set wantScrotS 1
            }
            import {
                set wantImportSel 1
            }
            default {
                bt_log "TEST: unknown region method $force"
            }
        }
    }

    # --- geometry ---
    set raw ""

    # Fast path: live X selectors (no fullscreen underlay)
    if {$raw eq "" && $wantSlop && [bt_have slop]} {
        if {![catch {exec -ignorestderr slop -f "%x %y %w %h"} out]} {
            set raw [string trim $out]
            set how "slop"
            bt_log "geometry: slop -> '$raw'"
        } else {
            bt_log "geometry: slop failed"
        }
    }

    if {$raw eq "" && $wantXrect && [bt_have xrectsel]} {
        set xrs [bt_tool_path xrectsel]
        if {$xrs ne "" &&
            ![catch {exec -ignorestderr $xrs -f "%x %y %w %h"} out2]} {
            set raw [string trim $out2]
            set how "xrectsel"
            bt_log "geometry: xrectsel -> '$raw'"
        } else {
            bt_log "geometry: xrectsel failed or unavailable"
        }
    }

    # Slow path: Tk frame + snapshot — only with no live geometry tool
    if {$raw eq "" && $force eq ""} {
        if {![bt_have slop] && ![bt_have xrectsel]} {
            set raw [string trim [region_frame_pick]]
            if {$raw ne ""} {
                set how "region-frame"
                bt_log "geometry: region-frame (fallback) -> '$raw'"
            } else {
                bt_log "geometry: region-frame cancelled or failed"
            }
        } else {
            bt_log "geometry: skip region-frame (slop/xrectsel preferred)"
        }
    }

    # Phase 1 region frame (Tk overlay). Empty → fall back to slop/xrectsel.
    if {$force eq ""} {
        set raw [string trim [region_frame_pick]]
        if {$raw ne ""} {
            set how "region-frame"
            bt_log "geometry: region-frame -> '$raw'"
        } else {
            bt_log "geometry: region-frame cancelled or empty; trying slop/xrectsel"
        }
    }

    if {$raw eq "" && $wantSlop && [bt_have slop]} {
        if {![catch {exec -ignorestderr slop -f "%x %y %w %h"} out]} {
            set raw [string trim $out]
            set how "slop"
            bt_log "geometry: slop -> '$raw'"
        } else {
            bt_log "geometry: slop failed"
        }
    } elseif {$wantSlop && ![bt_have slop]} {
        bt_log "geometry: skip slop (unavailable)"
    }

    if {$raw eq "" && $wantXrect && [bt_have xrectsel]} {
        set xrs [bt_tool_path xrectsel]
        if {$xrs eq ""} {
            bt_log "geometry: xrectsel path empty"
        } elseif {![catch {exec -ignorestderr $xrs -f "%x %y %w %h"} out2]} {
            set raw [string trim $out2]
            set how "xrectsel"
            bt_log "geometry: xrectsel -> '$raw'"
        } else {
            bt_log "geometry: xrectsel failed"
        }
    } elseif {$raw eq "" && $wantXrect && ![bt_have xrectsel]} {
        bt_log "geometry: skip xrectsel (unavailable)"
    }

    # Normal mode: if neither slop nor xrect forced-only path, still try xrect after slop
    if {$force eq "" && $raw eq "" && [bt_have xrectsel]} {
        set xrs [bt_tool_path xrectsel]
        if {$xrs ne "" &&
            ![catch {exec -ignorestderr $xrs -f "%x %y %w %h"} out2]} {
            set raw [string trim $out2]
            set how "xrectsel"
            bt_log "geometry: xrectsel -> '$raw'"
        }
    }

    if {$raw ne ""} {
        set g [parse_geom $raw]
        if {[llength $g] == 4} {
            lassign $g x y w h
            if {$w > 0 && $h > 0} {
                set haveGeom 1
                bt_log "Region geometry via $how: ${w}x${h}+${x}+${y}"
            }
        }
    }
    if {$haveGeom} {
        capture_delay_wait
    }

    if {$haveGeom} {
        # Region-frame path: crop the snapshot taken for the overlay (no second grab)
        if {!$ok && $how eq "region-frame" &&
            [info exists ::rf(shot)] && $::rf(shot) ne "" &&
            [file exists $::rf(shot)]} {
            if {[bt_have magick]} {
                if {![catch {
                    exec -ignorestderr magick $::rf(shot) \
                        -crop ${w}x${h}+${x}+${y} +repage $tmp
                } errRF] && [file exists $tmp] && [file size $tmp] >= 32} {
                    set ok 1
                    set how "region-frame+crop"
                    bt_log "grab: crop region-frame snapshot ${w}x${h}+${x}+${y}"
                } else {
                    bt_log "grab: region-frame magick crop failed"
                }
            }
            catch {file delete -force $::rf(shot)}
            set ::rf(shot) ""
        }

        if {!$ok && $wantScrotA && [bt_have scrot]} {
            if {![catch {
                exec -ignorestderr scrot -a ${x},${y},${w},${h} -o $tmp
            } errA] && [file exists $tmp] && [file size $tmp] >= 32} {
                set ok 1
                set how "$how+scrot -a"
            } else {
                bt_log "grab: scrot -a failed"
            }
        }
        if {!$ok && $wantImport && [bt_have import]} {
            if {![catch {
                exec -ignorestderr import -window root -crop ${w}x${h}+${x}+${y} $tmp
            } errI] && [file exists $tmp] && [file size $tmp] >= 32} {
                set ok 1
                set how "$how+import"
            } else {
                bt_log "grab: import crop failed"
            }
        }
        if {!$ok && $wantMagick && [bt_have magick]} {
            if {![catch {
                exec -ignorestderr magick x:root -crop ${w}x${h}+${x}+${y} +repage $tmp
            } errM] && [file exists $tmp] && [file size $tmp] >= 32} {
                set ok 1
                set how "$how+magick"
            } else {
                bt_log "grab: magick crop failed"
            }
        }
    }


    if {!$ok && $wantScrotS && [bt_have scrot]} {
        bt_log "select+grab: scrot -s"
        if {![catch {exec -ignorestderr scrot -s -o $tmp} errS] &&
            [file exists $tmp] && [file size $tmp] >= 32} {
            set ok 1
            set how "scrot -s"
        } else {
            bt_log "select+grab: scrot -s failed or cancelled"
        }
    }

    if {!$ok && $wantImportSel && [bt_have import]} {
        bt_log "select+grab: import"
        if {![catch {exec -ignorestderr import $tmp} err2] &&
            [file exists $tmp] && [file size $tmp] >= 32} {
            set ok 1
            set how "import"
        } else {
            bt_log "select+grab: import failed or cancelled"
        }
    }

    wm geometry . $oldgeom
    raise .
    update

    set elapsed [expr {[clock milliseconds] - $t0}]
    set result [expr {$ok ? "OK" : "FAIL"}]
    test_advance_region $elapsed $result

    if {!$ok || ![file exists $tmp]} {
        set msg "Region capture cancelled or failed."
        if {$force ne ""} {
            append msg "\n(TEST method was: $force)"
        }
        bt_log $msg
        tk_messageBox -icon error -title "Capture failed" -message $msg
        return
    }
    if {[file size $tmp] < 32} {
        set msg "Region file is empty."
        bt_log $msg
        tk_messageBox -icon error -title "Capture failed" -message $msg
        return
    }

    bt_log "Region via $how ($tmp)  ${elapsed}ms"
    load_image_file $tmp
    bt_busy_hide
}

proc text_ghost_string {} {
    set t [string trim $::text_entry_value]
    if {$t eq ""} {
        return "Text"
    }
    return $t
}

proc cancel_text_preview {} {
    set ::text_preview_suppressed 1
    set ::pending_text_x {}
    set ::pending_text_y {}
    clear_text_preview
    set_status "Text preview cancelled (Esc). Click canvas or type to resume."
}

proc clear_text_preview {} {
    if {[winfo exists .c]} {
        catch {.c delete textpreview}
    }
    set ::text_preview_id {}
}

proc show_text_preview {x y} {
    if {![winfo exists .c]} { return }
    if {$::tool ne "text" && $::shape_kind ne "text"} {
        clear_text_preview
        return
    }
    if {$::text_preview_suppressed} {
        return
    }

    set ::pending_text_x $x
    set ::pending_text_y $y

    set txt [text_ghost_string]
    if {[string trim $::text_entry_value] ne ""} {
        set txt "$txt  "
    } else {
        set txt "Text  "
    }

    set font [list $::text_font $::text_size]
    set existing [.c find withtag textpreview]

    if {[llength $existing] == 1} {
        set ::text_preview_id [lindex $existing 0]
        .c coords $::text_preview_id $x $y
        .c itemconfigure $::text_preview_id \
            -text $txt -font $font -fill #00e5ff -anchor nw
    } else {
        catch {.c delete textpreview}
        set ::text_preview_id [.c create text $x $y \
            -text $txt \
            -anchor nw \
            -fill #00e5ff \
            -font $font \
            -tags [list textpreview]]
    }
    catch {.c raise textpreview}
}

proc place_pending_text {} {
    catch {sanitize_text_size}
    catch {sanitize_color}
    if {$::shape_kind ne "text" && $::tool ne "text"} {
        set ::shape_kind text
        apply_shape_style
        if {[winfo exists .tools.shape]} {
            focus -force .tools.shape
            catch {.tools.shape selection range 0 end}
        }
        set_status "Switched Shape to text. Move over the image, then click to place."
        return
    }

    set txt [string trim $::text_entry_value]
    if {$txt eq ""} {
        set_status "Type something in the Text field first (or Place uses the ghost only after you type)."
        if {[winfo exists .style.textgrp.entry]} {
            focus -force .style.textgrp.entry
        }
        return
    }
    if {$::pending_text_x eq "" || $::pending_text_y eq ""} {
        set_status "Move the pointer over the image (ghost follows), then click to place."
        return
    }

    clear_text_preview
    set id [create_annotation_text $::pending_text_x $::pending_text_y $txt]
    if {$id ne ""} {
		push_undo $id
        set_status "Placed text (entry kept — Clear to empty it)."
        set ::text_preview_suppressed 0
    }
    # Keep ::text_entry_value so the same string can be stamped again
}

proc clear_text_entry {} {
    set ::text_entry_value ""
    clear_text_preview
    if {$::pending_text_x ne "" && ($::tool eq "text" || $::shape_kind eq "text")} {
        show_text_preview $::pending_text_x $::pending_text_y
    }
    if {[winfo exists .style.textgrp.entry]} {
        focus -force .style.textgrp.entry
    }
    set_status "Text field cleared."
}

proc set_highlight_name {name} {
    set ::highlight_name $name
    foreach {n col} $::highlight_palette {
        if {$n eq $name} {
            set ::highlight_color $col
            set_status "Highlight: $name"
            bt_log "highlight color -> $name $col"
            return
        }
    }
}
# Last-known-good snapshots (filled at startup and after each successful sanitize)
set ::ui_ok(color)           "#ff3333"
set ::ui_ok(thickness)       3
set ::ui_ok(text_size)       14
set ::ui_ok(blur_block)      12
set ::ui_ok(marker_next)     1
set ::ui_ok(capture_delay)   0
set ::ui_ok(spotlight_sigma) 8

proc ui_parse_color {s} {
    set s [string trim $s]
    if {$s eq ""} { return "" }
    # #rgb #rrggbb #rrggbbaa
    if {[regexp -nocase {^#([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$} $s]} {
        return $s
    }
    # named colors Tk knows (optional; ignore unknowns)
    if {![catch {winfo rgb . $s}]} {
        return $s
    }
    return ""
}

proc ui_parse_int {s min max} {
    set s [string trim $s]
    if {$s eq ""} { return "" }
    # Accept 010, +3, etc.; always decimal
    set n 0
    if {[scan $s "%d" n] != 1} { return "" }
    # Reject leftover junk after the number (e.g. 12x)
    if {![regexp {^[+-]?[0-9]+$} $s]} { return "" }
    if {$n < $min || $n > $max} { return "" }
    return $n
}
proc sanitize_text_entry {} {
    if {![info exists ::text_entry_value]} return
    set max 2000
    if {[info exists ::text_entry_max] &&
        [string is integer -strict $::text_entry_max] &&
        $::text_entry_max >= 32} {
        set max $::text_entry_max
    }
    set s $::text_entry_value
    if {[string length $s] <= $max} return
    set ::text_entry_value [string range $s 0 [expr {$max - 1}]]
    set_status "Text truncated to $max characters."
}

proc sanitize_color {} {
    set ok [ui_parse_color $::color]
    if {$ok ne ""} {
        set ::color $ok
        set ::ui_ok(color) $ok
        return
    }
    set ::color $::ui_ok(color)
    set_status "Color ignored (use #rgb / #rrggbb or a known name)."
}

proc sanitize_thickness {} {
    set lo 1
    set hi 40
    if {$::tool eq "arrow"} { set lo 3 }
    set ok [ui_parse_int $::thickness $lo $hi]
    if {$ok ne ""} {
        set ::thickness $ok
        set ::ui_ok(thickness) $ok
        catch {enforce_thickness_limits}
        return
    }
    set ::thickness $::ui_ok(thickness)
    catch {enforce_thickness_limits}
    set_status "Width ignored (need integer $lo–$hi)."
}

proc sanitize_text_size {} {
    set ok [ui_parse_int $::text_size 6 128]
    if {$ok ne ""} {
        set ::text_size $ok
        set ::ui_ok(text_size) $ok
    } else {
        set ::text_size $::ui_ok(text_size)
        set_status "Font size ignored (need integer 6–128)."
    }
    # Keep ghost in sync with a valid size
    if {($::tool eq "text" || $::shape_kind eq "text") &&
        $::pending_text_x ne "" && !$::text_preview_suppressed} {
        catch {show_text_preview $::pending_text_x $::pending_text_y}
    }
}

proc sanitize_blur_block {} {
    set ok [ui_parse_int $::blur_block 4 64]
    if {$ok ne ""} {
        set ::blur_block $ok
        set ::ui_ok(blur_block) $ok
        return
    }
    set ::blur_block $::ui_ok(blur_block)
    set_status "Blur ignored (need integer 4–64)."
}

proc sanitize_marker_next {} {
    set ok [ui_parse_int $::marker_next 1 9999]
    if {$ok ne ""} {
        set ::marker_next $ok
        set ::ui_ok(marker_next) $ok
        return
    }
    set ::marker_next $::ui_ok(marker_next)
    set_status "Marker # ignored (need integer 1–9999)."
}

proc sanitize_capture_delay {} {
    set ok [ui_parse_int $::capture_delay 0 30]
    if {$ok ne ""} {
        set ::capture_delay $ok
        set ::ui_ok(capture_delay) $ok
        return
    }
    if {![info exists ::ui_ok(capture_delay)]} {
        set ::ui_ok(capture_delay) 0
    }
    set ::capture_delay $::ui_ok(capture_delay)
    set_status "Delay ignored (need integer 0–30)."
}

proc ui_bind_sanitize {w cmd} {
    if {![winfo exists $w]} return
    bind $w <FocusOut> +$cmd
    bind $w <Return>   +$cmd
}

proc install_entry_guards {} {
    # Seed last-good from current globals
    foreach {k v} {
        color color thickness thickness text_size text_size
        blur_block blur_block marker_next marker_next
    } {
        if {[info exists ::$v]} {
            set ::ui_ok($k) [set ::$v]
        }
    }
    if {[info exists ::capture_delay]} {
        set ::ui_ok(capture_delay) $::capture_delay
    }

    # Leave / Return only — never KeyRelease (breaks multi-digit typing)
    ui_bind_sanitize .tools.color        sanitize_color
    ui_bind_sanitize .tools.thickness    sanitize_thickness
    ui_bind_sanitize .tools.blur         sanitize_blur_block
    ui_bind_sanitize .style.fontgrp.size     sanitize_text_size
    ui_bind_sanitize .style.markgrp.spin       sanitize_marker_next
    ui_bind_sanitize .toolbar.delay      sanitize_capture_delay
    ui_bind_sanitize .style.textgrp.entry    sanitize_text_entry

    # Spinbox arrow buttons produce a complete value; safe to sanitize then
    foreach {w cmd} {
        .style.fontgrp.size  sanitize_text_size
        .tools.thickness sanitize_thickness
        .tools.blur      sanitize_blur_block
        .style.markgrp.spin    sanitize_marker_next
        .toolbar.delay   sanitize_capture_delay
    } {
        if {[winfo exists $w]} {
            catch {$w configure -command $cmd}
        }
    }
}
proc app_quit {} {
    # Plain exit; no dirty prompt for now
    catch {bt_busy_hide}
    exit 0
}
# ------------------------------------------------------------
# User interface
# ------------------------------------------------------------
proc create_ui {} {
    wm title . "$::app(name) $::app(version)"
    wm minsize . 1024 280
    if {$::bt(autograb) ne ""} {
        wm withdraw .
    }
    wm geometry . 1024x280

    # ------------------------------------------------------------------
    # Row 1 — capture (grid; Quit in trailing column)
    # ------------------------------------------------------------------
    ttk::frame .toolbar
    pack .toolbar -side top -fill x -padx 4 -pady {2 2}

    ttk::button .toolbar.capfull -text "Screen" -command capture_fullscreen
    ttk::button .toolbar.capreg  -text "Region" -command capture_region
    ttk::label  .toolbar.dl -text "Delay:"
    ttk::spinbox .toolbar.delay -from 0 -to 30 -width 3 \
        -textvariable ::capture_delay
    ttk::button .toolbar.quit -text "Quit" -command app_quit

    grid .toolbar.capfull -row 0 -column 0 -padx {2 1} -pady 2 -sticky w
    grid .toolbar.capreg  -row 0 -column 1 -padx 1 -pady 2 -sticky w
    grid .toolbar.dl      -row 0 -column 2 -padx {6 1} -pady 2 -sticky w
    grid .toolbar.delay   -row 0 -column 3 -padx {1 2} -pady 2 -sticky w
    # columns 4–7 empty on this row — widths follow outbar; aligns Quit
    grid .toolbar.quit    -row 0 -column 8 -padx {558 2} -pady 2 -sticky w

    # ------------------------------------------------------------------
    # Row 2 — export / history (grid; Clear all under Quit)
    # ------------------------------------------------------------------
    ttk::frame .outbar
    pack .outbar -side top -fill x -padx 4 -pady {2 2}

    ttk::label .outbar.exl -text "Scale:"
    ttk::combobox .outbar.exportscale -width 18 -state readonly \
        -values [export_scale_labels]
    .outbar.exportscale set [export_scale_label_from_id $::export_scale]

    ttk::button .outbar.copy -text "Copy" -command copy_to_clipboard
    ttk::button .outbar.export -text "Save PNG" -command export_png
    ttk::label .outbar.owl -text "Open:"
    ttk::combobox .outbar.owapp -width 10 -state readonly \
        -textvariable ::open_with_app
    ttk::menubutton .outbar.open -text "Open…" -menu .outbar.open.m
    menu .outbar.open.m -tearoff 0

    ttk::button .outbar.undo -text "Undo" -command undo_last
    ttk::button .outbar.clearall -text "Clear all" -command clear_all_annotations

    grid .outbar.exl         -row 0 -column 0 -padx {2 1} -pady 2 -sticky w
    grid .outbar.exportscale -row 0 -column 1 -padx {1 4} -pady 2 -sticky w
    grid .outbar.copy        -row 0 -column 2 -padx 2 -pady 2 -sticky w
    grid .outbar.export      -row 0 -column 3 -padx 2 -pady 2 -sticky w
    grid .outbar.owl         -row 0 -column 4 -padx {4 1} -pady 2 -sticky w
    grid .outbar.owapp       -row 0 -column 5 -padx {1 2} -pady 2 -sticky w
    grid .outbar.open        -row 0 -column 6 -padx 2 -pady 2 -sticky w
    grid .outbar.undo        -row 0 -column 7 -padx 2 -pady 2 -sticky w
    grid .outbar.clearall    -row 0 -column 8 -padx {12 2} -pady 2 -sticky w

    # No columnconfigure -weight: chrome stays a static left block

    catch {rebuild_open_with_apps}
    catch {rebuild_open_with_menu}
    # ------------------------------------------------------------------
    # Row 2: shape, style, color, width, highlight, blur
    # ------------------------------------------------------------------
    ttk::frame .tools
    pack .tools -side top -fill x -padx 4 -pady {2 2}

    ttk::label .tools.sl -text "Shape:"
    ttk::combobox .tools.shape -width 8 -state readonly \
        -values {arrow rect oval text marker} \
        -textvariable ::shape_kind

    ttk::label .tools.yl -text "Style:"
    ttk::combobox .tools.style -width 9 -state readonly \
        -values {outline filled highlight blur spotlight} \
        -textvariable ::shape_style

    ttk::label .tools.cl -text "Color:"
    ttk::entry .tools.color -textvariable ::color -width 8

    ttk::label .tools.tl -text "Width:"
    ttk::spinbox .tools.thickness -from 1 -to 20 -width 3 \
        -textvariable ::thickness

    ttk::label .tools.hl -text "Hilight:"
    ttk::combobox .tools.hcolor -width 7 -state readonly \
        -values {yellow green pink} -textvariable ::highlight_name

    ttk::label .tools.bl -text "Blur:"
    ttk::spinbox .tools.blur -from 4 -to 48 -increment 2 -width 3 \
        -textvariable ::blur_block

    pack .tools.sl        -side left -padx {4 1}
    pack .tools.shape     -side left -padx {1 21}
    pack .tools.yl        -side left -padx {0 1}
    pack .tools.style     -side left -padx {1 21}
    pack .tools.cl        -side left -padx {0 1}
    pack .tools.color     -side left -padx {1 21}
    pack .tools.tl        -side left -padx {0 1}
    pack .tools.thickness -side left -padx {1 21}
    pack .tools.hl        -side left -padx {0 1}
    pack .tools.hcolor    -side left -padx {1 21}
    pack .tools.bl        -side left -padx {0 1}
    pack .tools.blur      -side left -padx {1 4}

    # ------------------------------------------------------------------
    # Row 3: text + markers
    # ------------------------------------------------------------------
    ttk::frame .style
    pack .style -side top -fill x -padx 4 -pady {2 2}

    # Group: font family + size (pt)
    ttk::labelframe .style.fontgrp -text "Font"
    ttk::combobox .style.fontgrp.face -width 24 -state readonly \
        -textvariable ::text_font
    catch {.style.fontgrp.face configure -values [merged_text_fonts]}
    ttk::spinbox .style.fontgrp.size -from 8 -to 72 -width 3 \
        -textvariable ::text_size
    ttk::label .style.fontgrp.unit -text "pt" -padding {4 5}
    pack .style.fontgrp.face .style.fontgrp.size .style.fontgrp.unit \
        -side left -padx 2 -pady 2

    # Group: text entry + clear
    ttk::labelframe .style.textgrp -text "Text"
    ttk::entry .style.textgrp.entry -textvariable ::text_entry_value -width 42
    ttk::button .style.textgrp.clear -text "×" -width 2 -command clear_text_entry
    pack .style.textgrp.clear -side right -padx 2 -pady 2
    pack .style.textgrp.entry -side left -padx 2 -pady 2

    # Group: marker + reset
    ttk::labelframe .style.markgrp -text "Marker #"
    ttk::spinbox .style.markgrp.spin -from 1 -to 999 -width 3 \
        -textvariable ::marker_next
    ttk::button .style.markgrp.reset -text "↺" -width 2 -command {
        set ::marker_next 1
        set ::ui_ok(marker_next) 1
        catch {sanitize_marker_next}
        set_status "Marker counter reset to 1."
    }
    pack .style.markgrp.spin .style.markgrp.reset -side left -padx 2 -pady 2

    # Fully justify the three groups across the row width
    grid .style.fontgrp .style.textgrp .style.markgrp -in .style \
        -row 0 -padx 3 -sticky ew
    grid columnconfigure .style 0 -weight 0
    grid columnconfigure .style 1 -weight 0
    grid columnconfigure .style 2 -weight 0

    # ------------------------------------------------------------------
    # Status + canvas
    # ------------------------------------------------------------------
    ttk::frame .status
    ttk::label .status.l -textvariable ::status_text -anchor w
    pack .status.l -side left -padx 6 -pady 2
    pack .status -side bottom -fill x

    ttk::frame .cframe
    pack .cframe -side top -fill both -expand 1

    if {[catch {
        tkp::canvas .c -background #2a2a2a -highlightthickness 0 \
            -width 640 -height 360 \
            -xscrollcommand [list .hx set] \
            -yscrollcommand [list .hy set]
    } err]} {
        puts stderr "tkp::canvas failed ($err); using Tk canvas"
        canvas .c -background #2a2a2a -highlightthickness 0 \
            -width 640 -height 360 \
            -xscrollcommand [list .hx set] \
            -yscrollcommand [list .hy set]
    }

    ttk::scrollbar .hx -orient horizontal -command [list .c xview]
    ttk::scrollbar .hy -orient vertical   -command [list .c yview]

    grid .c  -in .cframe -row 0 -column 0 -sticky nsew
    grid .hx -in .cframe -row 1 -column 0 -sticky ew
    grid .hy -in .cframe -row 0 -column 1 -sticky ns
    grid rowconfigure    .cframe 0 -weight 1
    grid columnconfigure .cframe 0 -weight 1

    # --- bindings (all in one place) ---
    bind .c <Configure> { catch {refresh_checker} }

    bind .tools.shape  <<ComboboxSelected>> { apply_shape_style }
    bind .tools.style  <<ComboboxSelected>> { apply_shape_style }
    bind .tools.hcolor <<ComboboxSelected>> {
        set_highlight_name $::highlight_name
    }
    bind .outbar.exportscale <<ComboboxSelected>> {
        set ::export_scale [export_scale_id_from_label [.outbar.exportscale get]]
        set_status "Export scale: [.outbar.exportscale get]"
    }

    bind .c <ButtonPress-1>   { start_draw %x %y }
    bind .c <B1-Motion>       { motion_draw %x %y %s }
    bind .c <Motion> {
        if {$::tool eq "text" || $::shape_kind eq "text"} {
            motion_draw %x %y %s
        }
    }
    bind .c <ButtonRelease-1> { end_draw %x %y %s }

    bind . <Key-a> { bt_tool_hotkey a }
    bind . <Key-r> { bt_tool_hotkey r }
    bind . <Key-o> { bt_tool_hotkey o }
    bind . <Key-t> { bt_tool_hotkey t }
    bind . <Key-m> { bt_tool_hotkey m }

    bind . <Control-z> undo_last
    bind . <Control-c> {
        set w [focus]
        if {$w ne ""} {
            set cls ""
            catch {set cls [winfo class $w]}
            if {$cls in {Entry TEntry Text}} {
                # let the entry keep Ctrl+C for text
                return
            }
        }
        if {[have_capture]} {
            copy_to_clipboard
        } else {
            set_status "Capture before copying."
        }
    }
    bind . <Control-s> {
        if {[have_capture]} {
            export_png
        } else {
            set_status "Capture the screen or a region before saving."
        }
    }
    bind . <Control-q> { app_quit }

    bind all <Escape> {
        set ::drawing 0
        catch {.c delete temp}
        set ::temp_item ""
        cancel_text_preview
    }
    bind .c <Escape> { cancel_text_preview }
    bind .style.textgrp.entry <Escape> {
        cancel_text_preview
        break
    }
    bind .style.textgrp.entry <KeyRelease> {
        set ::text_preview_suppressed 0
        if {($::tool eq "text" || $::shape_kind eq "text") &&
            $::pending_text_x ne ""} {
            show_text_preview $::pending_text_x $::pending_text_y
        }
    }
    bind .style.textgrp.entry <Return> { place_pending_text }

    catch {refresh_checker}
    catch {apply_shape_style}
    catch {update_export_state}
    catch {update_capture_sensitive_ui}
    catch {update_export_state}
    catch {update_open_with_state}
    catch {update_undo_state}

    wm geometry . 1024x280
    update idletasks

    install_entry_guards
}
proc effective_tool {} {
    switch -exact -- $::shape_kind {
        rect {
            switch -exact -- $::shape_style {
                outline   { return rect }
                filled    { return frect }
                highlight { return hrect }
                blur      { return brect }
                spotlight { return srect }
                default   { return rect }
            }
        }
        oval {
            switch -exact -- $::shape_style {
                outline   { return oval }
                filled    { return foval }
                highlight { return hoval }
                blur      { return boval }
                spotlight { return soval }
                default   { return oval }
            }
        }
        arrow  { return arrow }
        text   { return text }
        marker { return marker }
        default { return arrow }
    }
}

proc apply_shape_style {} {
    set ::tool [effective_tool]
    catch {enforce_thickness_limits}

    if {$::tool eq "text"} {
        set ::text_preview_suppressed 0
    } else {
        catch {clear_text_preview}
        # optional: leave suppressed alone, or force off ghost when leaving text
        set ::text_preview_suppressed 1
    }

    update_style_controls_state
    puts "Tool → $::tool  (shape=$::shape_kind style=$::shape_style)"
}

proc update_style_controls_state {} {
    set styleState disabled
    if {[have_capture] && $::shape_kind in {rect oval}} {
        set styleState normal
    }
    if {[winfo exists .tools.style]} {
        if {$styleState eq "normal"} {
            .tools.style state !disabled
        } else {
            .tools.style state disabled
        }
    }
}

proc set_tool {t} {
    switch -exact -- $t {
        arrow  { set ::shape_kind arrow }
        text   { set ::shape_kind text }
        marker { set ::shape_kind marker }
        rect - frect - hrect - brect - srect {
            set ::shape_kind rect
            switch -exact -- $t {
                frect { set ::shape_style filled }
                hrect { set ::shape_style highlight }
                brect { set ::shape_style blur }
                srect { set ::shape_style spotlight }
                default { set ::shape_style outline }
            }
        }
        oval - foval - hoval - boval - soval {
            set ::shape_kind oval
            switch -exact -- $t {
                foval { set ::shape_style filled }
                hoval { set ::shape_style highlight }
                boval { set ::shape_style blur }
                soval { set ::shape_style spotlight }
                default { set ::shape_style outline }
            }
        }
        default { set ::shape_kind arrow }
    }
    apply_shape_style
}

proc update_capture_sensitive_ui {} {
    set on [have_capture]
    set st [expr {$on ? "!disabled" : "disabled"}]

    foreach w {
        .outbar.export
        .outbar.exportscale
        .outbar.copy
        .tools.shape .tools.style
        .tools.color .tools.thickness .tools.hcolor .tools.blur
        .style.fontgrp.size .style.fontgrp.face
        .style.textgrp.entry .style.textgrp.clear
        .style.markgrp.spin .style.markgrp.reset
    } {
        if {[winfo exists $w]} {
            catch {$w state $st}
        }
    }

    catch {update_open_with_state}

    if {[winfo exists .outbar.copy]} {
        if {$on} {
            .outbar.copy state !disabled
        } else {
            .outbar.copy state disabled
        }
    }

    foreach w {.toolbar.capfull .toolbar.capreg .toolbar.delay} {
        if {[winfo exists $w]} {
            catch {$w state !disabled}
        }
    }
    update_style_controls_state
    update_undo_state
}

proc enforce_thickness_limits {} {
    if {$::tool eq "arrow"} {
        if {$::thickness < 3} {
            set ::thickness 3
        }
        catch { .tools.thickness configure -from 3 }
    } else {
        catch { .tools.thickness configure -from 1 }
    }
}

# ------------------------------------------------------------
# Test image
# ------------------------------------------------------------
proc load_photo_any {path} {
    bt_log "load_photo_any: $path"

    # 1) Native Tk photo (rare for PNG on some builds)
    if {![catch {set img [image create photo -file $path]}]} {
        if {[$img cget -width] > 0 && [$img cget -height] > 0} {
            bt_log "  native -file OK: [$img cget -width]x[$img cget -height]"
            return $img
        }
        catch {image delete $img}
    }

    set cfgdir [config_dir]
    file mkdir $cfgdir
    set ppm [file join $cfgdir load-tmp.ppm]

    set mw 0
    set mh 0
    if {[info exists ::capture_max_width] && $::capture_max_width > 0} {
        set mw $::capture_max_width
    }
    if {[info exists ::capture_max_height] && $::capture_max_height > 0} {
        set mh $::capture_max_height
    }

    # --- attempt A: full-res (or explicit max if both mw,mh > 0) ---
    set img [load_photo_via_ppm $path $ppm $mw $mh]
    if {$img ne ""} {
        return $img
    }

    # --- attempt B: fallback 1920x1080 if full-res failed and we were uncapped ---
    if {$mw == 0 && $mh == 0} {
        bt_log "  full-res load failed; retrying at 1920x1080"
        set_status "Full-res load failed; using 1920×1080 working size…"
        set img [load_photo_via_ppm $path $ppm 1920 1080]
        if {$img ne ""} {
            bt_log "  fallback OK: [$img cget -width]x[$img cget -height]"
            return $img
        }
    }

    bt_log "  load_photo_any: all methods failed"
    return ""
}
# mw/mh 0 = no -resize (full pixel size). Both >0 → magick "${mw}x${mh}>"
proc load_photo_via_ppm {path ppm mw mh} {
    catch {file delete -force $ppm}

    if {$mw > 0 && $mh > 0} {
        set geom "${mw}x${mh}>"
        set_status "Converting capture (max ${mw}x${mh})…"
        bt_busy_show "Converting capture (max ${mw}x${mh})…"
        bt_log "  magick resize $geom"
        set ok [expr {
            [catch {exec magick $path -resize $geom -depth 8 -define ppm:format=6 $ppm} err] == 0 ||
            [catch {exec magick $path -resize $geom -depth 8 $ppm} err2] == 0
        }]
    } else {
        set_status "Converting capture at full resolution…"
        bt_busy_show "Converting full-resolution image…"
        bt_log "  magick full-res → ppm"
        set ok [expr {
            [catch {exec magick $path -depth 8 -define ppm:format=6 $ppm} err] == 0 ||
            [catch {exec magick $path -depth 8 $ppm} err2] == 0
        }]
    }

    if {!$ok} {
        bt_log "  magick failed"
        bt_busy_hide
        return ""
    }
    if {![file exists $ppm] || [file size $ppm] < 32} {
        bt_log "  ppm missing after convert"
        bt_busy_hide
        return ""
    }
    bt_log "  converted ppm size=[file size $ppm]"

    bt_busy_show "Loading into editor…"
    set_status "Loading into editor…"
    set img [read_ppm_p6 $ppm]

    catch {file delete -force $ppm}
    if {$img ne ""} {
        bt_log "  read_ppm_p6 OK: [$img cget -width]x[$img cget -height]"
    }
    bt_busy_hide
    return $img
}
proc read_ppm_p6 {path} {
    set f [open $path rb]
    # Header: P6, then width height, then maxval, then one whitespace, then raw RGB
    set magic [gets $f]
    if {[string trim $magic] ne "P6"} {
        # may have comment lines after P6
        if {![string match "P6*" $magic]} {
            close $f
            puts "  not a P6 PPM (got: $magic)"
            return ""
        }
    }
    set w 0
    set h 0
    set maxv 0
    while {[gets $f line] >= 0} {
        set line [string trim $line]
        if {$line eq "" || [string match "\#*" $line]} continue
        if {$w == 0} {
            if {[scan $line "%d %d" w h] == 2} {
                continue
            }
            if {[scan $line "%d" w] == 1} {
                continue
            }
        } elseif {$h == 0} {
            if {[scan $line "%d" h] == 1} continue
        } elseif {$maxv == 0} {
            if {[scan $line "%d" maxv] == 1} break
        }
    }
    if {$w < 1 || $h < 1 || $maxv < 1} {
        close $f
        puts "  bad PPM header w=$w h=$h maxv=$maxv"
        return ""
    }
    # One whitespace already consumed by gets of maxv line; binary data follows
    set img [image create photo -width $w -height $h]
    set rown [expr {$w * 3}]
    for {set y 0} {$y < $h} {incr y} {
        set raw [read $f $rown]
        if {[string length $raw] < $rown} {
            close $f
            catch {image delete $img}
            puts "  short read at row $y"
            return ""
        }
        set row {}
        for {set x 0; set i 0} {$x < $w} {incr x; incr i 3} {
            binary scan $raw "@${i}cu cu cu" r g b
            lappend row [format "#%02x%02x%02x" $r $g $b]
        }
        $img put [list $row] -to 0 $y
        if {($y % 400) == 0} {
            update idletasks
        }
    }
    close $f
    return $img
}
proc load_image_file {path} {
    if {![file readable $path]} {
        set msg "Cannot read image:\n$path"
        puts $msg
        tk_messageBox -icon error -title "Load failed" -message $msg
	    set_status "Load failed."
        return
    }

    .c delete baseimage guide annotation text_preview
    set ::undo_stack {}
    set ::temp_item ""
    set ::pending_text_x {}
    set ::pending_text_y {}

    set img [load_photo_any $path]
    if {$img eq ""} {
        set msg "Tk could not load image:\n$path"
        puts $msg
        tk_messageBox -icon error -title "Load failed" -message $msg
        set_status "Load failed."
        return
    }

    set ::img_width  [$img cget -width]
    set ::img_height [$img cget -height]

    .c create image 0 0 -image $img -anchor nw -tags baseimage
    .c configure -scrollregion [list 0 0 $::img_width $::img_height]
    puts "Loaded image $path (${::img_width}x${::img_height})"

    set ::last_capture_path $path
    catch {update_open_with_state}
    catch {update_export_state}
    catch {update_capture_sensitive_ui}

    fit_window_to_image
    set_status "Loaded ${::img_width}x${::img_height}. Hold Shift for constrained shapes."
    refresh_checker
}
proc fit_window_to_image {} {
    if {![info exists ::img_width] || $::img_width < 1} return
    if {![winfo exists .c]} return

    set W $::img_width
    set H $::img_height

    update idletasks

    set chrome 0
    foreach w {.toolbar .tools .style .status} {
        if {[winfo exists $w]} {
            incr chrome [winfo reqheight $w]
            # pady 2 on each pack ≈ 4 vertical padding
            incr chrome 4
        }
    }
    if {$chrome < 40} { set chrome 100 }

    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    set maxw [expr {int($sw * 0.80)}]
    set maxh [expr {int($sh * 0.80)}]
    if {$maxw > $sw - 16} { set maxw [expr {$sw - 16}] }
    if {$maxh > $sh - 48} { set maxh [expr {$sh - 48}] }

    set need_x [expr {$W > $maxw}]
    set need_y [expr {$H + $chrome > $maxh}]

    if {[winfo exists .hx]} {
        if {$need_x} {
            grid .hx -in .cframe -row 1 -column 0 -sticky ew
        } else {
            grid remove .hx
        }
    }
    if {[winfo exists .hy]} {
        if {$need_y} {
            grid .hy -in .cframe -row 0 -column 1 -sticky ns
        } else {
            grid remove .hy
        }
    }
    update idletasks

    set sbw 0
    set sbh 0
    if {$need_y && [winfo exists .hy] && [winfo ismapped .hy]} {
        set sbw [winfo reqwidth .hy]
    }
    if {$need_x && [winfo exists .hx] && [winfo ismapped .hx]} {
        set sbh [winfo reqheight .hx]
    }

    set cw $W
    set ch $H
    if {$cw + $sbw > $maxw} { set cw [expr {$maxw - $sbw}] }
    if {$ch + $chrome + $sbh > $maxh} {
        set ch [expr {$maxh - $chrome - $sbh}]
    }
    if {$cw < 32} { set cw 32 }
    if {$ch < 32} { set ch 32 }

    .c configure -width $cw -height $ch -highlightthickness 0 -borderwidth 0
    .c configure -scrollregion [list 0 0 $W $H]
    .c xview moveto 0
    .c yview moveto 0

    set gw [expr {$cw + $sbw}]
    set gh [expr {$ch + $chrome + $sbh}]
    wm geometry . ${gw}x${gh}
    update idletasks
}
proc load_test_image {} {
    set w $::img_width
    set h $::img_height

    set img [image create photo -width $w -height $h]
    $img put #1e1e2e -to 0 0 $w $h

    .c create image 0 0 -image $img -anchor nw -tags baseimage
    .c create text 30 30 \
        -text "Burnt Tickle test canvas (${w}x${h}) – draw then Export PNG" \
        -fill white -anchor nw -font {Sans 14} -tags guide

    .c configure -scrollregion [list 0 0 $w $h]
    puts "Loaded image $path (${::img_width}x${::img_height})"
}
proc set_status {msg} {
    set ::status_text $msg
    catch {update idletasks}
}

# ------------------------------------------------------------
# Drawing
# ------------------------------------------------------------
proc stroke_opts {} {
    return [list -stroke $::color -strokewidth $::thickness]
}

proc draw_arrowhead_item {x2 y2 x1 y1} {
    set dx [expr {$x2 - $x1}]
    set dy [expr {$y2 - $y1}]
    set len [expr {hypot($dx, $dy)}]
    if {$len < 1.0} { return "" }

    set ux [expr {$dx / $len}]
    set uy [expr {$dy / $len}]

    # Head size ≈ 3× line thickness
    set size [expr {max(8.0, $::thickness * 3.0)}]

    set bx [expr {$x2 - $ux * $size}]
    set by [expr {$y2 - $uy * $size}]

    set px [expr {-$uy}]
    set py [expr {$ux}]
    set half [expr {$size * 0.45}]

    set x3 [expr {$bx + $px * $half}]
    set y3 [expr {$by + $py * $half}]
    set x4 [expr {$bx - $px * $half}]
    set y4 [expr {$by - $py * $half}]

    set path "M $x2 $y2 L $x3 $y3 L $x4 $y4 Z"
    return [.c create path $path \
        -fill $::color -stroke $::color -strokewidth 1 \
        -tags temp]
}

proc start_draw {x y} {
    catch {sanitize_thickness}
    catch {sanitize_color}
    set cx [canvas_x $x]
    set cy [canvas_y $y]
    if {$::tool eq "marker"} {
        place_numbered_marker [canvas_x $x] [canvas_y $y]
        return
    }
    if {$::tool eq "text" || $::shape_kind eq "text"} {
        catch {sanitize_text_size}
        catch {sanitize_color}
        set ::text_preview_suppressed 0
        show_text_preview $cx $cy
        if {[string trim $::text_entry_value] ne ""} {
            place_pending_text
        } else {
            set_status "Ghost follows the pointer. Type text, then click to place."
        }
        return
    }
    set ::drawing 1
    set ::start_x [canvas_x $x]
    set ::start_y [canvas_y $y]
    set ::temp_item ""
}

proc ellipse_path {x1 y1 x2 y2} {
    set cx [expr {($x1 + $x2) / 2.0}]
    set cy [expr {($y1 + $y2) / 2.0}]
    set rx [expr {abs($x2 - $x1) / 2.0}]
    set ry [expr {abs($y2 - $y1) / 2.0}]
    if {$rx < 0.5} { set rx 0.5 }
    if {$ry < 0.5} { set ry 0.5 }
    return [list M $cx [expr {$cy - $ry}] \
                 A $rx $ry 0 1 1 $cx [expr {$cy + $ry}] \
                 A $rx $ry 0 1 1 $cx [expr {$cy - $ry}] Z]
}

proc motion_draw {x y {state 0}} {
    set cx [canvas_x $x]
    set cy [canvas_y $y]

    # Text ghost follows the pointer even when not "drawing"
    if {$::tool eq "text" || $::shape_kind eq "text"} {
        show_text_preview $cx $cy
        return
    }

    if {!$::drawing} return

    # Bit 0x0001 is Shift on X11 for Tk event state
    set shift [expr {($state & 0x0001) != 0}]
    if {$shift} {
        switch -- $::tool {
            rect - frect - hrect - brect - oval - foval - hoval - boval {
                lassign [constrain_point $::start_x $::start_y $cx $cy square] cx cy
            }
            arrow {
                lassign [constrain_point $::start_x $::start_y $cx $cy ortho] cx cy
            }
        }
    }

    if {$::temp_item ne ""} {
        .c delete temp
        set ::temp_item ""
    }

    switch -- $::tool {
        arrow {
            set dx [expr {$cx - $::start_x}]
            set dy [expr {$cy - $::start_y}]
            set len [expr {hypot($dx, $dy)}]
            if {$len > 1.0} {
                set ux [expr {$dx / $len}]
                set uy [expr {$dy / $len}]
                set size [expr {max(8.0, $::thickness * 3.0)}]
                set bx [expr {$cx - $ux * $size}]
                set by [expr {$cy - $uy * $size}]
                set coords [list $::start_x $::start_y $bx $by]
            } else {
                set coords [list $::start_x $::start_y $cx $cy]
            }
            set ::temp_item [.c create polyline $coords \
                {*}[stroke_opts] -tags temp]
            set arrowid [draw_arrowhead_item $cx $cy $::start_x $::start_y]
            if {$arrowid ne ""} {
                .c addtag temp withtag $arrowid
            }
        }
        rect {
            set ::temp_item [.c create prect \
                $::start_x $::start_y $cx $cy \
                {*}[stroke_opts] -tags temp]
        }
        frect {
            set ::temp_item [.c create prect \
                $::start_x $::start_y $cx $cy \
                -fill $::color -stroke $::color -strokewidth 1 -tags temp]
        }
        hrect {
            set ::temp_item [.c create prect \
                $::start_x $::start_y $cx $cy \
                -fill $::highlight_color \
                -fillopacity $::highlight_opacity \
                -stroke "" -tags temp]
        }
        brect {
            set ::temp_item [.c create prect \
                $::start_x $::start_y $cx $cy \
                -stroke #88ccff -strokewidth 1 \
                -fill "" -tags temp]
        }
        srect {
            set ::temp_item [.c create prect \
                $::start_x $::start_y $cx $cy \
                -stroke #ffcc66 -strokewidth 1 -fill "" -tags temp]
        }
        oval {
            set ::temp_item [.c create path [ellipse_path $::start_x $::start_y $cx $cy] \
                {*}[stroke_opts] -fill "" -tags temp]
        }
        foval {
            set ::temp_item [.c create path [ellipse_path $::start_x $::start_y $cx $cy] \
                -fill $::color -stroke $::color -strokewidth 1 -tags temp]
        }
        hoval {
            set ::temp_item [.c create path [ellipse_path $::start_x $::start_y $cx $cy] \
                -fill $::highlight_color \
                -fillopacity $::highlight_opacity \
                -stroke "" -tags temp]
        }
        boval {
            set ::temp_item [.c create path \
                [ellipse_path $::start_x $::start_y $cx $cy] \
                -stroke #88ccff -strokewidth 1 -fill "" -tags temp]
        }
        soval {
            set ::temp_item [.c create path \
                [ellipse_path $::start_x $::start_y $cx $cy] \
                -stroke #ffcc66 -strokewidth 1 -fill "" -tags temp]
        }
        default {}
    }
}

proc end_draw {x y {state 0}} {
    if {!$::drawing} return
    set ::drawing 0

    if {$::tool in {brect boval srect soval}} {
        set cx [canvas_x $x]
        set cy [canvas_y $y]
        set shift [expr {($state & 0x0001) != 0}]
        if {$shift} {
            lassign [constrain_point $::start_x $::start_y $cx $cy square] cx cy
        }
        .c delete temp
        set ::temp_item ""
        switch -- $::tool {
            brect { apply_blur_rect $::start_x $::start_y $cx $cy }
            boval { apply_blur_oval $::start_x $::start_y $cx $cy }
            srect { apply_spotlight_rect $::start_x $::start_y $cx $cy }
            soval { apply_spotlight_oval $::start_x $::start_y $cx $cy }
        }
        return
    }

    # Promote every temporary item to a permanent annotation
    set ids [.c find withtag temp]
    if {[llength $ids] > 0} {
        foreach id $ids {
            .c itemconfigure $id -tags annotation
        }
        # One undo step for the whole stroke (line + arrowhead, etc.)
		push_undo $ids
        set ::temp_item ""
    }
}

proc constrain_point {x0 y0 x1 y1 mode} {
    # mode: square | ortho
    # square: equal |dx|,|dy| (rects/ovals)
    # ortho: snap to horizontal, vertical, or 45-degree (arrows)
    set dx [expr {$x1 - $x0}]
    set dy [expr {$y1 - $y0}]

    if {$mode eq "square"} {
        set adx [expr {abs($dx)}]
        set ady [expr {abs($dy)}]
        set s [expr {max($adx, $ady)}]
        set sx [expr {$dx < 0 ? -1 : 1}]
        set sy [expr {$dy < 0 ? -1 : 1}]
        if {$adx == 0 && $ady == 0} {
            return [list $x1 $y1]
        }
        return [list [expr {$x0 + $s * $sx}] [expr {$y0 + $s * $sy}]]
    }

    if {$mode eq "ortho"} {
        set adx [expr {abs($dx)}]
        set ady [expr {abs($dy)}]
        if {$adx == 0 && $ady == 0} {
            return [list $x1 $y1]
        }
        # Near 45° if the smaller component is at least ~half the larger
        if {$adx > 0 && $ady > 0 && $adx * 2 >= $ady && $ady * 2 >= $adx} {
            set s [expr {min($adx, $ady)}]
            set sx [expr {$dx < 0 ? -1 : 1}]
            set sy [expr {$dy < 0 ? -1 : 1}]
            return [list [expr {$x0 + $s * $sx}] [expr {$y0 + $s * $sy}]]
        }
        if {$adx >= $ady} {
            return [list $x1 $y0]
        }
        return [list $x0 $y1]
    }

    return [list $x1 $y1]
}

proc shift_down {} {
    return [expr {
        [info exists ::tk::Priv(shiftdown)] ? 0 :
        ([lsearch -exact [list {*}[bind .c]] Shift] >= 0 ? 0 : 0)
    }]
}

proc create_annotation_text {x y txt} {
    set fnt [list $::text_font $::text_size]

    # Nominal width of the real string
    set tw [font measure $fnt $txt]
    set th [font metrics $fnt -linespace]

    # Extra room for italic / display overhang (right side)
    set pad [expr {max(4, int($::text_size * 0.45))}]

    set id [.c create text $x $y \
        -text $txt \
        -fill $::color \
        -anchor nw \
        -font $fnt \
        -tags annotation]

    # If the item bbox is tighter than measure+pad, widen by
    # appending thin spaces until bbox is wide enough (no visible change for most fonts)
    set need [expr {$tw + $pad}]
    set padded $txt
    set guard 0
    while {$guard < 12} {
        set bb [.c bbox $id]
        if {$bb eq ""} { break }
        set got [expr {[lindex $bb 2] - [lindex $bb 0]}]
        if {$got >= $need} { break }
        append padded " "
        .c itemconfigure $id -text $padded
        incr guard
    }
    # Store the logical text (without padding spaces) if you need it later
    .c addtag textannot withtag $id
    return $id
}

proc push_undo {entry} {
    lappend ::undo_stack $entry
    update_undo_state
}

proc undo_last {} {
    if {[llength $::undo_stack] == 0} return
    set top [lindex $::undo_stack end]
    set ::undo_stack [lrange $::undo_stack 0 end-1]

    if {[llength $top] >= 1 && [lindex $top 0] eq "blur_patch"} {
        lassign $top _ x1 y1 patch
        set base [get_base_photo]
        if {$base ne "" && $patch ne ""} {
            $base copy $patch -to $x1 $y1
        }
        catch {image delete $patch}
        set_status "Undo blur."
        bt_log "undo blur_patch at $x1,$y1"
        update_undo_state
        return
    }

    if {[llength $top] == 1 || [string is integer -strict $top]} {
        foreach id $top {
            catch {.c delete $id}
        }
    } else {
        foreach id $top {
            catch {.c delete $id}
        }
    }
    set_status "Undo."
    update_undo_state
}
proc clear_all_annotations {} {
    if {![winfo exists .c]} return

    set hasUndo [expr {[llength $::undo_stack] > 0}]
    set hasItems 0
    if {[.c find withtag annotation] ne "" ||
        [.c find withtag marker] ne ""} {
        set hasItems 1
    }
    if {!$hasUndo && !$hasItems} {
        set_status "Nothing to clear."
        return
    }

    set ans [tk_messageBox -icon question -type yesno -title "Clear all" \
        -message "Remove all annotations on this image?"]
    if {$ans ne "yes"} return

    catch {.c delete annotation}
    catch {.c delete marker}
    catch {.c delete textannot}
    catch {.c delete textpreview}
    catch {.c delete temp}

    foreach entry $::undo_stack {
        if {[llength $entry] >= 1 && [lindex $entry 0] eq "blur_patch"} {
            catch {image delete [lindex $entry 3]}
        }
    }
    set ::undo_stack {}
    set ::temp_item ""
    set ::drawing 0
    catch {update_undo_state}
    set_status "All annotations cleared."
}
proc marker_font {} {
    return [list $::text_font $::text_size]
}
proc circle_coords {cx cy rad {n 0}} {
    if {$rad < 1.0} { set rad 1.0 }
    if {$n <= 0} {
        # ~8–10 samples per radius unit; higher cap for large markers / thick rings
        set n [expr {max(96, int(ceil($rad * 10.0)))}]
        if {$n > 256} { set n 256 }
    }
    set pts {}
    for {set i 0} {$i <= $n} {incr i} {
        set a [expr {6.28318530718 * double($i) / double($n)}]
        lappend pts \
            [expr {$cx + $rad * cos($a)}] \
            [expr {$cy + $rad * sin($a)}]
    }
    return $pts
}
proc marker_fill_luminance {fill} {
    set fill [string trim $fill]
    if {![regexp -nocase {^#([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})$} $fill -> rh gh bh]} {
        return 128.0
    }
    set r 0
    set g 0
    set b 0
    scan $rh %x r
    scan $gh %x g
    scan $bh %x b
    return [expr {0.299 * $r + 0.587 * $g + 0.114 * $b}]
}

proc marker_label_color {fill} {
    if {[marker_fill_luminance $fill] > 150} {
        return "#000000"
    }
    return "#ffffff"
}

proc marker_ring_color {fill} {
    if {[info exists ::marker_border_color] && $::marker_border_color ne ""} {
        return $::marker_border_color
    }
    # Ring opposite the label for clear edge
    if {[marker_label_color $fill] eq "#000000"} {
        return "#ffffff"
    }
    return "#000000"
}
proc place_numbered_marker {x y} {
    catch {sanitize_thickness}
    catch {sanitize_marker_next}
    catch {sanitize_text_size}
    catch {sanitize_color}
    set n $::marker_next
    set label [format "%d" $n]
    set fnt [marker_font]

    set tw [font measure $fnt $label]
    set th [font metrics $fnt -linespace]
    set rad [expr {
        max(14.0, 0.5 * hypot($tw, $th) * 1.35 + max(2.0, $::thickness) + 3.0)
    }]

    set fill $::color
    set ringCol $fill
    set ringW 1
    if {[info exists ::marker_border] && $::marker_border} {
        set ringCol [marker_ring_color $fill]
        set ringW $::marker_border_width
        if {$ringW < 1} { set ringW 2 }
        # Room for the stroke so digits stay inside
        set rad [expr {$rad + $ringW}]
    }

    set circ [.c create polyline [circle_coords $x $y $rad] \
        -fill $fill \
        -stroke $ringCol \
        -strokewidth $ringW \
        -tags [list annotation marker]]

    set labCol [marker_label_color $fill]
    set tid [.c create text $x $y \
        -text $label \
        -fill $labCol \
        -anchor center \
        -font $fnt \
        -tags [list annotation marker]]
    .c raise $tid

    set bb [.c bbox $tid]
    if {$bb ne ""} {
        set halfw [expr {([lindex $bb 2] - [lindex $bb 0]) / 2.0 + 4.0 + $ringW}]
        set halfh [expr {([lindex $bb 3] - [lindex $bb 1]) / 2.0 + 4.0 + $ringW}]
        set need [expr {max($halfw, $halfh, $rad)}]
        if {$need > $rad + 0.5} {
            set rad $need
            .c delete $circ
            set circ [.c create polyline [circle_coords $x $y $rad] \
                -fill $fill \
                -stroke $ringCol \
                -strokewidth $ringW \
                -tags [list annotation marker]]
            .c raise $tid
        }
    }

	push_undo [list $circ $tid]
    incr ::marker_next
    set_status "Placed marker $label. Next: $::marker_next"
    return [list $circ $tid]
}

# ------------------------------------------------------------
# PNG Export with annotation rendering
# ------------------------------------------------------------
proc export_scale_geom {preset} {
    switch -exact -- $preset {
        none - ""   { return "" }
        max-2048    { return "2048x2048>" }
        1080p       { return "1920x1080>" }
        720p        { return "1280x720>" }
        x-post      { return "1600x900>" }
        ig-square   { return "1080x1080>" }
        ig-portrait { return "1080x1350>" }
        linkedin    { return "1200x628>" }
        default     { return "" }
    }
}
proc export_scale_choices {} {
    # label -> id  (order = combobox order, roughly large → smaller box)
    return {
        "Full size (no scale)"     none
        "Max edge 2048px"          max-2048
        "1920×1080 (desktop / Discord)" 1080p
        "1600×900 (X post)"        x-post
        "1280×720"                 720p
        "1080×1350 (IG 4:5)"       ig-portrait
        "1080×1080 (IG square)"    ig-square
        "1200×628 (LinkedIn card)" linkedin
    }
}

proc export_scale_labels {} {
    set labs {}
    foreach {lab id} [export_scale_choices] { lappend labs $lab }
    return $labs
}

proc export_scale_id_from_label {lab} {
    foreach {l id} [export_scale_choices] {
        if {$l eq $lab} { return $id }
    }
    return none
}

proc export_scale_label_from_id {id} {
    foreach {l i} [export_scale_choices] {
        if {$i eq $id} { return $l }
    }
    return "Full size (no scale)"
}
proc export_apply_scale {path} {
    set geom [export_scale_geom $::export_scale]
    if {$geom eq ""} { return 1 }
    if {![bt_have magick] && [auto_execok magick] eq ""} {
        bt_log "export scale skipped: no magick"
        return 0
    }
    set tmp ${path}.scale.png
    if {[catch {
        exec magick $path -resize $geom $tmp
        file rename -force $tmp $path
    } err]} {
        catch {file delete -force $tmp}
        bt_log "export scale failed: $err"
        return 0
    }
    bt_log "export scaled to $geom → $path"
    return 1
}
proc export_png_fallback {filename} {
    puts "=== export_png_fallback called ==="
    set w $::img_width
    set h $::img_height
    puts "Creating photo ${w}x${h}"

    set out [image create photo -width $w -height $h]

    # Base image
    set base [lindex [.c find withtag baseimage] 0]
    if {$base ne ""} {
        set baseimg [.c itemcget $base -image]
        $out copy $baseimg
        puts "Base image copied"
    } else {
        $out put #1e1e2e -to 0 0 $w $h
    }

    # Render annotations
    set count 0
    foreach id [.c find withtag annotation] {
        set type [.c type $id]
        switch -- $type {
            line {
                set coords [.c coords $id]
                set fill   [.c itemcget $id -fill]
                set width  [.c itemcget $id -width]
                set arrow  [.c itemcget $id -arrow]

                draw_line_on_photo $out $coords $fill $width

                if {$arrow eq "last" || $arrow eq "both"} {
                    set n [llength $coords]
                    set x1 [lindex $coords end-3]
                    set y1 [lindex $coords end-2]
                    set x2 [lindex $coords end-1]
                    set y2 [lindex $coords end]
                    draw_arrowhead $out $x1 $y1 $x2 $y2 $fill $width
                }
                incr count
            }
            rectangle {
                set coords [.c coords $id]
                set outline [.c itemcget $id -outline]
                set width   [.c itemcget $id -width]
                draw_rect_on_photo $out $coords $outline $width
                incr count
            }
            text {
                puts "Skipping text item (not yet rendered to PNG)"
            }
            default {
                puts "Unhandled type: $type"
            }
        }
    }
    puts "Rendered $count annotation items"

    if {[catch {
        $out write $filename -format png
        puts "SUCCESS: wrote $filename"
        if {![export_apply_scale $filename]} {
            puts "export scale failed; full size kept"
        }
        mark_export_done $filename
        tk_messageBox -icon info -title "Exported" \
            -message "Saved to:\n$filename"
    } err]} {
        puts "ERROR: $err"
        tk_messageBox -icon error -title "Export failed" -message $err
    }

    image delete $out
}
proc export_png {{filename ""} {mode ""}} {
    clear_text_preview
    set silent [expr {$mode eq "-silent"}]
    bt_log "=== export_png called === (silent=$silent)"

    if {![have_capture]} {
        set_status "Capture the screen or a region before saving."
        return 0
    }
    if {$filename eq ""} {
        set initdir ""
        if {[info exists ::export_dir] && $::export_dir ne ""} {
            set initdir $::export_dir
        }
        if {$initdir eq "" || ![file isdirectory $initdir]} {
            set initdir [config_dir]
        }
        set filename [tk_getSaveFile \
            -defaultextension .png \
            -filetypes {{"PNG files" .png} {"All files" *}} \
            -initialdir $initdir \
            -title "Export PNG - Burnt Tickle"]
        puts "User chose: '$filename'"
        if {$filename eq ""} {
            puts "User cancelled the save dialog."
            return
        }
    }
    if {![string match -nocase *.png $filename]} {
        append filename ".png"
    }

    if {![info exists ::img_width] || $::img_width < 1 || ![have_capture]} {
        set msg "Nothing to export. Capture the screen or a region first."
        puts $msg
        tk_messageBox -icon info -title "Export" -message $msg
        return
    }

    set w $::img_width
    set h $::img_height
    puts "Export target size: ${w}x${h}"

    # Full-display images: write base photo only when there are no canvas
    # annotations (otherwise this path would drop arrows/text/shapes).
    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    set has_ann [expr {[llength [.c find withtag annotation]] > 0}]
    if {!$has_ann && ($w >= $sw - 16 || $h >= $sh - 48)} {
        if {[export_png_write_base $filename]} {
            bt_log "SUCCESS (base photo ${w}x${h}): wrote $filename"
            if {!$silent} {
                if {![export_apply_scale $filename]} {
                    set_status "Saved (scale failed; full size kept): $filename"
                } else {
                    set_status "Saved $filename"
                }
                mark_export_done $filename
                tk_messageBox -icon info -title "Exported" \
                    -message "Saved to:\n$filename"
            }
            return 1
        }
        bt_log "base photo write failed; trying window grab anyway"
    } elseif {$has_ann && ($w >= $sw - 16 || $h >= $sh - 48)} {
        bt_log "annotations present — window grab (may crop on full-display images)"
    }

    clear_text_preview
    .c xview moveto 0
    .c yview moveto 0

    set old_cw [.c cget -width]
    set old_ch [.c cget -height]
    set oldgeom [wm geometry .]

    grid remove .hx
    grid remove .hy
    .c configure -width $w -height $h

    set tbh 0
    foreach fr {.toolbar .outbar .tools .style .status} {
        if {[winfo exists $fr]} {
            incr tbh [winfo reqheight $fr]
        }
    }
    if {$tbh < 40} { set tbh 80 }

    set sw [winfo screenwidth .]
    set sh [winfo screenheight .]
    set gw [expr {min($w + 16, $sw - 10)}]
    set gh [expr {min($h + $tbh + 16, $sh - 10)}]
    wm geometry . ${gw}x${gh}
    raise .
    focus -force .
    update idletasks
    update

    set ch [winfo height .c]
    set cw [winfo width .c]
    if {$ch < $h || $cw < $w} {
        set extra_h [expr {$h - $ch + 8}]
        set extra_w [expr {$w - $cw + 8}]
        if {$extra_h < 0} { set extra_h 0 }
        if {$extra_w < 0} { set extra_w 0 }
        set gh [expr {min($gh + $extra_h, $sh - 10)}]
        set gw [expr {min($gw + $extra_w, $sw - 10)}]
        wm geometry . ${gw}x${gh}
        update idletasks
        update
        set ch [winfo height .c]
        set cw [winfo width .c]
        bt_log "export canvas after adjust: ${cw}x${ch} (target ${w}x${h})"
    }

    after 50 {set ::_bt_grab_ready 1}
    vwait ::_bt_grab_ready

    set cfgdir [config_dir]
    file mkdir $cfgdir
    set tmp [file join $cfgdir export-grab.png]
    set tmpxwd [file join $cfgdir export-grab.xwd]
    catch {file delete -force $tmp}
    catch {file delete -force $tmpxwd}

    set winId [winfo id .c]
    set rx [winfo rootx .c]
    set ry [winfo rooty .c]
    set grabbed 0
    set how ""

    # --- 1) ImageMagick import (only if X11 delegate exists) ---
    if {!$grabbed && [bt_have import]} {
        if {[catch {
            exec -ignorestderr import -window $winId $tmp 2>/dev/null
        } err1] == 0 && [file exists $tmp] && [file size $tmp] >= 32} {
            if {[catch {
                exec -ignorestderr magick $tmp -crop ${w}x${h}+0+0 +repage $filename 2>/dev/null
            }] == 0 && [file exists $filename] && [file size $filename] >= 32} {
                set grabbed 1
                set how "import+magick crop"
            } else {
                puts "import: window grab OK but crop failed"
            }
        } else {
            # Do not print $err1 — ImageMagick often dumps full --help text here
            puts "import -window skipped/failed (often no X11 delegate)"
        }
    }

    # --- 2) xwd of canvas + magick (no ImageMagick X11 delegate required) ---
    if {!$grabbed && [bt_have xwd] && [bt_have magick]} {
        if {[catch {
            exec -ignorestderr xwd -id $winId -out $tmpxwd 2>/dev/null
            exec -ignorestderr magick $tmpxwd -crop ${w}x${h}+0+0 +repage $filename 2>/dev/null
        } errX] == 0 && [file exists $filename] && [file size $filename] >= 32} {
            set grabbed 1
            set how "xwd+magick"
        } else {
            puts "xwd/magick failed (no XWD decoder or grab error)"
        }
    }
    # --- 3) scrot full screen + crop by canvas rootx/rooty ---
    if {!$grabbed && [bt_have scrot] && [bt_have magick]} {
        if {[catch {
            exec -ignorestderr scrot -o $tmp
            exec -ignorestderr magick $tmp -crop ${w}x${h}+${rx}+${ry} +repage $filename
        } errS] == 0 && [file exists $filename] && [file size $filename] >= 32} {
            set grabbed 1
            set how "scrot+magick crop ${w}x${h}+${rx}+${ry}"
        } else {
            puts "scrot/magick crop failed: $errS"
        }
    }

    catch {file delete -force $tmp}
    catch {file delete -force $tmpxwd}

    # Restore UI
    .c configure -width $old_cw -height $old_ch
    grid .hx -in .cframe -row 1 -column 0 -sticky ew
    grid .hy -in .cframe -row 0 -column 1 -sticky ns
    wm geometry . $oldgeom
    update idletasks

    if {$grabbed} {
        bt_log "SUCCESS ($how): wrote $filename"
        if {!$silent} {
            if {![export_apply_scale $filename]} {
                set_status "Saved (scale failed; full size kept): $filename"
            } else {
                set_status "Saved $filename"
            }
            mark_export_done $filename
            tk_messageBox -icon info -title "Exported" \
                -message "Saved to:\n$filename"
        }
        return 1
    }

    bt_log "Falling back to pure-Tk export (tkpath types incomplete)..."
    set ok [export_png_fallback $filename $silent]
    return $ok
}
proc have_capture {} {
    if {![winfo exists .c]} {
        return 0
    }
    set base [lindex [.c find withtag baseimage] 0]
    return [expr {$base ne ""}]
}
proc update_undo_state {} {
    set n 0
    if {[info exists ::undo_stack]} {
        set n [llength $::undo_stack]
    }

    # Undo
    if {[winfo exists .outbar.undo]} {
        if {$n > 0} {
            .outbar.undo state !disabled
            .outbar.undo configure -text "Undo ($n)"
            catch {
                ttk::style configure UndoReady.TButton -foreground #8b0000
                .outbar.undo configure -style UndoReady.TButton
            }
        } else {
            .outbar.undo state disabled
            .outbar.undo configure -text "Undo"
            catch {.outbar.undo configure -style TButton}
        }
    }

    # Clear all — same rule as Undo (dim until first annotation on stack)
    if {[winfo exists .outbar.clearall]} {
        if {$n > 0} {
            .outbar.clearall state !disabled
        } else {
            .outbar.clearall state disabled
        }
    }
}
proc update_export_state {} {
    if {![winfo exists .outbar.export]} {
        return
    }
    if {[have_capture]} {
        .outbar.export state !disabled
        if {[winfo exists .outbar.exportscale]} {
            .outbar.exportscale state !disabled
        }
    } else {
        .outbar.export state disabled
        if {[winfo exists .outbar.exportscale]} {
            .outbar.exportscale state disabled
        }
    }
    if {[winfo exists .outbar.copy]} {
        if {[have_capture]} {
            .outbar.copy state !disabled
        } else {
            .outbar.copy state disabled
        }
    }
}

proc bresenham_line {photo x1 y1 x2 y2 color} {
    set dx [expr {abs($x2 - $x1)}]
    set dy [expr {abs($y2 - $y1)}]
    set sx [expr {$x1 < $x2 ? 1 : -1}]
    set sy [expr {$y1 < $y2 ? 1 : -1}]
    set err [expr {$dx - $dy}]

    while {1} {
        $photo put $color -to $x1 $y1
        if {$x1 == $x2 && $y1 == $y2} break
        set e2 [expr {2 * $err}]
        if {$e2 > -$dy} {
            set err [expr {$err - $dy}]
            incr x1 $sx
        }
        if {$e2 < $dx} {
            set err [expr {$err + $dx}]
            incr y1 $sy
        }
    }
}

proc draw_line_on_photo {photo coords color width} {
    set n [llength $coords]
    if {$n < 4} return

    for {set i 0} {$i < $n - 2} {incr i 2} {
        set x1 [expr {int([lindex $coords $i])}]
        set y1 [expr {int([lindex $coords $i+1])}]
        set x2 [expr {int([lindex $coords $i+2])}]
        set y2 [expr {int([lindex $coords $i+3])}]
        bresenham_line $photo $x1 $y1 $x2 $y2 $color
    }
}

# Arrowhead (filled triangle, ~3× line width)
proc draw_arrowhead {photo x1 y1 x2 y2 color width} {
    set dx [expr {$x2 - $x1}]
    set dy [expr {$y2 - $y1}]
    set len [expr {hypot($dx, $dy)}]
    if {$len < 1} return

    set ux [expr {$dx / $len}]
    set uy [expr {$dy / $len}]

    set size [expr {max(8, $width * 3.0)}]

    set bx [expr {$x2 - $ux * $size}]
    set by [expr {$y2 - $uy * $size}]

    set px [expr {-$uy}]
    set py [expr {$ux}]

    set half [expr {$size * 0.45}]
    set x3 [expr {int($bx + $px * $half)}]
    set y3 [expr {int($by + $py * $half)}]
    set x4 [expr {int($bx - $px * $half)}]
    set y4 [expr {int($by - $py * $half)}]

    set x2i [expr {int($x2)}]
    set y2i [expr {int($y2)}]

    fill_triangle $photo $x2i $y2i $x3 $y3 $x4 $y4 $color
}

proc fill_triangle {photo x1 y1 x2 y2 x3 y3 color} {
    set pts [list [list $x1 $y1] [list $x2 $y2] [list $x3 $y3]]
    set pts [lsort -index 1 -integer $pts]
    lassign [lindex $pts 0] x1 y1
    lassign [lindex $pts 1] x2 y2
    lassign [lindex $pts 2] x3 y3

    for {set y $y1} {$y <= $y3} {incr y} {
        set xa $x1
        set xb $x1
        if {$y3 != $y1} {
            set xa [expr {$x1 + ($x3 - $x1) * ($y - $y1) / double($y3 - $y1)}]
        }
        if {$y < $y2} {
            if {$y2 != $y1} {
                set xb [expr {$x1 + ($x2 - $x1) * ($y - $y1) / double($y2 - $y1)}]
            }
        } else {
            if {$y3 != $y2} {
                set xb [expr {$x2 + ($x3 - $x2) * ($y - $y2) / double($y3 - $y2)}]
            }
        }
        set xleft  [expr {int(min($xa, $xb))}]
        set xright [expr {int(max($xa, $xb))}]
        for {set x $xleft} {$x <= $xright} {incr x} {
            $photo put $color -to $x $y
        }
    }
}

proc draw_rect_on_photo {photo coords color width} {
    lassign $coords x1 y1 x2 y2
    set x1 [expr {int($x1)}]
    set y1 [expr {int($y1)}]
    set x2 [expr {int($x2)}]
    set y2 [expr {int($y2)}]

    for {set x $x1} {$x <= $x2} {incr x} {
        $photo put $color -to $x $y1
        $photo put $color -to $x $y2
    }
    for {set y $y1} {$y <= $y2} {incr y} {
        $photo put $color -to $x1 $y
        $photo put $color -to $x2 $y
    }
}

# ------------------------------------------------------------
# Start
# ------------------------------------------------------------
parse_argv
load_user_config
create_ui

bt_log "Burnt Tickle $::app(version) ready."
bt_log "Approximate DPI scale factor: [get_dpi_scale]"

if {$::bt(testing)} {
    bt_log "TEST mode: click Capture repeatedly to cycle backends."
}
if {$::bt(sample)} {
    after idle {
        after 160 load_sample
    }
}

# One-shot grab for FVWM / CLI — keep main window off-screen until load finishes
if {$::bt(autograb) eq "region"} {
    after idle {
        after 50 {
            # Withdraw before any geometry tool / grab so the BT window is not in the shot
            catch {wm withdraw .}
            update
            bt_log "autograb: region"
            capture_region
            # capture_region should load the image; then show the UI
            catch {wm deiconify .}
            catch {raise .}
            catch {focus -force .}
        }
    }
} elseif {$::bt(autograb) eq "fullscreen"} {
    after idle {
        after 50 {
            catch {wm withdraw .}
            update
            bt_log "autograb: fullscreen"
            capture_fullscreen
            catch {wm deiconify .}
            catch {raise .}
            catch {focus -force .}
        }
    }
}
