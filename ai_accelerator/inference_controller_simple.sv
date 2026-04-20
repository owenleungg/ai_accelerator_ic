// ============================================================================
// Inference Controller FSM - Manages Full MNIST Inference
// MNIST AI Accelerator - Tiny Tapeout 2×2
// ============================================================================
// Manages 16 passes for 64-neuron layer, auto-sequences Layer1→Layer2
// ============================================================================

module inference_controller_simple (
    input  logic        clock,
    input  logic        reset,
    input  logic        start,           // Start inference
    output logic        busy,            // Inference in progress
    output logic        done,            // Inference complete
    
    // PE Array control
    output logic        clear_acc,
    output logic        compute_en,
    output logic        quantize_en,
    output logic [1:0]  read_sel,
    input  logic signed [7:0]  array_result,  // Result from PE array
    
    // Memory control
    output logic [10:0] weight_addr,
    output logic        weight_layer_sel, // 0=Layer1, 1=Layer2
    output logic [9:0]  pixel_addr,
    
    // Results output
    output logic [7:0]  final_result,
    output logic        result_valid
);

    // FSM States
    typedef enum logic [2:0] {
        IDLE        = 3'b000,
        LOAD_WEIGHT = 3'b001,
        COMPUTE     = 3'b010,
        READ_RESULT = 3'b011,
        LAYER2_PREP = 3'b100,
        DONE_STATE  = 3'b101
    } state_t;
    
    state_t state, next_state;
    
    // Counters
    logic [4:0]  pass_counter;      // 0-15 for 16 passes (4 neurons × 16 = 64)
    logic [3:0]  weight_load_cnt;   // 0-3 for loading 4 weights
    logic [9:0]  pixel_counter;     // 0-783 for 784 pixels
    logic [1:0]  result_read_cnt;   // 0-3 for reading 4 results
    logic        layer1_done;       // Layer 1 complete flag
    
    // Layer 1 result buffer (64 neurons → inputs for Layer 2)
    logic signed [7:0] layer1_results [0:63];
    logic [5:0] layer1_result_idx;  // Index for storing layer1 results
    
    // Layer 2 output buffer (10 neurons for MNIST digits 0-9)
    logic signed [7:0] layer2_outputs [0:9];
    logic [3:0] layer2_output_idx;  // Index for storing layer2 outputs
    
    // Argmax for finding predicted digit
    logic signed [7:0] max_value;
    logic [3:0] max_index;
    
    // Helper signal for pass counting
    logic [4:0] max_passes;
    
    // State register
    always_ff @(posedge clock) begin
        if (reset) begin
            state <= IDLE;
        end else begin
            state <= next_state;
        end
    end
    
    // Next state logic
    always_comb begin
        next_state = state;
        
        case (state)
            IDLE: begin
                if (start) next_state = LOAD_WEIGHT;
            end
            
            LOAD_WEIGHT: begin
                if (weight_load_cnt == 4'd3) begin
                    next_state = COMPUTE;
                end
            end
            
            COMPUTE: begin
                if (pixel_counter == 10'd783) begin
                    next_state = READ_RESULT;
                end
            end
            
            READ_RESULT: begin
                if (result_read_cnt == 2'd3) begin
                    // Layer 1: 16 passes for 64 neurons (4 × 16)
                    // Layer 2: 3 passes for 10 neurons (4+4+2)
                    
                    if (pass_counter == max_passes && !layer1_done) begin
                        // Layer 1 complete, start Layer 2
                        next_state = LAYER2_PREP;
                    end else if (pass_counter == max_passes && layer1_done) begin
                        // Both layers complete
                        next_state = DONE_STATE;
                    end else begin
                        // Next pass
                        next_state = LOAD_WEIGHT;
                    end
                end
            end
            
            LAYER2_PREP: begin
                // DEBUG: Print all 64 Layer 1 activations
                $display("\n========== LAYER 1 OUTPUTS (64 neurons) ==========");
                for (int i = 0; i < 64; i++) begin
                    if (i % 8 == 0) $write("\n  ");
                    $write("L1[%2d]=%4d ", i, $signed(layer1_results[i]));
                end
                $display("\n==================================================\n");
                
                // Transition to Layer 2
                next_state = LOAD_WEIGHT;
            end
            
            DONE_STATE: begin
                next_state = IDLE;
            end
        endcase
    end
    
    // Counter management
    always_ff @(posedge clock) begin
        if (reset || state == IDLE) begin
            pass_counter <= 5'd0;
            weight_load_cnt <= 4'd0;
            pixel_counter <= 10'd0;
            result_read_cnt <= 2'd0;
            layer1_done <= 1'b0;
            layer1_result_idx <= 6'd0;
            layer2_output_idx <= 4'd0;
            for (int i = 0; i < 10; i++) layer2_outputs[i] <= 8'sh0;
        end else begin
            case (state)
                LOAD_WEIGHT: begin
                    if (weight_load_cnt < 4'd3) begin
                        weight_load_cnt <= weight_load_cnt + 4'd1;
                    end
                end
                
                COMPUTE: begin
                    if (pixel_counter < 10'd783) begin
                        pixel_counter <= pixel_counter + 10'd1;
                    end
                end
                
                READ_RESULT: begin
                    if (result_read_cnt < 2'd3) begin
                        result_read_cnt <= result_read_cnt + 2'd1;
                        
                        // Store Layer 1 results
                        if (!layer1_done && layer1_result_idx < 64) begin
                            layer1_result_idx <= layer1_result_idx + 6'd1;
                        end
                    end else begin
                        // Move to next pass
                        result_read_cnt <= 2'd0;
                        weight_load_cnt <= 4'd0;
                        pixel_counter <= 10'd0;
                        
                        // Layer 1: 16 passes (0-15), Layer 2: 3 passes (0-2)
                        if (pass_counter < max_passes) begin
                            pass_counter <= pass_counter + 5'd1;
                        end else begin
                            pass_counter <= 5'd0;
                            if (!layer1_done) begin
                                layer1_done <= 1'b1;
                            end
                        end
                    end
                end
                
                LAYER2_PREP: begin
                    pass_counter <= 5'd0;
                    weight_load_cnt <= 4'd0;
                    pixel_counter <= 10'd0;
                    result_read_cnt <= 2'd0;
                end
            endcase
        end
    end
    
    // Connect array result input to internal signal
    assign pe_result_internal = array_result;
    
    // Calculate max passes based on current layer
    assign max_passes = layer1_done ? 5'd2 : 5'd15;  // Layer2=3 passes (0-2), Layer1=16 passes (0-15)
    
    // Store Layer 1 results and Layer 2 outputs
    always_ff @(posedge clock) begin
        if (state == READ_RESULT) begin
            if (!layer1_done && layer1_result_idx < 64) begin
                // Store Layer 1 outputs
                layer1_results[layer1_result_idx] <= pe_result_internal;
            end else if (layer1_done && layer2_output_idx < 10) begin
                // Store Layer 2 outputs
                layer2_outputs[layer2_output_idx] <= pe_result_internal;
                layer2_output_idx <= layer2_output_idx + 4'd1;
                
                // DEBUG: Print each Layer 2 output
                $display("[%0t] Layer 2 Output[%0d] = %0d (0x%02X)", 
                         $time, layer2_output_idx, $signed(pe_result_internal), pe_result_internal);
            end
        end
    end
    
    // Argmax: Find the digit with highest activation
    always_comb begin
        max_value = layer2_outputs[0];
        max_index = 4'd0;
        
        for (int i = 1; i < 10; i++) begin
            if ($signed(layer2_outputs[i]) > $signed(max_value)) begin
                max_value = layer2_outputs[i];
                max_index = i[3:0];
            end
        end
    end
    
    // Display all 10 outputs when Layer 2 completes
    always @(posedge clock) begin
        if (state == DONE_STATE) begin
            $display("\n========== LAYER 2 OUTPUTS (All 10 digits) ==========");
            for (int i = 0; i < 10; i++) begin
                if (i == max_index)
                    $display("  Digit %0d: %4d (0x%02X) ← MAX (PREDICTION)", 
                             i, $signed(layer2_outputs[i]), layer2_outputs[i]);
                else
                    $display("  Digit %0d: %4d (0x%02X)", 
                             i, $signed(layer2_outputs[i]), layer2_outputs[i]);
            end
            $display("=====================================================\n");
            $display("Argmax result: Predicted digit = %0d\n", max_index);
        end
    end
    
    // Output control signals
    assign busy = (state != IDLE) && (state != DONE_STATE);
    assign done = (state == DONE_STATE);
    
    assign clear_acc = (state == LOAD_WEIGHT && weight_load_cnt == 4'd0);
    assign compute_en = (state == COMPUTE);
    assign quantize_en = (state == READ_RESULT);
    assign read_sel = result_read_cnt;
    
    // Weight address calculation
    // Layer 1: pass × 4 × 784 + weight_idx × 784 + pixel
    // Layer 2: pass × 4 × 64 + weight_idx × 64 + pixel
    always_comb begin
        if (!layer1_done) begin
            // Layer 1: each neuron has 784 weights
            weight_addr = (pass_counter * 11'd4 + {9'd0, weight_load_cnt}) * 11'd784 + {1'b0, pixel_counter};
            weight_layer_sel = 1'b0;
        end else begin
            // Layer 2: each neuron has 64 weights
            weight_addr = (pass_counter * 11'd4 + {9'd0, weight_load_cnt}) * 11'd64 + {5'd0, pixel_counter[5:0]};
            weight_layer_sel = 1'b1;
        end
    end
    
    // Pixel address
    // Layer 1: from pixel memory
    // Layer 2: from layer1_results buffer
    assign pixel_addr = pixel_counter;
    
    // Result output - Use argmax result
    assign final_result = {4'd0, max_index};  // Return predicted digit (0-9)
    assign result_valid = (state == DONE_STATE);

endmodule : inference_controller_simple
