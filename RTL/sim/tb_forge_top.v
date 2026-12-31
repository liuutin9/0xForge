// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

`timescale 1ns/1ps
module tb_forge_top;
`include "../../SW/TP/top_vec_cfg.vh"
`ifdef NV
localparam NV = `NV;
`else
localparam NV = NV_FILE;
`endif
`ifdef CYCLE
localparam CYCLE = `CYCLE;
`else
localparam CYCLE = 10.0;
`endif
localparam MAX_WORDS = 40;
localparam TIMEOUT = 3000000;
localparam [255:0] N = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
localparam CMD_LOAD_KEY = 3'd1;
localparam CMD_GET_PUBKEY = 3'd2;
localparam CMD_GET_ADDR = 3'd3;
localparam CMD_SIGN = 3'd4;
localparam CMD_CLEAR_KEY = 3'd7;

reg clk = 0, rst_n = 0;
reg in_valid = 0, in_last = 0, out_ready = 0;
reg [2:0] cmd_in = 0;
reg [63:0] data_in = 0;
reg [2:0] in_byte_cnt = 0;
wire in_ready, out_valid, out_last;
wire [63:0] data_out;
wire [2:0] cmd_out;
wire [1:0] out_status;
reg [63:0] vec [0:NV_FILE * REC - 1];
reg [63:0] in_words [0:63];
reg [63:0] out_words [0:15];
reg [63:0] key_words [0:3];
integer out_n, got_status, got_cmd, t_in, t_out, lat;
integer nogap;
integer cycle = 0;
integer errs = 0;
integer leaks = 0;
integer lat_pub [0:NV_FILE - 1];
integer lat_addr [0:NV_FILE - 1];
integer lat_sign [0:NV_FILE - 1];
integer sign_class [0:NV_FILE - 1];
integer n, base, len, ntx, w, i, cnt_flip, cnt_v1, cnt_empty, cnt_multi, cnt_mult136, cnt_partial, ct_bad;

forge_top dut(.clk(clk), .rst_n(rst_n), .in_valid(in_valid), .in_ready(in_ready), .cmd_in(cmd_in), .data_in(data_in),
    .in_last(in_last), .in_byte_cnt(in_byte_cnt), .out_valid(out_valid), .out_ready(out_ready), .data_out(data_out),
    .out_last(out_last), .cmd_out(cmd_out), .out_status(out_status));

always #(CYCLE / 2.0) clk = ~clk;
always @(posedge clk) cycle = cycle + 1;

initial begin
`ifdef FSDB
    $fsdbDumpfile("tb_forge_top.fsdb");
    $fsdbDumpvars(0, tb_forge_top);
`elsif VCD
    $dumpfile("tb_forge_top.vcd");
    $dumpvars(0, tb_forge_top);
