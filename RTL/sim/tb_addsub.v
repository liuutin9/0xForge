// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

`timescale 1ns/1ps
module tb_addsub;
localparam [255:0] P = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F;
localparam [255:0] N = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
reg clk = 0, rst_n = 0, in_valid = 0, addsub = 0, msel = 0, out_ready = 0;
reg [255:0] a, b;
wire in_ready, out_valid;
wire [255:0] result;
mod_addsub dut(.clk(clk), .rst_n(rst_n), .in_valid(in_valid), .in_ready(in_ready), .addsub(addsub), .mod_sel(msel),
    .a(a), .b(b), .out_valid(out_valid), .out_ready(out_ready), .result(result));
always #5 clk = ~clk;
initial begin
`ifdef FSDB
    $fsdbDumpfile("tb_addsub.fsdb");
    $fsdbDumpvars(0, tb_addsub);
`elsif VCD
    $dumpfile("tb_addsub.vcd");
    $dumpvars(0, tb_addsub);
`endif
end
integer i, errs = 0, n_ok = 0, cyc, lat = -1;
integer hit_add_wrap = 0, hit_add_keep = 0, hit_sub_borrow = 0, hit_sub_keep = 0;
reg [257:0] m, exp, sum;
function [255:0] rnd256;
    input integer dummy;
    rnd256 = {$random, $random, $random, $random, $random, $random, $random, $random};
endfunction
initial begin
    repeat (2) @(negedge clk); rst_n = 1;
    for (i = 0; i < 4000; i = i + 1) begin
        addsub = i[0];
        msel = i[1];
        m = msel ? N : P;
        case ((i >> 2) % 12)
            0: begin a = m - 1; b = m - 1; end
            1: begin a = m - 1; b = 1; end
            2: begin a = m - 1; b = 0; end
            3: begin a = 0; b = m - 1; end
            4: begin a = 0; b = 0; end
            5: begin a = rnd256(0) % m; b = a; end
            6: begin a = rnd256(0) % m; b = m - a; if (b == m) b = 0; end
            7: begin a = rnd256(0) % m; b = (m - a - 1) % m; end
            8: begin a = 1; b = 2; end
            default: begin a = rnd256(0) % m; b = rnd256(0) % m; end
        endcase
        sum = {2'b0, a} + {2'b0, b};
        exp = addsub ? ({2'b0, a} + m - {2'b0, b}) % m : sum % m;
        if (!addsub && sum >= m) hit_add_wrap = hit_add_wrap + 1;
        if (!addsub && sum < m) hit_add_keep = hit_add_keep + 1;
        if (addsub && a < b) hit_sub_borrow = hit_sub_borrow + 1;
        if (addsub && a >= b) hit_sub_keep = hit_sub_keep + 1;
        @(negedge clk); in_valid = 1;
        cyc = 0;
        while (!in_ready && cyc < 100) begin @(negedge clk); cyc = cyc + 1; end
        if (cyc >= 100) begin $display("TIMEOUT: in_ready stuck low at op %0d", i); $finish; end
        @(negedge clk); in_valid = 0;
        cyc = 1;
        while (!out_valid && cyc < 100) begin @(negedge clk); cyc = cyc + 1; end
        if (cyc >= 100) begin $display("TIMEOUT: out_valid never rose at op %0d", i); $finish; end
        lat = cyc;
        repeat ($random & 3) @(negedge clk);
        out_ready = 1;
        if (result !== exp[255:0]) begin
            errs = errs + 1;
            if (errs <= 5) $display("  wrong %s mod %s a=..%h b=..%h got ..%h exp ..%h", addsub ? "SUB" : "ADD", msel ? "n" : "p", a[31:0], b[31:0], result[31:0], exp[31:0]);
        end else n_ok = n_ok + 1;
        @(negedge clk); out_ready = 0;
    end
    $display("coverage: add needs -m %0d, add keeps %0d, sub borrows %0d, sub keeps %0d", hit_add_wrap, hit_add_keep, hit_sub_borrow, hit_sub_keep);
    $display("summary: ok=%0d wrong=%0d latency=%0d cycle", n_ok, errs, lat);
    $display("RESULT %s errors=%0d", errs ? "FAIL" : "PASS", errs);
    $finish;
end
endmodule
