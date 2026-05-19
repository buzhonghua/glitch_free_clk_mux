//=============================================================================
// Module: glitch_free_clock_mux
// Purpose: Glitch-free 2-to-1 clock multiplexer
//
// Protocol: "break before make" with negedge-safe enable updates
//   - Synchronizers run on posedge (minimum latency for crossing)
//   - Enable registers update on negedge (clock is guaranteed low)
//   - This prevents truncated pulses at clock output
//=============================================================================
`timescale 1ns / 1ps

module glitch_free_clock_mux (
    input  wire clk0,       // clock source 0
    input  wire clk1,       // clock source 1
    input  wire rst_n,      // async reset, active low
    input  wire sel,        // 0 = clk0, 1 = clk1
    output wire clk_out     // selected clock output
);

    // enable registers — at most one of {en0, en1} is ever high
    reg en0, en1;

    // synchronizer chains (2-FF depth for metastability hardening)
    reg en0_sync1, en0_sync2;   // en0 cross-sampled into clk1 domain
    reg en1_sync1, en1_sync2;   // en1 cross-sampled into clk0 domain

    //=========================================================================
    // clk0 domain — synchronizer for en1 (posedge: minimum latency)
    //=========================================================================
    always @(posedge clk0 or negedge rst_n) begin
        if (!rst_n) begin
            en1_sync1 <= 1'b0;
            en1_sync2 <= 1'b0;
        end else begin
            {en1_sync2, en1_sync1} <= {en1_sync1, en1};
        end
    end

    //=========================================================================
    // clk0 domain — en0 enable (negedge: safe to change when clk0 is low)
    //=========================================================================
    always @(negedge clk0 or negedge rst_n) begin
        if (!rst_n) begin
            en0 <= 1'b1;     // default active after reset
        end else begin
            en0 <= ~sel & ~en1_sync2;
        end
    end

    //=========================================================================
    // clk1 domain — synchronizer for en0 (posedge: minimum latency)
    //=========================================================================
    always @(posedge clk1 or negedge rst_n) begin
        if (!rst_n) begin
            en0_sync1 <= 1'b0;
            en0_sync2 <= 1'b0;
        end else begin
            {en0_sync2, en0_sync1} <= {en0_sync1, en0};
        end
    end

    //=========================================================================
    // clk1 domain — en1 enable (negedge: safe to change when clk1 is low)
    //=========================================================================
    always @(negedge clk1 or negedge rst_n) begin
        if (!rst_n) begin
            en1 <= 1'b0;     // default inactive after reset
        end else begin
            en1 <= sel & ~en0_sync2;
        end
    end

    //=========================================================================
    // Clock gating output (AND-OR, safe because enables change at clk=low)
    //=========================================================================
    assign clk_out = (clk0 & en0) | (clk1 & en1);

endmodule
