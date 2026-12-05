`timescale 1ns/1ps

module tb_riscv16;

    parameter integer CLK_HALF = 50;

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

    always #(CLK_HALF) clk = ~clk;

    reg [15:0] data_mem [0:63];
    reg [15:0] rom [0:63];
    integer j;
    integer test_errors = 0;

    // Instruction encoding helpers
    function [15:0] enc_r;
        input [2:0] rd, rs1, rs2, funct3;
        begin
            enc_r = {4'b0000, rd, rs1, rs2, funct3};
        end
    endfunction

    function [15:0] enc_i;
        input [3:0] op;
        input [2:0] rd, rs1;
        input signed [5:0] imm6;
        begin
            enc_i = {op, rd, rs1, imm6[5:0]};
        end
    endfunction

    function [15:0] enc_u;
        input [3:0] op;
        input [2:0] rd;
        input signed [8:0] imm9;
        begin
            enc_u = {op, rd, imm9[8:0]};
        end
    endfunction

    localparam [3:0] OP_RTYPE = 4'b0000,
                     OP_ADDI  = 4'b0001,
                     OP_ANDI  = 4'b0010,
                     OP_ORI   = 4'b0011,
                     OP_XORI  = 4'b0100,
                     OP_SLTI  = 4'b0101,
                     OP_LW    = 4'b0110,
                     OP_SW    = 4'b0111,
                     OP_BEQ   = 4'b1000,
                     OP_BNE   = 4'b1001,
                     OP_BLT   = 4'b1010,
                     OP_BGE   = 4'b1011,
                     OP_JAL   = 4'b1100,
                     OP_JALR  = 4'b1101,
                     OP_LUI   = 4'b1110,
                     OP_HALT  = 4'b1111;

    task check_eq;
        input [8*40-1:0] label;
        input [15:0] got;
        input [15:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s: expected 0x%04h (%0d), got 0x%04h (%0d)", label, exp, $signed(exp), got, $signed(got));
                test_errors = test_errors + 1;
            end
        end
    endtask

    task check_bit;
        input [8*40-1:0] label;
        input got;
        input exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] %0s: expected %b, got %b", label, exp, got);
                test_errors = test_errors + 1;
            end
        end
    endtask

    reg [15:0] cur_pc;
    reg [15:0] cur_inst;
    reg [15:0] mem_addr_lat;
    reg [15:0] mem_wdata_lat;
    reg        lw_phase2;
    reg [15:0] cur_alu;
    reg        cur_br, cur_rw, cur_halt;
    reg        last_zero;

    task step_cycle;
        begin
            out_sel = 2'b00;
            #10;
            cur_pc = bus_out;

            if (!lw_phase2) begin
                cur_inst = rom[cur_pc[5:0]];
                in_sel   = 1'b0;
                bus_in   = cur_inst;
                #10;

                if (mem_read_out) begin
                    out_sel = 2'b01;
                    #10;
                    mem_addr_lat = bus_out;
                    exec_en      = 1'b0;
                    @(posedge clk);
                    #5;
                    lw_phase2 = 1'b1;
                end else if (mem_write_out) begin
                    out_sel = 2'b01;
                    #10;
                    mem_addr_lat = bus_out;
                    out_sel = 2'b10;
                    #10;
                    mem_wdata_lat = bus_out;
                    exec_en = 1'b1;
                    @(posedge clk);
                    data_mem[mem_addr_lat[5:0]] <= mem_wdata_lat;
                    $display("[TIME %0t ns] SW: PC=%2d mem[%0d] <= 0x%04h", $time, cur_pc, mem_addr_lat[5:0], mem_wdata_lat);
                    #5;
                end else begin
                    out_sel = 2'b01;
                    #10;
                    cur_alu  = bus_out;
                    cur_br   = branch_taken_out;
                    cur_rw   = reg_write_out;
                    cur_halt = halt_out;
                    exec_en = 1'b1;
                    @(posedge clk);
                    #5;
                    last_zero = zero_flag_out;
                    $display("[CYCLE] PC:%2d | Inst:0x%04h | ALU:0x%04h | Z(reg):%b | Br:%b | RW:%b | Halt:%b",
                             cur_pc, cur_inst, cur_alu, last_zero, cur_br, cur_rw, cur_halt);
                end
            end else begin
                in_sel  = 1'b1;
                exec_en = 1'b1;
                bus_in  = data_mem[mem_addr_lat[5:0]];
                #10;
                $display("[LW2  ] PC:%2d | mem[%0d] => 0x%04h", cur_pc, mem_addr_lat[5:0], bus_in);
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
            rom[j]      = {OP_HALT, 12'h000};
        end

        // Comprehensive program covering ALL 16 opcodes + all 8 R-type funct3
        // Arithmetic & R0 protection
        rom[0]  = enc_i(OP_ADDI,  3'd0, 3'd0,  6'sd15);        // R0 = 15 (must remain 0!)
        rom[1]  = enc_i(OP_ADDI,  3'd1, 3'd0,  6'sd10);        // R1 = 10
        rom[2]  = enc_i(OP_ADDI,  3'd2, 3'd0, -6'sd5);         // R2 = -5 (0xFFFB)
        rom[3]  = enc_r(3'd3, 3'd1, 3'd2, 3'b000);             // ADD  R3 = 10 + (-5) = 5
        rom[4]  = enc_r(3'd4, 3'd1, 3'd2, 3'b001);             // SUB  R4 = 10 - (-5) = 15
        rom[5]  = enc_r(3'd5, 3'd1, 3'd1, 3'b001);             // SUB  R5 = 10 - 10 = 0 (zero!)
        rom[6]  = enc_r(3'd6, 3'd2, 3'd1, 3'b101);             // SLT  R6 = (-5 < 10) = 1
        rom[7]  = enc_r(3'd7, 3'd1, 3'd2, 3'b101);             // SLT  R7 = (10 < -5) = 0
        rom[8]  = enc_i(OP_SLTI,  3'd6, 3'd2,  6'sd0);         // SLTI R6 = (-5 < 0) = 1
        rom[9]  = enc_u(OP_LUI,   3'd7, 9'h0A5);               // LUI  R7 = 0x5280
        // Logic & Shifts
        rom[10] = enc_i(OP_ORI,   3'd5, 3'd0,  6'sd12);        // ORI  R5 = 0 | 12 = 0x000C
        rom[11] = enc_i(OP_ANDI,  3'd5, 3'd5,  6'sd10);        // ANDI R5 = 12 & 10 = 0x0008
        rom[12] = enc_i(OP_XORI,  3'd5, 3'd5,  6'sd3);         // XORI R5 = 8 ^ 3 = 0x000B
        rom[13] = enc_i(OP_ADDI,  3'd6, 3'd0,  6'sd4);         // R6 = 4
        rom[14] = enc_r(3'd5, 3'd5, 3'd6, 3'b110);             // SLL  R5 = 0x000B << 4 = 0x00B0
        rom[15] = enc_i(OP_ADDI,  3'd6, 3'd0,  6'sd2);         // R6 = 2
        rom[16] = enc_r(3'd5, 3'd5, 3'd6, 3'b111);             // SRL  R5 = 0x00B0 >> 2 = 0x002C (44)
        rom[17] = enc_r(3'd5, 3'd5, 3'd1, 3'b010);             // AND  R5 = 0x2C & 0x0A = 0x0008
        rom[18] = enc_r(3'd5, 3'd5, 3'd3, 3'b011);             // OR   R5 = 0x08 | 0x05 = 0x000D (13)
        rom[19] = enc_r(3'd5, 3'd5, 3'd4, 3'b100);             // XOR  R5 = 13 ^ 15 = 0x0002
        // Data transfer: SW & LW
        rom[20] = enc_i(OP_SW,    3'd7, 3'd3,  6'sd3);         // SW   R7 (0x5280) -> mem[R3(5)+3 = 8]
        rom[21] = enc_i(OP_SW,    3'd5, 3'd0,  6'sd4);         // SW   R5 (0x0002) -> mem[4]
        rom[22] = enc_i(OP_LW,    3'd6, 3'd3,  6'sd3);         // LW   R6 = mem[8] = 0x5280
        // Control flow: BEQ (not taken, taken), BNE (not taken, taken), BLT (signed), BGE (signed), JAL, JALR, HALT
        // Note: rs2 = inst[5:3] shares bits with imm6[5:3] (so rs2=0 -> off 0..7, rs2=1 -> off 8..15, rs2=4..7 -> negative off)
        rom[22] = enc_i(OP_LW,    3'd6, 3'd3,  6'sd3);         // LW   R6 = mem[8] = 0x5280
        rom[23] = {OP_BEQ, 3'd0, 3'd1, 3'd2, 3'd2};            // BEQ  R1(10), R2(-5) -> NOT taken -> PC=24
        rom[24] = {OP_BEQ, 3'd0, 3'd6, 3'd0, 3'd2};            // BEQ  R6(0x5280), R0(0) -> NOT taken -> PC=25
        rom[25] = enc_i(OP_ADDI,  3'd4, 3'd0,  6'sd0);         // R4 = 0
        rom[26] = {OP_BEQ, 3'd0, 3'd4, 3'd0, 3'd2};            // BEQ  R4(0), R0(0), +2 -> TAKEN -> PC=28
        rom[27] = enc_i(OP_ADDI,  3'd5, 3'd0,  6'sd31);        // SKIPPED!
        rom[28] = {OP_BNE, 3'd0, 3'd4, 3'd0, 3'd2};            // BNE  R4(0), R0(0) -> NOT taken -> PC=29
        rom[29] = {OP_BNE, 3'd0, 3'd2, 3'd1, 3'd2};            // BNE  R2(-5), R1(10), +10 -> TAKEN -> PC=39
        rom[30] = enc_i(OP_ADDI,  3'd5, 3'd0,  6'sd31);        // SKIPPED!
        // Backward target at PC=34..37 jumped to from PC=41
        rom[34] = enc_i(OP_ADDI,  3'd4, 3'd4,  6'sd1);         // R4 = 1 (executed via backward BLT)
        rom[35] = {OP_BGE, 3'd0, 3'd1, 3'd1, 3'd0};            // BGE  R1(10) >= R1(10), +8 -> TAKEN -> PC=43
        rom[36] = enc_i(OP_ADDI,  3'd5, 3'd0,  6'sd31);        // SKIPPED!
        // Continuation from PC=29 (PC=39)
        rom[39] = {OP_BLT, 3'd0, 3'd1, 3'd2, 3'd2};            // BLT  R1(10) < R2(-5) FALSE -> PC=40
        rom[40] = {OP_BGE, 3'd0, 3'd2, 3'd1, 3'd2};            // BGE  R2(-5) >= R1(10) FALSE -> PC=41
        rom[41] = {OP_BLT, 3'd0, 3'd2, 3'd7, 3'd1};            // BLT  R2(-5) < R7(0x5280) TRUE, off=6'b111001=-7 -> PC=34
        rom[42] = enc_i(OP_ADDI,  3'd5, 3'd0,  6'sd31);        // SKIPPED!
        rom[43] = enc_u(OP_JAL,   3'd4, 9'sd2);                // JAL  R4 = 44, jump PC=45
        rom[44] = enc_i(OP_ADDI,  3'd5, 3'd0,  6'sd31);        // SKIPPED!
        rom[45] = enc_i(OP_ADDI,  3'd3, 3'd0,  6'sd20);        // R3 = 20
        rom[46] = enc_i(OP_JALR,  3'd6, 3'd3,  6'sd29);        // JALR R6 = 47, jump PC = 20+29 = 49
        rom[47] = enc_i(OP_ADDI,  3'd5, 3'd0,  6'sd31);        // SKIPPED!
        rom[49] = enc_i(OP_SW,    3'd4, 3'd0,  6'sd10);        // SW   R4 (44) -> mem[10] (verify JAL link)
        rom[50] = enc_i(OP_SW,    3'd6, 3'd0,  6'sd11);        // SW   R6 (47) -> mem[11] (verify JALR link)
        rom[51] = enc_i(OP_SW,    3'd5, 3'd0,  6'sd12);        // SW   R5 (2)  -> mem[12] (verify skipped blocks never ran)
        rom[52] = enc_i(OP_SW,    3'd0, 3'd0,  6'sd13);        // SW   R0 (0)  -> mem[13] (verify R0=0)
        rom[53] = {OP_HALT, 12'h000};                          // HALT at PC=53

        clk       = 0;
        rst_n     = 0;
        in_sel    = 0;
        exec_en   = 0;
        out_sel   = 2'b00;
        bus_in    = 16'h0000;
        lw_phase2 = 0;

        #120;
        @(negedge clk);
        rst_n = 1;

        repeat (48) begin
            step_cycle();
            // Verify registered zero_flag_out after posedge clk
            if (cur_pc == 16'd5) check_bit("PC5 zero_flag (registered)", last_zero, 1'b1);
            if (cur_pc == 16'd4) check_bit("PC4 zero_flag (registered)", last_zero, 1'b0);
            if (cur_pc == 16'd7) check_bit("PC7 zero_flag (SLT=0)",      last_zero, 1'b1);
            if (cur_pc == 16'd6) check_bit("PC6 zero_flag (SLT=1)",      last_zero, 1'b0);
        end

        $display("\n============================================================");
        $display(" Self-Test Verification");
        $display("============================================================");
        check_eq("mem[8] (LUI/SW)",   data_mem[8],  16'h5280);
        check_eq("mem[4] (ALU/Logic)",data_mem[4],  16'h0002);
        check_eq("mem[10] (JAL link)",data_mem[10], 16'd44);
        check_eq("mem[11] (JALR lnk)",data_mem[11], 16'd47);
        check_eq("mem[12] (skip chk)",data_mem[12], 16'h0002);
        check_eq("mem[13] (R0 == 0)", data_mem[13], 16'h0000);
        if (test_errors == 0) begin
            $display("[PASS] Arithmetic, Logic/Shift, Memory (LW/SW), Branches (BEQ/BNE/BLT/BGE), Jumps (JAL/JALR), R0=0, and Registered zero_flag_out all verified!");
        end

        out_sel = 2'b00; #10;
        check_eq("Final PC", bus_out, 16'd53);
        check_bit("Final halt_out", halt_out, 1'b1);

        // Also test out_sel = 2'b11 (inst_in)
        bus_in = 16'hABCD; in_sel = 1'b0; out_sel = 2'b11; #10;
        check_eq("out_sel=11 inst_in", bus_out, 16'hABCD);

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
