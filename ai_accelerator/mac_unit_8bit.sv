// ============================================================================
// 8-bit Fixed-Point MAC (Multiply-Accumulate) Unit
// AI Inference Accelerator - IEEE IC Hackathon 2026
// ============================================================================
// Description:
//   Core computational unit for neural network inference.
//   Performs signed 8-bit fixed-point multiply-accumulate operations.
//   
// Fixed-Point Format: Q7 (1 sign bit, 7 fractional bits)
//   - Range: -128 to +127 representing approximately -1.0 to +0.992
//   - Resolution: 1/128 ≈ 0.0078
//
// Operation: result = (weight × activation) + accumulator
// ============================================================================

module mac_unit_8bit (
    input  logic        clock,          // System clock
    input  logic        reset,          // Active-high synchronous reset
    input  logic        enable,         // Enable MAC operation
    input  logic        clear_acc,      // Clear accumulator
    input  logic [7:0]  weight,         // 8-bit signed weight (Q7 format)
    input  logic [7:0]  activation,     // 8-bit signed activation (Q7 format)
    output logic [23:0] accumulator     // 24-bit accumulator output
);

    // Internal signals
    logic signed [15:0] product;        // 16-bit product of 8-bit × 8-bit
    logic signed [24:0] acc_next_wide;  // 25-bit wide accumulator (for overflow detection)
    logic signed [23:0] acc_next;       // Next accumulator value (24-bit)
    logic signed [23:0] acc_saturated;  // Saturated accumulator value

    // Constants for saturation thresholds (24-bit limits represented in 25-bit)
    localparam logic signed [24:0] MAX_POS = 25'sd8388607;   // +8,388,607
    localparam logic signed [24:0] MIN_NEG = -25'sd8388608;  // -8,388,608

    // ========================================================================
    // Multiply Stage (Combinational)
    // ========================================================================
    // Perform signed multiplication
    // 8-bit × 8-bit = 16-bit product
    always_comb begin
        product = $signed(weight) * $signed(activation);
    end

    // ========================================================================
    // Accumulate Stage with Overflow Detection (Combinational)
    // ========================================================================
    // Use 25-bit arithmetic to detect 24-bit overflow before it wraps
    always_comb begin
        if (clear_acc) begin
            acc_next_wide = 25'sh0;
        end else if (enable) begin
            // Sign-extend both operands to 25 bits, then add
            acc_next_wide = 25'($signed(accumulator)) + 25'($signed(product));
        end else begin
            acc_next_wide = 25'($signed(accumulator));  // Hold current value
        end
    end

    // ========================================================================
    // Saturation Logic (Combinational)
    // ========================================================================
    // Clamp 25-bit result to 24-bit signed range
    // Valid range for 24-bit signed: -8,388,608 to +8,388,607
    always_comb begin
        // Check for positive overflow
        if (acc_next_wide > MAX_POS) begin
            acc_saturated = 24'sh7FFFFF;  // Saturate to max positive
        end 
        // Check for negative overflow
        else if (acc_next_wide < MIN_NEG) begin
            acc_saturated = 24'sh800000;  // Saturate to max negative
        end 
        // No overflow - use lower 24 bits
        else begin
            acc_saturated = acc_next_wide[23:0];
        end
    end

    // ========================================================================
    // Accumulator Register (Sequential)
    // ========================================================================
    // Store the accumulated result
    always_ff @(posedge clock) begin
        if (reset) begin
            accumulator <= 24'sh0;
        end else begin
            accumulator <= acc_saturated;
        end
    end

    // ========================================================================
    // Assertions for Verification (Optional - can be disabled for synthesis)
    // ========================================================================
    `ifdef SIMULATION
        // Check that enable and clear_acc are not both active
        assert property (@(posedge clock) disable iff (reset)
            !(enable && clear_acc))
        else $error("MAC: enable and clear_acc should not be asserted simultaneously");
    `endif

endmodule : mac_unit_8bit
