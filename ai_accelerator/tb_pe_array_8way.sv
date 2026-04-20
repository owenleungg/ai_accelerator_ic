// ============================================================================
// Testbench for 8-Way Parallel PE Array
// AI Inference Accelerator - IEEE IC Hackathon 2026
// ============================================================================
// Test Coverage:
//   1. Addressed weight loading (8 unique weights)
//   2. Broadcast input streaming (5 pixels to all PEs)
//   3. Parallel computation (8 neurons computed simultaneously)
//   4. Sequential output readout (8:1 multiplexer)
//   5. Real-world inference scenario validation
// ============================================================================

`timescale 1ns/1ps

module tb_pe_array_8way;

    // ========================================================================
    // DUT Signals
    // ========================================================================
    logic        clock;
    logic        reset;
    logic        load_weight;
    logic [2:0]  weight_addr;
    logic [7:0]  weight_data;
    logic        compute_enable;
    logic        clear_acc;
    logic [7:0]  activation_in;
    logic        apply_relu;
    logic        output_enable;
    logic [2:0]  output_select;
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
    pe_array_8way dut (
        .clock(clock),
        .reset(reset),
        .load_weight(load_weight),
        .weight_addr(weight_addr),
        .weight_data(weight_data),
        .compute_enable(compute_enable),
        .clear_acc(clear_acc),
        .activation_in(activation_in),
        .apply_relu(apply_relu),
        .output_enable(output_enable),
        .output_select(output_select),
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
    // Helper Function: Q7 to Real Conversion
    // ========================================================================
    function real q7_to_real(input logic signed [7:0] q7_val);
        return $signed(q7_val) / 128.0;
    endfunction

    // ========================================================================
    // Test Stimulus - Real-World Inference Scenario
    // ========================================================================
    initial begin
        // Variable declarations
        static logic signed [7:0] weights[8] = '{8'd13, 8'd26, 8'd38, 8'd51, 
                                                  8'd64, 8'd77, 8'd90, 8'd102};
        static logic signed [7:0] pixels[5] = '{8'd10, 8'd20, 8'd30, 8'd40, 8'd50};
        static logic signed [7:0] expected_outputs[8];
        static int broadcast_pass;
        
        // Pre-calculate expected outputs
        // Each PE computes: weight × (sum of pixels) in Q14, then >> 7 to Q7
        // Sum of pixels: 10+20+30+40+50 = 150
        // PE0: 13×150=1950, >>7 = 15
        // PE1: 26×150=3900, >>7 = 30
        // PE2: 38×150=5700, >>7 = 44
        // PE3: 51×150=7650, >>7 = 59
        // PE4: 64×150=9600, >>7 = 75
        // PE5: 77×150=11550, >>7 = 90
        // PE6: 90×150=13500, >>7 = 105
        // PE7: 102×150=15300, >>7 = 119
        expected_outputs = '{8'd15, 8'd30, 8'd44, 8'd59, 8'd75, 8'd90, 8'd105, 8'd119};
        
        $display("TEST START");
        $display("========================================");
        $display("8-Way PE Array Verification");
        $display("Spatial Dataflow Architecture Test");
        $display("========================================");

        // Initialize signals
        reset = 1;
        load_weight = 0;
        weight_addr = 3'b000;
        weight_data = 8'h00;
        compute_enable = 0;
        clear_acc = 0;
        activation_in = 8'h00;
        apply_relu = 0;
        output_enable = 0;
        output_select = 3'b000;

        // Apply reset
        repeat(2) @(posedge clock);
        reset = 0;
        @(posedge clock);

        // ====================================================================
        // TEST 1: Load Unique Weights into 8 PEs
        // ====================================================================
        $display("\n[TEST 1] Addressed Weight Loading");
        $display("  Loading 8 unique weights: [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8]");
        $display("  In Q7 format: [13, 26, 38, 51, 64, 77, 90, 102]");
        test_count++;

        for (int i = 0; i < 8; i++) begin
            load_weight = 1;
            weight_addr = i[2:0];
            weight_data = weights[i];
            @(posedge clock);
            $display("  PE[%0d] ← Weight = %3d (%.2f)", i, $signed(weights[i]), q7_to_real(weights[i]));
        end
        load_weight = 0;
        @(posedge clock);

        // Weight loading complete (verification will be done through output results)
        $display("\n  Weight loading complete - will verify through computation results");

        // ====================================================================
        // TEST 2: Broadcast Pixel Stream (Parallel Computation)
        // ====================================================================
        $display("\n[TEST 2] Broadcast Streaming & Parallel Computation");
        $display("  Streaming 5 pixels: [10, 20, 30, 40, 50]");
        $display("  All 8 PEs computing in parallel (same input, different weights)");
        test_count++;

        // Clear all accumulators
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;
        @(posedge clock);

        // Stream 5 pixels (broadcast to all PEs)
        for (int i = 0; i < 5; i++) begin
            activation_in = pixels[i];
            compute_enable = 1;
            @(posedge clock);
            $display("  Cycle %0d: Broadcasting pixel = %2d to all 8 PEs", i+1, $signed(pixels[i]));
        end
        compute_enable = 0;
        @(posedge clock);

        $display("\n  Parallel computation complete!");
        $display("  All 8 neurons computed their dot products simultaneously");

        // ====================================================================
        // TEST 3: Apply Quantization & ReLU, Then Read Outputs
        // ====================================================================
        $display("\n[TEST 3] Sequential Output Readout (8:1 Multiplexer)");
        $display("  Applying quantization (Q14 → Q7) and reading via output mux");
        test_count++;

        // Apply output enable (quantize and latch all PE outputs)
        apply_relu = 0;  // No ReLU for this test
        output_enable = 1;
        @(posedge clock);
        output_enable = 0;
        @(posedge clock);

        // Sequential readout through 8:1 multiplexer
        $display("\n  Sequential Readout:");
        $display("  %-4s | %-10s | %-10s | %-8s | %-10s", "PE", "Weight", "Expected", "Actual", "Status");
        $display("  -----|------------|------------|----------|------------");
        
        for (int i = 0; i < 8; i++) begin
            output_select = i[2:0];
            @(posedge clock);  // Allow mux to settle
            
            // Check output
            if (activation_out == expected_outputs[i]) begin
                $display("  PE%0d  | %3d (%.2f) | %3d (%.2f)  | %3d      | PASS ✓",
                         i, 
                         $signed(weights[i]), q7_to_real(weights[i]),
                         $signed(expected_outputs[i]), q7_to_real(expected_outputs[i]),
                         $signed(activation_out));
            end else begin
                $display("  PE%0d  | %3d (%.2f) | %3d (%.2f)  | %3d      | FAIL ✗",
                         i,
                         $signed(weights[i]), q7_to_real(weights[i]),
                         $signed(expected_outputs[i]), q7_to_real(expected_outputs[i]),
                         $signed(activation_out));
                $display("LOG: %0t : ERROR : tb_pe_array_8way : dut.activation_out[PE%0d] : expected_value: %0d actual_value: %0d",
                         $time, i, $signed(expected_outputs[i]), $signed(activation_out));
                error_count++;
            end
        end

        // ====================================================================
        // TEST 4: Verify Multiplexer Independence
        // ====================================================================
        $display("\n[TEST 4] Output Multiplexer Verification");
        $display("  Cycling through all 8 outputs to verify mux works correctly");
        test_count++;

        // Cycle through outputs multiple times
        for (int cycle = 0; cycle < 2; cycle++) begin
            $display("\n  Mux Cycle %0d:", cycle + 1);
            for (int i = 0; i < 8; i++) begin
                output_select = i[2:0];
                #1;  // Combinational delay
                
                if (activation_out == expected_outputs[i]) begin
                    $display("    output_select=%0d → activation_out=%3d ✓", i, $signed(activation_out));
                end else begin
                    $display("    output_select=%0d → activation_out=%3d ✗ (expected %3d)",
                             i, $signed(activation_out), $signed(expected_outputs[i]));
                    error_count++;
                end
            end
        end

        // ====================================================================
        // TEST 5: Verify Broadcast (All PEs See Same Input)
        // ====================================================================
        $display("\n[TEST 5] Broadcast Network Verification");
        $display("  Verifying all PEs received identical input stream");
        test_count++;

        // This is implicitly verified by the correct output values,
        // but we can check by running a second computation with known values

        // Load all PEs with the same weight (64 = 0.5)
        for (int i = 0; i < 8; i++) begin
            load_weight = 1;
            weight_addr = i[2:0];
            weight_data = 8'd64;  // 0.5 for all PEs
            @(posedge clock);
        end
        load_weight = 0;
        @(posedge clock);

        // Clear and compute with single pixel (50)
        clear_acc = 1;
        @(posedge clock);
        clear_acc = 0;
        @(posedge clock);  // Wait one cycle after clear

        activation_in = 8'd50;
        compute_enable = 1;
        @(posedge clock);
        compute_enable = 0;
        @(posedge clock);

        // All PEs should have same result: 64×50=3200, >>7 = 25
        apply_relu = 0;
        output_enable = 1;
        @(posedge clock);
        output_enable = 0;
        @(posedge clock);

        broadcast_pass = 1;
        for (int i = 0; i < 8; i++) begin
            output_select = i[2:0];
            @(posedge clock);  // Wait for mux to settle
            if (activation_out != 8'd25) begin
                $display("  FAIL: PE%0d output = %0d (expected 25)", i, $signed(activation_out));
                broadcast_pass = 0;
                error_count++;
            end
        end

        if (broadcast_pass) begin
            $display("  PASS: All 8 PEs produced identical output (25)");
            $display("  ✓ Broadcast network confirmed working");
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
            $display("\n✓ All 8-way array tests passed!");
            $display("✓ Addressed weight loading verified");
            $display("✓ Broadcast network verified");
            $display("✓ Parallel computation verified (8× speedup)");
            $display("✓ Output multiplexer verified");
            $display("✓ Spatial dataflow architecture ready for MNIST!");
            $display("\nTEST PASSED");
        end else begin
            $display("\n✗ %0d test(s) failed", error_count);
            $display("ERROR");
            $error("8-way array verification failed with %0d errors", error_count);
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
        $dumpfile("pe_array_8way.fst");
        $dumpvars(0);
    end

endmodule : tb_pe_array_8way
