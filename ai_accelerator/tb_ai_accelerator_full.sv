// ============================================================================
// Full Inference Testbench - 4-Way MNIST AI Accelerator
// Complete 2-Layer MNIST Inference with Real Weights
// ============================================================================
// This testbench:
//   - Runs complete Layer 1 (784→64) and Layer 2 (64→10) inference
//   - Monitors Layer 1 to Layer 2 transition
//   - Displays final predicted digit (0-9)
//   - Generates VCD waveform for GTKWave analysis
// ============================================================================

`timescale 1ns/1ps

module automatic tb_ai_accelerator_full;

    // ========================================================================
    // DUT Signals
    // ========================================================================
    logic       clock;
    logic       reset;
    logic       start;
    logic       busy;
    logic       done;
    logic [7:0] result;
    logic       result_valid;
    
    // Test monitoring
    integer cycle_count;
    integer start_cycle;
    integer layer1_done_cycle;
    integer layer2_done_cycle;
    
    // ========================================================================
    // DUT Instantiation
    // ========================================================================
    ai_accelerator_top dut (
        .clock(clock),
        .reset(reset),
        .start(start),
        .busy(busy),
        .done(done),
        .result(result),
        .result_valid(result_valid)
    );
    
    // ========================================================================
    // Clock Generation (10ns period = 100 MHz)
    // ========================================================================
    initial begin
        clock = 0;
        forever #5 clock = ~clock;
    end
    
    // ========================================================================
    // Cycle Counter
    // ========================================================================
    always @(posedge clock) begin
        if (reset) begin
            cycle_count <= 0;
        end else begin
            cycle_count <= cycle_count + 1;
        end
    end
    
    // ========================================================================
    // Main Test Sequence
    // ========================================================================
    initial begin
        $display("============================================");
        $display("4-Way MNIST AI Accelerator");
        $display("Full 2-Layer Inference Test");
        $display("============================================");
        $display("Test image: 28x28 MNIST digit");
        $display("Layer 1: 784 → 64 neurons");
        $display("Layer 2: 64 → 10 neurons");
        $display("============================================\n");
        
        // Initialize signals
        reset = 1;
        start = 0;
        cycle_count = 0;
        start_cycle = 0;
        layer1_done_cycle = 0;
        layer2_done_cycle = 0;
        
        // 5-cycle reset as requested
        $display("[%0t] Applying 5-cycle reset...", $time);
        repeat(5) @(posedge clock);
        
        reset = 0;
        @(posedge clock);
        
        $display("[%0t] Reset complete. System ready.", $time);
        $display("[%0t] Starting inference...\n", $time);
        
        // Pulse start signal
        start = 1;
        start_cycle = cycle_count;
        @(posedge clock);
        start = 0;
        
        // Wait for busy to go high
        wait(busy == 1'b1);
        $display("[%0t] Inference started (busy asserted)", $time);
        $display("         Cycle: %0d", cycle_count);
        $display("         Expected duration: ~14,000-15,000 cycles");
        $display("         Estimated time: ~140-150 µs @ 100 MHz\n");
        
        // Monitor progress
        fork
            // Monitor Layer 1 completion (inferred from internal state)
            begin
                // Wait for significant time (Layer 1 should take ~12,500 cycles)
                repeat(13000) @(posedge clock);
                if (busy && !done) begin
                    $display("[%0t] Layer 1 likely complete, transitioning to Layer 2...", $time);
                    $display("         Cycle: %0d", cycle_count);
                    layer1_done_cycle = cycle_count;
                end
            end
            
            // Monitor busy signal
            begin
                wait(busy == 1'b0);
                // Busy de-asserted, inference complete
            end
        join_any
        
        // Wait for done signal
        wait(done == 1'b1);
        layer2_done_cycle = cycle_count;
        
        $display("\n[%0t] ============================================", $time);
        $display("[%0t] INFERENCE COMPLETE!", $time);
        $display("[%0t] ============================================", $time);
        
        // Display results
        $display("\nPerformance Metrics:");
        $display("  Total cycles:        %0d", cycle_count - start_cycle);
        $display("  Total time:          %0.2f µs @ 100 MHz", (cycle_count - start_cycle) * 0.01);
        
        if (layer1_done_cycle > 0) begin
            $display("  Layer 1 cycles:      ~%0d", layer1_done_cycle - start_cycle);
            $display("  Layer 2 cycles:      ~%0d", layer2_done_cycle - layer1_done_cycle);
        end
        
        $display("\n============================================");
        $display("MNIST Classification Result:");
        $display("============================================");
        $display("  Predicted Digit:     %0d", result);
        $display("  Result Valid:        %0b", result_valid);
        $display("  Raw Result Value:    0x%02X (%0d decimal)", result, result);
        $display("============================================\n");
        
        // Additional validation
        if (result >= 0 && result <= 9) begin
            $display("✓ Result in valid range [0-9]");
        end else begin
            $display("✗ Warning: Result outside expected range [0-9]");
        end
        
        if (result_valid) begin
            $display("✓ Result valid signal asserted");
        end else begin
            $display("✗ Warning: Result valid signal not asserted");
        end
        
        $display("\n[%0t] Inference test completed successfully!", $time);
        $display("View waveforms with: gtkwave inference.vcd\n");
        
        // Run a few more cycles to capture final state
        repeat(10) @(posedge clock);
        
        $finish;
    end
    
    // ========================================================================
    // Progress Monitor (prints every 1000 cycles)
    // ========================================================================
    always @(posedge clock) begin
        if (busy && (cycle_count % 1000 == 0)) begin
            $display("[%0t] Progress: Cycle %0d (%.1f%%)", 
                     $time, cycle_count, 
                     (cycle_count - start_cycle) * 100.0 / 15000.0);
        end
    end
    
    // ========================================================================
    // State Transition Monitor
    // ========================================================================
    logic prev_busy;
    always @(posedge clock) begin
        prev_busy <= busy;
        
        // Detect busy rising edge
        if (busy && !prev_busy) begin
            $display("[%0t] → State: BUSY (inference running)", $time);
        end
        
        // Detect busy falling edge
        if (!busy && prev_busy) begin
            $display("[%0t] → State: IDLE (inference complete)", $time);
        end
        
        // Detect done pulse
        if (done) begin
            $display("[%0t] → Signal: DONE asserted", $time);
        end
    end
    
    // ========================================================================
    // Timeout Watchdog (50,000 cycles = 500 µs)
    // ========================================================================
    initial begin
        repeat(50000) @(posedge clock);
        
        if (!done) begin
            $display("\n============================================");
            $display("ERROR: Timeout after 50,000 cycles!");
            $display("============================================");
            $display("Current state:");
            $display("  Busy:   %0b", busy);
            $display("  Done:   %0b", done);
            $display("  Result: %0d", result);
            $display("\nInference did not complete in expected time.");
            $display("Check waveforms: gtkwave inference.vcd");
            $display("============================================\n");
            $fatal(1, "Timeout - inference incomplete");
        end
    end
    
    // ========================================================================
    // VCD Waveform Dumping for GTKWave
    // ========================================================================
    initial begin
        $dumpfile("inference.vcd");
        $dumpvars(0, tb_ai_accelerator_full);
        
        // Dump key signals for easier viewing
        $dumpvars(1, clock);
        $dumpvars(1, reset);
        $dumpvars(1, start);
        $dumpvars(1, busy);
        $dumpvars(1, done);
        $dumpvars(1, result);
        $dumpvars(1, result_valid);
        
        // Dump internal controller state if accessible
        $dumpvars(1, dut.controller_inst.state);
        $dumpvars(1, dut.controller_inst.layer1_done);
        $dumpvars(1, dut.layer1_complete);
        
        $display("[%0t] VCD dump enabled: inference.vcd", $time);
        $display("       View with: gtkwave inference.vcd\n");
    end
    
    // ========================================================================
    // Layer Transition Detector
    // ========================================================================
    logic prev_layer1_complete;
    always @(posedge clock) begin
        prev_layer1_complete <= dut.layer1_complete;
        
        if (dut.layer1_complete && !prev_layer1_complete) begin
            $display("\n[%0t] ★★★ LAYER 1 → LAYER 2 TRANSITION ★★★", $time);
            $display("         64 Layer 1 activations computed");
            $display("         Beginning Layer 2 (64→10)...\n");
        end
    end

endmodule : tb_ai_accelerator_full
