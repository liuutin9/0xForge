// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

module keccak256 (
    input wire clk,
    input wire rst_n,
    input wire start,
    input wire in_valid,
    output reg in_ready,
    input wire [63:0] in_data,
    input wire in_last,
    input wire [3:0] in_nbytes,
    output reg out_valid,
    input wire out_ready,
    output reg [255:0] digest
);

    localparam S_IDLE = 3'd0;
    localparam S_ABSORB = 3'd1;
    localparam S_PAD = 3'd2;
    localparam S_PERM = 3'd3;
    localparam S_DONE = 3'd4;

    localparam RATE_LANES = 5'd17;
    localparam LAST_ROUND = 5'd23;

    reg [2:0] state, next_state;
    reg [63:0] lanes [0:24];
    reg [63:0] next_lanes [0:24];
    reg [4:0] lane_idx, next_lane_idx;
    reg [4:0] round_cnt, next_round_cnt;
    reg [7:0] pad_pos, next_pad_pos;
    reg pad_after_perm, next_pad_after_perm;
    reg final_perm, next_final_perm;
    reg [255:0] next_digest;
    reg [63:0] absorb_lanes [0:24];
    reg [63:0] pad_lanes [0:24];
    reg [63:0] theta_c [0:4];
    reg [63:0] theta_d [0:4];
    reg [63:0] theta_lanes [0:24];
    reg [63:0] rho_pi_b [0:24];
    reg [63:0] word_masked;
    reg [63:0] word_le;
    reg [63:0] round_const;
    reg [255:0] round_digest;
    reg [63:0] round_lanes [0:24];

    wire next_in_ready, next_out_valid;
    wire input_en, output_en;
    wire [3:0] word_nbytes;
    wire [63:0] word_mask;
    wire word_full;
    wire [4:0] lane_idx_inc;
    wire block_full;

    integer i, j, k, h, l, m, n, o, p;

    assign input_en = in_valid && in_ready;
    assign output_en = out_valid && out_ready;

    // word_mask、word_masked：只保留有效的 byte。不是最後一個 word 就全保留；最後一個 word 依 in_nbytes 保留最高的幾個 byte。
    assign word_nbytes = in_last ? in_nbytes : 4'd8;
    assign word_mask = (~64'd0) << ((4'd8 - word_nbytes) * 8); // 保留最高的 word_nbytes 個 byte，因為可能沒放滿。
    assign word_full = (word_nbytes == 4'd8);
    assign lane_idx_inc = lane_idx + 5'd1;
    assign block_full = word_full && (lane_idx_inc == RATE_LANES);
    assign next_in_ready = (next_state == S_ABSORB);
    assign next_out_valid = (next_state == S_DONE);

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            in_ready <= 1'b0;
            out_valid <= 1'b0;
        end else begin
            state <= next_state;
            in_ready <= next_in_ready;
            out_valid <= next_out_valid;
        end
    end

    always @(posedge clk) begin
        for (n = 0; n < 25; n = n + 1) begin
            lanes[n] <= next_lanes[n];
        end
        lane_idx <= next_lane_idx;
        round_cnt <= next_round_cnt;
        pad_pos <= next_pad_pos;
        pad_after_perm <= next_pad_after_perm;
        final_perm <= next_final_perm;
        digest <= next_digest;
    end

    always @(*) begin
        case (state)
            S_IDLE: next_state = start ? S_ABSORB : S_IDLE;
            S_ABSORB: next_state = input_en ? (block_full ? S_PERM : (in_last ? S_PAD : S_ABSORB)) : S_ABSORB;
            S_PAD: next_state = S_PERM;
            S_PERM: next_state = (round_cnt == LAST_ROUND) ? (final_perm ? S_DONE : (pad_after_perm ? S_PAD : S_ABSORB)) : S_PERM;
            S_DONE: next_state = output_en ? S_IDLE : S_DONE;
            default: next_state = S_IDLE;
        endcase
    end

    always @(*) begin
        for (o = 0; o < 25; o = o + 1) begin
            case (state)
                S_IDLE: next_lanes[o] = start ? 64'd0 : lanes[o];
                S_ABSORB: next_lanes[o] = input_en ? absorb_lanes[o] : lanes[o];
                S_PAD: next_lanes[o] = pad_lanes[o];
                S_PERM: next_lanes[o] = round_lanes[o];
                default: next_lanes[o] = lanes[o];
            endcase
        end
    end

    always @(*) begin
        next_round_cnt = (state == S_PERM) ? ((round_cnt == LAST_ROUND) ? 5'd0 : round_cnt + 5'd1) : 5'd0;
    end

    always @(*) begin
        case (state)
            S_IDLE: begin
                next_lane_idx = 5'd0;
                next_pad_pos = 8'd0;
                next_pad_after_perm = 1'b0;
                next_final_perm = 1'b0;
            end
            S_ABSORB: begin
                next_lane_idx = (input_en && word_full) ? (block_full ? 5'd0 : lane_idx_inc) : lane_idx;
                next_pad_pos = (input_en && in_last) ? (word_full ? (block_full ? 8'd0 : {lane_idx_inc, 3'd0}) : {lane_idx, 3'd0} + {4'd0, in_nbytes}) : pad_pos;
                next_pad_after_perm = input_en && in_last && block_full;
                next_final_perm = 1'b0;
            end
            S_PAD: begin
                next_lane_idx = 5'd0;
                next_pad_pos = pad_pos;
                next_pad_after_perm = 1'b0;
                next_final_perm = 1'b1;
            end
            S_PERM: begin
                next_lane_idx = 5'd0;
                next_pad_pos = pad_pos;
                next_pad_after_perm = pad_after_perm;
                next_final_perm = final_perm;
            end
            default: begin
                next_lane_idx = lane_idx;
                next_pad_pos = pad_pos;
                next_pad_after_perm = pad_after_perm;
                next_final_perm = final_perm;
            end
        endcase
    end

    always @(*) begin
        word_masked = in_data & word_mask;
    end

    // 介面上第一個 byte 在 [63:56]，但 Keccak 的 lane 規定第一個 byte 在 [7:0]，所以要 byte-swap。
    // 純 reinterpret 應該不會真的合東西。
    always @(*) begin
        for (i = 0; i < 8; i = i + 1) begin
            word_le[i * 8 +: 8] = word_masked[(7 - i) * 8 +: 8];
        end
    end

    // permutation 的第一步是 theta，計算每一列的 parity，然後再 XOR 回去。
    always @(*) begin
        for (j = 0; j < 5; j = j + 1) begin
            theta_c[j] = lanes[j] ^ lanes[j + 5] ^ lanes[j + 10] ^ lanes[j + 15] ^ lanes[j + 20];
        end
        for (j = 0; j < 5; j = j + 1) begin
            theta_d[j] = theta_c[(j + 4) % 5] ^ {theta_c[(j + 1) % 5][62:0], theta_c[(j + 1) % 5][63]};
        end
        for (j = 0; j < 25; j = j + 1) begin
            theta_lanes[j] = lanes[j] ^ theta_d[j % 5];
        end
    end

    // reinterpret 應該不耗 timing。
    // 每個 lane 旋轉固定位數，再搬到新的位置。
    always @(*) begin
        rho_pi_b[0] = theta_lanes[0];
        rho_pi_b[10] = {theta_lanes[1][62:0], theta_lanes[1][63:63]};
        rho_pi_b[20] = {theta_lanes[2][1:0], theta_lanes[2][63:2]};
        rho_pi_b[5] = {theta_lanes[3][35:0], theta_lanes[3][63:36]};
        rho_pi_b[15] = {theta_lanes[4][36:0], theta_lanes[4][63:37]};
        rho_pi_b[16] = {theta_lanes[5][27:0], theta_lanes[5][63:28]};
        rho_pi_b[1] = {theta_lanes[6][19:0], theta_lanes[6][63:20]};
        rho_pi_b[11] = {theta_lanes[7][57:0], theta_lanes[7][63:58]};
        rho_pi_b[21] = {theta_lanes[8][8:0], theta_lanes[8][63:9]};
        rho_pi_b[6] = {theta_lanes[9][43:0], theta_lanes[9][63:44]};
        rho_pi_b[7] = {theta_lanes[10][60:0], theta_lanes[10][63:61]};
        rho_pi_b[17] = {theta_lanes[11][53:0], theta_lanes[11][63:54]};
        rho_pi_b[2] = {theta_lanes[12][20:0], theta_lanes[12][63:21]};
        rho_pi_b[12] = {theta_lanes[13][38:0], theta_lanes[13][63:39]};
        rho_pi_b[22] = {theta_lanes[14][24:0], theta_lanes[14][63:25]};
        rho_pi_b[23] = {theta_lanes[15][22:0], theta_lanes[15][63:23]};
        rho_pi_b[8] = {theta_lanes[16][18:0], theta_lanes[16][63:19]};
        rho_pi_b[18] = {theta_lanes[17][48:0], theta_lanes[17][63:49]};
        rho_pi_b[3] = {theta_lanes[18][42:0], theta_lanes[18][63:43]};
        rho_pi_b[13] = {theta_lanes[19][55:0], theta_lanes[19][63:56]};
        rho_pi_b[14] = {theta_lanes[20][45:0], theta_lanes[20][63:46]};
        rho_pi_b[24] = {theta_lanes[21][61:0], theta_lanes[21][63:62]};
        rho_pi_b[9] = {theta_lanes[22][2:0], theta_lanes[22][63:3]};
        rho_pi_b[19] = {theta_lanes[23][7:0], theta_lanes[23][63:8]};
        rho_pi_b[4] = {theta_lanes[24][49:0], theta_lanes[24][63:50]};
    end

    // 24 輪各有一個不同的 round const
    always @(*) begin
        case (round_cnt)
            5'd0: round_const = 64'h0000000000000001;
            5'd1: round_const = 64'h0000000000008082;
            5'd2: round_const = 64'h800000000000808A;
            5'd3: round_const = 64'h8000000080008000;
            5'd4: round_const = 64'h000000000000808B;
            5'd5: round_const = 64'h0000000080000001;
            5'd6: round_const = 64'h8000000080008081;
            5'd7: round_const = 64'h8000000000008009;
            5'd8: round_const = 64'h000000000000008A;
            5'd9: round_const = 64'h0000000000000088;
            5'd10: round_const = 64'h0000000080008009;
            5'd11: round_const = 64'h000000008000000A;
            5'd12: round_const = 64'h000000008000808B;
            5'd13: round_const = 64'h800000000000008B;
            5'd14: round_const = 64'h8000000000008089;
            5'd15: round_const = 64'h8000000000008003;
            5'd16: round_const = 64'h8000000000008002;
            5'd17: round_const = 64'h8000000000000080;
            5'd18: round_const = 64'h000000000000800A;
            5'd19: round_const = 64'h800000008000000A;
            5'd20: round_const = 64'h8000000080008081;
            5'd21: round_const = 64'h8000000000008080;
            5'd22: round_const = 64'h0000000080000001;
            default: round_const = 64'h8000000080008008;
        endcase
    end

    // round_lanes[i] = rho_pi_b[i] ^ (~rho_pi_b[右邊一格] & rho_pi_b[右邊兩格]) ^ ((i == 0) ? round_const : 64'd0);
    // 到這裡 rho_phi_b 已經過有一段距離的計算了，可能可以注意 timing 的問題
    always @(*) begin
        for (k = 0; k < 25; k = k + 1) begin
            round_lanes[k] = rho_pi_b[k] ^ (~rho_pi_b[(k % 5 + 1) % 5 + 5 * (k / 5)] & rho_pi_b[(k % 5 + 2) % 5 + 5 * (k / 5)]) ^ ((k == 0) ? round_const : 64'd0);
        end
    end

    // absorb 是 Keccak 結構裡的術語，意思是把輸入的資料用 XOR 的方式混進 state 裡
    // 每收到一個 64-bit word，就 XOR 進 lane_idx 指到的那個 lane，其他 lane 不變，然後 lane_idx 加 1
    always @(*) begin
        for (h = 0; h < 25; h = h + 1) begin
            absorb_lanes[h] = (h == lane_idx) ? (lanes[h] ^ word_le) : lanes[h];
        end
    end

    // padding
    always @(*) begin
        for (l = 0; l < 25; l = l + 1) begin
            for (m = 0; m < 8; m = m + 1) begin
                pad_lanes[l][m * 8 +: 8] = lanes[l][m * 8 +: 8] ^ ((l * 8 + m == pad_pos) ? 8'h01 : 8'h00) ^ ((l * 8 + m == 135) ? 8'h80 : 8'h00);
            end
        end
    end

    // reinterpret，應該不耗 timing。Keccak 的 digest 是把 state 的前 4 個 lane 取出來，然後每個 lane 的 byte 順序要反過來。
    always @(*) begin
        for (p = 0; p < 4; p = p + 1) begin
            for (j = 0; j < 8; j = j + 1) begin
                round_digest[(31 - (p * 8 + j)) * 8 +: 8] = round_lanes[p][j * 8 +: 8];
            end
        end
    end

    always @(*) begin
        if (state == S_PERM && round_cnt == LAST_ROUND && final_perm) begin
            next_digest = round_digest;
        end else begin
            next_digest = digest;
        end
    end

endmodule
