# Multi-corner Clock Tree Synthesis, post-CTS DRC/slew cleanup, Boron-notch fix, and filler placement
set design_dir $::env(DESIGN_DIR)
set design_name $::env(DESIGN_NAME)
set tmp_dir "$design_dir/runs/RUN/tmp/cts"
set res_dir "$design_dir/runs/RUN/results/cts"
file mkdir $tmp_dir
file mkdir $res_dir

set boron_proc_tcl {
proc find_boron_pairs {} {
    array set b_l {
        AND300 {16700 21100} BUFF00 {17650 22250} CDRI00 {14250 21650} CDRI01 {13750 26550}
        INVR00 {16300 20700} INVR01 {14800 21850} INVR02 {14250 21650} INVR03 {16250 21650}
        INVR04 {16250 22450} INVR05 {15450 23550} LTCH11 {15450 22050} LTCL11 {15450 22050}
        LTPC11 {15450 22450} LTPR11 {15450 22800} NND300 {16700 21100} NND600 {14150 22100}
        NND700 {14150 22100} NOR200 {15400 22100} NOR201 {15400 25300} NOR500 {13900 23950}
        OR2100 {16300 22600} OR2101 {16500 24400} OR3100 {14700 24700} ORND00 {17650 23150}
        TBUF00 {17250 22250} TBUF01 {17250 23450} TRAN00 {16850 24850} XNR200 {15800 25650}
        XOR200 {15800 25650} XOR300 {15800 25650} VSSCON {17000 28850}
    }
    array set b_r {
        DELY00 {16300 20900} DFCL11 {13900 22800} DFFL11 {15250 23750} DFPC11 {13900 22700}
        DFPR11 {13900 22700} LTCH11 {15450 22050} LTPC11 {15450 22450} LTPR11 {15450 22800}
        NND200 {17350 21850} NND201 {15350 22350} NOR500 {13900 23950} OAI400 {15450 23800}
        OR2100 {16300 22600} OR2101 {16500 24400} VSSCON {17000 28850}
    }
    set block [[[ord::get_db] getChip] getBlock]
    set row_h 25350
    array set row_insts {}
    foreach row [$block getRows] { set row_insts([[$row getBBox] yMin]) {} }
    foreach inst [$block getInsts] {
        set iy [lindex [$inst getLocation] 1]
        if {[info exists row_insts($iy)]} { lappend row_insts($iy) $inst }
    }
    set pairs {}
    foreach ry [array names row_insts] {
        set raw_list $row_insts($ry)
        if {[llength $raw_list] < 2} { continue }
        set entries {}
        foreach inst $raw_list {
            set ib [$inst getBBox]
            lappend entries [list [$ib xMin] [$ib xMax] $inst]
        }
        set entries [lsort -integer -index 0 $entries]
        for {set i 0} {$i < [expr {[llength $entries] - 1}]} {incr i} {
            set eA [lindex $entries $i]; set eB [lindex $entries [expr {$i + 1}]]
            if {[lindex $eA 1] != [lindex $eB 0]} { continue }
            set instA [lindex $eA 2]; set instB [lindex $eB 2]
            set mA [[$instA getMaster] getName]; set mB [[$instB getMaster] getName]
            set oA [$instA getOrient]; set oB [$instB getOrient]
            set lA ""; set rA ""; set lB ""; set rB ""
            if {[info exists b_l($mA)]} { set lA $b_l($mA) }; if {[info exists b_r($mA)]} { set rA $b_r($mA) }
            if {[info exists b_l($mB)]} { set lB $b_l($mB) }; if {[info exists b_r($mB)]} { set rB $b_r($mB) }
            if {$oA eq "R0"} { set a_right $rA } elseif {$oA eq "MY"} { set a_right $lA } elseif {$oA eq "MX"} {
                if {$rA ne ""} { set a_right [list [expr {$row_h - [lindex $rA 1]}] [expr {$row_h - [lindex $rA 0]}]] } else { set a_right "" }
            } else { if {$lA ne ""} { set a_right [list [expr {$row_h - [lindex $lA 1]}] [expr {$row_h - [lindex $lA 0]}]] } else { set a_right "" } }
            if {$oB eq "R0"} { set b_left $lB } elseif {$oB eq "MY"} { set b_left $rB } elseif {$oB eq "MX"} {
                if {$lB ne ""} { set b_left [list [expr {$row_h - [lindex $lB 1]}] [expr {$row_h - [lindex $lB 0]}]] } else { set b_left "" }
            } else { if {$rB ne ""} { set b_left [list [expr {$row_h - [lindex $rB 1]}] [expr {$row_h - [lindex $rB 0]}]] } else { set b_left "" } }
            if {$a_right ne "" && $b_left ne ""} {
                set lo [expr {max([lindex $a_right 0], [lindex $b_left 0])}]
                set hi [expr {min([lindex $a_right 1], [lindex $b_left 1])}]
                if {[expr {$hi - $lo}] < 3400} { lappend pairs [list $instA $instB] }
            }
        }
    }
    return $pairs
}

proc fix_boron_abutment {} {
    for {set k 0} {$k < 8} {incr k} {
        set bp [find_boron_pairs]
        puts "Boron-notch iter $k pairs: [llength $bp]"
        if {[llength $bp] == 0} { break }
        foreach p $bp {
            set instB [lindex $p 1]
            set_placement_padding -instances [get_cells [$instB getName]] -left 1 -right 1
        }
        detailed_placement
    }
    set rem [find_boron_pairs]
    if {[llength $rem] > 0} {
        error "Boron-notch violations remain: [llength $rem]"
    }
    set_placement_padding -global -left 1 -right 0
}
}

