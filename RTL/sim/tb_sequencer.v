// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

`timescale 1ns/1ps
module tb_sequencer;

localparam ENTRY_LADDER_INIT = 8'd0;
localparam ENTRY_PADD = 8'd7;
localparam ENTRY_PDBL = 8'd44;
localparam ENTRY_INVP_INIT = 8'd66;
localparam ENTRY_INVP_SQR = 8'd69;
localparam ENTRY_INVP_MUL = 8'd71;
localparam ENTRY_TO_AFFINE = 8'd73;
localparam ENTRY_INVN_INIT = 8'd76;
localparam ENTRY_INVN_SQR = 8'd79;
localparam ENTRY_INVN_MUL = 8'd81;
localparam ENTRY_ECDSA_PRE = 8'd83;
localparam ENTRY_ECDSA_POST = 8'd86;
localparam ENTRY_LADDER_STEP = 8'd91;

localparam NV_FILE = 100;
`ifdef NV
localparam NV = `NV;
`else
localparam NV = NV_FILE;
`endif
localparam [255:0] P = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F;
localparam [255:0] N = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
localparam [3:0] R_X0 = 4'd0;
localparam [3:0] R_Y0 = 4'd1;
localparam [3:0] R_X1 = 4'd3;
localparam [3:0] R_T0 = 4'd6;
localparam [3:0] R_T3 = 4'd9;

integer pts = 0, bad_pts = 0;
reg clk = 0, rst_n = 0;
reg start = 0;
reg [7:0] entry = 0;
reg swap = 0;
reg [3:0] raddr_c = 0;
reg key_we = 0, key_clr = 0, scalar_we = 0, hash_we = 0;
reg [255:0] key_in = 0, scalar_in = 0, hash_in = 0;
reg [7:0] bit_sel = 0;
wire /*busy, */done, flip;
wire [7:0] rom_addr;
wire [17:0] rom_instr;
wire [4:0] raddr_a, raddr_b;
wire [255:0] rdata_a, rdata_b, rdata_c;
wire rf_we;
wire [3:0] rf_waddr;
wire [255:0] rf_wdata;
wire key_bit, scalar_bit, key_valid;
wire mul_in_valid, mul_in_ready, mul_mod_sel, mul_out_valid, mul_out_ready;
wire [255:0] mul_a, mul_b, mul_result;
wire mul1_in_valid, mul1_in_ready, mul1_out_valid, mul1_out_ready;
wire [255:0] mul1_result;
wire addsub_in_valid, addsub_in_ready, addsub_op, addsub_mod_sel, addsub_out_valid, addsub_out_ready;
wire [255:0] addsub_a, addsub_b, addsub_result;
reg [255:0] vec [0:NV_FILE * 8 - 1];

ucode_rom u_rom(.addr(rom_addr), .instr(rom_instr));
reg_file u_rf(.clk(clk), .rst_n(rst_n), .swap(swap), .raddr_a(raddr_a), .raddr_b(raddr_b), .rdata_a(rdata_a), .rdata_b(rdata_b),
    .raddr_c(raddr_c), .rdata_c(rdata_c), .we(rf_we), .waddr(rf_waddr), .wdata(rf_wdata),
    .key_we(key_we), .key_clr(key_clr), .key_in(key_in), .scalar_we(scalar_we), .scalar_in(scalar_in),
    .hash_we(hash_we), .hash_in(hash_in), .bit_sel(bit_sel), .key_bit(key_bit), .scalar_bit(scalar_bit), .key_valid(key_valid));
sequencer u_seq(.clk(clk), .rst_n(rst_n), .start(start), .entry(entry), /*.busy(busy), */.done(done), .flip(flip),
    .rom_addr(rom_addr), .rom_instr(rom_instr), .raddr_a(raddr_a), .raddr_b(raddr_b), .rdata_a(rdata_a), .rdata_b(rdata_b),
    .rf_we(rf_we), .rf_waddr(rf_waddr), .rf_wdata(rf_wdata),
    .mul_in_valid(mul_in_valid), .mul_in_ready(mul_in_ready), .mul_mod_sel(mul_mod_sel), .mul_a(mul_a), .mul_b(mul_b),
    .mul_out_valid(mul_out_valid), .mul_out_ready(mul_out_ready), .mul_result(mul_result),
    .mul1_in_valid(mul1_in_valid), .mul1_in_ready(mul1_in_ready),
    .mul1_out_valid(mul1_out_valid), .mul1_out_ready(mul1_out_ready), .mul1_result(mul1_result),
    .addsub_in_valid(addsub_in_valid), .addsub_in_ready(addsub_in_ready), .addsub_op(addsub_op), .addsub_mod_sel(addsub_mod_sel),
    .addsub_a(addsub_a), .addsub_b(addsub_b), .addsub_out_valid(addsub_out_valid), .addsub_out_ready(addsub_out_ready), .addsub_result(addsub_result));

mod_mul u_mul(.clk(clk), .rst_n(rst_n), .in_valid(mul_in_valid), .in_ready(mul_in_ready), .mod_sel(mul_mod_sel), .a(mul_a), .b(mul_b),
    .out_valid(mul_out_valid), .out_ready(mul_out_ready), .result(mul_result));

mod_mul u_mul1(.clk(clk), .rst_n(rst_n), .in_valid(mul1_in_valid), .in_ready(mul1_in_ready), .mod_sel(mul_mod_sel), .a(mul_a), .b(mul_b),
    .out_valid(mul1_out_valid), .out_ready(mul1_out_ready), .result(mul1_result));

mod_addsub u_addsub(.clk(clk), .rst_n(rst_n), .in_valid(addsub_in_valid), .in_ready(addsub_in_ready), .addsub(addsub_op), .mod_sel(addsub_mod_sel),
    .a(addsub_a), .b(addsub_b), .out_valid(addsub_out_valid), .out_ready(addsub_out_ready), .result(addsub_result));

always #5 clk = ~clk;
initial begin
`ifdef FSDB
    $fsdbDumpfile("tb_sequencer.fsdb");
    $fsdbDumpvars(0, tb_sequencer);
