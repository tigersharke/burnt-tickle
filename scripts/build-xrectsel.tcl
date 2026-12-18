#!/usr/bin/env tclsh
# Build vendored gvalkov/xrectsel into vendor/xrectsel/xrectsel

set root [file normalize [file join [file dirname [info script]] ..]]
set src  [file join $root vendor xrectsel]
set bin  [file join $src xrectsel]

if {![file isdirectory $src]} {
    puts stderr "missing $src"
    exit 1
}
if {![file exists [file join $src xrectsel.c]]} {
    puts stderr "xrectsel.c not found under vendor/xrectsel"
    exit 1
}

cd $src
# FreeBSD: gmake; CFLAGS already mention /usr/local for X11
if {[catch {exec gmake clean} err]} {
    # ignore clean failures on first build
}
if {[catch {exec gmake all} err]} {
    puts stderr "gmake failed:\n$err"
    exit 1
}
if {![file exists $bin]} {
    puts stderr "build produced no binary: $bin"
    exit 1
}
puts "xrectsel built: $bin"
exit 0
