// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

module forge_top (
    input wire clk,
    input wire rst_n,
    input wire in_valid,
    output wire in_ready,
    input wire [2:0] cmd_in,
    input wire [63:0] data_in,
    input wire in_last,
    input wire [2:0] in_byte_cnt,
    output wire out_valid,
    input wire out_ready,
    output wire [63:0] data_out,
    output wire out_last,
    output wire [2:0] cmd_out,
    output wire [1:0] out_status
);

    // `include "ucode_entry.vh"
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


    localparam [255:0] N = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
    localparam [255:0] P_MINUS_2 = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2D;
    localparam [255:0] N_MINUS_2 = 256'hFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD036413F;

    localparam CMD_LOAD_KEY = 3'd1;
    localparam CMD_GET_PUBKEY = 3'd2;
    localparam CMD_GET_ADDR = 3'd3;
    localparam CMD_SIGN = 3'd4;
    localparam CMD_CLEAR_KEY = 3'd7;

    localparam ST_OK = 2'd0;
    localparam ST_NO_KEY = 2'd1;
    localparam ST_RANGE = 2'd2;
    localparam ST_BAD_CMD = 2'd3;

    localparam R_X0 = 4'd0;
    localparam R_Y0 = 4'd1;
    localparam R_T0 = 4'd6;
    localparam R_T3 = 4'd9;

    localparam S_RECV = 5'd0;
    localparam S_DECODE = 5'd1;
    localparam S_K_START = 5'd2;
    localparam S_TX = 5'd3;
    localparam S_TX_EMPTY = 5'd4;
    localparam S_HASH_WAIT = 5'd5;
    localparam S_SIGN_CHECK = 5'd6;
    localparam S_SM_BEGIN = 5'd7;
    localparam S_LADDER_ADD = 5'd8;
    localparam S_LADDER_DBL = 5'd9;
    localparam S_LADDER_NEXT = 5'd10;
    localparam S_INV_BEGIN = 5'd11;
    localparam S_INV_SQR = 5'd12;
    localparam S_INV_MUL = 5'd13;
    localparam S_INV_NEXT = 5'd14;
    localparam S_AFFINE = 5'd15;
    localparam S_RD_X = 5'd16;
    localparam S_RD_Y = 5'd17;
    localparam S_AFTER_SM = 5'd18;
    localparam S_ADDR_KSTART = 5'd19;
    localparam S_ADDR_FEED = 5'd20;
    localparam S_ADDR_WAIT = 5'd21;
    localparam S_SIGN_INVSET = 5'd22;
    localparam S_SIGN_POST = 5'd23;
    localparam S_RD_R = 5'd24;
    localparam S_RD_S = 5'd25;
    localparam S_SIGN_FINISH = 5'd26;
    localparam S_RESP = 5'd27;
    localparam S_OUT = 5'd28;
    localparam S_CALL = 5'd29;
    localparam S_CALL_WAIT = 5'd30;
    localparam S_VAL_WAIT = 5'd31;

    reg [4:0] state, next_state;
    reg [2:0] cmd_reg, next_cmd_reg;
    reg [2:0] word_cnt, next_word_cnt;
    reg [255:0] val_buf, next_val_buf;
    reg empty_tx, next_empty_tx;
    reg [7:0] call_entry, next_call_entry;
    reg [4:0] call_ret, next_call_ret;
    reg [7:0] bit_idx, next_bit_idx;
    reg [7:0] exp_idx, next_exp_idx;
    reg inv_mod_n, next_inv_mod_n;
    reg [4:0] inv_ret, next_inv_ret;
    reg swap_reg, next_swap_reg;
    reg parity_reg, next_parity_reg;
    reg x_ge_n, next_x_ge_n;
    reg r_zero, next_r_zero;
    reg s_zero, next_s_zero;
    reg [1:0] status_reg, next_status_reg;
    reg [63:0] out_buf [0:8];
    reg [63:0] next_out_buf [0:8];
    reg [3:0] out_count, next_out_count;
    reg [3:0] out_idx, next_out_idx;
    reg [2:0] feed_idx, next_feed_idx;
    reg [3:0] rf_read_addr;
    reg [3:0] kec_nbytes;
    integer i;

    wire input_en;
    wire output_en;
    wire val_ok;
    wire next_val_ok;
    wire ladder_bit;
    wire exp_bit;
    wire [3:0] tx_nbytes;
    wire seq_start;
    wire [7:0] seq_entry;
    // wire seq_busy;
    wire seq_done;
    wire seq_flip;
    wire [7:0] rom_addr;
    wire [17:0] rom_instr;
    wire [4:0] raddr_a;
    wire [4:0] raddr_b;
    wire [255:0] rdata_a;
    wire [255:0] rdata_b;
    wire [255:0] rdata_c;
    wire rf_we;
    wire [3:0] rf_waddr;
    wire [255:0] rf_wdata;
    wire key_we;
    wire key_clr;
    wire scalar_we;
    wire hash_we;
    wire key_bit;
    wire scalar_bit;
    wire key_valid;
    wire mul_in_valid;
    wire mul_in_ready;
    wire mul1_in_valid, mul1_in_ready, mul1_out_valid, mul1_out_ready;
    wire [255:0] mul1_result;
    wire mul_mod_sel;
    wire [255:0] mul_a;
    wire [255:0] mul_b;
    wire mul_out_valid;
    wire mul_out_ready;
    wire [255:0] mul_result;
    wire addsub_in_valid;
    wire addsub_in_ready;
    wire addsub_op;
    wire addsub_mod_sel;
    wire [255:0] addsub_a;
    wire [255:0] addsub_b;
    wire addsub_out_valid;
    wire addsub_out_ready;
    wire [255:0] addsub_result;
    wire kec_start;
    wire kec_in_valid;
    wire kec_in_ready;
    wire [63:0] kec_in_data;
    wire kec_in_last;
    wire [3:0] kec_in_nbytes;
    wire kec_out_valid;
    wire kec_out_ready;
    wire [255:0] kec_digest;

    ucode_rom u_rom(.addr(rom_addr), .instr(rom_instr));

    reg_file u_rf(.clk(clk), .rst_n(rst_n), .swap(swap_reg), .raddr_a(raddr_a), .raddr_b(raddr_b), .rdata_a(rdata_a), .rdata_b(rdata_b),
        .raddr_c(rf_read_addr), .rdata_c(rdata_c), .we(rf_we), .waddr(rf_waddr), .wdata(rf_wdata),
        .key_we(key_we), .key_clr(key_clr), .key_in(val_buf), .scalar_we(scalar_we), .scalar_in(val_buf),
        .hash_we(hash_we), .hash_in(kec_digest), .bit_sel(bit_idx), .key_bit(key_bit), .scalar_bit(scalar_bit), .key_valid(key_valid));

    sequencer u_seq(.clk(clk), .rst_n(rst_n), .start(seq_start), .entry(seq_entry),/* .busy(seq_busy),*/ .done(seq_done), .flip(seq_flip),
        .rom_addr(rom_addr), .rom_instr(rom_instr), .raddr_a(raddr_a), .raddr_b(raddr_b), .rdata_a(rdata_a), .rdata_b(rdata_b),
        .rf_we(rf_we), .rf_waddr(rf_waddr), .rf_wdata(rf_wdata),
        .mul_in_valid(mul_in_valid), .mul_in_ready(mul_in_ready), .mul_mod_sel(mul_mod_sel), .mul_a(mul_a), .mul_b(mul_b),
        .mul_out_valid(mul_out_valid), .mul_out_ready(mul_out_ready), .mul_result(mul_result),
        .mul1_in_valid(mul1_in_valid), .mul1_in_ready(mul1_in_ready), .mul1_out_valid(mul1_out_valid), .mul1_out_ready(mul1_out_ready), .mul1_result(mul1_result),
        .addsub_in_valid(addsub_in_valid), .addsub_in_ready(addsub_in_ready), .addsub_op(addsub_op), .addsub_mod_sel(addsub_mod_sel),
        .addsub_a(addsub_a), .addsub_b(addsub_b), .addsub_out_valid(addsub_out_valid), .addsub_out_ready(addsub_out_ready), .addsub_result(addsub_result));

    mod_mul u_mul(.clk(clk), .rst_n(rst_n), .in_valid(mul_in_valid), .in_ready(mul_in_ready), .mod_sel(mul_mod_sel), .a(mul_a), .b(mul_b),
        .out_valid(mul_out_valid), .out_ready(mul_out_ready), .result(mul_result));

    mod_mul u_mul1(.clk(clk), .rst_n(rst_n), .in_valid(mul1_in_valid), .in_ready(mul1_in_ready), .mod_sel(mul_mod_sel), .a(mul_a), .b(mul_b), .out_valid(mul1_out_valid), .out_ready(mul1_out_ready), .result(mul1_result));
    mod_addsub u_addsub(.clk(clk), .rst_n(rst_n), .in_valid(addsub_in_valid), .in_ready(addsub_in_ready), .addsub(addsub_op), .mod_sel(addsub_mod_sel),
        .a(addsub_a), .b(addsub_b), .out_valid(addsub_out_valid), .out_ready(addsub_out_ready), .result(addsub_result));

    keccak256 u_keccak(.clk(clk), .rst_n(rst_n), .start(kec_start), .in_valid(kec_in_valid), .in_ready(kec_in_ready), .in_data(kec_in_data),
        .in_last(kec_in_last), .in_nbytes(kec_in_nbytes), .out_valid(kec_out_valid), .out_ready(kec_out_ready), .digest(kec_digest));

    assign in_ready = (state == S_RECV) || (state == S_TX && kec_in_ready); // 可以收輸入：在 S_RECV，或 S_TX 時 keccak 也能收
    assign input_en = in_valid && in_ready; // 輸入 handshake 成立，這個 cycle 收下一個 word
    assign out_valid = (state == S_OUT); // 在 S_OUT 時 data_out 有效
    assign output_en = out_valid && out_ready; // 輸出 handshake 成立，host 收下一個 word
    assign data_out = out_buf[out_idx]; // 目前要送出的 word
    assign out_last = (out_idx == out_count - 4'd1); // 這次回應的最後一個 word
    assign cmd_out = cmd_reg; // 回傳這筆回應所屬的 opcode
    assign out_status = status_reg; // 回傳 status：OK / NO_KEY / RANGE / BAD_CMD
    assign val_ok = next_val_ok;
    assign next_val_ok = (val_buf != 256'd0) && (val_buf < N); // 收到的 key 或 k 在合法範圍 1 <= v < n
    assign ladder_bit = (cmd_reg == CMD_SIGN) ? scalar_bit : key_bit; // ladder 用的 scalar bit：SIGN 用 k，其他用私鑰 d
    assign exp_bit = inv_mod_n ? N_MINUS_2[exp_idx] : P_MINUS_2[exp_idx]; // Fermat 反元素目前的指數 bit（n-2 或 p-2）
    assign tx_nbytes = (in_byte_cnt == 3'd0) ? 4'd8 : {1'b0, in_byte_cnt}; // tx 最後一個 word 的有效 byte 數，0 代表 8
    assign seq_start = (state == S_CALL); // 啟動 sequencer（一個 cycle 的 pulse）
    assign seq_entry = call_entry; // 要執行的 microcode 起始位址
    assign key_we = (state == S_DECODE) && (cmd_reg == CMD_LOAD_KEY) && val_ok; // LOAD_KEY 且 key 合法：寫入 RF 的 key
    assign key_clr = (state == S_DECODE) && (cmd_reg == CMD_CLEAR_KEY); // CLEAR_KEY：清掉 key，key_valid 變 0
    assign scalar_we = (state == S_SIGN_CHECK) && key_valid && val_ok; // SIGN 檢查通過：把 k 寫入 RF 的 scalar
    assign hash_we = (state == S_HASH_WAIT) && kec_out_valid; // 交易 hash 算好：digest 寫入 RF 的 hash（z）
    assign kec_start = (state == S_K_START) || (state == S_ADDR_KSTART); // 開始新的 Keccak 訊息，清空 state
    assign kec_in_valid = (state == S_TX && in_valid) || (state == S_TX_EMPTY) || (state == S_ADDR_FEED); // 送給 keccak 的 word 有效：tx 資料、空交易或 x||y
    assign kec_in_data = (state == S_ADDR_FEED) ? out_buf[feed_idx] : data_in; // keccak 輸入：GET_ADDR 用 x||y，SIGN 用 data_in
    assign kec_in_last = (state == S_ADDR_FEED) ? (feed_idx == 3'd7) : ((state == S_TX_EMPTY) || in_last); // Keccak 訊息的最後一個 word
    assign kec_in_nbytes = kec_nbytes; // 這個 word 給 keccak 的有效 byte 數
    assign kec_out_ready = (state == S_HASH_WAIT) || (state == S_ADDR_WAIT); // 準備好收 keccak 的 digest

    always @(*) begin
        case (state)
            S_TX_EMPTY: kec_nbytes = 4'd0; // 空交易：送一個 0 byte 的結尾 word，只觸發 padding
            S_TX: kec_nbytes = in_last ? tx_nbytes : 4'd8; // 收 tx：最後一個 word 依 in_byte_cnt，其餘 8 byte 全有效
            default: kec_nbytes = 4'd8; // 其他（GET_ADDR 餵 x||y）：每個 word 都是滿的 8 byte
        endcase
    end

    always @(*) begin
        case (state)
            S_RD_X: rf_read_addr = R_X0; // 讀公鑰或 R 點的 x（轉 affine 後放在 X0）
            S_RD_Y: rf_read_addr = R_Y0; // 讀公鑰或 R 點的 y（轉 affine 後放在 Y0）
            S_RD_R: rf_read_addr = R_T0; // 讀簽章的 r（ECDSA_PRE 算完放在 T0）
            S_RD_S: rf_read_addr = R_T3; // 讀簽章的 s（ECDSA_POST 算完、做過 low-s 後放在 T3）
            default: rf_read_addr = R_X0; // 其他 state 不會用到讀埠 c，給固定值避免 latch
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_RECV; // FSM 目前的 state，reset 後回到等指令
            word_cnt <= 3'd0; // 這筆指令收到第幾個 word，歸零才能正確辨認下一個 word 是指令開頭
            swap_reg <= 1'b0; // ladder 的 swap 控制，決定 RF 位址 0-2 和 3-5 是否互換，reset 時不交換
            out_idx <= 4'd0; // 目前送到 out_buf 的第幾個 word，從 0 開始
            status_reg <= ST_OK; // 這次回應的 status
        end else begin
            state <= next_state;
            word_cnt <= next_word_cnt;
            swap_reg <= next_swap_reg;
            out_idx <= next_out_idx;
            status_reg <= next_status_reg;
        end
    end

    always @(posedge clk) begin
        cmd_reg <= next_cmd_reg; // 鎖存的 opcode，在指令第一個 word 時存入
        val_buf <= next_val_buf; // 收到的 256-bit 值：LOAD_KEY 的私鑰 d 或 SIGN 的 nonce k
        empty_tx <= next_empty_tx; // SIGN 的第 4 個 word 就是 in_last，代表沒有交易資料
        call_entry <= next_call_entry; // 這次要呼叫的 microcode 起始位址
        call_ret <= next_call_ret; // microcode 跑完後要回到的 state
        bit_idx <= next_bit_idx; // ladder 目前處理的 scalar bit 位置，255 到 0
        exp_idx <= next_exp_idx; // Fermat 反元素目前處理的指數 bit 位置，254 到 0
        inv_mod_n <= next_inv_mod_n; // 這次反元素是 mod n（算 k^-1）還是 mod p（算 Z^-1）
        inv_ret <= next_inv_ret; // 反元素算完要回到的 state（S_AFFINE 或 S_SIGN_POST）
        parity_reg <= next_parity_reg; // R 點 y 的最低位，用來算 v
        x_ge_n <= next_x_ge_n; // R 點的 x >= n，r 需要再減 n，目前直接回 RANGE
        r_zero <= next_r_zero; // r == 0，簽章無效
        s_zero <= next_s_zero; // s == 0，簽章無效
        out_count <= next_out_count; // 這次回應總共要送幾個 word（1、3、8 或 9）
        feed_idx <= next_feed_idx; // GET_ADDR 餵給 keccak 的是 out_buf 的第幾個 word，0 到 7
    end

    always @(posedge clk) begin
        for (i = 0; i < 9; i = i + 1) begin
            out_buf[i] <= next_out_buf[i];
        end
    end

    always @(*) begin
        case (state)
            S_RECV: begin // 等指令、收 word；收完 key / k 會先存在 val_buf
                if (input_en && cmd_in == CMD_SIGN && word_cnt == 3'd3) begin // SIGN 收滿 4 個 word 的 k，接著改收交易
                    next_state = S_K_START;
                end else if (input_en && in_last) begin // 其他指令收到最後一個 word，去解碼
                    next_state = S_DECODE;
                end else begin
                    next_state = S_RECV;
                end
            end
            S_VAL_WAIT: next_state = S_DECODE;
            S_DECODE: begin // 依 opcode 分派；LOAD_KEY 寫 key、CLEAR_KEY 清 key 都在這個 cycle 完成
                if (cmd_reg == CMD_LOAD_KEY || cmd_reg == CMD_CLEAR_KEY || cmd_reg == CMD_SIGN) begin // 不用運算的指令直接回應；SIGN 走到這裡代表 k 沒收滿，回 RANGE
                    next_state = S_RESP;
                end else if (cmd_reg == CMD_GET_PUBKEY || cmd_reg == CMD_GET_ADDR) begin // 要算 d*G：有 key 就開始，沒有就回 NO_KEY
                    next_state = key_valid ? S_SM_BEGIN : S_RESP;
                end else begin // 不認得的 opcode，回 BAD_CMD
                    next_state = S_RESP;
                end
            end
            S_K_START: next_state = empty_tx ? S_TX_EMPTY : S_TX; // 清空 keccak state；依有沒有交易資料分兩路
            S_TX: next_state = (input_en && in_last) ? S_HASH_WAIT : S_TX; // 把交易 word 直接串流給 keccak，收到最後一個為止
            S_TX_EMPTY: next_state = kec_in_ready ? S_HASH_WAIT : S_TX_EMPTY; // 空交易：送一個 0 byte 的結尾 word 給 keccak
            S_HASH_WAIT: next_state = kec_out_valid ? S_SIGN_CHECK : S_HASH_WAIT; // 等 z = Keccak(tx)，算好寫進 RF 的 hash
            S_SIGN_CHECK: next_state = (key_valid && val_ok) ? S_SM_BEGIN : S_RESP; // 檢查有 key 且 1 <= k < n，通過才把 k 寫入 scalar
            S_SM_BEGIN: next_state = S_CALL; // scalar mult 開始：bit_idx = 255，呼叫 LADDER_INIT（R0 = 無窮遠點, R1 = G）
            S_LADDER_ADD: next_state = S_CALL; // swap 設成目前的 bit，呼叫 PADD：R1 = R0 + R1
            S_LADDER_DBL: next_state = S_CALL; // 呼叫 PDBL：R0 = 2 * R0
            S_LADDER_NEXT: next_state = (bit_idx == 8'd0) ? S_INV_BEGIN : S_LADDER_ADD; // 清 swap、bit_idx 減 1；256 個 bit 做完就去算 Z^-1 mod p
            S_INV_BEGIN: next_state = S_CALL; // 反元素開始：exp_idx = 254，呼叫 INV_INIT（A = B = 底數）
            S_INV_SQR: next_state = S_CALL; // 呼叫平方：A = A * A
            S_INV_MUL: next_state = exp_bit ? S_CALL : S_INV_NEXT; // 指數 bit 為 1 才呼叫乘法 A = A * B，為 0 跳過
            S_INV_NEXT: next_state = (exp_idx == 8'd0) ? inv_ret : S_INV_SQR; // exp_idx 減 1；做完回 inv_ret（S_AFFINE 或 S_SIGN_POST）
            S_AFFINE: next_state = S_CALL; // 呼叫 TO_AFFINE：x = X * Z^-1, y = Y * Z^-1
            S_RD_X: next_state = S_RD_Y; // 讀 x 寫進 out_buf[0:3]，同時判斷 x >= n
            S_RD_Y: next_state = S_AFTER_SM; // 讀 y 寫進 out_buf[4:7]，同時記下 y 的奇偶
            S_AFTER_SM: begin // scalar mult 結束，依指令分派
                if (cmd_reg == CMD_GET_PUBKEY) begin // 公鑰 (x, y) 已在 out_buf，直接輸出 8 個 word
                    next_state = S_OUT;
                end else if (cmd_reg == CMD_GET_ADDR) begin // 接著算 Keccak(x||y)
                    next_state = S_ADDR_KSTART;
                end else begin // SIGN：x >= n 回 RANGE；否則呼叫 ECDSA_PRE（r = x mod n, z = hash mod n）
                    next_state = x_ge_n ? S_RESP : S_CALL;
                end
            end
            S_ADDR_KSTART: next_state = S_ADDR_FEED; // 清空 keccak state，feed_idx = 0
            S_ADDR_FEED: next_state = (kec_in_ready && feed_idx == 3'd7) ? S_ADDR_WAIT : S_ADDR_FEED; // 把 out_buf[0:7]（x||y，64 bytes）餵給 keccak
            S_ADDR_WAIT: next_state = kec_out_valid ? S_OUT : S_ADDR_WAIT; // 等 digest，取後 20 bytes 寫進 out_buf[0:2]
            S_SIGN_INVSET: next_state = S_INV_BEGIN; // 設定這次反元素為 mod n、底數 k，做完回 S_SIGN_POST
            S_SIGN_POST: next_state = S_CALL; // 呼叫 ECDSA_POST：s = k^-1 * (z + r * d) mod n，再做 low-s
            S_RD_R: next_state = S_RD_S; // 讀 r 寫進 out_buf[0:3]，判斷 r == 0
            S_RD_S: next_state = S_SIGN_FINISH; // 讀 s 寫進 out_buf[4:7]，判斷 s == 0；v = parity ^ flip 寫進 out_buf[8]
            S_SIGN_FINISH: next_state = (r_zero || s_zero) ? S_RESP : S_OUT; // r 或 s 為 0 回 RANGE，否則輸出 9 個 word
            S_RESP: next_state = S_OUT; // 錯誤或不需運算的指令：out_buf 清 0，只送 1 個 word 加 status
            S_OUT: next_state = (output_en && out_last) ? S_RECV : S_OUT; // 逐 word 輸出，最後一個被 host 收下就回去等指令
            S_CALL: next_state = S_CALL_WAIT; // 送 seq_start 和 call_entry，啟動 sequencer
            S_CALL_WAIT: next_state = seq_done ? call_ret : S_CALL_WAIT; // 等 microcode 跑完，回到呼叫時設定的 call_ret
            default: next_state = S_RECV; // 不會用到的編碼（5'd31），回到等指令
        endcase
    end

    always @(*) begin
        if (state == S_RECV && input_en) begin
            next_cmd_reg = (word_cnt == 3'd0) ? cmd_in : cmd_reg;
            next_word_cnt = (in_last || (cmd_in == CMD_SIGN && word_cnt == 3'd3)) ? 3'd0 : ((word_cnt == 3'd4) ? word_cnt : word_cnt + 3'd1);
            next_val_buf = (word_cnt < 3'd4) ? {val_buf[191:0], data_in} : val_buf;
            next_empty_tx = in_last;
        end else begin
            next_cmd_reg = cmd_reg;
            next_word_cnt = word_cnt;
            next_val_buf = val_buf;
            next_empty_tx = empty_tx;
        end
    end

    always @(*) begin
        case (state)
            S_SM_BEGIN: begin // 初始化 ladder：R0 = 無窮遠點 (0:1:0)，R1 = G (Gx:Gy:1)
                next_call_entry = ENTRY_LADDER_INIT;
                next_call_ret = S_LADDER_ADD;
            end
            S_LADDER_ADD: begin // 點加法：R1 = R0 + R1（位址已依 swap 互換）
                next_call_entry = ENTRY_LADDER_STEP;
                next_call_ret = S_LADDER_NEXT;
            end
            S_LADDER_DBL: begin // 點倍加：R0 = 2 * R0（位址已依 swap 互換）
                next_call_entry = ENTRY_PDBL;
                next_call_ret = S_LADDER_NEXT;
            end
            S_INV_BEGIN: begin // 反元素初始化：A = B = 底數（mod p 用 Z0，mod n 用 k）
                next_call_entry = inv_mod_n ? ENTRY_INVN_INIT : ENTRY_INVP_INIT;
                next_call_ret = S_INV_SQR;
            end
            S_INV_SQR: begin // 平方：A = A * A（mod n 或 mod p）
                next_call_entry = inv_mod_n ? ENTRY_INVN_SQR : ENTRY_INVP_SQR;
                next_call_ret = S_INV_MUL;
            end
            S_INV_MUL: begin // 乘底數：A = A * B（只有 exp_bit 為 1 才真的呼叫）
                next_call_entry = inv_mod_n ? ENTRY_INVN_MUL : ENTRY_INVP_MUL;
                next_call_ret = S_INV_NEXT;
            end
            S_AFFINE: begin // 轉 affine：x = X * Z^-1, y = Y * Z^-1（Z^-1 在 A）
                next_call_entry = ENTRY_TO_AFFINE;
                next_call_ret = S_RD_X;
            end
            S_AFTER_SM: begin // ECDSA 前處理：r = x mod n, z = hash mod n（只有 SIGN 會真的呼叫）
                next_call_entry = ENTRY_ECDSA_PRE;
                next_call_ret = S_SIGN_INVSET;
            end
            S_SIGN_POST: begin // ECDSA 後處理：s = k^-1 * (z + r * d) mod n，再做 low-s
                next_call_entry = ENTRY_ECDSA_POST;
                next_call_ret = S_RD_R;
            end
            default: begin // 其他 state 不呼叫，維持原值
                next_call_entry = call_entry;
                next_call_ret = call_ret;
            end
        endcase
    end

    always @(*) begin
        case (state)
            S_SM_BEGIN: next_bit_idx = 8'd255;
            S_LADDER_NEXT: next_bit_idx = (bit_idx == 8'd0) ? bit_idx : bit_idx - 8'd1;
            default: next_bit_idx = bit_idx;
        endcase
    end

    always @(*) begin
        case (state)
            S_LADDER_ADD: next_swap_reg = ladder_bit;
            S_LADDER_NEXT: next_swap_reg = 1'b0;
            default: next_swap_reg = swap_reg;
        endcase
    end

    always @(*) begin
        case (state)
            S_INV_BEGIN: next_exp_idx = 8'd254;
            S_INV_NEXT: next_exp_idx = (exp_idx == 8'd0) ? exp_idx : exp_idx - 8'd1;
            default: next_exp_idx = exp_idx;
        endcase
    end

    always @(*) begin
        case (state)
            S_LADDER_NEXT: begin
                next_inv_mod_n = 1'b0;
                next_inv_ret = S_AFFINE;
            end
            S_SIGN_INVSET: begin
                next_inv_mod_n = 1'b1;
                next_inv_ret = S_SIGN_POST;
            end
            default: begin
                next_inv_mod_n = inv_mod_n;
                next_inv_ret = inv_ret;
            end
        endcase
    end

    always @(*) begin
        next_x_ge_n = (state == S_RD_X) ? (rdata_c >= N) : x_ge_n;
        next_parity_reg = (state == S_RD_Y) ? rdata_c[0] : parity_reg;
        next_r_zero = (state == S_RD_R) ? (rdata_c == 256'd0) : r_zero;
        next_s_zero = (state == S_RD_S) ? (rdata_c == 256'd0) : s_zero;
    end

    always @(*) begin
        case (state)
            S_DECODE: begin
                if (cmd_reg == CMD_LOAD_KEY) begin
                    next_status_reg = val_ok ? ST_OK : ST_RANGE;
                end else if (cmd_reg == CMD_CLEAR_KEY) begin
                    next_status_reg = ST_OK;
                end else if (cmd_reg == CMD_GET_PUBKEY || cmd_reg == CMD_GET_ADDR) begin
                    next_status_reg = key_valid ? ST_OK : ST_NO_KEY;
                end else if (cmd_reg == CMD_SIGN) begin
                    next_status_reg = ST_RANGE;
                end else begin
                    next_status_reg = ST_BAD_CMD;
                end
            end
            S_SIGN_CHECK: next_status_reg = !key_valid ? ST_NO_KEY : (val_ok ? ST_OK : ST_RANGE);
            S_AFTER_SM: next_status_reg = (cmd_reg == CMD_SIGN && x_ge_n) ? ST_RANGE : status_reg;
            S_SIGN_FINISH: next_status_reg = (r_zero || s_zero) ? ST_RANGE : status_reg;
            default: next_status_reg = status_reg;
        endcase
    end

    always @(*) begin
        case (state)
            S_ADDR_KSTART: next_feed_idx = 3'd0;
            S_ADDR_FEED: next_feed_idx = (kec_in_ready && feed_idx != 3'd7) ? feed_idx + 3'd1 : feed_idx;
            default: next_feed_idx = feed_idx;
        endcase
    end

    always @(*) begin
        case (state)
            S_AFTER_SM: next_out_count = 4'd8;
            S_ADDR_WAIT: next_out_count = 4'd3;
            S_SIGN_FINISH: next_out_count = 4'd9;
            S_RESP: next_out_count = 4'd1;
            default: next_out_count = out_count;
        endcase
    end

    always @(*) begin
        if (state == S_OUT && output_en) begin
            next_out_idx = out_last ? 4'd0 : out_idx + 4'd1;
        end else begin
            next_out_idx = out_idx;
        end
    end

    always @(*) begin
        for (i = 0; i < 9; i = i + 1) begin // 每一格 out_buf[i] 各自決定下一個值
            if (state == S_RESP) begin // 錯誤或不需運算的指令：全部清 0，只會送出 out_buf[0] = 0
                next_out_buf[i] = 64'd0;
            end else if ((state == S_RD_X || state == S_RD_R) && i < 4) begin // x 或 r 拆成 4 個 word 放進 [0:3]，高位在前
                next_out_buf[i] = rdata_c[(3 - i) * 64 +: 64];
            end else if ((state == S_RD_Y || state == S_RD_S) && i >= 4 && i < 8) begin // y 或 s 拆成 4 個 word 放進 [4:7]，高位在前
                next_out_buf[i] = rdata_c[(7 - i) * 64 +: 64];
            end else if (state == S_RD_S && i == 8) begin // v = y 的奇偶 ^ low-s 有沒有翻轉，放進 [8]
                next_out_buf[i] = {63'd0, parity_reg ^ seq_flip};
            end else if (state == S_ADDR_WAIT && kec_out_valid && i == 0) begin // 地址第 1 個 word：digest 後 20 bytes 的前 8 bytes
                next_out_buf[i] = kec_digest[159:96];
            end else if (state == S_ADDR_WAIT && kec_out_valid && i == 1) begin // 地址第 2 個 word：接下來 8 bytes
                next_out_buf[i] = kec_digest[95:32];
            end else if (state == S_ADDR_WAIT && kec_out_valid && i == 2) begin // 地址第 3 個 word：最後 4 bytes，後半補 0
                next_out_buf[i] = {kec_digest[31:0], 32'd0};
            end else begin // 其他情況維持原值
                next_out_buf[i] = out_buf[i];
            end
        end
    end

endmodule
