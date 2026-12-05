# pdn_cp8d.tcl for VDD & GROUND straps + 8 pad-ring trunks

read_liberty $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lib/cp8d_core_typ.lib

read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.tech/openlane/digital_cp8d/lef/tech_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/core_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/pads_cp8d.lef
read_lef $::env(PDK_ROOT)/$::env(PDK)/libs.ref/digital_cp8d/lef/corner_cp8d.lef

read_def "$::env(DESIGN_DIR)/runs/RUN/results/floorplan/$::env(DESIGN_NAME).def"

add_global_connection -net VDD -pin_pattern VDD -power
add_global_connection -net GROUND -pin_pattern GROUND -ground

global_connect

set_voltage_domain -name CORE -power VDD -ground GROUND
define_pdn_grid -name "Core_1" -voltage_domain CORE -pins "metal2"
set_pdnsim_net_voltage -net VDD -voltage 5.0
set_pdnsim_net_voltage -net GROUND -voltage 0.0

add_pdn_stripe -grid "Core_1" -layer metal1 -width 7.0 -followpins -extend_to_core_ring
add_pdn_stripe -grid "Core_1" -layer metal2 -width 12.0 -spacing 6.0 -pitch 1400.0 -offset 700.0 -extend_to_core_ring
add_pdn_connect -grid "Core_1" -layers {"metal1" "metal2"}
add_pdn_ring -grid "Core_1" -layer {"metal1" "metal2"} -widths "30 30" -spacings "3 3" -core_offsets "30 30"

pdngen

# Add 8 power/ground pad-port trunks extending from PDN rings to the 4300x4300 die edges,
# aligned with the 4 PVDD01 and 4 PVSS01 pads in frame5mmx5mm (offset (350,350)).
set blk [ord::get_db_block]
set tech [ord::get_db_tech]
set m1 [$tech findLayer metal1]
set m2 [$tech findLayer metal2]
set via_ring [$blk findVia M2_M1_10_10_3000_3000]

set vdd_sw [lindex [[$blk findNet VDD] getSWires] 0]
set gnd_sw [lindex [[$blk findNet GROUND] getSWires] 0]

# S PVDD01 (x=2815..2910 um), N PVDD01 (x=1415..1510 um) -> connect to VDD M1 rings
odb::dbSBox_create $vdd_sw $m2 2815000 0       2910000 89100   STRIPE
odb::dbSBox_create $vdd_sw $via_ring 2862500 74100 STRIPE
odb::dbSBox_create $vdd_sw $m2 1415000 4195050 1510000 4300000 STRIPE
odb::dbSBox_create $vdd_sw $via_ring 1462500 4210050 STRIPE
# W PVDD01 (y=1415..1510 um), E PVDD01 (y=2815..2910 um) -> connect directly to VDD M2 rings
odb::dbSBox_create $vdd_sw $m2 0       1415000 89100   1510000 STRIPE
odb::dbSBox_create $vdd_sw $m2 4212600 2815000 4300000 2910000 STRIPE

# S PVSS01 (x=1435..1485 um), N PVSS01 (x=2835..2885 um) -> M2 over VDD M1 ring to GROUND M1 ring
odb::dbSBox_create $gnd_sw $m2 1435000 0       1485000 122100  STRIPE
odb::dbSBox_create $gnd_sw $via_ring 1460000 107100 STRIPE
odb::dbSBox_create $gnd_sw $m2 2835000 4162050 2885000 4300000 STRIPE
odb::dbSBox_create $gnd_sw $via_ring 2860000 4177050 STRIPE
# W PVSS01 (y=2835..2885 pad, M1 trunk y=2830..2856 covering GROUND followpin y=2835.7..2842.7
# while staying >=5um clear of VDD followpins at y=2810.35..2817.35 and y=2861.05..2868.05)
# and E PVSS01 (y=1435..1485 pad, M1 trunk y=1454..1486 covering GROUND followpin y=1466.8..1473.8
# while staying >=5.5um clear of VDD followpins at y=1441.45..1448.45 and y=1492.15..1499.15)
set via_fpin [$blk findVia M2_M1_2_10_3000_3000]
odb::dbSBox_create $gnd_sw $m1 0       2830000 122100  2856000 STRIPE
odb::dbSBox_create $gnd_sw $via_fpin 107100 2849000 STRIPE
odb::dbSBox_create $gnd_sw $m1 4179600 1454000 4300000 1486000 STRIPE
odb::dbSBox_create $gnd_sw $via_fpin 4194600 1460500 STRIPE
odb::dbSBox_create $gnd_sw $via_fpin 4194600 1480100 STRIPE

write_def $::env(DESIGN_DIR)/runs/RUN/results/floorplan/$::env(DESIGN_NAME)_pdn.def
puts "Success: PDN generated successfully."
