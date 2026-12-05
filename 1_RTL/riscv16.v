`timescale 1ns/1ps

module riscv16 (
    input         clk,
    input         rst_n,
    input         in_sel,          // 0: bus_in = instruction, 1: bus_in = mem_data_in
    input         exec_en,         // 1: execute & update PC/regs/zero_flag; 0: latch inst_reg when in_sel==0
    input  [1:0]  out_sel,         // 00: pc, 01: alu_result, 10: mem_data_out, 11: active_inst
    input  [15:0] bus_in,          // Shared 16-bit input bus (inst_in / mem_data_in)
    output [15:0] bus_out,         // Multiplexed 16-bit output bus
    output        mem_read_out,
    output        mem_write_out,
    output        halt_out,
    output        branch_taken_out,
    output        zero_flag_out,
    output        reg_write_out
);

    // Latched instruction register for 2-phase load (OP_LW) when bus_in carries mem_data_in
    reg [15:0] inst_reg;

    // Duplicate high-fanout in_sel across lower/upper instruction bytes
    (* keep = "true" *) wire in_sel_lo;
    (* keep = "true" *) wire in_sel_hi;
    assign in_sel_lo = in_sel;
    assign in_sel_hi = in_sel;

    wire [15:0] inst_in;
    assign inst_in[7:0]  = in_sel_lo ? inst_reg[7:0]  : bus_in[7:0];
    assign inst_in[15:8] = in_sel_hi ? inst_reg[15:8] : bus_in[15:8];

    wire [15:0] mem_data_in = bus_in;

    // Instruction fields
    wire [3:0]  opcode = inst_in[15:12];
    wire [2:0]  rd     = inst_in[11:9];
    wire [2:0]  rs1    = inst_in[8:6];
    wire [2:0]  rs2    = inst_in[5:3];
    wire [2:0]  funct3 = inst_in[2:0];
    wire [5:0]  imm6   = inst_in[5:0];
    wire [8:0]  imm9   = inst_in[8:0];

    // Sign extensions
    wire [15:0] imm6_ext = {{10{imm6[5]}}, imm6};
    wire [15:0] imm9_ext = {{7{imm9[8]}}, imm9};

    // Opcode parameters
    localparam [3:0] OP_RTYPE = 4'b0000;
    localparam [3:0] OP_ADDI  = 4'b0001;
    localparam [3:0] OP_ANDI  = 4'b0010;
    localparam [3:0] OP_ORI   = 4'b0011;
    localparam [3:0] OP_XORI  = 4'b0100;
    localparam [3:0] OP_SLTI  = 4'b0101;
    localparam [3:0] OP_LW    = 4'b0110;
    localparam [3:0] OP_SW    = 4'b0111;
    localparam [3:0] OP_BEQ   = 4'b1000;
    localparam [3:0] OP_BNE   = 4'b1001;
    localparam [3:0] OP_BLT   = 4'b1010;
    localparam [3:0] OP_BGE   = 4'b1011;
    localparam [3:0] OP_JAL   = 4'b1100;
    localparam [3:0] OP_JALR  = 4'b1101;
    localparam [3:0] OP_LUI   = 4'b1110;
    localparam [3:0] OP_HALT  = 4'b1111;

    // Registers: R0 hardwired to 0, R1..R7
    reg [15:0] reg_file [1:7];
    reg [15:0] pc;
    reg        zero_flag_reg;

    // Duplicate high-fanout register-file read selects across lower/upper bytes
    (* keep = "true" *) wire [2:0] rs1_lo;
    (* keep = "true" *) wire [2:0] rs1_hi;
    (* keep = "true" *) wire [2:0] rs2_lo;
    (* keep = "true" *) wire [2:0] rs2_hi;
    assign rs1_lo = rs1;
    assign rs1_hi = rs1;
    assign rs2_lo = rs2;
    assign rs2_hi = rs2;

    wire [15:0] rdata1;
    assign rdata1[7:0]  = (rs1_lo == 3'b000) ? 8'h00 : reg_file[rs1_lo][7:0];
    assign rdata1[15:8] = (rs1_hi == 3'b000) ? 8'h00 : reg_file[rs1_hi][15:8];

    wire [15:0] rdata2;
    assign rdata2[7:0]  = (rs2_lo == 3'b000) ? 8'h00 : reg_file[rs2_lo][7:0];
    assign rdata2[15:8] = (rs2_hi == 3'b000) ? 8'h00 : reg_file[rs2_hi][15:8];

    // For SW, the store data comes from inst_in[11:9]
    wire [15:0] wdata_store = (rd == 3'b000) ? 16'h0000 : reg_file[rd];

    // ALU Operand Selection (duplicated select for lower/upper bytes)
    wire is_imm = (opcode == OP_ADDI) || (opcode == OP_ANDI) || (opcode == OP_ORI) ||
                  (opcode == OP_XORI) || (opcode == OP_SLTI) || (opcode == OP_LW)   ||
                  (opcode == OP_SW);

    (* keep = "true" *) wire is_imm_lo;
    (* keep = "true" *) wire is_imm_hi;
    assign is_imm_lo = is_imm;
    assign is_imm_hi = is_imm;

    wire [15:0] alu_b;
    assign alu_b[7:0]  = is_imm_lo ? imm6_ext[7:0]  : rdata2[7:0];
    assign alu_b[15:8] = is_imm_hi ? imm6_ext[15:8] : rdata2[15:8];

    // Shared parallel-prefix Kogge-Stone 16-bit Adder and Subtractor (cuts 16-bit carry depth from 16 -> 4)
    wire [15:0] add_g0 = rdata1 & alu_b;
    wire [15:0] add_p0 = rdata1 ^ alu_b;
    wire [15:0] add_g1, add_p1, add_g2, add_p2, add_g3, add_p3, add_g4;
    genvar ks_i;
    generate
        for (ks_i = 0; ks_i < 16; ks_i = ks_i + 1) begin : gen_ks_add
            if (ks_i >= 1) begin : g_d1
                assign add_g1[ks_i] = add_g0[ks_i] | (add_p0[ks_i] & add_g0[ks_i - 1]);
                assign add_p1[ks_i] = add_p0[ks_i] & add_p0[ks_i - 1];
            end else begin : g_d1z
                assign add_g1[ks_i] = add_g0[ks_i];
                assign add_p1[ks_i] = 1'b0;
            end
            if (ks_i >= 2) begin : g_d2
                assign add_g2[ks_i] = add_g1[ks_i] | (add_p1[ks_i] & add_g1[ks_i - 2]);
                assign add_p2[ks_i] = add_p1[ks_i] & add_p1[ks_i - 2];
            end else begin : g_d2z
                assign add_g2[ks_i] = add_g1[ks_i];
                assign add_p2[ks_i] = 1'b0;
            end
            if (ks_i >= 4) begin : g_d4
                assign add_g3[ks_i] = add_g2[ks_i] | (add_p2[ks_i] & add_g2[ks_i - 4]);
                assign add_p3[ks_i] = add_p2[ks_i] & add_p2[ks_i - 4];
            end else begin : g_d4z
                assign add_g3[ks_i] = add_g2[ks_i];
                assign add_p3[ks_i] = 1'b0;
            end
            if (ks_i >= 8) begin : g_d8
                assign add_g4[ks_i] = add_g3[ks_i] | (add_p3[ks_i] & add_g3[ks_i - 8]);
            end else begin : g_d8z
                assign add_g4[ks_i] = add_g3[ks_i];
            end
        end
    endgenerate
    wire [15:0] add_res = {add_p0[15:1] ^ add_g4[14:0], add_p0[0]};

    wire [15:0] sub_b_inv = ~alu_b;
    wire [15:0] sub_px    = rdata1 ^ sub_b_inv;
    wire [15:0] sub_g0    = {rdata1[15:1] & sub_b_inv[15:1], rdata1[0] | sub_b_inv[0]};
    wire [15:0] sub_p0    = {sub_px[15:1], 1'b0};
    wire [15:0] sub_g1, sub_p1, sub_g2, sub_p2, sub_g3, sub_p3, sub_g4;
    generate
        for (ks_i = 0; ks_i < 16; ks_i = ks_i + 1) begin : gen_ks_sub
            if (ks_i >= 1) begin : g_d1
                assign sub_g1[ks_i] = sub_g0[ks_i] | (sub_p0[ks_i] & sub_g0[ks_i - 1]);
                assign sub_p1[ks_i] = sub_p0[ks_i] & sub_p0[ks_i - 1];
            end else begin : g_d1z
                assign sub_g1[ks_i] = sub_g0[ks_i];
                assign sub_p1[ks_i] = 1'b0;
            end
            if (ks_i >= 2) begin : g_d2
                assign sub_g2[ks_i] = sub_g1[ks_i] | (sub_p1[ks_i] & sub_g1[ks_i - 2]);
                assign sub_p2[ks_i] = sub_p1[ks_i] & sub_p1[ks_i - 2];
            end else begin : g_d2z
                assign sub_g2[ks_i] = sub_g1[ks_i];
                assign sub_p2[ks_i] = 1'b0;
            end
            if (ks_i >= 4) begin : g_d4
                assign sub_g3[ks_i] = sub_g2[ks_i] | (sub_p2[ks_i] & sub_g2[ks_i - 4]);
                assign sub_p3[ks_i] = sub_p2[ks_i] & sub_p2[ks_i - 4];
            end else begin : g_d4z
                assign sub_g3[ks_i] = sub_g2[ks_i];
                assign sub_p3[ks_i] = 1'b0;
            end
            if (ks_i >= 8) begin : g_d8
                assign sub_g4[ks_i] = sub_g3[ks_i] | (sub_p3[ks_i] & sub_g3[ks_i - 8]);
            end else begin : g_d8z
                assign sub_g4[ks_i] = sub_g3[ks_i];
            end
        end
    endgenerate
    wire [15:0] sub_res = {sub_px[15:1] ^ sub_g4[14:0], ~sub_px[0]};
    wire [15:0] and_res = rdata1 & alu_b;
    wire [15:0] or_res  = rdata1 | alu_b;
    wire [15:0] xor_res = rdata1 ^ alu_b;
    wire [15:0] sll_res = rdata1 << alu_b[3:0];
    wire [15:0] srl_res = rdata1 >> alu_b[3:0];
    wire [15:0] lui_res = {imm9, 7'b0000000};

    wire eq_ab = (xor_res == 16'h0000);
    // Reuse 16-bit subtractor sub_res = rdata1 - alu_b for signed less-than:
    // if signs differ, rdata1 < alu_b iff rdata1[15]==1; if signs match, sub_res never overflows
    wire lt_ab = (rdata1[15] ^ alu_b[15]) ? rdata1[15] : sub_res[15];
    wire [15:0] slt_res = {15'b0, lt_ab};

    // Parallel per-unit zero flags (eliminates 16-bit comparator after ALU mux)
    wire add_zero = (add_res == 16'h0000);
    wire and_zero = (and_res == 16'h0000);
    wire or_zero  = (or_res  == 16'h0000);
    wire sll_zero = (sll_res == 16'h0000);
    wire srl_zero = (srl_res == 16'h0000);
    wire lui_zero = (imm9    == 9'd0);

    // ALU Result & Parallel Zero-Flag Mux
    reg [15:0] alu_result;
    reg        alu_zero;
    always @(*) begin
        case (opcode)
            OP_RTYPE: begin
                case (funct3)
                    3'b000: begin alu_result = add_res; alu_zero = add_zero; end // ADD
                    3'b001: begin alu_result = sub_res; alu_zero = eq_ab;    end // SUB
                    3'b010: begin alu_result = and_res; alu_zero = and_zero; end // AND
                    3'b011: begin alu_result = or_res;  alu_zero = or_zero;  end // OR
                    3'b100: begin alu_result = xor_res; alu_zero = eq_ab;    end // XOR
                    3'b101: begin alu_result = slt_res; alu_zero = ~lt_ab;   end // SLT
                    3'b110: begin alu_result = sll_res; alu_zero = sll_zero; end // SLL
                    3'b111: begin alu_result = srl_res; alu_zero = srl_zero; end // SRL
                    default: begin alu_result = 16'h0000; alu_zero = 1'b1;   end
                endcase
            end
            OP_ADDI, OP_LW, OP_SW: begin alu_result = add_res; alu_zero = add_zero; end
            OP_ANDI:               begin alu_result = and_res; alu_zero = and_zero; end
            OP_ORI:                begin alu_result = or_res;  alu_zero = or_zero;  end
            OP_XORI:               begin alu_result = xor_res; alu_zero = eq_ab;    end
            OP_SLTI:               begin alu_result = slt_res; alu_zero = ~lt_ab;   end
            OP_LUI:                begin alu_result = lui_res; alu_zero = lui_zero; end
            default:               begin alu_result = 16'h0000; alu_zero = 1'b1;    end
        endcase
    end

    // Memory control signals
    wire mem_read  = (opcode == OP_LW);
    wire mem_write = (opcode == OP_SW);

    // Register Write Control
    wire reg_write = (opcode == OP_RTYPE) || (opcode == OP_ADDI) || (opcode == OP_ANDI) ||
                     (opcode == OP_ORI)   || (opcode == OP_XORI) || (opcode == OP_SLTI) ||
                     (opcode == OP_LW)    || (opcode == OP_LUI)  || (opcode == OP_JAL)  ||
                     (opcode == OP_JALR);

    wire [15:0] pc_plus_1 = pc + 16'd1;

    wire [15:0] reg_wdata = (opcode == OP_LW)   ? mem_data_in :
                            (opcode == OP_JAL || opcode == OP_JALR) ? pc_plus_1 :
                            alu_result;

    // Branch condition (reuses shared eq_ab / lt_ab comparators since is_imm==0 for branches)
    reg branch_taken;
    always @(*) begin
        case (opcode)
            OP_BEQ:  branch_taken = eq_ab;
            OP_BNE:  branch_taken = ~eq_ab;
            OP_BLT:  branch_taken = lt_ab;
            OP_BGE:  branch_taken = ~lt_ab;
            default: branch_taken = 1'b0;
        endcase
    end

    // Next PC Calculation
    reg [15:0] next_pc;
    always @(*) begin
        if (opcode == OP_HALT) begin
            next_pc = pc;
        end else if (opcode == OP_JAL) begin
            next_pc = pc + imm9_ext;
        end else if (opcode == OP_JALR) begin
            next_pc = rdata1 + imm6_ext;
        end else if (branch_taken) begin
            next_pc = pc + imm6_ext;
        end else begin
            next_pc = pc_plus_1;
        end
    end

    // Multiplexed 16-bit output and dedicated status outputs
    assign bus_out = (out_sel == 2'b00) ? pc :
                     (out_sel == 2'b01) ? alu_result :
                     (out_sel == 2'b10) ? wdata_store :
                                          inst_in;

    assign mem_read_out     = mem_read;
    assign mem_write_out    = mem_write;
    assign halt_out         = (opcode == OP_HALT);
    assign branch_taken_out = branch_taken;
    assign zero_flag_out    = zero_flag_reg;
    assign reg_write_out    = reg_write && (rd != 3'b000);

    // Sequential update for PC, Register File, latched LW instruction, and registered zero flag
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc            <= 16'h0000;
            inst_reg      <= 16'h0000;
            zero_flag_reg <= 1'b0;
            for (i = 1; i <= 7; i = i + 1) begin
                reg_file[i] <= 16'h0000;
            end
        end else begin
            if (!exec_en && !in_sel) begin
                inst_reg <= bus_in;
            end
            if (exec_en) begin
                pc            <= next_pc;
                zero_flag_reg <= alu_zero;
                if (reg_write && (rd != 3'b000)) begin
                    reg_file[rd] <= reg_wdata;
                end
            end
        end
    end

endmodule
