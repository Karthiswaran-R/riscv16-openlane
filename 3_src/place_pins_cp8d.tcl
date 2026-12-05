# Pad-aligned pin placement for riscv16 (4300x4300 die placed at (350,350) inside frame5mmx5mm)
# Every core pin aligns directly with one of the 44 signal pads of frame5mmx5mm:
#   22 inputs  -> 22 SPAD00 pads (OUT1)
#   22 outputs -> 22 ASPAD00 pads (PADIN)

proc snap_track {val offset pitch} {
    set idx [expr {round(($val - $offset) / $pitch)}]
    return [expr {$offset + $idx * $pitch}]
}

# South edge (y = 0, metal2 vertical pins): x_core = x_pad - 350
foreach {pname xpad} {
    {bus_out[0]}   420.0
    {bus_in[0]}    870.6
    {bus_out[1]}  1120.0
    {bus_in[1]}   1570.6
    {bus_out[2]}  2170.0
    {bus_in[2]}   2620.6
    {bus_out[3]}  2870.0
    {bus_in[3]}   3670.6
    {bus_out[4]}  3920.0
    {bus_in[4]}   4370.6
    {bus_out[5]}  4620.0
} {
    set xc [snap_track [expr {$xpad - 350.0}] 1.95 3.9]
    place_pin -pin_name $pname -layer metal2 -location [list $xc 0] -pin_size {2.0 4.0} -force_to_die_boundary
}

# North edge (y = 4300, metal2 vertical pins): x_core = x_pad - 350
foreach {pname xpad} {
    {bus_out[11]}  420.0
    {bus_in[11]}   870.6
    {bus_out[12]} 1120.0
    {bus_in[12]}  1570.6
    {bus_out[13]} 2170.0
    {clk}         2620.6
    {bus_out[14]} 2870.0
    {rst_n}       3670.6
    {bus_out[15]} 3920.0
    {bus_in[13]}  4370.6
    {mem_read_out} 4620.0
} {
    set xc [snap_track [expr {$xpad - 350.0}] 1.95 3.9]
    place_pin -pin_name $pname -layer metal2 -location [list $xc 4300] -pin_size {2.0 4.0} -force_to_die_boundary
}

# West edge (x = 0, metal1 horizontal pins): y_core = y_pad - 350 (PAD34 clamped inside 4300 die)
foreach {pname ypad} {
    {bus_in[14]}       520.6
    {mem_write_out}    770.0
    {bus_in[15]}      1220.6
    {halt_out}        1470.0
    {in_sel}          2270.6
    {branch_taken_out} 2520.0
    {exec_en}         2970.6
    {zero_flag_out}   3570.0
    {out_sel[0]}      4020.6
    {reg_write_out}   4270.0
    {out_sel[1]}      4580.0
} {
    set yc [snap_track [expr {$ypad - 350.0}] 0.0 3.7]
    place_pin -pin_name $pname -layer metal1 -location [list 0 $yc] -pin_size {4.0 1.7} -force_to_die_boundary
}

# East edge (x = 4300, metal1 horizontal pins): y_core = y_pad - 350 (PAD22 clamped inside 4300 die)
foreach {pname ypad} {
    {bus_in[5]}    520.6
    {bus_out[6]}   770.0
    {bus_in[6]}   1220.6
    {bus_out[7]}  1470.0
    {bus_in[7]}   2270.6
    {bus_out[8]}  2520.0
    {bus_in[8]}   2970.6
    {bus_out[9]}  3570.0
    {bus_in[9]}   4020.6
    {bus_out[10]} 4270.0
    {bus_in[10]}  4580.0
} {
    set yc [snap_track [expr {$ypad - 350.0}] 0.0 3.7]
    place_pin -pin_name $pname -layer metal1 -location [list 4300 $yc] -pin_size {4.0 1.7} -force_to_die_boundary
}
