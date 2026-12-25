#!/usr/bin/env tclsh
# Build vendored tkpath against Tcl/Tk 9.x and a Tk source tree (private headers).
# Private-header location comes from env TK_SRC at build time (no static patch).

set root [file normalize [file join [file dirname [info script]] ..]]
set tp   [file join $root vendor tkpath]

if {![info exists env(TK_SRC)] || $env(TK_SRC) eq ""} {
    puts stderr "Set TK_SRC to the Tk source directory (contains generic/tkInt.h)"
    exit 1
}
set tkSrc [file normalize $env(TK_SRC)]
if {![file exists [file join $tkSrc generic tkInt.h]]} {
    puts stderr "tkInt.h not found under $tkSrc/generic"
    exit 1
}

set tclConfigDir [expr {[info exists env(TCL_CONFIG_DIR)] ? $env(TCL_CONFIG_DIR) : "/usr/local/lib/tcl9.1"}]
set tkConfigDir  [expr {[info exists env(TK_CONFIG_DIR)]  ? $env(TK_CONFIG_DIR)  : "/usr/local/lib/tk9.1"}]

if {![file isdirectory $tp]} {
    puts stderr "missing vendored tkpath at $tp"
    exit 1
}
cd $tp

# ------------------------------------------------------------------
# TEA configure: when private headers are not next to the public Tk
# install, it checks ${TK_SRC_DIR}/generic/tkInt.h. Inject TK_SRC here
# so FreeBSD ports and any host use the same mechanism (no home path).
# ------------------------------------------------------------------
set conf [file join $tp configure]
if {![file exists $conf]} {
    puts stderr "missing $conf"
    exit 1
}
set fh [open $conf r]
set data [read $fh]
close $fh

set marker "# burnt-tickle TK_SRC_DIR inject"
# Escape backslashes and quotes for embedding in configure shell text
set tkSrcQ [string map [list \\ \\\\ \" \\\"] $tkSrc]
set inject "    $marker\n    TK_SRC_DIR=\"$tkSrcQ\""

if {[string match "*$marker*" $data]} {
    # Prior build — refresh path only
    if {![regsub -all {# burnt-tickle TK_SRC_DIR inject\n    TK_SRC_DIR="[^"]*"} $data $inject data]} {
        puts stderr "configure: failed to refresh TK_SRC_DIR inject"
        exit 1
    }
} else {
    set needle {if test ! -f "${TK_SRC_DIR}/generic/tkInt.h"}
    if {[string first $needle $data] < 0} {
        puts stderr "configure: could not find private-header check to inject TK_SRC_DIR"
        exit 1
    }
    set injectBlock "$inject\n    $needle"
    set data [string map [list $needle $injectBlock] $data]
}

set fh [open $conf w]
puts -nonewline $fh $data
close $fh
puts "configure: TK_SRC_DIR inject -> $tkSrc"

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
