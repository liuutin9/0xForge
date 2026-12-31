// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

`timescale 1ns/1ps
module tb_demo;
localparam REC = 49;
localparam MAX_WORDS = 40;
localparam CMD_LOAD_KEY = 3'd1;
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
reg [63:0] vec [0:REC - 1];
reg [63:0] in_words [0:63];
reg [63:0] out_words [0:15];
reg [63:0] addr_words [0:2];
reg [63:0] sig_words [0:8];
integer out_n, got_status, status_all;
integer cycle = 0;
integer fd, len, ntx, w, c0;

forge_top dut(.clk(clk), .rst_n(rst_n), .in_valid(in_valid), .in_ready(in_ready), .cmd_in(cmd_in), .data_in(data_in),
    .in_last(in_last), .in_byte_cnt(in_byte_cnt), .out_valid(out_valid), .out_ready(out_ready), .data_out(data_out),
    .out_last(out_last), .cmd_out(cmd_out), .out_status(out_status));

always #5 clk = ~clk;
always @(posedge clk) cycle = cycle + 1;

initial begin
`ifdef FSDB
    $fsdbDumpfile("tb_demo.fsdb");
    $fsdbDumpvars(0, tb_demo);
`elsif VCD
    $dumpfile("tb_demo.vcd");
    $dumpvars(0, tb_demo);
`endif
end

task run_cmd;
    input [2:0] cmd;
    input integer nwords;
    input [2:0] last_bytes;
    integer t, done_out;
    begin
        for (w = 0; w < nwords; w = w + 1) begin
            @(negedge clk);
            in_valid = 1;
            cmd_in = cmd;
            data_in = in_words[w];
            in_last = (w == nwords - 1);
            in_byte_cnt = (w == nwords - 1) ? last_bytes : 3'd0;
            t = 0;
            while (!in_ready && t < 3000000) begin @(negedge clk); t = t + 1; end
            if (t >= 3000000) begin $display("TIMEOUT: in_ready stuck low (cmd %0d word %0d)", cmd, w); $finish; end
        end
        @(negedge clk);
        in_valid = 0;
        in_last = 0;
        out_ready = 1;
        out_n = 0;
        done_out = 0;
        t = 0;
        while (!done_out) begin
            #1;
            if (out_valid && out_ready) begin
                out_words[out_n] = data_out;
                out_n = out_n + 1;
                got_status = out_status;
                if (out_last) done_out = 1;
            end
            @(negedge clk);
            t = t + 1;
            if (t >= 3000000) begin $display("TIMEOUT: no output for cmd %0d", cmd); $finish; end
        end
        out_ready = 0;
        if (status_all == 0) status_all = got_status;
    end
endtask

initial begin
    status_all = 0;
    $readmemh("demo_in.hex", vec);
    len = vec[8];
    ntx = (len + 7) / 8;
    repeat (3) @(negedge clk);
    rst_n = 1;

    for (w = 0; w < 4; w = w + 1) in_words[w] = vec[w];
    run_cmd(CMD_LOAD_KEY, 4, 3'd0);
    $display("LOAD_KEY   status %0d", got_status);

    in_words[0] = 0;
    c0 = cycle;
    run_cmd(CMD_GET_ADDR, 1, 3'd0);
    for (w = 0; w < 3; w = w + 1) addr_words[w] = (out_n == 3) ? out_words[w] : 64'd0;
    $display("GET_ADDR   status %0d  %0d cycles  addr %h%h%h", got_status, cycle - c0, addr_words[0], addr_words[1], addr_words[2][63:32]);

    for (w = 0; w < 4; w = w + 1) in_words[w] = vec[4 + w];
    for (w = 0; w < ntx; w = w + 1) in_words[4 + w] = vec[9 + w];
    c0 = cycle;
    run_cmd(CMD_SIGN, 4 + ntx, len % 8);
    $display("SIGN       status %0d  %0d cycles  tx %0d bytes", got_status, cycle - c0, len);
    for (w = 0; w < 9; w = w + 1) sig_words[w] = (out_n == 9) ? out_words[w] : 64'd0;
    $display("  r %h%h%h%h", sig_words[0], sig_words[1], sig_words[2], sig_words[3]);
    $display("  s %h%h%h%h", sig_words[4], sig_words[5], sig_words[6], sig_words[7]);
    $display("  v %0d", sig_words[8]);

    in_words[0] = 0;
    run_cmd(CMD_CLEAR_KEY, 1, 3'd0);

    fd = $fopen("demo_out.hex", "w");
    $fwrite(fd, "%016h\n", status_all);
    for (w = 0; w < 3; w = w + 1) $fwrite(fd, "%016h\n", addr_words[w]);
    for (w = 0; w < 9; w = w + 1) $fwrite(fd, "%016h\n", sig_words[w]);
    $fclose(fd);
    $display("wrote demo_out.hex");
    $finish;
end
endmodule
