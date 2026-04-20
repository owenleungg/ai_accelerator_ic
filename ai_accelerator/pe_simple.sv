// ============================================================================
// Processing Element - Simplified Q7 MAC Unit
// MNIST AI Accelerator - 4-Way Array for Tiny Tapeout 2×2
// ============================================================================

module pe_simple (
    input  logic               clock,
    input  logic               reset,
    input  logic               clear_acc,      // Clear accumulator
    input  logic               compute_en,     // Enable MAC operation
    input  logic signed [7:0]  weight,         // Q7 weight (SIGNED)
    input  logic signed [7:0]  pixel,          // Q7 pixel/activation (SIGNED)
    input  logic               quantize_en,    // Enable quantization & ReLU
    output logic signed [7:0]  result          // Q7 result after quantization & ReLU (SIGNED)
);

    // 24-bit accumulator for Q14 format
    logic signed [23:0] accumulator;
    
    // MAC operation: acc = acc + (weight * pixel)
    always_ff @(posedge clock) begin
        if (reset || clear_acc) begin
            accumulator <= 24'sh0;
        end else if (compute_en) begin
            // Signed multiply-accumulate (inputs already declared signed)
            accumulator <= accumulator + (weight * pixel);
        end
    end
    
    // Quantization: Q14 → Q7 with saturation and ReLU
    always_comb begin
        if (quantize_en) begin
            logic signed [23:0] acc_val;
            logic signed [15:0] shifted;
            logic signed [7:0]  saturated;
            
            acc_val = accumulator;
            shifted = acc_val >>> 7;  // Q14 to Q7 conversion
            
            // Saturate to 8-bit range
            if (shifted > 16'sd127) begin
                saturated = 8'sd127;
            end else if (shifted < -16'sd128) begin
                saturated = -8'sd128;
            end else begin
                saturated = shifted[7:0];
            end
            
            // Apply ReLU: max(0, saturated)
            if ($signed(saturated) < $signed(8'sh0)) begin
                result = 8'sh0;
            end else begin
                result = saturated;
            end
        end else begin
            result = 8'sh0;
        end
    end

endmodule : pe_simple
