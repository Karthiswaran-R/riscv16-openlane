# ----------------------------------------------------------------------------
# OpenROAD Routing Script for SCL 0.8um Process
# ----------------------------------------------------------------------------

read_liberty $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_typ.lib

read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.tech/openlane/digital_cp8d/lef/tech_cp8d.lef
read_lef $::env(DESIGN_DIR)/3_src/core_cp8d_routing.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/pads_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/corner_cp8d.lef

read_def "$::env(DESIGN_DIR)/runs/RUN/results/cts/$::env(DESIGN_NAME)_plcts.def"

# Fix any non-special nets that were assigned POWER or GROUND sigType (defensive safeguard)
set block [[[ord::get_db] getChip] getBlock]
foreach net [$block getNets] {
    if { [$net isSpecial] == 0 } {
        if { [$net getSigType] == "GROUND" || [$net getSigType] == "POWER" } {
            puts "Fixing non-special net [$net getName] from [$net getSigType] to SIGNAL"
            $net setSigType "SIGNAL"
        }
    }
}

set_thread_count 6

if { [llength [$block getTrackGrids]] == 0 } {
    make_tracks metal1 -x_offset 0 -x_pitch 3.7 -y_offset 0 -y_pitch 3.7
    make_tracks metal2 -x_offset 1.95 -x_pitch 3.9 -y_offset 0 -y_pitch 3.9
}

# Re-apply exact pad-aligned pin positions on all 4 edges
foreach bterm [$block getBTerms] {
    if { [$bterm getSigType] == "SIGNAL" } {
        foreach bpin [$bterm getBPins] {
            odb::dbBPin_destroy $bpin
        }
    }
}
source $::env(DESIGN_DIR)/3_src/place_pins_cp8d.tcl

# Routing layer settings
set_global_routing_layer_adjustment metal1 0
set_global_routing_layer_adjustment metal2 0

# Restricted layers
set_routing_layers -signal metal1-metal2 -clock metal1-metal2

# Global routing (FastRoute respects metal1 cell/PDN obstructions; allow up to 200 congestion iterations for 3D layer assignment)
global_route -congestion_iterations 200 -allow_congestion -verbose -critical_nets_percentage 0

file mkdir "$::env(DESIGN_DIR)/runs/RUN/results/routing"

# Detailed routing
detailed_route \
    -output_drc "$::env(DESIGN_DIR)/runs/RUN/results/routing/drc.rpt" \
    -drc_report_iter_step 10 \
    -verbose 1

file mkdir "$::env(DESIGN_DIR)/runs/RUN/reports/routing"
check_antennas -verbose -report_file "$::env(DESIGN_DIR)/runs/RUN/reports/routing/antenna.rpt"

# Write outputs
write_def "$::env(DESIGN_DIR)/runs/RUN/results/routing/$::env(DESIGN_NAME)_rt.def"

write_verilog -include_pwr_gnd "$::env(DESIGN_DIR)/runs/RUN/results/routing/$::env(DESIGN_NAME)_rt_pwr.v"

write_verilog -remove_cells {FILLER1 FILLER2 FILLER3 FILLER4 FILLER5 FILLER6 CORNER} "$::env(DESIGN_DIR)/runs/RUN/results/routing/$::env(DESIGN_NAME)_rt_sim.v"

puts "Success: Routing completed."
