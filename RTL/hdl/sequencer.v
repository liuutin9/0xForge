// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

module sequencer #(
    parameter [255:0] HALF_N = 256'h7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0
) (
    input wire clk,
    input wire rst_n,
    input wire start,
    input wire [7:0] entry,
    output reg done,
    output reg flip,
    output wire [7:0] rom_addr,
    input wire [17:0] rom_instr,
    output wire [4:0] raddr_a,
    output wire [4:0] raddr_b,
    input wire [255:0] rdata_a,
    input wire [255:0] rdata_b,
    output wire rf_we,
    output wire [3:0] rf_waddr,
    output wire [255:0] rf_wdata,
    output wire mul_in_valid,
    input wire mul_in_ready,
    output wire mul_mod_sel,
    output wire [255:0] mul_a,
    output wire [255:0] mul_b,
    input wire mul_out_valid,
    output wire mul_out_ready,
    input wire [255:0] mul_result,
    output wire addsub_in_valid,
    input wire addsub_in_ready,
    output wire addsub_op,
    output wire addsub_mod_sel,
    output wire [255:0] addsub_a,
    output wire [255:0] addsub_b,
    input wire addsub_out_valid,
    output wire addsub_out_ready,
    input wire [255:0] addsub_result,

    output wire mul1_in_valid,
    input  wire mul1_in_ready,
    input  wire mul1_out_valid,
    output wire mul1_out_ready,
    input wire [255:0] mul1_result
);

localparam S_IDLE = 2'd0;
localparam S_RUN  = 2'd1;
// localparam S_EXEC = 2'd1;
// localparam S_WAIT = 2'd2;

localparam OP_END = 4'd0;
localparam OP_MULP = 4'd1;
localparam OP_ADDP = 4'd2;
localparam OP_SUBP = 4'd3;
localparam OP_MULN = 4'd4;
localparam OP_ADDN = 4'd5;
localparam OP_SUBN = 4'd6;
localparam OP_COPY = 4'd7;
localparam OP_LOWS = 4'd8;

reg [1:0] state, next_state;
reg [7:0] pc, next_pc;
reg [15:0] pend, next_pend; //scoreboard
reg [3:0] mul_dst, next_mul_dst;
reg [3:0] mul1_dst, next_mul1_dst;
reg [3:0] add_dst, next_add_dst;
reg next_done;
reg next_flip;
reg lows_keep, next_lows_keep;

wire [3:0] op;
wire [3:0] dst;
wire is_end;
wire is_copy;
wire is_lows;

wire is_mul;
wire is_addsub;
wire uses_b;
wire [256:0] half_diff;
wire lows_flip;

wire use_mul;
wire use_addsub;
wire use_direct;
wire src_a_ok;

wire src_b_ok;
wire dst_ok;
wire can_issue;
wire mul_wb;
wire mul1_wb;
wire add_wb;

wire issue_mul;
wire issue_mul1;
wire issue_add;
wire issue_dir;
wire finish;

assign op = rom_instr[17:14];
assign dst = rom_instr[13:10];
assign raddr_a = rom_instr[9:5];
assign raddr_b = rom_instr[4:0];
assign rom_addr = pc;

assign is_end = (op == OP_END);
assign is_copy = (op == OP_COPY);
assign is_lows = (op == OP_LOWS);
assign is_mul = (op == OP_MULP) || (op == OP_MULN);
assign is_addsub = (op == OP_ADDP) || (op == OP_SUBP) || (op == OP_ADDN) || (op == OP_SUBN);

assign uses_b = is_mul || is_addsub;
assign half_diff = {1'b0, HALF_N} - {1'b0, rdata_a};
assign lows_flip = is_lows && half_diff[256];
assign use_mul = is_mul;

assign use_addsub = is_addsub || is_lows;
assign use_direct = is_copy;
//=============== scoreboard ========================
assign src_a_ok = raddr_a[4] || !pend[raddr_a[3:0]];
assign src_b_ok = !uses_b || raddr_b[4] || !pend[raddr_b[3:0]];
assign dst_ok = !pend[dst];
assign can_issue = (state == S_RUN) && !is_end && src_a_ok && src_b_ok && dst_ok;

