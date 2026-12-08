#!/usr/bin/env tclsh
# Build vendored tkpath against Tcl/Tk 9.x and a Tk source tree (private headers).

set root [file normalize [file join [file dirname [info script]] ..]]
set tp   [file join $root vendor tkpath]
set patch [file join $root vendor tkpath-patches tkpath-private-headers.patch]

if {![info exists env(TK_SRC)] || $env(TK_SRC) eq ""} {
    puts stderr "Set TK_SRC to the Tk source directory (contains generic/tkInt.h)"
    exit 1
}
set tkSrc $env(TK_SRC)
if {![file exists [file join $tkSrc generic tkInt.h]]} {
    puts stderr "tkInt.h not found under $tkSrc/generic"
    exit 1
}

set tclConfigDir [expr {[info exists env(TCL_CONFIG_DIR)] ? $env(TCL_CONFIG_DIR) : "/usr/local/lib/tcl9.1"}]
set tkConfigDir  [expr {[info exists env(TK_CONFIG_DIR)]  ? $env(TK_CONFIG_DIR)  : "/usr/local/lib/tk9.1"}]

cd $tp

# Apply patch once
set stamp [file join $tp .bt-patched]
if {[file exists $patch] && ![file exists $stamp]} {
    if {[catch {exec patch -p1 -i $patch} err] &&
        [catch {exec patch -p0 -i $patch} err2]} {
        puts stderr "patch failed: $err $err2"
        exit 1
    }
    close [open $stamp w]
}

set env(TK_SRC_DIR) $tkSrc

set cppflags "-I$tkSrc/generic -I$tkSrc/unix"
if {[catch {
    exec ./configure \
        --with-tcl=$tclConfigDir \
        --with-tk=$tkConfigDir \
        CPPFLAGS=$cppflags \
        --prefix=/usr/local \
        2>@1
} cfgOut]} {
    puts stderr $cfgOut
    exit 1
}
puts $cfgOut

if {[catch {exec gmake 2>@1} buildOut]} {
    puts stderr $buildOut
    exit 1
}
puts $buildOut

# pkgIndex expects tkpath.tcl next to the .so
set link [file join $tp tkpath.tcl]
if {![file exists $link]} {
    file link -symbolic $link [file join library tkpath.tcl]
}

puts "tkpath build finished in $tp"
