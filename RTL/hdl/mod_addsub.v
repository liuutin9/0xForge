// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

module mod_addsub #(
    parameter [255:0] P = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F,
    parameter [255:0] N = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
) (
    input wire clk,
    input wire rst_n,
    input wire in_valid,
    output reg in_ready,
    input wire addsub,
    input wire mod_sel,
    input wire [255:0] a,
    input wire [255:0] b,
    output reg out_valid,
    input wire out_ready,
    output reg [255:0] result
);

    reg next_in_ready;
    reg next_out_valid;
    reg [255:0] next_result;
    reg [255:0] a_q, b_q;
    reg addsub_q, mod_sel_q;
    reg calc_q;
    wire input_en;
    wire output_en;
    wire [255:0] modulus;
    wire [256:0] b_ext;
    wire [256:0] modulus_ext;
    wire [256:0] ab_ext;
    wire [256:0] ab_reduce;
    wire use_ext;

    assign input_en = in_valid && in_ready;
    assign output_en = out_valid && out_ready;
    assign modulus = mod_sel_q ? N : P;
    assign b_ext = addsub_q ? ~{1'b0, b_q} : {1'b0, b_q};
    assign ab_ext = {1'b0, a_q} + b_ext + addsub_q;
    assign modulus_ext = addsub_q ? {1'b0, modulus} : ~{1'b0, modulus};
    // csa
    wire [256:0] csa_s, csa_c;
    assign csa_s = {1'b0, a_q} ^ b_ext ^ modulus_ext;
    assign csa_c = {(a_q & b_ext[255:0]) | (a_q & modulus_ext[255:0]) | (b_ext[255:0] & modulus_ext[255:0]), 1'b1};
    assign ab_reduce = csa_s + csa_c;

    assign use_ext = addsub_q ? !ab_ext[256] : ab_reduce[256];

    always @(posedge clk) begin
        if (!rst_n) begin
            in_ready <= 1'b1;
            out_valid <= 1'b0;
            calc_q <= 1'b0;
        end else begin
            in_ready <= next_in_ready;
            out_valid <= next_out_valid;
            calc_q <= input_en;
        end
    end

    always @(posedge clk) begin
        result <= next_result;
        if (input_en) begin
            a_q <= a;
            b_q <= b;
            addsub_q <= addsub;
            mod_sel_q <= mod_sel;
        end
    end

    always @(*) begin
        if (input_en) begin
            next_in_ready = 1'b0;
            next_out_valid = 1'b0;
            next_result = result;
        end else if (calc_q) begin
            next_in_ready = 1'b0;
            next_out_valid = 1'b1;
            next_result = use_ext ? ab_ext[255:0] : ab_reduce[255:0];
        end else if (output_en) begin
            next_in_ready = 1'b1;
            next_out_valid = 1'b0;
            next_result = result;
        end else begin
            next_in_ready = in_ready;
            next_out_valid = out_valid;
            next_result = result;
        end
    end

endmodule
