// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

`timescale 1ns/1ps
module tb_mul;
localparam [255:0] P = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F;
localparam [255:0] N = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
`ifdef NOPS
localparam NOPS = `NOPS;
`else
localparam NOPS = 3000;
`endif
localparam [255:0] A_DEEP_P = 256'h7CE42C8218072E8C35BF992DC9E9C616612E7696A6CECC1B78E510617311D8A3;
localparam [255:0] B_DEEP_P = 256'hC0D586BD1386CD84D2D73B0A290ED0D2D2B4BD1691C936B06418789E5DFD46F8;
localparam [255:0] A_DEEP_N = 256'hFBF3CF85C54E7BE43DCA93061B3220A7B76C4EDA9B11854331AFC3D07ADC1508;
localparam [255:0] B_DEEP_N = 256'hAFE5398D6F88FDADAC4BD8BE6728D3A1D5DAD230B8F0356FBAE48234931D8BB7;
reg clk = 0, rst_n = 0, in_valid = 0, msel = 0, out_ready = 0;
reg [255:0] a, b;
wire in_ready, out_valid;
wire [255:0] result;
mod_mul dut(.clk(clk), .rst_n(rst_n), .in_valid(in_valid), .in_ready(in_ready), .mod_sel(msel), .a(a), .b(b),
    .out_valid(out_valid), .out_ready(out_ready), .result(result));
always #5 clk = ~clk;
initial begin
`ifdef FSDB
    $fsdbDumpfile("tb_mul.fsdb");
    $fsdbDumpvars(0, tb_mul);
`elsif VCD
    $dumpfile("tb_mul.vcd");
    $dumpvars(0, tb_mul);
`endif
end
integer i, f, errs = 0, n_ok = 0, t, cyc, cyc_p = -1, cyc_n = -1, overflow = 0;
integer hit_p [0:3];
integer hit_n [0:3];
integer final_p = 0, final_n = 0;
reg [511:0] exp, m;
reg [255:0] r1, r2;
`ifndef GATE
always @(posedge clk) begin
    if (dut.v1 && (dut.acc_sum < dut.acc)) overflow = overflow + 1;
    if (dut.state == 3'd2 && dut.acc[511:256] != 256'd0) begin
        if (dut.mod_sel_reg) hit_n[dut.fold_cnt] = hit_n[dut.fold_cnt] + 1;
        else hit_p[dut.fold_cnt] = hit_p[dut.fold_cnt] + 1;
    end
    if (dut.state == 3'd4 && !dut.final_diff[256]) begin
        if (dut.mod_sel_reg) final_n = final_n + 1;
        else final_p = final_p + 1;
    end
end
`endif
initial begin
    for (f = 0; f < 4; f = f + 1) begin hit_p[f] = 0; hit_n[f] = 0; end
    repeat (2) @(negedge clk); rst_n = 1;
    for (i = 0; i < NOPS; i = i + 1) begin
        msel = (i / 12) % 2;
        m = msel ? N : P;
        r1 = {$random, $random, $random, $random, $random, $random, $random, $random};
        r2 = {$random, $random, $random, $random, $random, $random, $random, $random};
        case (i % 12)
            0: begin a = m - 1; b = m - 1; end
            1: begin a = 0; b = m - 1; end
            2: begin a = 1; b = r1 % m; end
            3: begin a = ~256'd0; b = ~256'd0; end
            4: begin a = m - 2; b = m - 3; end
            5: begin a = {64'hFFFFFFFFFFFFFFFF, 64'd0, 64'hFFFFFFFFFFFFFFFF, 64'd0} % m; b = {64'd0, 64'hFFFFFFFFFFFFFFFF, 64'd0, 64'hFFFFFFFFFFFFFFFF}; end
            6: begin a = 1; b = m + (i % 97) + 1; end
            7: begin a = 1; b = ~256'd0; end
            8: begin a = msel ? A_DEEP_N : A_DEEP_P; b = msel ? B_DEEP_N : B_DEEP_P; end
            default: begin a = r1 % m; b = r2 % m; end
        endcase
        exp = ({256'd0, a} * {256'd0, b}) % m;
        @(negedge clk); in_valid = 1;
        cyc = 0;
        while (!in_ready && cyc < 100) begin @(negedge clk); cyc = cyc + 1; end
        if (cyc >= 100) begin $display("TIMEOUT: in_ready stuck low at op %0d", i); $finish; end
        @(negedge clk); in_valid = 0;
        cyc = 1;
        while (!out_valid && cyc < 100) begin @(negedge clk); cyc = cyc + 1; end
        if (cyc >= 100) begin $display("TIMEOUT: out_valid never rose at op %0d", i); $finish; end
        if (msel) cyc_n = cyc; else cyc_p = cyc;
        repeat ($random & 3) @(negedge clk);
        out_ready = 1;
        if (result !== exp[255:0]) begin
            errs = errs + 1;
            if (errs <= 5) $display("  wrong mod %s a=..%h b=..%h got ..%h exp ..%h", msel ? "n" : "p", a[31:0], b[31:0], result[31:0], exp[31:0]);
        end else n_ok = n_ok + 1;
        @(negedge clk); out_ready = 0;
    end
`ifndef GATE
    $display("coverage: fold input high != 0  mod p: f0 %0d f1 %0d f2 %0d | mod n: f0 %0d f1 %0d f2 %0d f3 %0d", hit_p[0], hit_p[1], hit_p[2], hit_n[0], hit_n[1], hit_n[2], hit_n[3]);
    $display("coverage: final subtraction taken  mod p %0d  mod n %0d; accumulator overflow %0d", final_p, final_n, overflow);
    if (final_p == 0 || final_n == 0 || hit_p[2] == 0 || hit_n[3] == 0) begin
        errs = errs + 1;
        $display("  coverage hole: a required point was never hit");
    end
    if (overflow) errs = errs + 1;
`endif
    $display("latency: mod p %0d, mod n %0d cycles; %0d ok", cyc_p, cyc_n, n_ok);
    $display("RESULT %s errors=%0d", errs ? "FAIL" : "PASS", errs);
    $finish;
end
endmodule