assign mul_wb = mul_out_valid;
assign mul1_wb = mul1_out_valid && !mul_out_valid;
assign add_wb = addsub_out_valid && !mul_out_valid && !mul1_out_valid;

assign issue_mul = can_issue && use_mul && mul_in_ready;
assign issue_mul1 = can_issue && use_mul && !mul_in_ready && mul1_in_ready;
assign issue_add = can_issue && use_addsub && addsub_in_ready;
assign issue_dir = can_issue && use_direct && !mul_wb && !add_wb && !mul1_wb;
assign finish    = (state == S_RUN) && is_end && (pend == 16'd0);

// assign issue_en = (state == S_EXEC) && ((use_mul && mul_in_ready) || (use_addsub && addsub_in_ready));
// assign result_en = (state == S_WAIT) && ((use_mul && mul_out_valid) || (use_addsub && addsub_out_valid));
// assign direct_write = (state == S_EXEC) && is_copy;

assign mul_in_valid = can_issue && use_mul;
assign mul1_in_valid = can_issue && use_mul && !mul_in_ready;
assign mul_mod_sel = (op == OP_MULN);
assign mul_a = rdata_a;
assign mul_b = rdata_b;
assign mul_out_ready = 1'b1;
assign mul1_out_ready = !mul_out_valid;

assign addsub_in_valid = can_issue && use_addsub;
assign addsub_op = (op == OP_SUBP) || (op == OP_SUBN) || is_lows;
assign addsub_mod_sel = (op == OP_ADDN) || (op == OP_SUBN) || is_lows;
assign addsub_a = is_lows ? 256'd0 : rdata_a;
assign addsub_b = is_lows ? rdata_a : rdata_b;

assign addsub_out_ready = !mul_out_valid && !mul1_out_valid;

assign rf_we = mul_wb || (add_wb && !lows_keep) || issue_dir || mul1_wb;
assign rf_waddr = mul_wb ? mul_dst : (mul1_wb ? mul1_dst : (add_wb ? add_dst : dst));
assign rf_wdata = mul_wb ? mul_result : (mul1_wb ? mul1_result : (add_wb ? addsub_result : rdata_a));

always @(posedge clk) begin
    if (!rst_n) begin
        state <= S_IDLE;
        pc <= 8'd0;
        pend <= 16'd0;
        mul_dst <= 4'd0;
        mul1_dst <= 4'd0;
        add_dst <= 4'd0;
        done <= 1'b0;
        flip <= 1'b0;
        lows_keep <= 1'b0;
    end else begin
        state <= next_state;
        pc <= next_pc;
        pend <= next_pend;
        mul_dst <= next_mul_dst;
        mul1_dst <= next_mul1_dst;
        add_dst <= next_add_dst;
        done <= next_done;
        flip <= next_flip;
        lows_keep <= next_lows_keep;
    end
end

always @(*) begin
    case (state)
        S_IDLE: next_state = start ? S_RUN : S_IDLE;
        S_RUN:  next_state = finish ? S_IDLE : S_RUN;
        default: next_state = S_IDLE;
    endcase
end

always @(*) begin
    if (state == S_IDLE && start) begin
        next_pc = entry;
    end else if (issue_mul || issue_add || issue_dir || issue_mul1) begin
        next_pc = pc + 8'd1;
    end else begin
        next_pc = pc;
    end
end

always @(*) begin
    next_pend = pend;
    if(mul_wb) next_pend[mul_dst] = 1'b0;
    if(mul1_wb) next_pend[mul1_dst] = 1'b0;
    if(add_wb) next_pend[add_dst] = 1'b0;
    if(issue_mul || issue_mul1 || issue_add) next_pend[dst] = 1'b1;
end

always @(*) begin
    next_mul_dst = issue_mul ? dst : mul_dst;
    next_mul1_dst = issue_mul1 ? dst : mul1_dst;
    next_add_dst = issue_add ? dst : add_dst;
end

always @(*) begin
    next_done = finish;
    next_flip = (issue_add && is_lows) ? lows_flip : flip;
    next_lows_keep = issue_add ? (is_lows && !lows_flip) : lows_keep;
end


endmodule
