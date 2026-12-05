# Multi-corner placement, custom INVR01/INVR05 buffer optimization, and setup timing repair for SCL 0.8um CP8D
set design_dir $::env(DESIGN_DIR)
set design_name $::env(DESIGN_NAME)
set tmp_dir "$design_dir/runs/RUN/tmp/placement"
set res_dir "$design_dir/runs/RUN/results/placement"
file mkdir $tmp_dir
file mkdir $res_dir

# Helper Tcl generator for clean DEF reload stages
proc write_stage_tcl {tcl_path def_in body_tcl} {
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
    puts $fp "set_dont_use {XOR300 DC2400 ADR100 CDRI00 CDRI01 AOI400 MX4100}"
    puts $fp "set_placement_padding -global -left 1 -right 0"
    puts $fp $body_tcl
    close $fp
}

proc count_vios {vio_file} {
    set fp [open $vio_file r]
    set txt [read $fp]
    close $fp
    return [llength [regexp -all -inline {VIOLATED} $txt]]
}

# Stage 0: Global placement -> initial DPL -> repair_design (creates baseline BUFF00 Steiner buffering)
define_corners slow fast
read_liberty -corner slow $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_max.lib
read_liberty -corner slow $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_pads_max.lib
read_liberty -corner fast $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_min.lib
read_liberty -corner fast $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_pads_min.lib
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.tech/openlane/digital_cp8d/lef/tech_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/core_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/pads_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/corner_cp8d.lef

read_def "$design_dir/runs/RUN/results/floorplan/${design_name}_pdn.def"
set_thread_count 6
set_cmd_units -time ns -capacitance pF -resistance kOhm -voltage V -current mA -distance um
set_layer_rc -layer metal1 -resistance 4.12e-5 -capacitance 2.25e-4
set_layer_rc -layer metal2 -resistance 2.00e-5 -capacitance 2.25e-4
set_wire_rc -signal -layer metal2
set_wire_rc -clock -layer metal2
source "$design_dir/3_src/riscv16.sdc"
set_dont_use {XOR300 DC2400 ADR100 CDRI00 CDRI01 AOI400 MX4100}

global_placement -density 0.65 -pad_left 1 -pad_right 0
set_placement_padding -global -left 1 -right 0
detailed_placement
check_placement -verbose
estimate_parasitics -placement
puts "=== PRE-REPAIR PLACEMENT TIMING (SLOW) ==="
report_wns -max
report_tns -max

# Distributed Steiner buffering with exact liberty limits (no artificial margin bloat),
# then flatten/rebuild BUFF00 trees -> INVR01..05 to preserve routability and cut path depth.
repair_design -slew_margin 0 -cap_margin 0
set pre_def "$tmp_dir/pl_pre.def"
write_def $pre_def

set cur_def "$tmp_dir/pl_s0_legal.def"
set cur_vio "$tmp_dir/vios_s0.log"
set s1_raw "$tmp_dir/pl_s1_raw.def"
exec python3 "$design_dir/3_src/optimize_buff_cp8d.py" $pre_def $s1_raw --compress-chains >@stdout

write_stage_tcl "$tmp_dir/stage1.tcl" $s1_raw "
global_placement -skip_initial_place -density 0.63 -pad_left 1 -pad_right 0
detailed_placement
check_placement -verbose
estimate_parasitics -placement
report_check_types -corner slow -max_slew -max_capacitance -max_fanout -violators > \"$cur_vio\"
report_check_types -corner fast -max_slew -max_capacitance -max_fanout -violators >> \"$cur_vio\"
write_def \"$cur_def\"
"
exec openroad -exit "$tmp_dir/stage1.tcl" >@stdout
set nvio [count_vios $cur_vio]
puts "=== AFTER CHAIN COMPRESSION: $nvio VIOLATORS ==="

