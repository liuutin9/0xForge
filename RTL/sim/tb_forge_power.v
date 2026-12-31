// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

`timescale 1ns/1ps
module tb_forge_power;
`ifdef CYCLE
localparam CYCLE = `CYCLE;
`else
localparam CYCLE = 10.0;
`endif
`ifdef START
localparam START = `START;
`else
localparam START = 1594;
`endif
`ifdef LEN
localparam LEN = `LEN;
`else
localparam LEN = 778;
`endif
localparam [255:0] KEY = 256'hC3A596172D4B8E715A0F3C96E1B74D289E3779B97F4A7C151B873593CC9E2D51;
localparam [255:0] K = 256'hB7E151628AED2A6ABF7158809CF4F3C762E7160F38B4DA56A784D9045190CFEF;
localparam [63:0] TX = 64'h0123456789ABCDEF;
localparam [255:0] EXP_R = 256'hdff1d77f2a671c5f36183726db2341be58feae1da2deced843240f7b502ba659;
localparam [255:0] EXP_S = 256'h1313ae37fd5afb18a45225eaca58af97c811f7f5d538cf648c82d29ec5314637;
localparam [63:0] EXP_V = 64'd0;

reg clk = 0, rst_n = 0;
reg in_valid = 0, in_last = 0, out_ready = 1;
reg [2:0] cmd_in = 0;
reg [63:0] data_in = 0;
reg [2:0] in_byte_cnt = 0;
wire in_ready, out_valid, out_last;
wire [63:0] data_out;
wire [2:0] cmd_out;
wire [1:0] out_status;
reg [575:0] got;
integer n;

forge_top dut(.clk(clk), .rst_n(rst_n), .in_valid(in_valid), .in_ready(in_ready), .cmd_in(cmd_in), .data_in(data_in),
    .in_last(in_last), .in_byte_cnt(in_byte_cnt), .out_valid(out_valid), .out_ready(out_ready), .data_out(data_out),
    .out_last(out_last), .cmd_out(cmd_out), .out_status(out_status));

always #(CYCLE / 2.0) clk = ~clk;

`ifdef SDF
initial $sdf_annotate("forge_top.sdf", dut);
`endif

task send;
    input [2:0] cmd;
    input [63:0] word;
    input last;
    begin
        @(negedge clk);
        in_valid = 1;
        cmd_in = cmd;
        data_in = word;
        in_last = last;
        while (in_ready !== 1'b1) @(negedge clk);
    end
endtask

task receive;
    reg finished;
    begin
        got = 0;
        n = 0;
        finished = 0;
        while (!finished) begin
            #(CYCLE / 2.0 - 1.0);
            if (out_valid === 1'b1) begin
                got = {got[511:0], data_out};
                n = n + 1;
                finished = (out_last !== 1'b0);
            end
            @(negedge clk);
        end
    end
endtask

initial begin
    repeat (3) @(negedge clk);
    rst_n = 1;
    send(3'd1, KEY[255:192], 1'b0);
    send(3'd1, KEY[191:128], 1'b0);
    send(3'd1, KEY[127:64], 1'b0);
    send(3'd1, KEY[63:0], 1'b1);
    @(negedge clk);
    in_valid = 0;
    receive;
    if (n != 1 || got !== 576'd0 || out_status !== 2'd0) begin
        $display("RESULT FAIL LOAD_KEY status %b data %h", out_status, got[63:0]);
        $finish;
    end
    send(3'd4, K[255:192], 1'b0);
    send(3'd4, K[191:128], 1'b0);
    send(3'd4, K[127:64], 1'b0);
    send(3'd4, K[63:0], 1'b0);
    send(3'd4, TX, 1'b1);
    @(negedge clk);
    in_valid = 0;
    in_last = 0;
    repeat (START) @(negedge clk);
    $display("power window start %.3f ns", $realtime);
`ifdef VCD
    $dumpfile("forge_power.vcd");
    $dumpvars(0, dut);
`else
    $fsdbDumpfile("forge_power.fsdb");
    $fsdbDumpvars(0, dut);
`endif
    repeat (LEN) @(negedge clk);
    $display("power window end   %.3f ns (%0d cycles)", $realtime, LEN);
`ifdef VCD
    $dumpoff;
`else
    $fsdbDumpoff;
`endif
`ifdef CHECK
    receive;
    if (n != 9 || got !== {EXP_R, EXP_S, EXP_V}) $display("RESULT FAIL signature %h", got);
    else $display("RESULT PASS signature correct");
`endif
    $finish;
end
endmodule