proc write_cts_stage_tcl {tcl_path def_in body_tcl} {
    global boron_proc_tcl
    set fp [open $tcl_path w]
    puts $fp "define_corners slow fast"
    puts $fp "read_liberty -corner slow \$::env(PDK_ROOT)/\$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_max.lib"
    puts $fp "read_liberty -corner slow \$::env(PDK_ROOT)/\$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_pads_max.lib"
    puts $fp "read_liberty -corner fast \$::env(PDK_ROOT)/\$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_min.lib"
    puts $fp "read_liberty -corner fast \$::env(PDK_ROOT)/\$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_pads_min.lib"
    puts $fp "read_lef \$::env(PDK_ROOT)/\$::env(PDK)/libs.tech/openlane/digital_cp8d/lef/tech_cp8d.lef"
    puts $fp "read_lef \$::env(PDK_ROOT)/\$::env(PDK)/libs.ref/digital_cp8d/lef/core_cp8d.lef"
    puts $fp "read_lef \$::env(PDK_ROOT)/\$::env(PDK)/libs.ref/digital_cp8d/lef/pads_cp8d.lef"
    puts $fp "read_lef \$::env(PDK_ROOT)/\$::env(PDK)/libs.ref/digital_cp8d/lef/corner_cp8d.lef"
    puts $fp "read_def \"$def_in\""
    puts $fp "set_thread_count 6"
    puts $fp "set_cmd_units -time ns -capacitance pF -resistance kOhm -voltage V -current mA -distance um"
    puts $fp "set_layer_rc -layer metal1 -resistance 4.12e-5 -capacitance 2.25e-4"
    puts $fp "set_layer_rc -layer metal2 -resistance 2.00e-5 -capacitance 2.25e-4"
    puts $fp "set_wire_rc -signal -layer metal2"
    puts $fp "set_wire_rc -clock -layer metal2"
    puts $fp "source \"\$::env(DESIGN_DIR)/3_src/riscv16.sdc\""
    puts $fp "set_propagated_clock \[all_clocks\]"
    puts $fp "set_dont_use {XOR300 DC2400 ADR100 CDRI00 CDRI01 AOI400 MX4100}"
    puts $fp "set_placement_padding -global -left 1 -right 0"
    puts $fp $boron_proc_tcl
    puts $fp $body_tcl
    close $fp
}