`elsif VCD
    $dumpfile("tb_sequencer.vcd");
    $dumpvars(0, tb_sequencer);
`endif
end

integer cycle = 0;
always @(posedge clk) cycle = cycle + 1;

integer mul0_cnt = 0, mul1_cnt = 0;
always @(posedge clk) begin
    if (mul_in_valid && mul_in_ready) mul0_cnt = mul0_cnt + 1;
    if (mul1_in_valid && mul1_in_ready) mul1_cnt = mul1_cnt + 1;
end

task run_prog;
    input [7:0] prog_entry;
    input prog_swap;
    integer t;
    begin
        @(negedge clk);
        entry = prog_entry;
        swap = prog_swap;
        start = 1;
        @(negedge clk);
        start = 0;
        t = 0;
        while (!done && t < 100000) begin @(negedge clk); t = t + 1; end
        if (t >= 100000) begin $display("TIMEOUT in program at entry %0d", prog_entry); $finish; end
        swap = 0;
    end
endtask

task inv;
    input mod_n;
    reg [255:0] e;
    integer i;
    begin
        e = mod_n ? N - 2 : P - 2;
        run_prog(mod_n ? ENTRY_INVN_INIT : ENTRY_INVP_INIT, 1'b0);
        for (i = 254; i >= 0; i = i - 1) begin
            run_prog(mod_n ? ENTRY_INVN_SQR : ENTRY_INVP_SQR, 1'b0);
            if (e[i]) run_prog(mod_n ? ENTRY_INVN_MUL : ENTRY_INVP_MUL, 1'b0);
        end
    end
endtask

task scalar_mult;
    input use_key;
    integer i;
    reg b;
    begin
        run_prog(ENTRY_LADDER_INIT, 1'b0);
        for (i = 255; i >= 0; i = i - 1) begin
            bit_sel = i;
            #1;
            b = use_key ? key_bit : scalar_bit;
`ifdef SPLIT
            run_prog(ENTRY_PADD, b);
            run_prog(ENTRY_PDBL, b);
`else
            run_prog(ENTRY_LADDER_STEP, b);
`endif
            check_on_curve(R_X0);
            check_on_curve(R_X1);
        end
        inv(1'b0);
        run_prog(ENTRY_TO_AFFINE, 1'b0);
    end
endtask

task read_reg;
    input [3:0] idx;
    output [255:0] value;
    begin
        raddr_c = idx;
        #1;
        value = rdata_c;
    end
endtask


task check_on_curve;
    input [3:0] base;
    reg [255:0] px, py, pz;
    reg [511:0] x2, z2, lhs, rhs;
    begin
        read_reg(base, px);
        read_reg(base + 4'd1, py);
        read_reg(base + 4'd2, pz);
        x2 = ({256'd0, px} * px) % P;
        z2 = ({256'd0, pz} * pz) % P;
        lhs = ({256'd0, py} * py) % P;
        lhs = (lhs * pz) % P;
        rhs = ((x2 * px) % P + ((z2 * pz) % P) * 7) % P;
        pts = pts + 1;
        if (lhs !== rhs || (^px) === 1'bx || (px == 0 && py == 0 && pz == 0)) bad_pts = bad_pts + 1;
    end
endtask

integer n, errs = 0, c0, cyc_pub, cyc_sign;
reg [255:0] got_x, got_y, got_r, got_s;
reg got_v, parity;
initial begin
    $readmemh("../../SW/TP/seq_vec.hex", vec);

    if ((^vec[0] === 1'bx) || (^vec[NV_FILE * 8 - 1] === 1'bx)) begin $display("RESULT FAIL seq_vec.hex missing or too short"); $finish; end
    repeat (2) @(negedge clk); rst_n = 1;
    for (n = 0; n < NV; n = n + 1) begin
        @(negedge clk); key_in = vec[n * 8]; key_we = 1;
        @(negedge clk); key_we = 0;
        c0 = cycle;
        scalar_mult(1'b1);
        cyc_pub = cycle - c0;
        read_reg(R_X0, got_x);
        read_reg(R_Y0, got_y);
        if (got_x !== vec[n * 8 + 3] || got_y !== vec[n * 8 + 4]) begin
            errs = errs + 1;
            $display("  vector %0d PUBKEY wrong: x=..%h y=..%h", n, got_x[31:0], got_y[31:0]);
        end
        @(negedge clk); scalar_in = vec[n * 8 + 1]; scalar_we = 1; hash_in = vec[n * 8 + 2]; hash_we = 1;
        @(negedge clk); scalar_we = 0; hash_we = 0;
        c0 = cycle;
        scalar_mult(1'b0);
        read_reg(R_Y0, got_y);
        parity = got_y[0];
        run_prog(ENTRY_ECDSA_PRE, 1'b0);
        inv(1'b1);
        run_prog(ENTRY_ECDSA_POST, 1'b0);
        cyc_sign = cycle - c0;
        read_reg(R_T0, got_r);
        read_reg(R_T3, got_s);
        got_v = parity ^ flip;
        if (got_r !== vec[n * 8 + 5] || got_s !== vec[n * 8 + 6] || got_v !== vec[n * 8 + 7][0]) begin
            errs = errs + 1;
            $display("  vector %0d SIGN wrong: r=..%h s=..%h v=%0d", n, got_r[31:0], got_s[31:0], got_v);
        end
        $display("  vector %0d  key ..%h  pubkey %0d cycles, sign %0d cycles, flip=%0d  %s", n, vec[n * 8][31:0], cyc_pub, cyc_sign, flip, errs ? "FAIL" : "ok");
    end

    $display("on-curve check: %0d points, %0d not on curve", pts, bad_pts);
    if (bad_pts) errs = errs + 1;

    $display("mul0 used %0d times, mul1 used %0d times", mul0_cnt, mul1_cnt);
    if (mul1_cnt == 0) errs = errs + 1;
    $display("RESULT %s errors=%0d", errs ? "FAIL" : "PASS", errs);
    $finish;
end
endmodule
