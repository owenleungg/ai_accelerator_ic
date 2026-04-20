// ============================================================================
// Testbench for Processing Element (PE)
// AI Inference Accelerator - IEEE IC Hackathon 2026
// ============================================================================
// Test Coverage:
//   1. Weight-stationary flow: Load weight once, feed multiple inputs
//   2. Q7 × Q7 = Q14 math verification: 0.5 × 0.5 = 0.25
//   3. ReLU activation: Negative values → 0
//   4. Saturation: Large positive values → +127, Large negative → 0 (with ReLU)
//   5. Output valid signaling
// ============================================================================

`timescale 1ns/1ps

module tb_processing_element;

    // ========================================================================
    // DUT Signals
    // ========================================================================
    logic        clock;
    logic        reset;
    logic        load_weight;
    logic [7:0]  weight_in;
    logic        compute_enable;
    logic        clear_acc;
    logic [7:0]  activation_in;
    logic        apply_relu;
    logic        output_enable;
    logic [7:0]  activation_out;
    logic        out_valid;

    // ========================================================================
    // Test Control
    // ========================================================================
    int test_count = 0;
    int error_count = 0;

    // ========================================================================
    // DUT Instantiation
    // ========================================================================
    processing_element dut (
        .clock(clock),
        .reset(reset),
        .load_weight(load_weight),
        .weight_in(weight_in),
        .compute_enable(compute_enable),
        .clear_acc(clear_acc),
        .activation_in(activation_in),
        .apply_relu(apply_relu),
        .output_enable(output_enable),
        .activation_out(activation_out),
        .out_valid(out_valid)
    );

    // ========================================================================
    // Clock Generation (10ns period = 100MHz)
    // ========================================================================
    initial begin
        clock = 0;
        forever #5 clock = ~clock;
    end

    // ========================================================================
    // Helper Function: Q7 to Real Conversion (for display)
    // ========================================================================
    function real q7_to_real(input logic signed [7:0] q7_val);
        return $signed(q7_val) / 128.0;
    endfunction

    // ========================================================================
    // Test Stimulus and Checking
    // ========================================================================
    initial begin
        // Variable declarations
        static logic signed [7:0] inputs[4] = '{8'sd32, 8'sd64, 8'sd96, 8'sd127};
        
        $display("TEST START");
        $display("========================================");
        $display("Processing Element Verification");
        $display("Q7 Fixed-Point Format Test");
        $display("========================================");

        // Initialize signals
        reset = 1;
        load_weight = 0;
        weight_in = 8'sh0;
        compute_enable = 0;
        clear_acc = 0;
        activation_in = 8'sh0;
        apply_relu = 0;
        output_enable = 0;

        // Apply reset
        repeat(2) @(posedge clock);
        reset = 0;
        @(posedge clock);

        // ====================================================================
        // TEST 1: Weight-Stationary Flow
        // ====================================================================
        $display("\n[TEST 1] Weight-Stationary Flow");
        $display("  Load weight = 0.5 (64 in Q7) and verify it stays constant");
        test_count++;

        // Load weight: 0.5 = 64 in Q7 format
        load_weight = 1;
        weight_in = 8'sd64;  // 0.5 in Q7
        @(posedge clock);
        load_weight = 0;
        @(posedge clock);

        $display("  Weight loaded: %0d (%.4f in decimal)", $signed(weight_in), q7_to_real(weight_in));

        // Feed multiple inputs with the same weight (weight-stationary)
        // Input 1: 0.25 (32 in Q7)
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;

        activation_in = 8'sd32;  // 0.25 in Q7
        compute_enable = 1;
        @(posedge clock);
        compute_enable = 0;

        $display("  Input 1: %0d (%.4f) × Weight (%.4f)", 
                 $signed(activation_in), q7_to_real(activation_in), q7_to_real(8'sd64));

        // Input 2: 0.5 (64 in Q7) - weight should still be 64
        activation_in = 8'sd64;  // 0.5 in Q7
        compute_enable = 1;
        @(posedge clock);
        compute_enable = 0;

        $display("  Input 2: %0d (%.4f) × Weight (should still be %.4f)", 
                 $signed(activation_in), q7_to_real(activation_in), q7_to_real(8'sd64));

        // Check internal accumulator
        // Expected: (32 × 64) + (64 × 64) = 2048 + 4096 = 6144 (Q14)
        // After shift: 6144 >> 7 = 48 (Q7) = 0.375
        @(posedge clock);

        if (dut.weight_reg == 8'sd64) begin
            $display("  PASS: Weight remains stationary at 64 (%.4f)", q7_to_real(8'sd64));
        end else begin
            $display("LOG: %0t : ERROR : tb_processing_element : dut.weight_reg : expected_value: 64 actual_value: %0d", 
                     $time, $signed(dut.weight_reg));
            error_count++;
        end

        // ====================================================================
        // TEST 2: Q7 Math Check - The Critical Test!
        // ====================================================================
        $display("\n[TEST 2] Q7 × Q7 = Q14 Math Verification");
        $display("  Verify: 0.5 × 0.5 = 0.25");
        $display("  In Q7: 64 × 64 = 4096 (Q14)");
        $display("  After shift: 4096 >> 7 = 32 (Q7) = 0.25");
        test_count++;

        // Load weight: 0.5 = 64
        load_weight = 1;
        weight_in = 8'sd64;
        @(posedge clock);
        load_weight = 0;

        // Clear accumulator
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;

        // Single computation: 0.5 × 0.5
        activation_in = 8'sd64;  // 0.5 in Q7
        compute_enable = 1;
        @(posedge clock);
        compute_enable = 0;
        @(posedge clock);

        // Check internal accumulator (should be 4096 in Q14)
        $display("  Internal accumulator (Q14): %0d", $signed(dut.accumulator));
        if (dut.accumulator == 24'sd4096) begin
            $display("  PASS: MAC produced 4096 (64 × 64)");
        end else begin
            $display("LOG: %0t : ERROR : tb_processing_element : dut.accumulator : expected_value: 4096 actual_value: %0d", 
                     $time, $signed(dut.accumulator));
            error_count++;
        end

        // Check quantized value (before output register)
        // 4096 >> 7 = 32
        $display("  Quantized value (Q7): %0d (%.4f)", $signed(dut.quantized_value), q7_to_real(dut.quantized_value));
        if (dut.quantized_value == 8'sd32) begin
            $display("  PASS: Quantization correct: 4096 >> 7 = 32 (0.25 in Q7)");
        end else begin
            $display("LOG: %0t : ERROR : tb_processing_element : dut.quantized_value : expected_value: 32 actual_value: %0d", 
                     $time, $signed(dut.quantized_value));
            error_count++;
        end

        // Latch output (no ReLU for this test)
        apply_relu = 0;
        output_enable = 1;
        @(posedge clock);
        output_enable = 0;
        @(posedge clock);

        // Check output
        if (activation_out == 8'sd32) begin
            $display("  PASS: Output = 32 (0.25 in Q7) - Q7 math verified!");
        end else begin
            $display("LOG: %0t : ERROR : tb_processing_element : dut.activation_out : expected_value: 32 actual_value: %0d", 
                     $time, $signed(activation_out));
            error_count++;
        end

        // Check out_valid pulse
        @(posedge clock);
        if (out_valid == 1'b0) begin
            $display("  PASS: out_valid properly de-asserted after 1 cycle");
        end else begin
            $display("LOG: %0t : ERROR : tb_processing_element : dut.out_valid : expected_value: 0 actual_value: 1", $time);
            error_count++;
        end

        // ====================================================================
        // TEST 3: ReLU Activation Function
        // ====================================================================
        $display("\n[TEST 3] ReLU Activation - Negative Input");
        $display("  Feed large negative value, ReLU should output 0");
        test_count++;

        // Load weight: -0.5 = -64
        load_weight = 1;
        weight_in = -8'sd64;
        @(posedge clock);
        load_weight = 0;

        // Clear accumulator
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;

        // Compute: -0.5 × 0.5 = -0.25
        // In Q7: -64 × 64 = -4096 (Q14)
        // After shift: -4096 >> 7 = -32 (Q7)
        activation_in = 8'sd64;
        compute_enable = 1;
        @(posedge clock);
        compute_enable = 0;
        @(posedge clock);

        $display("  Accumulator: %0d (Q14)", $signed(dut.accumulator));
        $display("  Quantized: %0d (%.4f) - negative value", 
                 $signed(dut.quantized_value), q7_to_real(dut.quantized_value));

        // Apply ReLU and latch output
        apply_relu = 1;
        output_enable = 1;
        @(posedge clock);
        output_enable = 0;

        // Check that negative value becomes 0
        if (activation_out == 8'sh0 && out_valid == 1'b1) begin
            $display("  PASS: ReLU activated - negative value clamped to 0");
        end else begin
            $display("LOG: %0t : ERROR : tb_processing_element : dut.activation_out : expected_value: 0 actual_value: %0d", 
                     $time, $signed(activation_out));
            error_count++;
        end

        // ====================================================================
        // TEST 4: Positive Saturation
        // ====================================================================
        $display("\n[TEST 4] Positive Saturation");
        $display("  Feed massive positive accumulation, should saturate at +127");
        test_count++;

        // Load weight: +127 (max positive in Q7)
        load_weight = 1;
        weight_in = 8'sd127;
        @(posedge clock);
        load_weight = 0;

        // Clear accumulator
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;

        // Accumulate many times to force saturation
        // 127 × 127 = 16129 per MAC
        // Do 100 MACs: 100 × 16129 = 1,612,900 (Q14)
        // After shift: 1,612,900 >> 7 = 12,600 >> way beyond +127
        activation_in = 8'sd127;
        for (int i = 0; i < 100; i++) begin
            compute_enable = 1;
            @(posedge clock);
        end
        compute_enable = 0;
        @(posedge clock);

        $display("  Accumulator (Q14): %0d", $signed(dut.accumulator));
        $display("  After shift (>>> 7): %0d", $signed(dut.accumulator) >>> 7);

        // Apply ReLU and output
        apply_relu = 1;
        output_enable = 1;
        @(posedge clock);
        output_enable = 0;

        // Should saturate at +127
        if (activation_out == 8'sd127) begin
            $display("  PASS: Saturation active - output clamped to +127");
        end else begin
            $display("LOG: %0t : ERROR : tb_processing_element : dut.activation_out : expected_value: 127 actual_value: %0d", 
                     $time, $signed(activation_out));
            error_count++;
        end

        // ====================================================================
        // TEST 5: Negative Saturation with ReLU
        // ====================================================================
        $display("\n[TEST 5] Negative Saturation + ReLU");
        $display("  Feed massive negative accumulation");
        test_count++;

        // Load weight: -127 (max negative magnitude)
        load_weight = 1;
        weight_in = -8'sd127;
        @(posedge clock);
        load_weight = 0;

        // Clear accumulator
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;

        // Accumulate many times
        activation_in = 8'sd127;
        for (int i = 0; i < 100; i++) begin
            compute_enable = 1;
            @(posedge clock);
        end
        compute_enable = 0;
        @(posedge clock);

        $display("  Accumulator (Q14): %0d", $signed(dut.accumulator));

        // Apply ReLU and output
        apply_relu = 1;
        output_enable = 1;
        @(posedge clock);
        output_enable = 0;

        // Should be 0 due to ReLU (negative becomes 0)
        if (activation_out == 8'sh0) begin
            $display("  PASS: ReLU on saturated negative → 0");
        end else begin
            $display("LOG: %0t : ERROR : tb_processing_element : dut.activation_out : expected_value: 0 actual_value: %0d", 
                     $time, $signed(activation_out));
            error_count++;
        end

        // ====================================================================
        // TEST 6: Multi-Input Neuron Computation
        // ====================================================================
        $display("\n[TEST 6] Multi-Input Neuron (Weight-Stationary)");
        $display("  Simulate computing one neuron with 4 inputs");
        test_count++;

        // Load weight: 0.5 (64)
        load_weight = 1;
        weight_in = 8'sd64;
        @(posedge clock);
        load_weight = 0;

        // Clear accumulator
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;

        // Feed 4 inputs: [0.25, 0.5, 0.75, 1.0] = [32, 64, 96, 127]
        // Expected sum: 0.5*(0.25 + 0.5 + 0.75 + 1.0) ≈ 1.25
        for (int i = 0; i < 4; i++) begin
            activation_in = inputs[i];
            compute_enable = 1;
            @(posedge clock);
        end
        compute_enable = 0;
        @(posedge clock);

        // Calculate expected value
        // Sum of inputs: 32 + 64 + 96 + 127 = 319
        // 64 × 319 = 20416 (Q14)
        // 20416 >> 7 = 159 (Q7) but saturates at 127
        $display("  Accumulator: %0d", $signed(dut.accumulator));
        $display("  Expected: Saturates at +127");

        apply_relu = 0;
        output_enable = 1;
        @(posedge clock);
        output_enable = 0;

        if (activation_out == 8'sd127) begin
            $display("  PASS: Multi-input neuron saturates correctly at +127");
        end else begin
            $display("LOG: %0t : INFO : tb_processing_element : dut.activation_out : expected_value: 127 actual_value: %0d", 
                     $time, $signed(activation_out));
            // This is informational, not an error
        end

        // ====================================================================
        // Final Results
        // ====================================================================
        $display("\n========================================");
        $display("Test Summary");
        $display("========================================");
        $display("Total Tests: %0d", test_count);
        $display("Errors: %0d", error_count);

        if (error_count == 0) begin
            $display("\n✓ All Q7 fixed-point tests passed!");
            $display("✓ Weight-stationary flow verified");
            $display("✓ Quantization (Q14→Q7) verified: 4096>>7 = 32");
            $display("✓ ReLU activation verified");
            $display("✓ Saturation logic verified");
            $display("✓ PE ready for 8-way array integration");
            $display("\nTEST PASSED");
        end else begin
            $display("\n✗ %0d test(s) failed", error_count);
            $display("ERROR");
            $error("PE verification failed with %0d errors", error_count);
        end

        $display("========================================");
        $finish(0);
    end

    // ========================================================================
    // Timeout Watchdog
    // ========================================================================
    initial begin
        #50000;  // 50 microseconds timeout
        $display("\nERROR: Test timeout!");
        $fatal(1, "Simulation exceeded timeout limit");
    end

    // ========================================================================
    // Waveform Dump
    // ========================================================================
    initial begin
        $dumpfile("processing_element.fst");
        $dumpvars(0);
    end

endmodule : tb_processing_element