`endif
end

`ifdef SDF
initial $sdf_annotate("forge_top.sdf", dut);
`endif

task run_cmd;
    input [2:0] cmd;
    input integer nwords;
    input [2:0] last_bytes;
    integer wi, t, done_out, seen_out;
    begin
        for (wi = 0; wi < nwords; wi = wi + 1) begin
            @(negedge clk);
            while (!nogap && ($random % 4 == 0)) begin
                in_valid = 0;
                @(negedge clk);
            end
            in_valid = 1;
            cmd_in = cmd;
            data_in = in_words[wi];
            in_last = (wi == nwords - 1);
            in_byte_cnt = (wi == nwords - 1) ? last_bytes : 3'd0;
            t = 0;
            while (in_ready !== 1'b1 && t < TIMEOUT) begin @(negedge clk); t = t + 1; end
            if (t >= TIMEOUT) begin $display("TIMEOUT: in_ready stuck low (cmd %0d word %0d)", cmd, wi); $finish; end
        end
        t_in = cycle;
        @(negedge clk);
        in_valid = 0;
        in_last = 0;
        out_n = 0;
        done_out = 0;
        seen_out = 0;
        t = 0;
        while (!done_out) begin
            out_ready = nogap ? 1'b1 : ($random % 3 != 0);
            #(CYCLE / 2.0 - 1.0);
            if (out_valid === 1'b1 && !seen_out) begin
                seen_out = 1;
                t_out = cycle;
            end
            if (out_valid === 1'b1 && out_ready) begin
                out_words[out_n] = data_out;
                out_n = out_n + 1;
                got_status = out_status;
                got_cmd = cmd_out;
                if (out_last === 1'b1) done_out = 1;
            end
            @(negedge clk);
            t = t + 1;
            if (t >= TIMEOUT) begin $display("TIMEOUT: no output for cmd %0d", cmd); $finish; end
        end
        out_ready = 0;
        lat = t_out - t_in;
        if (got_cmd !== cmd) begin
            errs = errs + 1;
            $display("  MISMATCH cmd_out %0d, expected %0d", got_cmd, cmd);
        end
    end
endtask

task check_leak;
    integer a, b;
    begin
        for (a = 0; a < out_n; a = a + 1) begin
            for (b = 0; b < 4; b = b + 1) begin
                if (key_words[b] > 64'hFFFF && out_words[a] === key_words[b]) begin
                    leaks = leaks + 1;
                    $display("  KEY LEAK: output word %0d equals key word %0d", a, b);
                end
            end
        end
    end
endtask

task expect_words;
    input [8*16-1:0] name;
    input integer nexp;
    input integer at;
    integer a, bad;
    begin
        bad = (out_n != nexp) || (got_status !== 0);
        for (a = 0; a < nexp && a < out_n; a = a + 1) begin
            if (out_words[a] !== vec[at + a]) bad = 1;
        end
        if (bad) begin
            errs = errs + 1;
            $display("  MISMATCH %0s: status %0d, %0d words (exp %0d), word0 %h (exp %h)", name, got_status, out_n, nexp, out_words[0], vec[at]);
        end
        check_leak;
    end
endtask

task expect_status;
    input [8*16-1:0] name;
    input integer status;
    begin
        if (got_status !== status || out_n != 1 || out_words[0] !== 64'd0) begin
            errs = errs + 1;
            $display("  MISMATCH %0s: status %0d (exp %0d), %0d words, word0 %h", name, got_status, status, out_n, out_words[0]);
        end
    end
endtask

task set_value;
    input [255:0] v;
    begin
        in_words[0] = v[255:192];
        in_words[1] = v[191:128];
        in_words[2] = v[127:64];
        in_words[3] = v[63:0];
    end
endtask

initial begin
    nogap = $test$plusargs("nogap");
    $readmemh("../../SW/TP/top_vec.hex", vec);
    if ((^vec[0] === 1'bx) || (^vec[NV_FILE * REC - 1] === 1'bx)) begin $display("RESULT FAIL top_vec.hex missing or too short"); $finish; end
    for (i = 0; i < 4; i = i + 1) key_words[i] = 0;
    repeat (3) @(negedge clk);
    rst_n = 1;

    in_words[0] = 0;
    run_cmd(3'd0, 1, 3'd0); expect_status("bad cmd 0", 3);
    run_cmd(3'd5, 1, 3'd0); expect_status("bad cmd 5", 3);
    run_cmd(3'd6, 1, 3'd0); expect_status("bad cmd 6", 3);
    run_cmd(CMD_GET_ADDR, 1, 3'd0); expect_status("addr, no key", 1);
    run_cmd(CMD_GET_PUBKEY, 1, 3'd0); expect_status("pubkey, no key", 1);
    set_value(256'd0); run_cmd(CMD_LOAD_KEY, 4, 3'd0); expect_status("key = 0", 2);
    set_value(N); run_cmd(CMD_LOAD_KEY, 4, 3'd0); expect_status("key = n", 2);
    set_value(N + 256'd1); run_cmd(CMD_LOAD_KEY, 4, 3'd0); expect_status("key = n + 1", 2);
    set_value(~256'd0); run_cmd(CMD_LOAD_KEY, 4, 3'd0); expect_status("key = 2^256-1", 2);
    set_value(256'd1); in_words[4] = 64'h0102030000000000;
    run_cmd(CMD_SIGN, 5, 3'd3); expect_status("sign, no key", 1);
    set_value(256'd1); run_cmd(CMD_LOAD_KEY, 4, 3'd0); expect_status("load key 1", 0);
    set_value(256'd0); run_cmd(CMD_SIGN, 5, 3'd3); expect_status("sign, k = 0", 2);
    set_value(N); run_cmd(CMD_SIGN, 5, 3'd3); expect_status("sign, k = n", 2);
    set_value(~256'd0); run_cmd(CMD_SIGN, 5, 3'd3); expect_status("sign, k = max", 2);
    set_value(256'd5); run_cmd(CMD_SIGN, 2, 3'd0); expect_status("sign, 2 words", 2);
    run_cmd(CMD_CLEAR_KEY, 1, 3'd0); expect_status("clear key", 0);
    run_cmd(CMD_GET_PUBKEY, 1, 3'd0); expect_status("pubkey, cleared", 1);
    set_value(256'd1); in_words[4] = 64'h0102030000000000;
    run_cmd(CMD_SIGN, 5, 3'd3); expect_status("sign, cleared", 1);
    $display("status tests done, %0d mismatches", errs);

    cnt_flip = 0; cnt_v1 = 0; cnt_empty = 0; cnt_multi = 0; cnt_mult136 = 0; cnt_partial = 0;
    for (n = 0; n < NV; n = n + 1) begin
        base = n * REC;
        len = vec[base + 8];
        ntx = (len + 7) / 8;
        for (w = 0; w < 4; w = w + 1) key_words[w] = vec[base + w];

        for (w = 0; w < 4; w = w + 1) in_words[w] = vec[base + w];
        run_cmd(CMD_LOAD_KEY, 4, 3'd0);
        expect_status("LOAD_KEY", 0);

        in_words[0] = 0;
        run_cmd(CMD_GET_PUBKEY, 1, 3'd0);
        lat_pub[n] = lat;
        expect_words("GET_PUBKEY", 8, base + 49);

        run_cmd(CMD_GET_ADDR, 1, 3'd0);
        lat_addr[n] = lat;
        expect_words("GET_ADDR", 3, base + 57);

        for (w = 0; w < 4; w = w + 1) in_words[w] = vec[base + 4 + w];
        for (w = 0; w < ntx; w = w + 1) in_words[4 + w] = vec[base + 9 + w];
        run_cmd(CMD_SIGN, 4 + ntx, len % 8);
        lat_sign[n] = lat;
        sign_class[n] = vec[base + 70];
        expect_words("SIGN", 9, base + 60);

        cnt_flip = cnt_flip + vec[base + 69][0];
        cnt_v1 = cnt_v1 + vec[base + 69][2];
        cnt_empty = cnt_empty + (len == 0);
        cnt_multi = cnt_multi + (len >= 136);
        cnt_mult136 = cnt_mult136 + (len != 0 && len % 136 == 0);
        cnt_partial = cnt_partial + (len % 8 != 0);
        $display("  vector %0d  tx %3d B  latency pubkey %0d  addr %0d  sign %0d  flip %0d v %0d  %s", n, len, lat_pub[n], lat_addr[n], lat_sign[n],
            vec[base + 69][0], vec[base + 69][2], errs ? "FAIL" : "ok");
    end

    ct_bad = 0;
    for (n = 1; n < NV; n = n + 1) begin
        if (lat_pub[n] != lat_pub[0] || lat_addr[n] != lat_addr[0]) ct_bad = ct_bad + 1;
        for (i = 0; i < n; i = i + 1) begin
            if (sign_class[i] == sign_class[n] && lat_sign[i] != lat_sign[n]) ct_bad = ct_bad + 1;
        end
    end
    $display("coverage: %0d vectors, low-s flip %0d/%0d, v=1 %0d/%0d, empty tx %0d, >=136 B %0d, multiple of 136 %0d, partial last word %0d",
        NV, cnt_flip, NV, cnt_v1, NV, cnt_empty, cnt_multi, cnt_mult136, cnt_partial);
    if (ct_bad) $display("constant time: DIFFER (%0d mismatching pairs); key leaks %0d", ct_bad, leaks);
    else $display("constant time: equal (pubkey %0d, addr %0d cycles after last input, sign equal within each tx class); key leaks %0d", lat_pub[0], lat_addr[0], leaks);
    if (ct_bad || leaks) errs = errs + 1;
    $display("RESULT %s errors=%0d", errs ? "FAIL" : "PASS", errs);
    $finish;
end
endmodule
