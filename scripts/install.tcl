#!/usr/bin/env tclsh
# scripts/install.tcl — copy Burnt Tickle files into DESTDIR/PREFIX
# Does not package; FreeBSD ports use this (or equivalent) only for staging.

set root [file normalize [file join [file dirname [info script]] ..]]

set prefix /usr/local
if {[info exists ::env(PREFIX)] && $::env(PREFIX) ne ""} {
    set prefix $::env(PREFIX)
}
if {[llength $argv]} { set prefix [lindex $argv 0] }

set destroot $prefix
if {[info exists ::env(DESTDIR)] && $::env(DESTDIR) ne ""} {
    set destroot [file join $::env(DESTDIR) $prefix]
}

proc putfile {src rel {mode 0644}} {
    global destroot root
    set from [file join $root {*}$src]
    set to   [file join $destroot {*}$rel]
    if {![file exists $from]} {
        puts stderr "skip (missing): $from"
        return
    }
    file mkdir [file dirname $to]
    file copy -force $from $to
    catch {file attributes $to -permissions $mode}
    puts $to
}

puts "DESTDIR+PREFIX -> $destroot"

putfile {src burnt.tcl}                         {lib burnt-tickle burnt.tcl}
putfile {share burnt-tickle.conf.example}       {share burnt-tickle burnt-tickle.conf.example}

# tkpath runtime (whichever .so the build produced)
foreach so [glob -nocomplain -directory [file join $root vendor tkpath] \
        libtcl9tkpath*.so libtkpath*.so] {
    putfile [file split [file join vendor tkpath [file tail $so]]] \
        [list lib burnt-tickle vendor tkpath [file tail $so]] 0755
}
putfile {share applications burnt-tickle.desktop} {share applications burnt-tickle.desktop}
putfile {vendor tkpath pkgIndex.tcl}            {lib burnt-tickle vendor tkpath pkgIndex.tcl}
if {[file exists [file join $root vendor tkpath tkpath.tcl]]} {
    putfile {vendor tkpath tkpath.tcl}          {lib burnt-tickle vendor tkpath tkpath.tcl}
} else {
    putfile {vendor tkpath library tkpath.tcl}  {lib burnt-tickle vendor tkpath tkpath.tcl}
}

# bin wrapper: leave to the port (burnt-tickle.in) so %%PREFIX%% / %%TCLSH%% stay correct
