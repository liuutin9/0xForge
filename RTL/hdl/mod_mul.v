// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

module mod_mul #(
    parameter [255:0] P = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F,
    parameter [255:0] N = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141,
    parameter [255:0] C_P = 256'h1000003D1,
    parameter [255:0] C_N = 256'h14551231950B75FC4402DA1732FC9BEBF
) (
    input wire clk,
    input wire rst_n,
    input wire in_valid,
    output reg in_ready,
    input wire mod_sel,
    input wire [255:0] a,
    input wire [255:0] b,
    output reg out_valid,
    input wire out_ready,
    output reg [255:0] result
);

    localparam S_IDLE = 3'd0;
    localparam S_MUL = 3'd1;
    localparam S_LOAD = 3'd2;
    localparam S_FOLD = 3'd3;
    localparam S_FINAL = 3'd4;
    localparam S_DONE = 3'd5;
    localparam S_DRAIN = 3'd6; // wait for the multiplier pipeline to flush into acc

    reg [2:0] state, next_state;
    reg [255:0] a_reg, next_a_reg;
    reg [255:0] b_reg, next_b_reg;
    reg mod_sel_reg, next_mod_sel_reg;
    reg [511:0] acc, next_acc;
    reg [255:0] high_reg, next_high_reg;
    reg [1:0] i_cnt, next_i_cnt;
    reg [1:0] j_cnt, next_j_cnt;
    reg [1:0] fold_cnt, next_fold_cnt;
    reg next_in_ready;
    reg next_out_valid;
    reg [255:0] next_result;

    // ---- multiplier pipeline (cuts the old mux -> 64x64 mul -> shift -> 512b add path) ----
    // s1: operand select + 64x64 multiply                -> prod_q
    // s2: limb shift + 512-bit accumulate                -> acc
    reg [127:0] prod_q;
    reg [2:0]   pos1;
    reg         v1;
    reg [1:0]   drain_cnt, next_drain_cnt;
    reg         final_pending, next_final_pending;

    wire input_en;
    wire output_en;
    wire [255:0] modulus;
    wire [255:0] c_const;
    wire [2:0] c_limbs;
    wire [2:0] h_limbs;
    wire fold_last;
    wire i_last;
    wire j_last;
    wire [63:0] mul_x;
    wire [63:0] mul_y;
    wire [127:0] product;
    wire issue_v;
    wire [2:0] limb_pos;
    wire [511:0] product_shifted;
    wire [511:0] acc_sum;
    wire [256:0] final_diff;
    wire [255:0] final_result;

    assign input_en = in_valid && in_ready;
    assign output_en = out_valid && out_ready;
    
    assign modulus = mod_sel_reg ? N : P;
    assign c_const = mod_sel_reg ? C_N : C_P;
    assign c_limbs = mod_sel_reg ? 3'd3 : 3'd1;
    assign h_limbs = (fold_cnt == 2'd0) ? 3'd4 : (mod_sel_reg && fold_cnt == 2'd1) ? 3'd3 : 3'd1;
    assign fold_last = mod_sel_reg ? (fold_cnt == 2'd3) : (fold_cnt == 2'd2);
    assign i_last = (state == S_MUL) ? (i_cnt == 2'd3) : ({1'b0, i_cnt} == h_limbs - 3'd1);
    assign j_last = (state == S_MUL) ? (j_cnt == 2'd3) : ({1'b0, j_cnt} == c_limbs - 3'd1);
    assign mul_x = (state == S_MUL) ? a_reg[i_cnt * 64 +: 64] : high_reg[i_cnt * 64 +: 64];
    assign mul_y = (state == S_MUL) ? b_reg[j_cnt * 64 +: 64] : c_const[j_cnt * 64 +: 64];
    assign issue_v = (state == S_MUL) || (state == S_FOLD);
    assign limb_pos = i_cnt + j_cnt;
    assign product = mul_x * mul_y; // s1: 64-bit multiplication
    assign product_shifted = {384'd0, prod_q} << (pos1 * 64); // s2 shift (pos1 = position of prod_q)
    assign acc_sum = acc + product_shifted;
    assign final_diff = {1'b0, acc[255:0]} - {1'b0, modulus};
    assign final_result = final_diff[256] ? acc[255:0] : final_diff[255:0];

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            in_ready <= 1'b1;
            out_valid <= 1'b0;
            v1 <= 1'b0;
            final_pending <= 1'b0;
        end else begin
            v1 <= issue_v;
            final_pending <= next_final_pending;
            state <= next_state;
            in_ready <= next_in_ready;
            out_valid <= next_out_valid;
        end
    end

    always @(posedge clk) begin
        a_reg <= next_a_reg;
        b_reg <= next_b_reg;
        mod_sel_reg <= next_mod_sel_reg;
        acc <= next_acc;
        high_reg <= next_high_reg;
        i_cnt <= next_i_cnt;
        j_cnt <= next_j_cnt;
        fold_cnt <= next_fold_cnt;
        result <= next_result;
        drain_cnt <= next_drain_cnt;
        // pipeline data registers
        pos1   <= limb_pos;
        prod_q <= product;
    end

    always @(*) begin
        case (state)
            S_IDLE: next_state = input_en ? S_MUL : S_IDLE;
            S_MUL: next_state = (i_last && j_last) ? S_DRAIN : S_MUL;
            S_LOAD: next_state = S_FOLD;
            S_FOLD: next_state = (i_last && j_last) ? S_DRAIN : S_FOLD;
            S_DRAIN: next_state = (drain_cnt == 2'd0) ? (final_pending ? S_FINAL : S_LOAD) : S_DRAIN;
            S_FINAL: next_state = S_DONE;
            S_DONE: next_state = output_en ? S_IDLE : S_DONE;
            default: next_state = S_IDLE;
        endcase
    end

    always @(*) begin
        next_in_ready = (next_state == S_IDLE);
        next_out_valid = (next_state == S_DONE);
    end

    always @(*) begin
        if (state == S_IDLE && input_en) begin
            next_a_reg = a;
            next_b_reg = b;
            next_mod_sel_reg = mod_sel;
        end else begin
            next_a_reg = a_reg;
            next_b_reg = b_reg;
            next_mod_sel_reg = mod_sel_reg;
        end
    end

    always @(*) begin
        next_acc = acc;
        next_high_reg = high_reg;
        if (v1) begin
            next_acc = acc_sum;
        end else begin
            case (state)
                S_IDLE: next_acc = 512'd0;
                S_LOAD: begin
                    next_acc = {256'd0, acc[255:0]};
                    next_high_reg = acc[511:256];
                end
                default: ;
            endcase
        end
    end

    always @(*) begin
        next_drain_cnt = (state == S_DRAIN) ? drain_cnt + 2'd1 : 2'd0;
        if (state == S_IDLE) next_final_pending = 1'b0;
        else if (state == S_FOLD && i_last && j_last && fold_last) next_final_pending = 1'b1;
        else next_final_pending = final_pending;
    end

    always @(*) begin
        case (state)
            S_MUL, S_FOLD: begin
                next_j_cnt = j_last ? 2'd0 : j_cnt + 2'd1;
                next_i_cnt = j_last ? (i_last ? 2'd0 : i_cnt + 2'd1) : i_cnt;
            end
            default: begin
                next_j_cnt = 2'd0;
                next_i_cnt = 2'd0;
            end
        endcase
    end

    always @(*) begin
        case (state)
            S_IDLE: next_fold_cnt = 2'd0;
            S_FOLD: next_fold_cnt = (i_last && j_last && !fold_last) ? fold_cnt + 2'd1 : fold_cnt;
            default: next_fold_cnt = fold_cnt;
        endcase
    end

    always @(*) begin
        if (state == S_FINAL) begin
            next_result = final_result;
        end else begin
            next_result = result;
        end
    end

endmodule
