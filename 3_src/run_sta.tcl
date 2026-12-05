# ----------------------------------------------------------------------------
# OpenROAD Static Timing Analysis (STA) Script for SCL 0.8um Process
# ----------------------------------------------------------------------------

read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.tech/openlane/digital_cp8d/lef/tech_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/core_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/pads_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/corner_cp8d.lef

read_liberty $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_typ.lib
read_liberty $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_pads_typ.lib

read_verilog "$::env(DESIGN_DIR)/runs/RUN/results/routing/$::env(DESIGN_NAME)_rt_sim.v"

link_design $::env(DESIGN_TOP_CELL_NAME)

read_spef "$::env(DESIGN_DIR)/runs/RUN/results/spef/$::env(DESIGN_NAME)_rt.spef"

set clk_port [get_ports -quiet clk]
if { $clk_port != "" } {
    create_clock -name CLK -period $::env(CLOCK_PERIOD) [get_ports clk]
    set_propagated_clock [all_clocks]
    set_clock_uncertainty 0.5 [get_clocks CLK]
    set non_clk_inputs [all_inputs -no_clocks]
    set_input_delay -clock CLK 10.0 $non_clk_inputs
    set_output_delay -clock CLK 10.0 [all_outputs]
    set_driving_cell -lib_cell SPAD00 -pin OUT1 $non_clk_inputs
    set_load 0.033442 [all_outputs]
} else {
    create_clock -name V_CLK -period $::env(CLOCK_PERIOD)
    set_input_delay -clock V_CLK 10.0 [all_inputs]
    set_output_delay -clock V_CLK 10.0 [all_outputs]
    set_driving_cell -lib_cell SPAD00 -pin OUT1 [all_inputs]
    set_load 0.033442 [all_outputs]
}

check_setup -verbose

file mkdir "$::env(DESIGN_DIR)/runs/RUN/results/sta"
file mkdir "$::env(DESIGN_DIR)/runs/RUN/reports/sta"

report_checks -path_delay min_max -format full_clock_expanded > "$::env(DESIGN_DIR)/runs/RUN/results/sta/timing_report.txt"
report_checks -path_delay min_max -format full_clock_expanded > "$::env(DESIGN_DIR)/runs/RUN/reports/sta/timing_report.rpt"
report_tns > "$::env(DESIGN_DIR)/runs/RUN/results/sta/tns_report.txt"
report_wns > "$::env(DESIGN_DIR)/runs/RUN/results/sta/wns_report.txt"
report_power > "$::env(DESIGN_DIR)/runs/RUN/reports/sta/power.rpt"
report_design_area > "$::env(DESIGN_DIR)/runs/RUN/reports/sta/area.rpt"

write_sdf "$::env(DESIGN_DIR)/runs/RUN/results/sta/$::env(DESIGN_NAME)_rt.sdf"
puts "Success: Static Timing Analysis and SDF generation completed."