proc count_vios {vio_file} {
    set fp [open $vio_file r]
    set txt [read $fp]
    close $fp
    return [llength [regexp -all -inline {VIOLATED} $txt]]
}

define_corners slow fast
read_liberty -corner slow $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_max.lib
read_liberty -corner slow $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_pads_max.lib
read_liberty -corner fast $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_min.lib
read_liberty -corner fast $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_pads_min.lib
read_db "$design_dir/runs/RUN/results/placement/${design_name}_plcts.odb"
set_thread_count 6

set clk_port [get_ports -quiet clk]
if { $clk_port != "" && [info exists ::env(RUN_CTS)] && $::env(RUN_CTS) == 1 } {
    set_cmd_units -time ns -capacitance pF -resistance kOhm -voltage V -current mA -distance um
    set_layer_rc -layer metal1 -resistance 4.12e-5 -capacitance 2.25e-4
    set_layer_rc -layer metal2 -resistance 2.00e-5 -capacitance 2.25e-4
    set_wire_rc -signal -layer metal2
    set_wire_rc -clock -layer metal2
    source "$design_dir/3_src/riscv16.sdc"
    set_dont_use {XOR300 DC2400 ADR100 CDRI00 CDRI01 AOI400 MX4100}

    configure_cts_characterization -max_slew 1.2 -max_cap 0.22
    clock_tree_synthesis \
        -root_buf INVR05 \
        -buf_list "INVR05" \
        -sink_clustering_enable \
        -sink_clustering_size 4 \
        -sink_clustering_max_diameter 140 \
        -distance_between_buffers 320 \
        -sink_buffer_max_cap_derate 0.5 \
        -dont_use_dummy_load

    # Insert 1 uniform leaf INVR05 stage after every leaf clkbuf_ (fixes parity 5->6 AND eliminates all leaf clk slew/cap violations without loading trunk clkbufs)
    set cts_block_pre [[[ord::get_db] getChip] getBlock]
    set inv05_m [[ord::get_db] findMaster "INVR05"]
    set leaf_bufs {}
    foreach inst [$cts_block_pre getInsts] {
        set iname [$inst getName]
        if { ![string match "clkbuf_*" $iname] } { continue }
        set out_it [$inst findITerm "OUT1"]
        if { $out_it == "NULL" } { continue }
        set onet [$out_it getNet]
        if { $onet == "NULL" } { continue }
        set has_clkbuf_sink 0
        set sink_cnt 0
        foreach it [$onet getITerms] {
            if { [[$it getMTerm] getIoType] == "INPUT" } {
                incr sink_cnt
                if { [string match "clkbuf_*" [[$it getInst] getName]] } { set has_clkbuf_sink 1 }
            }
        }
        if { !$has_clkbuf_sink && $sink_cnt > 0 } { lappend leaf_bufs $inst }
    }
    set leaf_idx 0
    foreach inst $leaf_bufs {
        set iname [$inst getName]
        set onet [[$inst findITerm "OUT1"] getNet]
        set sinks {}
        set minx 1e12; set maxx -1e12; set miny 1e12; set maxy -1e12
        foreach it [$onet getITerms] {
            if { [[$it getMTerm] getIoType] == "INPUT" } {
                lappend sinks $it
                set loc [[$it getInst] getLocation]
                set lx [lindex $loc 0]; set ly [lindex $loc 1]
                if { $lx < $minx } { set minx $lx }
                if { $lx > $maxx } { set maxx $lx }
                if { $ly < $miny } { set miny $ly }
                if { $ly > $maxy } { set maxy $ly }
            }
        }
        set ns [llength $sinks]
        set span_um [expr {(($maxx - $minx) + ($maxy - $miny)) / 1000.0}]
        set est_cap [expr {$span_um * 1.2 * 0.000225 + $ns * 0.016}]
        set k_fan [expr {($ns + 3) / 4}]
        set k_cap [expr {int(ceil($est_cap / 0.16))}]
        set k [expr {$k_fan > $k_cap ? $k_fan : $k_cap}]
        if { $k < 1 } { set k 1 }
        if { $k > $ns } { set k $ns }
        set sort_idx [expr {($maxx - $minx) >= ($maxy - $miny) ? 0 : 1}]
        set tagged {}
        foreach it $sinks {
            set loc [[$it getInst] getLocation]
            lappend tagged [list [lindex $loc $sort_idx] $it]
        }
        set sorted [lsort -real -index 0 $tagged]
        foreach it $sinks { $it disconnect }
        for {set c 0} {$c < $k} {incr c} {
            set i0 [expr {($c * $ns) / $k}]
            set i1 [expr {(($c + 1) * $ns) / $k}]
            set grp {}
            set sx 0.0; set sy 0.0
            for {set j $i0} {$j < $i1} {incr j} {
                set it [lindex [lindex $sorted $j] 1]
                lappend grp $it
                set l [[$it getInst] getLocation]
                set sx [expr {$sx + [lindex $l 0]}]
                set sy [expr {$sy + [lindex $l 1]}]
            }
            if { [llength $grp] == 0 } { continue }
            incr leaf_idx
            set ploc [$inst getLocation]
            set cx_g [expr {$sx / [llength $grp]}]
            set cy_g [expr {$sy / [llength $grp]}]
            set px_l [expr {int(0.35 * $cx_g + 0.65 * [lindex $ploc 0])}]
            set py_l [expr {int(0.35 * $cy_g + 0.65 * [lindex $ploc 1])}]
            set cinst [odb::dbInst_create $cts_block_pre $inv05_m "clkleaf_${leaf_idx}"]
            $cinst setLocation $px_l $py_l
            $cinst setOrient "R0"
            $cinst setPlacementStatus "PLACED"
            set cnet [odb::dbNet_create $cts_block_pre "clknet_leaf_${leaf_idx}"]
            $cnet setSigType "CLOCK"
            [$cinst findITerm "IN1"] connect $onet
            [$cinst findITerm "OUT1"] connect $cnet
            foreach it $grp { $it connect $cnet }
        }
    }
    puts "=== CTS LEAF STAGE: split [llength $leaf_bufs] trunk leaves into $leaf_idx INVR05 leaf buffers ==="
    set_propagated_clock [all_clocks]

    # Ensure even inversion count (non-inverting CLK polarity) from clk port to FFs
    set cts_block [[[ord::get_db] getChip] getBlock]
    set cts_clk_net [$cts_block findNet "clk"]
    set cts_root_inst ""
    foreach iterm [$cts_clk_net getITerms] {
        if { [[$iterm getMTerm] getIoType] == "INPUT" } {
            set cts_root_inst [$iterm getInst]
            break
        }
    }
    set cts_dff_inst ""
    foreach inst [$cts_block getInsts] {
        if { [string match "DF*" [[$inst getMaster] getName]] } {
            set cts_dff_inst $inst
            break
        }
    }
    set cts_inv_cnt 0
    if { $cts_dff_inst != "" } {
        set cur_it [$cts_dff_inst findITerm "C"]
        while { $cur_it != "NULL" } {
            set cnet [$cur_it getNet]
            if { $cnet == "NULL" || [$cnet getName] == "clk" } { break }
            set drv_i ""
            foreach it [$cnet getITerms] {
                if { [[$it getMTerm] getIoType] == "OUTPUT" } { set drv_i [$it getInst]; break }
            }
            if { $drv_i == "" } { break }
            if { [string match "INVR*" [[$drv_i getMaster] getName]] } { incr cts_inv_cnt }
            set cur_it [$drv_i findITerm "IN1"]
        }
    }
    puts "=== CTS PARITY INV_COUNT = $cts_inv_cnt ==="
    if { $cts_inv_cnt % 2 == 1 && $cts_root_inst != "" } {
        set rloc [$cts_root_inst getLocation]
        set inv_m [[ord::get_db] findMaster "INVR05"]
        set fix_inst [odb::dbInst_create $cts_block $inv_m "clk_pol_fix"]
        $fix_inst setLocation [lindex $rloc 0] [lindex $rloc 1]
        $fix_inst setOrient "R0"
        $fix_inst setPlacementStatus "PLACED"
        set fix_net [odb::dbNet_create $cts_block "clk_pol_fix_net"]
        set r_in [$cts_root_inst findITerm "IN1"]
        $r_in disconnect
        [$fix_inst findITerm "IN1"] connect $cts_clk_net
        [$fix_inst findITerm "OUT1"] connect $fix_net
        $r_in connect $fix_net
        puts "Inserted clk_pol_fix INVR05 to keep non-inverting CLK polarity."
    }
    set_placement_padding -global -left 1 -right 0
    detailed_placement
    estimate_parasitics -placement
    repair_timing -hold -hold_margin 1.6 -verbose
    detailed_placement
    check_placement -verbose
} else {
    puts "Notice: Skipping TritonCTS."
}

