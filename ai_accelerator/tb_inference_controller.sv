// ============================================================================
// Testbench for Complete Inference System
// AI Inference Accelerator - IEEE IC Hackathon 2026
// ============================================================================
// Test Coverage:
//   1. FSM LOAD_WEIGHTS state: Load 8 unique weights
//   2. FSM COMPUTE_STREAM state: Stream 10 pixels with clear_acc on first
//   3. FSM READ_OUTPUT state: Cycle through output_select 0-7
//   4. FSM DONE state: Verify done signal and return to IDLE
//   5. Complete end-to-end inference pass verification
// ============================================================================

`timescale 1ns/1ps

module tb_inference_controller;

    // ========================================================================
    // DUT Signals - Controller
    // ========================================================================
    logic        clock;
    logic        reset;
    logic        start;
    logic [9:0]  num_pixels;
    logic [7:0]  weight_data_in;
    logic [2:0]  weight_addr;
    logic        weight_write;
    logic [7:0]  pixel_data_in;
    logic [9:0]  pixel_addr;
    logic        pixel_read_req;
    logic        array_load_weight;
    logic [2:0]  array_weight_addr;
    logic [7:0]  array_weight_data;
    logic        array_compute_en;
    logic        array_clear_acc;
    logic [7:0]  array_activation;
    logic        array_apply_relu;
    logic        array_output_en;
    logic [2:0]  array_output_sel;
    logic [7:0]  array_output_data;
    logic        array_output_valid;
    logic [7:0]  result_data_out;
    logic [2:0]  result_addr;
    logic        result_valid;
    logic        busy;
    logic        done;

    // ========================================================================
    // Test Control
    // ========================================================================
    int test_count = 0;
    int error_count = 0;

    // Test data arrays
    logic [7:0] test_weights[8] = '{8'd10, 8'd20, 8'd30, 8'd40, 8'd50, 8'd60, 8'd70, 8'd80};
    logic [7:0] test_pixels[10] = '{8'd5, 8'd10, 8'd15, 8'd20, 8'd25, 8'd30, 8'd35, 8'd40, 8'd45, 8'd50};
    logic [7:0] collected_outputs[8];

    // ========================================================================
    // DUT Instantiation - Controller
    // ========================================================================
    inference_controller controller (
        .clock(clock),
        .reset(reset),
        .start(start),
        .num_pixels(num_pixels),
        .weight_data_in(weight_data_in),
        .weight_addr(weight_addr),
        .weight_write(weight_write),
        .pixel_data_in(pixel_data_in),
        .pixel_addr(pixel_addr),
        .pixel_read_req(pixel_read_req),
        .array_load_weight(array_load_weight),
        .array_weight_addr(array_weight_addr),
        .array_weight_data(array_weight_data),
        .array_compute_en(array_compute_en),
        .array_clear_acc(array_clear_acc),
        .array_activation(array_activation),
        .array_apply_relu(array_apply_relu),
        .array_output_en(array_output_en),
        .array_output_sel(array_output_sel),
        .array_output_data(array_output_data),
        .array_output_valid(array_output_valid),
        .result_data_out(result_data_out),
        .result_addr(result_addr),
        .result_valid(result_valid),
        .busy(busy),
        .done(done)
    );

    // ========================================================================
    // DUT Instantiation - PE Array
    // ========================================================================
    pe_array_8way pe_array (
        .clock(clock),
        .reset(reset),
        .load_weight(array_load_weight),
        .weight_addr(array_weight_addr),
        .weight_data(array_weight_data),
        .compute_enable(array_compute_en),
        .clear_acc(array_clear_acc),
        .activation_in(array_activation),
        .apply_relu(array_apply_relu),
        .output_enable(array_output_en),
        .output_select(array_output_sel),
        .activation_out(array_output_data),
        .out_valid(array_output_valid)
    );

    // ========================================================================
    // Clock Generation (10ns period = 100MHz)
    // ========================================================================
    initial begin
        clock = 0;
        forever #5 clock = ~clock;
    end

    // ========================================================================
    // Memory Models (Weight & Pixel Memory)
    // ========================================================================
    // Provide weight data when controller requests it
    always_comb begin
        if (weight_write && weight_addr < 8) begin
            weight_data_in = test_weights[weight_addr];
        end else begin
            weight_data_in = 8'h00;
        end
    end

    // Provide pixel data when controller requests it
    always_comb begin
        if (pixel_read_req && pixel_addr < 10'd10) begin
            pixel_data_in = test_pixels[pixel_addr];
        end else begin
            pixel_data_in = 8'h00;
        end
    end

    // ========================================================================
    // Output Collection
    // ========================================================================
    // Collect outputs as they become valid
    always_ff @(posedge clock) begin
        if (result_valid && result_addr < 8) begin
            collected_outputs[result_addr] <= result_data_out;
        end
    end

    // ========================================================================
    // Test Stimulus
    // ========================================================================
    initial begin
        // Variable declarations at the top
        static int pixel_sum;
        static logic [7:0] expected_outputs[8];
        static int output_errors;
        
        $display("TEST START");
        $display("========================================");
        $display("Complete Inference System Verification");
        $display("FSM Controller + 8-Way PE Array");
        $display("========================================");

        // Initialize signals
        reset = 1;
        start = 0;
        num_pixels = 10'd10;  // Test with 10 pixels instead of full 784
        
        // Apply reset
        repeat(2) @(posedge clock);
        reset = 0;
        @(posedge clock);

        $display("\n[SETUP] Starting inference pass with 10 pixels");
        $display("  Weights: [10, 20, 30, 40, 50, 60, 70, 80]");
        $display("  Pixels:  [5, 10, 15, 20, 25, 30, 35, 40, 45, 50]");

        // ====================================================================
        // Start Inference
        // ====================================================================
        $display("\n[TEST 1] FSM Control Flow Verification");
        test_count++;

        // Pulse start signal
        start = 1;
        @(posedge clock);
        start = 0;
        
        // Wait for FSM to transition (2 cycles: register start, then state transition)
        repeat(2) @(posedge clock);

        // Check that busy goes high
        if (busy) begin
            $display("  PASS: busy signal asserted after start");
        end else begin
            $display("LOG: %0t : ERROR : tb_inference_controller : busy : expected_value: 1 actual_value: 0", $time);
            error_count++;
        end

        // ====================================================================
        // TEST 2: LOAD_WEIGHTS State
        // ====================================================================
        $display("\n[TEST 2] LOAD_WEIGHTS State");
        test_count++;

        $display("  Monitoring weight loading sequence:");
        // FSM is now in LOAD_WEIGHTS, check signals
        for (int i = 0; i < 8; i++) begin
            if (array_load_weight && array_weight_addr == i[2:0]) begin
                $display("    Cycle %0d: Loading PE[%0d] with weight = %3d", 
                         i, array_weight_addr, array_weight_data);
                
                if (array_weight_data == test_weights[i]) begin
                    // Correct weight loaded
                end else begin
                    $display("LOG: %0t : ERROR : tb_inference_controller : array_weight_data : expected_value: %0d actual_value: %0d",
                             $time, test_weights[i], array_weight_data);
                    error_count++;
                end
            end else begin
                $display("LOG: %0t : ERROR : tb_inference_controller : array_load_weight/addr : Load signal not active for PE%0d", $time, i);
                error_count++;
            end
            @(posedge clock);
        end

        if (error_count == 0) begin
            $display("  PASS: All 8 weights loaded correctly");
        end

        // ====================================================================
        // TEST 3: COMPUTE_STREAM State
        // ====================================================================
        $display("\n[TEST 3] COMPUTE_STREAM State");
        test_count++;

        // Wait for transition to COMPUTE_STREAM
        @(posedge clock);

        // Check clear_acc on first cycle
        if (array_clear_acc && !array_compute_en) begin
            $display("  PASS: clear_acc asserted on first cycle (accumulator reset)");
        end else begin
            $display("LOG: %0t : ERROR : tb_inference_controller : array_clear_acc : expected_value: 1 actual_value: %0d", 
                     $time, array_clear_acc);
            error_count++;
        end
        @(posedge clock);

        // Monitor pixel streaming
        $display("\n  Monitoring pixel stream:");
        for (int i = 0; i < 10; i++) begin
            if (array_compute_en) begin
                $display("    Pixel %0d: activation=%3d, compute_enable=%0d", 
                         i, array_activation, array_compute_en);
                
                if (array_activation == test_pixels[i]) begin
                    // Correct pixel
                end else begin
                    $display("LOG: %0t : ERROR : tb_inference_controller : array_activation : expected_value: %0d actual_value: %0d",
                             $time, test_pixels[i], array_activation);
                    error_count++;
                end
            end
            @(posedge clock);
        end

        if (error_count == 0) begin
            $display("  PASS: All 10 pixels streamed correctly with compute_enable");
        end

        // ====================================================================
        // TEST 4: READ_OUTPUT State
        // ====================================================================
        $display("\n[TEST 4] READ_OUTPUT State");
        test_count++;

        // Wait for transition to READ_OUTPUT
        @(posedge clock);

        // Check output_enable pulse
        if (array_output_en) begin
            $display("  PASS: output_enable pulsed to latch PE outputs");
        end else begin
            $display("LOG: %0t : ERROR : tb_inference_controller : array_output_en : expected_value: 1 actual_value: 0", $time);
            error_count++;
        end
        @(posedge clock);

        // Monitor output readout sequence
        $display("\n  Monitoring output readout:");
        for (int i = 0; i < 8; i++) begin
            if (array_output_sel == i[2:0]) begin
                @(posedge clock);  // Wait for output to settle
                $display("    Reading PE[%0d]: output_sel=%0d, output_data=%3d, result_valid=%0d",
                         i, array_output_sel, result_data_out, result_valid);
                
                if (result_valid) begin
                    // Output is valid
                end else begin
                    $display("LOG: %0t : ERROR : tb_inference_controller : result_valid : expected_value: 1 actual_value: 0", $time);
                    error_count++;
                end
            end else begin
                $display("LOG: %0t : ERROR : tb_inference_controller : array_output_sel : expected_value: %0d actual_value: %0d",
                         $time, i, array_output_sel);
                error_count++;
                @(posedge clock);
            end
        end

        if (error_count == 0) begin
            $display("  PASS: All 8 outputs read sequentially via multiplexer");
        end

        // ====================================================================
        // TEST 5: DONE State
        // ====================================================================
        $display("\n[TEST 5] DONE State");
        test_count++;

        // Wait a few cycles for done signal
        repeat(2) @(posedge clock);

        // Check done signal
        if (done) begin
            $display("  PASS: done signal asserted");
        end else begin
            $display("LOG: %0t : ERROR : tb_inference_controller : done : expected_value: 1 actual_value: 0", $time);
            error_count++;
        end

        // Check that busy is deasserted
        @(posedge clock);
        if (!busy) begin
            $display("  PASS: busy signal de-asserted after completion");
        end else begin
            $display("LOG: %0t : ERROR : tb_inference_controller : busy : expected_value: 0 actual_value: 1", $time);
            error_count++;
        end

        // Check return to IDLE
        @(posedge clock);
        if (!done && !busy) begin
            $display("  PASS: FSM returned to IDLE state");
        end else begin
            $display("LOG: %0t : ERROR : tb_inference_controller : FSM state : Not in IDLE", $time);
            error_count++;
        end

        // ====================================================================
        // TEST 6: Output Correctness
        // ====================================================================
        $display("\n[TEST 6] Computational Correctness");
        test_count++;

        $display("  Collected outputs from all 8 PEs:");
        for (int i = 0; i < 8; i++) begin
            $display("    PE[%0d]: output = %3d (weight=%3d)", 
                     i, collected_outputs[i], test_weights[i]);
        end

        // Calculate expected values:
        // Each PE: weight × (sum of 10 pixels) in Q14, then >> 7
        // Sum of pixels: 5+10+15+20+25+30+35+40+45+50 = 275
        pixel_sum = 275;
        for (int i = 0; i < 8; i++) begin
            int product;
            int quantized;
            product = test_weights[i] * pixel_sum;
            quantized = product >>> 7;  // Q14 to Q7
            // Saturate
            if (quantized > 127) quantized = 127;
            if (quantized < -128) quantized = -128;
            expected_outputs[i] = quantized[7:0];
        end

        $display("\n  Expected outputs:");
        output_errors = 0;
        for (int i = 0; i < 8; i++) begin
            $display("    PE[%0d]: expected=%3d, actual=%3d, %s",
                     i, $signed(expected_outputs[i]), $signed(collected_outputs[i]),
                     (expected_outputs[i] == collected_outputs[i]) ? "PASS ✓" : "FAIL ✗");
            if (expected_outputs[i] != collected_outputs[i]) begin
                output_errors++;
            end
        end

        if (output_errors == 0) begin
            $display("  PASS: All outputs match expected values");
        end else begin
            $display("  FAIL: %0d outputs incorrect", output_errors);
            error_count += output_errors;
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
            $display("\n✓ Complete inference system verified!");
            $display("✓ FSM state transitions correct");
            $display("✓ Weight loading verified (8 weights)");
            $display("✓ Pixel streaming verified (10 pixels)");
            $display("✓ clear_acc pulsed correctly");
            $display("✓ compute_enable sequenced correctly");
            $display("✓ Output multiplexer sequenced correctly");
            $display("✓ done signal timing correct");
            $display("✓ Computational results accurate");
            $display("\n🎉 RTL DESIGN PHASE COMPLETE!");
            $display("🚀 Ready for synthesis and gate count estimation");
            $display("\nTEST PASSED");
        end else begin
            $display("\n✗ %0d test(s) failed", error_count);
            $display("ERROR");
            $error("Inference system verification failed with %0d errors", error_count);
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
        $dumpfile("inference_system.fst");
        $dumpvars(0);
    end

endmodule : tb_inference_controller
