// Disclosure of External Materials and AI Use
// External materials: SEC 2 v2.0 (curve parameters), Renes et al. 2016
//   (point formulas), The Keccak Reference v3.0 (hash).
// AI tools: Anthropic Claude Opus 5.5 and 5.6. This file was written by the
//   team together with the AI tools (design, coding, debugging).

module reg_file #(
    parameter [255:0] GX = 256'h79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798,
    parameter [255:0] GY = 256'h483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8
) (
    input wire clk,
    input wire rst_n,
    input wire swap,
    input wire [4:0] raddr_a,
    input wire [4:0] raddr_b,
    output reg [255:0] rdata_a,
    output reg [255:0] rdata_b,
    input wire [3:0] raddr_c,
    output wire [255:0] rdata_c,
    input wire we,
    input wire [3:0] waddr,
    input wire [255:0] wdata,
    input wire key_we,
    input wire key_clr,
    input wire [255:0] key_in,
    input wire scalar_we,
    input wire [255:0] scalar_in,
    input wire hash_we,
    input wire [255:0] hash_in,
    input wire [7:0] bit_sel,
    output wire key_bit,
    output wire scalar_bit,
    output reg key_valid
);

    localparam S_KEY = 5'd16;
    localparam S_SCAL = 5'd17;
    localparam S_HASH = 5'd18;
    localparam S_C_B3 = 5'd19;
    localparam S_C_GX = 5'd20;
    localparam S_C_GY = 5'd21;
    localparam S_C_ONE = 5'd22;

    reg [255:0] rf [0:15];
    reg [255:0] next_rf [0:15];
    reg [255:0] key_reg, next_key_reg;
    reg [255:0] scalar_reg, next_scalar_reg;
    reg [255:0] hash_reg, next_hash_reg;
    reg next_key_valid;
    integer k;

    wire [3:0] phys_a;
    wire [3:0] phys_b;
    wire [3:0] phys_w;

    assign phys_a = (swap && raddr_a < 5'd6) ? ((raddr_a < 5'd3) ? raddr_a[3:0] + 4'd3 : raddr_a[3:0] - 4'd3) : raddr_a[3:0];
    assign phys_b = (swap && raddr_b < 5'd6) ? ((raddr_b < 5'd3) ? raddr_b[3:0] + 4'd3 : raddr_b[3:0] - 4'd3) : raddr_b[3:0];
    assign phys_w = (swap && waddr < 4'd6) ? ((waddr < 4'd3) ? waddr + 4'd3 : waddr - 4'd3) : waddr;
    assign rdata_c = rf[raddr_c];
    assign key_bit = key_reg[bit_sel];
    assign scalar_bit = scalar_reg[bit_sel];

    always @(*) begin
        if (raddr_a[4]) begin
            case (raddr_a)
                S_KEY: rdata_a = key_reg;
                S_SCAL: rdata_a = scalar_reg;
                S_HASH: rdata_a = hash_reg;
                S_C_B3: rdata_a = 256'd21;
                S_C_GX: rdata_a = GX;
                S_C_GY: rdata_a = GY;
                S_C_ONE: rdata_a = 256'd1;
                default: rdata_a = 256'd0;
            endcase
        end else begin
            rdata_a = rf[phys_a];
        end
    end

    always @(*) begin
        if (raddr_b[4]) begin
            case (raddr_b)
                S_KEY: rdata_b = key_reg;
                S_SCAL: rdata_b = scalar_reg;
                S_HASH: rdata_b = hash_reg;
                S_C_B3: rdata_b = 256'd21;
                S_C_GX: rdata_b = GX;
                S_C_GY: rdata_b = GY;
                S_C_ONE: rdata_b = 256'd1;
                default: rdata_b = 256'd0;
            endcase
        end else begin
            rdata_b = rf[phys_b];
        end
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            key_reg <= 256'd0;
            key_valid <= 1'b0;
        end else begin
            key_reg <= next_key_reg;
            key_valid <= next_key_valid;
        end
    end

    always @(posedge clk) begin
        for (k = 0; k < 16; k = k + 1) begin
            rf[k] <= next_rf[k];
        end
    end

    always @(posedge clk) begin
        scalar_reg <= next_scalar_reg;
        hash_reg <= next_hash_reg;
    end

    always @(*) begin
        for (k = 0; k < 16; k = k + 1) begin
            next_rf[k] = (we && phys_w == k) ? wdata : rf[k];
        end
    end

    always @(*) begin
        if (key_clr) begin
            next_key_reg = 256'd0;
            next_key_valid = 1'b0;
        end else if (key_we) begin
            next_key_reg = key_in;
            next_key_valid = 1'b1;
        end else begin
            next_key_reg = key_reg;
            next_key_valid = key_valid;
        end
    end

    always @(*) begin
        next_scalar_reg = scalar_we ? scalar_in : scalar_reg;
        next_hash_reg = hash_we ? hash_in : hash_reg;
    end

endmodule