estimate_parasitics -placement
set cur_def "$tmp_dir/cts_s0.def"
set cur_vio "$tmp_dir/vios_s0.log"
write_def $cur_def
report_check_types -corner slow -max_slew -max_capacitance -max_fanout -violators > $cur_vio
report_check_types -corner fast -max_slew -max_capacitance -max_fanout -violators >> $cur_vio
set nvio [count_vios $cur_vio]
puts "=== POST-CTS VIOLATORS: $nvio ==="

for {set iter 1} {$iter <= 4 && $nvio > 0} {incr iter} {
    set nxt_raw "$tmp_dir/cts_i${iter}_raw.def"
    set nxt_def "$tmp_dir/cts_i${iter}_legal.def"
    set nxt_vio "$tmp_dir/vios_i${iter}.log"
    exec python3 "$design_dir/3_src/optimize_buff_cp8d.py" $cur_def $nxt_raw --fix-vios $cur_vio >@stdout
    write_cts_stage_tcl "$tmp_dir/iter_${iter}.tcl" $nxt_raw "
detailed_placement
fix_boron_abutment
check_placement -verbose
estimate_parasitics -placement
report_check_types -corner slow -max_slew -max_capacitance -max_fanout -violators > \"$nxt_vio\"
report_check_types -corner fast -max_slew -max_capacitance -max_fanout -violators >> \"$nxt_vio\"
write_def \"$nxt_def\"
"
    exec openroad -exit "$tmp_dir/iter_${iter}.tcl" >@stdout
    set cur_def $nxt_def
    set cur_vio $nxt_vio
    set nvio [count_vios $cur_vio]
    puts "=== POST-CTS CLEANUP ITER $iter VIOLATORS: $nvio ==="
}

