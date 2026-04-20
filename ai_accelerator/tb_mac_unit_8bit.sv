// ============================================================================
// Testbench for 8-bit Fixed-Point MAC Unit
// AI Inference Accelerator - IEEE IC Hackathon 2026
// ============================================================================
// Test Coverage:
//   1. Basic MAC operations
//   2. Positive saturation (overflow protection)
//   3. Negative saturation (underflow protection)
//   4. Accumulator clear functionality
//   5. Enable signal control
//   6. Typical inference workload patterns
// ============================================================================

`timescale 1ns/1ps

module tb_mac_unit_8bit;

    // ========================================================================
    // DUT Signals
    // ========================================================================
    logic        clock;
    logic        reset;
    logic        enable;
    logic        clear_acc;
    logic [7:0]  weight;
    logic [7:0]  activation;
    logic [23:0] accumulator;

    // ========================================================================
    // Test Control
    // ========================================================================
    int test_count = 0;
    int error_count = 0;
    
    // ========================================================================
    // DUT Instantiation
    // ========================================================================
    mac_unit_8bit dut (
        .clock(clock),
        .reset(reset),
        .enable(enable),
        .clear_acc(clear_acc),
        .weight(weight),
        .activation(activation),
        .accumulator(accumulator)
    );

    // ========================================================================
    // Clock Generation (10ns period = 100MHz)
    // ========================================================================
    initial begin
        clock = 0;
        forever #5 clock = ~clock;
    end

    // ========================================================================
    // Test Stimulus and Checking
    // ========================================================================
    initial begin
        // Variable declarations at the top
        static logic signed [23:0] pre_overflow_value;
        static logic signed [23:0] pre_underflow_value;
        static logic signed [7:0] test_weights[8] = '{8'sd45, 8'sd12, -8'sd30, 8'sd25, 
                                                       8'sd10, -8'sd15, 8'sd20, 8'sd8};
        static logic signed [7:0] test_activations[8] = '{8'sd50, 8'sd40, 8'sd35, 8'sd30,
                                                           8'sd25, 8'sd20, 8'sd15, 8'sd10};
        static logic signed [23:0] expected_sum;
        
        $display("TEST START");
        $display("========================================");
        $display("MAC Unit Verification");
        $display("========================================");

        // Initialize signals
        reset = 1;
        enable = 0;
        clear_acc = 0;
        weight = 8'sh0;
        activation = 8'sh0;

        // Apply reset
        repeat(2) @(posedge clock);
        reset = 0;
        @(posedge clock);

        // ====================================================================
        // TEST 1: Basic MAC Operation
        // ====================================================================
        $display("\n[TEST 1] Basic MAC Operation");
        test_count++;
        
        enable = 0;
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;
        
        // Perform: (10 * 5) + 0 = 50
        weight = 8'sd10;
        activation = 8'sd5;
        enable = 1;
        @(posedge clock);  // Single-cycle MAC operation
        
        if (accumulator == 24'sd50) begin
            $display("  PASS: 10 × 5 = %0d (expected 50)", $signed(accumulator));
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: 50 actual_value: %0d", 
                     $time, $signed(accumulator));
            error_count++;
        end

        // Accumulate: (10 * 5) + 50 = 100
        @(posedge clock);  // One more MAC operation
        
        if (accumulator == 24'sd100) begin
            $display("  PASS: Accumulation = %0d (expected 100)", $signed(accumulator));
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: 100 actual_value: %0d", 
                     $time, $signed(accumulator));
            error_count++;
        end

        // ====================================================================
        // TEST 2: Negative MAC Operation
        // ====================================================================
        $display("\n[TEST 2] Negative MAC Operation");
        test_count++;
        
        enable = 0;
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;
        
        // Perform: (-20) * 10 = -200
        weight = -8'sd20;
        activation = 8'sd10;
        enable = 1;
        @(posedge clock);  // Single-cycle MAC operation
        
        if (accumulator == -24'sd200) begin
            $display("  PASS: -20 × 10 = %0d (expected -200)", $signed(accumulator));
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: -200 actual_value: %0d", 
                     $time, $signed(accumulator));
            error_count++;
        end

        // ====================================================================
        // TEST 3: POSITIVE SATURATION (Critical Test)
        // ====================================================================
        $display("\n[TEST 3] POSITIVE SATURATION - Overflow Protection");
        test_count++;
        
        enable = 0;
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;
        enable = 1;
        
        // Drive accumulator close to positive limit
        // Max value = 24'sh7FFFFF = 8,388,607
        // Use max weight (127) and max activation (127)
        // Product = 127 × 127 = 16,129
        weight = 8'sd127;
        activation = 8'sd127;
        
        // Accumulate 520 times: 520 × 16,129 = 8,387,080 (just under limit)
        for (int i = 0; i < 520; i++) begin
            @(posedge clock);
        end
        @(posedge clock);
        
        pre_overflow_value = accumulator;
        $display("  Accumulator before overflow: %0d", $signed(pre_overflow_value));
        
        // Now do one more MAC to push it over the limit
        // 8,387,080 + 16,129 = 8,403,209 > 8,388,607 (should saturate)
        @(posedge clock);
        
        if (accumulator == 24'sh7FFFFF) begin
            $display("  PASS: Positive saturation active - clamped to %0d (max = 8,388,607)", 
                     $signed(accumulator));
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: 8388607 actual_value: %0d", 
                     $time, $signed(accumulator));
            error_count++;
        end
        
        // Verify it STAYS saturated (doesn't wrap around)
        @(posedge clock);
        
        if (accumulator == 24'sh7FFFFF) begin
            $display("  PASS: Saturation persists - stays at %0d (no wrap-around)", 
                     $signed(accumulator));
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: 8388607 actual_value: %0d", 
                     $time, $signed(accumulator));
            $display("  CRITICAL: Accumulator wrapped around instead of saturating!");
            error_count++;
        end

        // ====================================================================
        // TEST 4: NEGATIVE SATURATION (Critical Test)
        // ====================================================================
        $display("\n[TEST 4] NEGATIVE SATURATION - Underflow Protection");
        test_count++;
        
        enable = 0;
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;
        enable = 1;
        
        // Drive accumulator close to negative limit
        // Min value = 24'sh800000 = -8,388,608
        // Use max negative: -127 × 127 = -16,129
        weight = -8'sd127;
        activation = 8'sd127;
        
        // Accumulate 520 times: 520 × (-16,129) = -8,387,080
        for (int i = 0; i < 520; i++) begin
            @(posedge clock);
        end
        @(posedge clock);
        
        pre_underflow_value = accumulator;
        $display("  Accumulator before underflow: %0d", $signed(pre_underflow_value));
        
        // Push over the limit: -8,387,080 + (-16,129) = -8,403,209 < -8,388,608
        @(posedge clock);
        
        if (accumulator == 24'sh800000) begin
            $display("  PASS: Negative saturation active - clamped to %0d (min = -8,388,608)", 
                     $signed(accumulator));
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: -8388608 actual_value: %0d", 
                     $time, $signed(accumulator));
            error_count++;
        end
        
        // Verify it STAYS saturated (doesn't wrap to positive)
        @(posedge clock);
        
        if (accumulator == 24'sh800000) begin
            $display("  PASS: Saturation persists - stays at %0d (no wrap-around)", 
                     $signed(accumulator));
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: -8388608 actual_value: %0d", 
                     $time, $signed(accumulator));
            $display("  CRITICAL: Accumulator wrapped around instead of saturating!");
            error_count++;
        end

        // ====================================================================
        // TEST 5: Clear Accumulator
        // ====================================================================
        $display("\n[TEST 5] Clear Accumulator Functionality");
        test_count++;
        
        // Accumulator should still be at negative saturation
        // Clear it
        enable = 0;
        clear_acc = 1;
        @(posedge clock);
        
        if (accumulator == 24'sh0) begin
            $display("  PASS: Accumulator cleared to 0");
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: 0 actual_value: %0d", 
                     $time, $signed(accumulator));
            error_count++;
        end

        // ====================================================================
        // TEST 6: Enable Control
        // ====================================================================
        $display("\n[TEST 6] Enable Signal Control");
        test_count++;
        
        clear_acc = 0;
        enable = 0;
        weight = 8'sd50;
        activation = 8'sd50;
        
        @(posedge clock);
        
        if (accumulator == 24'sh0) begin
            $display("  PASS: Enable=0 holds accumulator at 0");
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: 0 actual_value: %0d", 
                     $time, $signed(accumulator));
            error_count++;
        end
        
        // Now enable and verify operation
        enable = 1;
        @(posedge clock);
        
        if (accumulator == 24'sd2500) begin
            $display("  PASS: Enable=1 allows MAC operation (50 × 50 = 2500)");
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: 2500 actual_value: %0d", 
                     $time, $signed(accumulator));
            error_count++;
        end

        // ====================================================================
        // TEST 7: Typical Inference Workload
        // ====================================================================
        $display("\n[TEST 7] Typical Neural Network Inference Pattern");
        test_count++;
        
        enable = 0;
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;
        enable = 1;
        
        // Simulate computing one neuron output with 8 weights
        // Typical small values in normalized Q7 format
        expected_sum = 0;
        
        for (int i = 0; i < 8; i++) begin
            weight = test_weights[i];
            activation = test_activations[i];
            expected_sum += $signed(test_weights[i]) * $signed(test_activations[i]);
            @(posedge clock);
        end
        
        if (accumulator == expected_sum) begin
            $display("  PASS: 8-input neuron computation = %0d (expected %0d)", 
                     $signed(accumulator), $signed(expected_sum));
        end else begin
            $display("LOG: %0t : ERROR : tb_mac_unit_8bit : dut.accumulator : expected_value: %0d actual_value: %0d", 
                     $time, $signed(expected_sum), $signed(accumulator));
            error_count++;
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
            $display("\n✓ All saturation tests passed!");
            $display("✓ MAC unit verified and ready for PE integration");
            $display("\nTEST PASSED");
        end else begin
            $display("\n✗ %0d test(s) failed", error_count);
            $display("ERROR");
            $error("MAC unit verification failed with %0d errors", error_count);
        end
        
        $display("========================================");
        $finish(0);
    end

    // ========================================================================
    // Timeout Watchdog
    // ========================================================================
    initial begin
        #100000;  // 100 microseconds timeout
        $display("\nERROR: Test timeout!");
        $fatal(1, "Simulation exceeded timeout limit");
    end

    // ========================================================================
    // Waveform Dump
    // ========================================================================
    initial begin
        $dumpfile("mac_unit_8bit.fst");
        $dumpvars(0);
    end

endmodule : tb_mac_unit_8bit
