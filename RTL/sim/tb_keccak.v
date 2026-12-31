// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

`timescale 1ns/1ps
module tb_keccak;
`include "../../SW/TP/keccak_vec_cfg.vh"
localparam MAX_WORDS = 40;
localparam REC = 1 + MAX_WORDS + 4;
reg clk = 0, rst_n = 0, start = 0, in_valid = 0, in_last = 0, out_ready = 0;
reg [63:0] in_data = 0;
reg [3:0] in_nbytes = 0;
wire in_ready, out_valid;
wire [255:0] digest;
reg [63:0] vec [0:NV * REC - 1];

keccak256 dut(.clk(clk), .rst_n(rst_n), .start(start), .in_valid(in_valid), .in_ready(in_ready), .in_data(in_data),
    .in_last(in_last), .in_nbytes(in_nbytes), .out_valid(out_valid), .out_ready(out_ready), .digest(digest));

always #5 clk = ~clk;
initial begin
`ifdef FSDB
    $fsdbDumpfile("tb_keccak.fsdb");
    $fsdbDumpvars(0, tb_keccak);
`elsif VCD
    $dumpfile("tb_keccak.vcd");
    $dumpvars(0, tb_keccak);
`endif
end

integer n, w, nwords, len, base, t, errs = 0, n_ok = 0, cyc, cyc64 = -1;
reg [255:0] expected;
initial begin
    $readmemh("../../SW/TP/keccak_vec.hex", vec);
    if ((^vec[0] === 1'bx) || (^vec[NV * REC - 1] === 1'bx)) begin $display("RESULT FAIL keccak_vec.hex missing or too short"); $finish; end
    repeat (2) @(negedge clk); rst_n = 1;
    for (n = 0; n < NV; n = n + 1) begin
        base = n * REC;
        len = vec[base];
        nwords = (len == 0) ? 1 : (len + 7) / 8;
        expected = {vec[base + 1 + MAX_WORDS], vec[base + 2 + MAX_WORDS], vec[base + 3 + MAX_WORDS], vec[base + 4 + MAX_WORDS]};
        @(negedge clk); start = 1;
        @(negedge clk); start = 0;
        cyc = 1;
        for (w = 0; w < nwords; w = w + 1) begin
            if ($random & 1) begin
                in_valid = 0;
                @(negedge clk); cyc = cyc + 1;
            end
            in_valid = 1;
            in_data = vec[base + 1 + w];
            in_last = (w == nwords - 1);
            in_nbytes = (w == nwords - 1) ? (len - 8 * w) : 4'd8;
            t = 0;
            while (!in_ready && t < 200) begin @(negedge clk); cyc = cyc + 1; t = t + 1; end
            if (t >= 200) begin $display("TIMEOUT: in_ready stuck low, vector %0d word %0d", n, w); $finish; end
            @(negedge clk); cyc = cyc + 1;
        end
        in_valid = 0;
        in_last = 0;
        t = 0;
        while (!out_valid && t < 200) begin @(negedge clk); cyc = cyc + 1; t = t + 1; end
        if (t >= 200) begin $display("TIMEOUT: out_valid never rose, vector %0d", n); $finish; end
        if (len == 64) cyc64 = cyc;
        repeat ($random & 3) @(negedge clk);
        out_ready = 1;
        if (digest !== expected) begin
            errs = errs + 1;
            if (errs <= 5) $display("  wrong vector %0d (len %0d): got %h", n, len, digest);
        end else n_ok = n_ok + 1;
        @(negedge clk); out_ready = 0;
    end
    $display("summary: ok=%0d wrong=%0d (64-byte message: %0d cycles incl. random input gaps)", n_ok, errs, cyc64);
    $display("RESULT %s errors=%0d", errs ? "FAIL" : "PASS", errs);
    $finish;
end
endmodule
