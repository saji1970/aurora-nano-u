# The lanes between the memory blocks were closed so that no logic settled there. That is done: now the few cells of the
# clock tree, the repairs and the antenna protection may use them. The strips at the edge of the core, 12 um high or wide,
# are only opened while the clock tree is built: closed all round, they made it put its buffers far away (20 m more wire)
set ::strips {}
foreach b [[ord::get_db_block] getBlockages] {
    set r [$b getBBox]; set box [list [$r xMin] [$r yMin] [$r xMax] [$r yMax]]
    if {min([$r xMax] - [$r xMin], [$r yMax] - [$r yMin]) < 20000} { lappend ::strips $box; odb::dbBlockage_destroy $b
    } elseif {[$r xMax] - [$r xMin] > 2 * ([$r yMax] - [$r yMin])} { odb::dbBlockage_destroy $b }
}
# Before the clock tree. In the RAM block the clock is also a signal: it chooses the byte at the
# data pins, and behind 12 delay cells it is the RAM's own clock. The tool counts that delayed
# clock and the pads as a branch of the chip's clock (19 ns, all others at most 6 ns) and slows
# all others to match. It also goes out through the data pads and back in through their inputs. So the pads'
# output wires are taken off while the tree is built, and put back before the cells are moved
# and the timing is repaired. layout/timing.tcl measures the RAM bus afterwards.
set ::ram_pads {}; set ::ram_cut {}
foreach i [[ord::get_db_block] getInsts] {
    if {![regexp {^pad_MEM_(DQ|RWDS|CK)} [$i getName]]} continue
    set t [$i findITerm c2p]
    lappend ::ram_pads $t
    # The mirrored RAM clock is cut in front of its inverter: the clock tree deletes an inverter
    # that drives nothing
    set gate [[[$t getNet] getFirstOutput] getInst]
    if {[string match *_inv_* [[$gate getMaster] getName]]} { set t [$gate findITerm A] }
    if {[$t getNet] ne "NULL"} { lappend ::ram_cut [list $t [[$t getNet] getName]]; $t disconnect }
}
# The adjustable delays themselves (rtl/g1r1_hyperram.sv) also stay out of the tree: a clock buffer between two
# of their cells would change the settings. Both are taken off at their start. Behind the one for reading, the RAM's
# strobe is the clock of some registers: for the time of the building, it starts there.
foreach i [[ord::get_db_block] getInsts] {
    if {![regexp {(u_ck|u_rwds)/g_delay\W+0\W+u_d$} [$i getName]]} continue
    set net [[$i findITerm A] getNet]
    foreach t [$net getITerms] {
        if {[$t getIoType] ne "INPUT" || ![regexp {g_delay} [[$t getInst] getName]]} continue
        lappend ::ram_cut [list $t [$net getName]]
        set j [$t getInst]; set fixed [$j isDoNotTouch]; $j setDoNotTouch 0; $t disconnect; $j setDoNotTouch $fixed
    }
}
foreach i [[ord::get_db_block] getInsts] {
    if {[regexp {u_rwds/g_delay_sel\W+4\W.*u_m$} [$i getName]]} { create_clock -name rwds_tree -period 20.833 [get_pins "[$i getName]/X"] }
}
# The bond pad and the pad's circuit are one piece of metal, but two cells on the clock's net. The
# tool took the bond pad for a second end of the clock and put 51 delay cells in front of it, which
# would have driven against the clock coming in. layout/lvs.py found it.
set n 0
foreach i [[ord::get_db_block] getInsts] {
    if {![regexp {^IO_BOND_pad_(CLK48|JTAG_TCK|MEM_RWDS)$} [$i getName]]} continue
    set t [$i findITerm pad]
    lappend ::ram_cut [list $t [[$t getNet] getName]]; $t disconnect; incr n
}
if {$n != 3} { error "clocks: $n bond pads, not 3" }
if {[llength $::ram_pads] != 22} { error "RAM bus: [llength $::ram_pads] pads, not 22" }
# The data wires must leave together. One strong buffer goes behind each gate that chooses the
# byte and one beside each pad: without them a small gate drives up to 5 mm of wire and two
# pads, and the slowest wire comes 8 ns after the fastest.
proc ram_buffer {name x y} {
    set b [odb::dbInst_create [ord::get_db_block] [[ord::get_db] findMaster sg13g2_buf_16] $name]
    $b setLocation [expr {int($x)}] [expr {int($y)}]; $b setPlacementStatus PLACED
    foreach p {VDD VSS} { [$b findITerm $p] connect [[ord::get_db_block] findNet $p] }
    return $b
}
proc ram_drivers {} {
    set block [ord::get_db_block]; set core [$block getCoreArea]; set n 0
    foreach cut $::ram_cut {
        set i [[lindex $cut 0] getInst]; set fixed [$i isDoNotTouch]; $i setDoNotTouch 0
        [lindex $cut 0] connect [$block findNet [lindex $cut 1]]; $i setDoNotTouch $fixed
    }
    delete_clock [get_clocks rwds_tree]; set_propagated_clock [all_clocks]
    foreach pin $::ram_pads {
        set net [$pin getNet]
        if {![regexp {ram_(dq|rwds|ck)} [$net getName]]} { error "RAM bus: [[$pin getInst] getName] is on [$net getName]" }
        if {![info exists behind($net)]} {
            set gate [$net getFirstOutput]
            set b [ram_buffer ram_gate_$n {*}[[$gate getInst] getLocation]]
            set new [odb::dbNet_create $block ram_gate_net_$n]
            set i [$gate getInst]; set fixed [$i isDoNotTouch]; $i setDoNotTouch 0     ;# the delay cells
            $gate disconnect; $gate connect $new; [$b findITerm A] connect $new; [$b findITerm X] connect $net
            $i setDoNotTouch $fixed
            $b setDoNotTouch 1; set behind($net) 1
        }
        set box [[$pin getInst] getBBox]
        set x [expr {([$box xMin] + [$box xMax]) / 2}]; set y [expr {([$box yMin] + [$box yMax]) / 2}]
        set x [expr {max([$core xMin] + 10000, min([$core xMax] - 20000, $x))}]
        set y [expr {max([$core yMin] + 10000, min([$core yMax] - 20000, $y))}]
        set b [ram_buffer ram_pad_$n $x $y]
        set new [odb::dbNet_create $block ram_pad_net_$n]
        [$b findITerm A] connect $net; [$b findITerm X] connect $new; $pin connect $new
        $b setDoNotTouch 1; incr n
    }
    puts "RAM bus: $n pads connected again, [array size behind] gates"
}
rename detailed_placement_helper place_after_clock
proc detailed_placement_helper {args} {
    if {$::ram_pads ne ""} { ram_drivers; set ::ram_pads {} }
    foreach box $::strips { odb::dbBlockage_create [ord::get_db_block] {*}$box }; set ::strips {}
    place_after_clock {*}$args
}
# The layout's stages carry the constraints of the synthesis along; these are the current ones.
unset_input_delay -clock rwds [get_ports MEM_DQ*]
source $::env(REV1)/layout/rambus.sdc
# The timing analysis kept a separate path for every pair of the 2,350 clock switches, to take out
# what two clock paths have in common, and needed more than 17 GB. Without variation inside one
# chip in the libraries that correction is close to nothing, and leaving it out is the safe side.
sta::set_crpr_enabled 0
# The paths from the eight tag memories of the data cache are the slowest of the chip, those into them have time to spare. The
# clock tree puts 3 to 5 buffers in front of each only to slow its clock down: take two of them out again (docs/layout.md, lesson 28).
# All of them would leave the paths into the memories too short of time
proc early_tags {} {
    set gone {}; set n 0
    foreach i [[ord::get_db_block] getInsts] {
        if {![[$i getMaster] isBlock] || ![regexp {i_dcache/.*gen_dir_sram} [$i getName]]} continue
        incr n; set k 0; set net [[$i findITerm A_CLK] getNet]
        while {$k < 2} {
            set b [[$net getFirstOutput] getInst]; set name [file tail [$b getName]]
            if {![regexp {^(delaybuf|clkbuf_leaf)_} $name]} break
            set net [[$b findITerm A] getNet]
            if {[string match delaybuf_* $name] } { incr k; if {$b ni $gone} { lappend gone $b } }
        }
    }
    foreach b $gone {
        set in [[$b findITerm A] getNet]; set out [[$b findITerm X] getNet]
        foreach t [$out getITerms] { if {![$t isOutputSignal]} { $t disconnect; $t connect $in } }
        odb::dbInst_destroy $b; odb::dbNet_destroy $out
    }
    puts "early_tags: [llength $gone] clock buffers taken out in front of $n memories"
    if {$n != 8} { error "early_tags: $n memories, not 8" }
}
rename repair_timing_helper repair_after_clock
proc repair_timing_helper {args} {
    early_tags; estimate_parasitics -placement
    write_db $::env(RESULTS_DIR)/clock.odb; write_sdc -no_timestamp $::env(RESULTS_DIR)/clock.sdc
    repair_after_clock {*}$args -skip_crpr
}
