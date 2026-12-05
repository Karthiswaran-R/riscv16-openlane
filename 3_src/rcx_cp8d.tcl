# ----------------------------------------------------------------------------
# OpenROAD RCX Extraction Script for SCL 0.8um Process
# ----------------------------------------------------------------------------

read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.tech/openlane/digital_cp8d/lef/tech_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/core_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/pads_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/corner_cp8d.lef

read_def "$::env(DESIGN_DIR)/runs/RUN/results/routing/$::env(DESIGN_NAME)_rt.def"

set rcx_rules "$::env(DESIGN_DIR)/3_src/scl800.rcx.lib"
define_process_corner -ext_model_index 0 $rcx_rules
set_extraction_rules_file $rcx_rules

extract_parasitics -lef_res

file mkdir "$::env(DESIGN_DIR)/runs/RUN/results/spef"

write_spef "$::env(DESIGN_DIR)/runs/RUN/results/spef/$::env(DESIGN_NAME)_rt.spef"
puts "Success: Parasitics extraction (SPEF) completed."
