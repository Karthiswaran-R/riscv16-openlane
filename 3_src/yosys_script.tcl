file mkdir $::env(DESIGN_DIR)/4A_synthesis_netlist
file mkdir $::env(DESIGN_DIR)/runs/RUN/results/synthesis
file mkdir $::env(DESIGN_DIR)/runs/RUN/reports/synthesis
file mkdir $::env(DESIGN_DIR)/runs/RUN/tmp/synthesis

set clk_period_ns 100.0
if {[info exists ::env(CLOCK_PERIOD)]} {
    set clk_period_ns [expr {double($::env(CLOCK_PERIOD))}]
}
# Budget combinational delay target (~35 ns delay-driven mapping in slow corner)
set abc_delay_ps [expr {int($clk_period_ns * 1000.0 * 0.35)}]
set constr_file "$::env(DESIGN_DIR)/3_src/abc.constr"

# Use slow-corner liberty if available in PDK, otherwise local typ liberty
set src_lib "$::env(DESIGN_DIR)/3_src/cp8d_core_typ.lib"
if {[info exists ::env(PDK_ROOT)] && [info exists ::env(PDK)]} {
    set max_lib "$::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_max.lib"
    if {[file exists $max_lib]} {
        set src_lib $max_lib
    }
}

# Create runtime filtered liberty in tmp/synthesis (do not modify PDK or repo liberty files)
# Exclude multi-output combinational cells (Yosys/ABC 0.9 bug) and XOR300
set lib_file "$::env(DESIGN_DIR)/runs/RUN/tmp/synthesis/synth_core.lib"
set fin [open $src_lib r]
set lib_txt [read $fin]
close $fin
foreach excl {DC2400 ADR100 CDRI00 CDRI01 XOR300 AOI400 MX4100 NND200 NOR200 AND200 OR2100 INVR00} {
    set pat "cell(${excl}) \{"
    set rep "cell(${excl}) \{\n    dont_use : true ;"
    set lib_txt [string map [list $pat $rep] $lib_txt]
}
set fout [open $lib_file w]
puts -nonewline $fout $lib_txt
close $fout

yosys read_liberty -lib $lib_file
yosys read_verilog $::env(DESIGN_DIR)/1_RTL/$::env(DESIGN_NAME).v
yosys hierarchy -top $::env(DESIGN_TOP_CELL_NAME)
yosys proc; yosys opt; yosys fsm; yosys opt; yosys memory; yosys opt
yosys techmap; yosys opt;
yosys dfflibmap -liberty $lib_file
yosys abc -liberty $lib_file -D $abc_delay_ps -constr $constr_file \
    -script "+read_constr,$constr_file;strash;ifraig;scorr;dc2;dretime;strash;dch,-f;map,{D};upsize,{D};stime,-p"
yosys opt; yosys clean;

# --- tie-cell insertion ---
yosys setundef -zero
yosys hilomap -hicell VDDCON TIEHI -locell VSSCON TIELO
yosys opt_clean
# ---------------------------

yosys tee -o $::env(DESIGN_DIR)/runs/RUN/reports/synthesis/stat.rpt stat -liberty $lib_file

yosys write_verilog $::env(DESIGN_DIR)/4A_synthesis_netlist/$::env(DESIGN_NAME)_sys.v
yosys write_verilog $::env(DESIGN_DIR)/runs/RUN/results/synthesis/$::env(DESIGN_NAME)_sys.v