# Final hold verification, Boron verification, placement verification, reports, and filler insertion
write_cts_stage_tcl "$tmp_dir/cts_final.tcl" $cur_def "
estimate_parasitics -placement
if { [sta::worst_slack -min -corner fast] < 0.0 || [sta::worst_slack -min -corner slow] < 0.0 } {
    repair_timing -hold -hold_margin 1.2 -verbose
    detailed_placement
}
fix_boron_abutment
check_placement -verbose
estimate_parasitics -placement
puts \"=== FINAL CTS CLOCK SKEW ===\"
report_clock_skew -setup -corner slow
report_clock_skew -hold -corner fast
puts \"=== FINAL CTS TIMING ===\"
report_wns -max
report_wns -min
report_check_types -corner slow -max_slew -max_capacitance -max_fanout -violators
report_check_types -corner fast -max_slew -max_capacitance -max_fanout -violators
set_placement_padding -global -left 0 -right 0
set ::env(FP_FILL_CELL) \"FILLER1 FILLER2 FILLER3 FILLER4 FILLER5 FILLER6\"
filler_placement -prefix FILLER \[list \"FILLER1\" \"FILLER2\" \"FILLER3\" \"FILLER4\" \"FILLER5\" \"FILLER6\"\]
write_db  \"$res_dir/${design_name}_plcts.odb\"
write_def \"$res_dir/${design_name}_plcts.def\"
"
exec openroad -exit "$tmp_dir/cts_final.tcl" >@stdout
puts "Success: CTS / Filler placement completed."
