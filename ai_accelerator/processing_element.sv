// ============================================================================
// Processing Element (PE) for Neural Network Accelerator
// AI Inference Accelerator - IEEE IC Hackathon 2026
// ============================================================================
// Description:
//   Complete neuron processing unit with:
//   - Local weight storage (weight-stationary dataflow)
//   - MAC unit for dot product computation
//   - Q14 to Q7 quantization with saturation
//   - ReLU activation function
//   - Pipeline control with output valid signaling
//
// Fixed-Point Format:
//   Input/Output: Q7 (8-bit signed, 7 fractional bits)
//   Internal Accumulator: Q14 (24-bit)
//   Scaling: Right-shift by 7 bits to convert Q14 → Q7
// ============================================================================

module processing_element (
    input  logic        clock,           // System clock
    input  logic        reset,           // Active-high synchronous reset
    
    // Weight loading interface
    input  logic        load_weight,     // Load weight into local register
    input  logic [7:0]  weight_in,       // Weight value to load (Q7 format)
    
    // Computation interface
    input  logic        compute_enable,  // Enable MAC computation
    input  logic        clear_acc,       // Clear accumulator (start new neuron)
    input  logic [7:0]  activation_in,   // Input activation (Q7 format)
    
    // Quantization control
    input  logic        apply_relu,      // Apply ReLU activation function
    input  logic        output_enable,   // Latch output and assert out_valid
    
    // Output interface
    output logic [7:0]  activation_out,  // Output activation (Q7 format, ReLU applied)
    output logic        out_valid        // Output valid signal (pulsed for 1 cycle)
);

    // ========================================================================
    // Internal Signals
    // ========================================================================
    logic [7:0]  weight_reg;             // Local weight register
    logic [23:0] accumulator;            // 24-bit accumulator from MAC
    logic [7:0]  quantized_value;        // Quantized 8-bit value (before ReLU)
    logic [7:0]  relu_output;            // Output after ReLU
    
    // ========================================================================
    // Weight Register (Weight-Stationary Storage)
    // ========================================================================
    // Store weight locally - loaded once per layer, reused for all activations
    always_ff @(posedge clock) begin
        if (reset) begin
            weight_reg <= 8'sh0;
        end else if (load_weight) begin
            weight_reg <= weight_in;
        end
        // else: hold current weight value
    end

    // ========================================================================
    // MAC Unit Instantiation
    // ========================================================================
    // Core multiply-accumulate unit with 24-bit accumulator
    mac_unit_8bit mac (
        .clock(clock),
        .reset(reset),
        .enable(compute_enable),
        .clear_acc(clear_acc),
        .weight(weight_reg),           // Use locally stored weight
        .activation(activation_in),
        .accumulator(accumulator)
    );

    // ========================================================================
    // Q14 to Q7 Quantization with Saturation
    // ========================================================================
    // Convert 24-bit Q14 accumulator back to 8-bit Q7 output
    //
    // Q7 format: [sign][i0].[f6 f5 f4 f3 f2 f1 f0]
    // Q14 format: [sign][i9 i8 ... i0].[f13 f12 ... f1 f0]
    //
    // After Q7 × Q7 multiply:
    //   Product is Q14 → bits [13:0] are meaningful
    //   Integer part: bits [13:7]
    //   Fractional part: bits [6:0] of product
    //
    // To convert Q14 → Q7: Right-shift by 7 bits
    //   Q7 result = bits [14:7] of Q14 value
    //   But Q7 range is [-128, +127], so we need saturation
    //
    // Accumulator mapping for Q14:
    //   Bits [23:14] - Sign extension and overflow detection
    //   Bits [13:7]  - Integer part (7 bits)
    //   Bits [6:0]   - Fractional part (7 bits)
    //
    // For Q7 output, we want:
    //   Bits [14:7] of accumulator
    always_comb begin
        logic signed [23:0] acc_signed;
        logic signed [15:0] scaled_value;  // After right-shift by 7
        
        acc_signed = $signed(accumulator);
        
        // Right-shift by 7 to convert Q14 → Q7
        // This is arithmetic right-shift (preserves sign)
        scaled_value = acc_signed >>> 7;
        
        // Saturate to 8-bit signed range [-128, +127]
        if (scaled_value > 16'sd127) begin
            quantized_value = 8'sd127;      // Saturate to max positive
        end else if (scaled_value < -16'sd128) begin
            quantized_value = -8'sd128;     // Saturate to max negative
        end else begin
            quantized_value = scaled_value[7:0];  // Use lower 8 bits
        end
    end

    // ========================================================================
    // ReLU Activation Function
    // ========================================================================
    // ReLU(x) = max(0, x)
    // For signed values: output = (x < 0) ? 0 : x
    always_comb begin
        if (apply_relu) begin
            // Check sign bit of quantized value
            if ($signed(quantized_value) < 0) begin
                relu_output = 8'sh0;        // Negative → clamp to zero
            end else begin
                relu_output = quantized_value;  // Positive → pass through
            end
        end else begin
            relu_output = quantized_value;  // No ReLU, pass quantized value
        end
    end

    // ========================================================================
    // Output Register and Valid Signal
    // ========================================================================
    // Latch output and generate valid pulse
    always_ff @(posedge clock) begin
        if (reset) begin
            activation_out <= 8'sh0;
            out_valid <= 1'b0;
        end else if (output_enable) begin
            activation_out <= relu_output;
            out_valid <= 1'b1;              // Assert valid for 1 cycle
        end else begin
            // Hold activation_out, de-assert valid
            out_valid <= 1'b0;
        end
    end

    // ========================================================================
    // Assertions for Verification
    // ========================================================================
    `ifdef SIMULATION
        // Check that compute_enable and clear_acc aren't both active
        assert property (@(posedge clock) disable iff (reset)
            !(compute_enable && clear_acc))
        else $error("PE: compute_enable and clear_acc should not be asserted simultaneously");
        
        // Check that load_weight isn't asserted during computation
        assert property (@(posedge clock) disable iff (reset)
            !(load_weight && compute_enable))
        else $warning("PE: Loading weight during computation - this may cause incorrect results");
    `endif

endmodule : processing_element
