# Shared SDC constraints for riscv16 (SCL 0.8 um CP8D)
set clk_period 100.0
if {[info exists ::env(CLOCK_PERIOD)]} {
    set clk_period [expr {double($::env(CLOCK_PERIOD))}]
}

set clk_port [get_ports -quiet clk]
if {$clk_port != ""} {
    create_clock -name CLK -period $clk_period $clk_port
    set_clock_uncertainty -setup 0.5 [get_clocks CLK]
    set_clock_uncertainty -hold  0.5 [get_clocks CLK]

    set non_clk_inputs [all_inputs -no_clocks]
    # Reviewed tester/board IO constraints (replacing flat 10.0 ns placeholder):
    # Inputs: external t_CO_max + PCB/pad <= 10.0 ns; t_CO_min + min path >= 2.0 ns
    set_input_delay -clock CLK -max 10.0 $non_clk_inputs
    set_input_delay -clock CLK -min  2.0 $non_clk_inputs

    # Outputs: external setup + ASPAD00/PCB <= 10.0 ns; external hold 1.5 ns - 0.5 ns min skew => -1.0 ns
    set_output_delay -clock CLK -max 10.0 [all_outputs]
    set_output_delay -clock CLK -min -1.0 [all_outputs]

    set_driving_cell -lib_cell SPAD00 -pin OUT1 $non_clk_inputs
    set_load 0.033442 [all_outputs]
}