# Stage 2..6: Iterative STA-guided violator cleanup (target: 0 violators)
for {set iter 1} {$iter <= 5 && ($iter == 1 || $nvio > 0)} {incr iter} {
    set nxt_raw "$tmp_dir/pl_i${iter}_raw.def"
    set nxt_def "$tmp_dir/pl_i${iter}_legal.def"
    set nxt_vio "$tmp_dir/vios_i${iter}.log"
    if {$iter == 1} {
        exec python3 "$design_dir/3_src/optimize_buff_cp8d.py" $cur_def $nxt_raw --fix-vios $cur_vio --rebalance-opt >@stdout
    } else {
        exec python3 "$design_dir/3_src/optimize_buff_cp8d.py" $cur_def $nxt_raw --fix-vios $cur_vio >@stdout
    }
    write_stage_tcl "$tmp_dir/iter_${iter}.tcl" $nxt_raw "
detailed_placement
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
    puts "=== ITER $iter REMAINING VIOLATORS: $nvio ==="
}

# Stage 7: Setup timing optimization (without BUFF00 buffering) + final violator polish if needed
set rt_def "$tmp_dir/pl_rt.def"
set rt_vio "$tmp_dir/vios_rt.log"
write_stage_tcl "$tmp_dir/repair_setup.tcl" $cur_def "
estimate_parasitics -placement
repair_timing -setup -setup_margin 3.0 -skip_buffering -verbose
detailed_placement
check_placement -verbose
estimate_parasitics -placement
report_check_types -corner slow -max_slew -max_capacitance -max_fanout -violators > \"$rt_vio\"
report_check_types -corner fast -max_slew -max_capacitance -max_fanout -violators >> \"$rt_vio\"
write_def \"$rt_def\"
"
exec openroad -exit "$tmp_dir/repair_setup.tcl" >@stdout
set cur_def $rt_def
set cur_vio $rt_vio
set nvio [count_vios $cur_vio]
puts "=== AFTER REPAIR_TIMING -SETUP VIOLATORS: $nvio ==="

for {set iter 1} {$iter <= 4 && $nvio > 0} {incr iter} {
    set nxt_raw "$tmp_dir/pl_postrt_${iter}_raw.def"
    set nxt_def "$tmp_dir/pl_postrt_${iter}_legal.def"
    set nxt_vio "$tmp_dir/vios_postrt_${iter}.log"
    exec python3 "$design_dir/3_src/optimize_buff_cp8d.py" $cur_def $nxt_raw --fix-vios $cur_vio >@stdout
    write_stage_tcl "$tmp_dir/postrt_${iter}.tcl" $nxt_raw "
detailed_placement
check_placement -verbose
estimate_parasitics -placement
report_check_types -corner slow -max_slew -max_capacitance -max_fanout -violators > \"$nxt_vio\"
report_check_types -corner fast -max_slew -max_capacitance -max_fanout -violators >> \"$nxt_vio\"
write_def \"$nxt_def\"
"
    exec openroad -exit "$tmp_dir/postrt_${iter}.tcl" >@stdout
    set cur_def $nxt_def
    set cur_vio $nxt_vio
    set nvio [count_vios $cur_vio]
    puts "=== POST-RT ITER $iter VIOLATORS: $nvio ==="
}

# Final report and save outputs
write_stage_tcl "$tmp_dir/final_pl.tcl" $cur_def "
check_placement -verbose
estimate_parasitics -placement
puts \"=== FINAL PLACEMENT TIMING (SLOW) ===\"
report_wns -max
report_tns -max
report_checks -corner slow -path_delay max -fields {slew cap fanout} -digits 2
report_check_types -corner slow -max_slew -max_capacitance -max_fanout -violators
write_def \"$res_dir/${design_name}_pl.def\"
write_db \"$res_dir/${design_name}_plcts.odb\"
"
exec openroad -exit "$tmp_dir/final_pl.tcl" >@stdout
puts "Success: Placement, repair_design, and repair_timing -setup completed."
