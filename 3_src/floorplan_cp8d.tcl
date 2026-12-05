read_liberty $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_typ.lib

read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.tech/openlane/digital_cp8d/lef/tech_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/core_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/pads_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/corner_cp8d.lef

read_verilog $::env(DESIGN_DIR)/4A_synthesis_netlist/$::env(DESIGN_NAME)_sys.v

link_design $::env(DESIGN_TOP_CELL_NAME)

initialize_floorplan -site $::env(PLACE_SITE) -die_area "$::env(DIE_AREA)" -core_area "$::env(CORE_AREA)"

# Delete alternating odd rows to provide 1-row horizontal routing channels and
# prevent base-layer DRC overlaps from cell boundary extensions (-3.5..+28.85um).
set block [[ord::get_db_block] getRows]
set count 0
foreach row $block {
    if { [expr $count % 2] != 0 } {
        odb::dbRow_destroy $row
    }
    incr count
}
puts "Custom Row Modification: Retained [llength [[ord::get_db_block] getRows]] active rows with 1-row routing channels."

# Create routing tracks and place all 44 I/O pins aligned with frame5mmx5mm pads
make_tracks metal1 -x_offset 0 -x_pitch 3.7 -y_offset 0 -y_pitch 3.7
make_tracks metal2 -x_offset 1.95 -x_pitch 3.9 -y_offset 0 -y_pitch 3.9

source $::env(DESIGN_DIR)/3_src/place_pins_cp8d.tcl

file mkdir "$::env(DESIGN_DIR)/runs/RUN/results/floorplan"
set output_def "$::env(DESIGN_DIR)/runs/RUN/results/floorplan/$::env(DESIGN_NAME).def"

write_def $output_def

puts "Success: Floorplan saved to results folder."
