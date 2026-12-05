`timescale 1ns/1ps

module tb_riscv16;

    reg         clk;
    reg         rst_n;
    reg         in_sel;
    reg         exec_en;
    reg  [1:0]  out_sel;
    reg  [15:0] bus_in;

    wire [15:0] bus_out;
    wire        mem_read_out;
    wire        mem_write_out;
    wire        halt_out;
    wire        branch_taken_out;
    wire        zero_flag_out;
    wire        reg_write_out;

    // Instantiate UUT (44-signal-pad interface)
    riscv16 uut (
        .clk(clk),
        .rst_n(rst_n),
        .in_sel(in_sel),
        .exec_en(exec_en),
        .out_sel(out_sel),
        .bus_in(bus_in),
        .bus_out(bus_out),
        .mem_read_out(mem_read_out),
        .mem_write_out(mem_write_out),
        .halt_out(halt_out),
        .branch_taken_out(branch_taken_out),
        .zero_flag_out(zero_flag_out),
        .reg_write_out(reg_write_out)
    );

    // Clock generator: 100ns period (10 MHz)
    always #50 clk = ~clk;

    // Data Memory Model (64 words)
    reg [15:0] data_mem [0:63];
    integer j;

    function [15:0] inst_rom;
        input [15:0] pc_addr;
        begin
            case (pc_addr)
                16'd0:  inst_rom = 16'h120a; // ADDI R1, R0, 10
                16'd1:  inst_rom = 16'h1414; // ADDI R2, R0, 20
                16'd2:  inst_rom = 16'h0650; // ADD  R3, R1, R2  (R3 = 30)
                16'd3:  inst_rom = 16'h0891; // SUB  R4, R2, R1  (R4 = 10)
                16'd4:  inst_rom = 16'h0a52; // AND  R5, R1, R2  (R5 = 0)
                16'd5:  inst_rom = 16'h0c53; // OR   R6, R1, R2  (R6 = 30)
                16'd6:  inst_rom = 16'h0e54; // XOR  R7, R1, R2  (R7 = 30)
                16'd7:  inst_rom = 16'h7604; // SW   R3, R0, 4   (mem[4] = 30)
                16'd8:  inst_rom = 16'h6804; // LW   R4, R0, 4   (R4 = mem[4] = 30)
                16'd9:  inst_rom = 16'h8702; // BEQ  R3, R4, +2  (Branch taken to PC=11)
                16'd10: inst_rom = 16'h1a1f; // ADDI R5, R0, 31  (SHOULD BE SKIPPED)
                16'd11: inst_rom = 16'h1c2a; // ADDI R6, R0, 42  (Branch Target)
                16'd12: inst_rom = 16'hc202; // JAL  R1, +2      (Jump to PC=14, R1=13)
                16'd13: inst_rom = 16'h1e1f; // ADDI R7, R0, 31  (SHOULD BE SKIPPED)
                16'd14: inst_rom = 16'hf000; // HALT
                default: inst_rom = 16'hf000; // HALT
            endcase
        end
    endfunction

    reg [15:0] cur_pc;
    reg [15:0] cur_inst;
    reg [15:0] mem_addr_lat;
    reg [15:0] mem_wdata_lat;
    reg        lw_phase2;
    integer    test_errors = 0;

    task step_cycle;
        begin
            out_sel = 2'b00;
            #5;
            cur_pc = bus_out;

            if (!lw_phase2) begin
                cur_inst = inst_rom(cur_pc);
                in_sel   = 1'b0;
                bus_in   = cur_inst;
                #5;

                if (mem_read_out) begin
                    out_sel = 2'b01;
                    #5;
                    mem_addr_lat = bus_out;
                    exec_en      = 1'b0;
                    @(posedge clk);
                    #5;
                    lw_phase2 = 1'b1;
                end else if (mem_write_out) begin
                    out_sel = 2'b01;
                    #5;
                    mem_addr_lat = bus_out;
                    out_sel = 2'b10;
                    #5;
                    mem_wdata_lat = bus_out;
                    exec_en = 1'b1;
                    @(posedge clk);
                    data_mem[mem_addr_lat[5:0]] <= mem_wdata_lat;
                    $display("[TIME %0t ns] MEM WRITE: Address = 0x%04h, Data = 0x%04h (%0d)",
                             $time, mem_addr_lat, mem_wdata_lat, mem_wdata_lat);
                    #5;
                end else begin
                    out_sel = 2'b01;
                    #5;
                    $display("[CYCLE] PC: 0x%04h (%2d) | Inst: 0x%04h | ALU_Out: 0x%04h | Z: %b | Br: %b | Halt: %b",
                             cur_pc, cur_pc, cur_inst, bus_out, zero_flag_out, branch_taken_out, halt_out);
                    exec_en = 1'b1;
                    @(posedge clk);
                    #5;
                end
            end else begin
                in_sel  = 1'b1;
                exec_en = 1'b1;
                bus_in  = data_mem[mem_addr_lat[5:0]];
                #5;
                $display("[CYCLE-LW2] PC: 0x%04h (%2d) | MemAddr: 0x%04h | MemData: 0x%04h",
                         cur_pc, cur_pc, mem_addr_lat, bus_in);
                @(posedge clk);
                #5;
                lw_phase2 = 1'b0;
            end
        end
    endtask

    initial begin
        $dumpfile("riscv16_waves.vcd");
        $dumpvars(0, tb_riscv16);

        for (j = 0; j < 64; j = j + 1) begin
            data_mem[j] = 16'h0000;
        end

        clk       = 0;
        rst_n     = 0;
        in_sel    = 0;
        exec_en   = 0;
        out_sel   = 2'b00;
        bus_in    = 16'h0000;
        lw_phase2 = 0;

        $display("============================================================");
        $display(" Starting Simulation: 44-Pad Multiplexed riscv16");
        $display(" Technology: SCL CP8D (0.8um Digital PDK)");
        $display("============================================================");

        #150;
        @(negedge clk);
        rst_n = 1;
        $display("[TIME %0t ns] Reset released. Beginning instruction fetch...", $time);

        repeat (20) begin
            step_cycle();
        end

        $display("\n============================================================");
        $display(" Execution Complete. Performing Self-Test Verification...");
        $display("============================================================");

        if (data_mem[4] === 16'd30) begin
            $display("[PASS] Memory Test: mem[4] = 0x%04h (%0d)", data_mem[4], data_mem[4]);
        end else begin
            $display("[FAIL] Memory Test: Expected mem[4] = 30, Got 0x%04h", data_mem[4]);
            test_errors = test_errors + 1;
        end

        out_sel = 2'b00;
        #25;
        if (bus_out === 16'd14 && halt_out === 1'b1) begin
            $display("[PASS] Control Flow: Core halted at expected PC = %0d (halt_out=%b)", bus_out, halt_out);
        end else begin
            $display("[FAIL] Control Flow: Expected PC = 14 & halt_out = 1, Got PC = %0d & halt_out = %b", bus_out, halt_out);
            test_errors = test_errors + 1;
        end

        $display("============================================================");
        if (test_errors == 0) begin
            $display("   *** ALL TESTBENCH CHECKS PASSED SUCCESSFULLY! ***");
        end else begin
            $display("   *** TESTBENCH FAILED WITH %0d ERRORS ***", test_errors);
        end
        $display("============================================================\n");

        $finish;
    end

endmodule
