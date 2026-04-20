// ============================================================================
// AI Accelerator Top - Complete MNIST Inference Engine
// 4-Way Parallel Spatial Array - Tiny Tapeout 2×2
// ============================================================================
// Complete system integrating:
//   - 4-way PE array with Q7 MACs
//   - Weight ROM (Layer 1 & Layer 2 weights)
//   - Pixel memory (784-pixel MNIST image)
//   - FSM controller (auto-sequences both layers)
// ============================================================================

module ai_accelerator_top (
    input  logic       clock,
    input  logic       reset,
    input  logic       start,         // Start inference
    output logic       busy,          // Inference in progress
    output logic       done,          // Inference complete
    output logic signed [7:0] result,        // Final classification result - SIGNED
    output logic              result_valid   // Result is valid
);

    // Internal signals - Controller to Array
    logic        ctrl_clear_acc;
    logic        ctrl_compute_en;
    logic        ctrl_quantize_en;
    logic [1:0]  ctrl_read_sel;
    
    // Internal signals - Controller to Memory
    logic [10:0] ctrl_weight_addr;
    logic        ctrl_weight_layer_sel;
    logic [9:0]  ctrl_pixel_addr;
    
    // Internal signals - Memory outputs - SIGNED
    logic signed [7:0]  weight_data;
    logic signed [7:0]  pixel_data;
    
    // Internal signals - Array - SIGNED
    logic signed [7:0]  pe_weights [4];
    logic signed [7:0]  array_result;
    
    // Internal signals - Layer 1 results buffer (for Layer 2 input) - SIGNED
    logic signed [7:0]  layer1_results [0:63];
    logic [5:0]         layer1_store_idx;
    logic               layer1_complete;
    
    // ========================================================================
    // Weight Loading Logic
    // ========================================================================
    // Load weights sequentially into 4 PE weight registers
    logic [1:0] weight_load_idx;
    logic       loading_weights;
    
    always_ff @(posedge clock) begin
        if (reset) begin
            weight_load_idx <= 2'd0;
            loading_weights <= 1'b0;
            for (int i = 0; i < 4; i++) begin
                pe_weights[i] <= 8'sh0;
            end
        end else begin
            if (ctrl_clear_acc) begin
                // Start loading weights
                loading_weights <= 1'b1;
                weight_load_idx <= 2'd0;
            end else if (loading_weights) begin
                // Store weight in appropriate PE
                pe_weights[weight_load_idx] <= weight_data;
                
                if (weight_load_idx == 2'd3) begin
                    loading_weights <= 1'b0;
                end else begin
                    weight_load_idx <= weight_load_idx + 2'd1;
                end
            end
        end
    end
    
    // ========================================================================
    // Pixel/Activation Selection
    // ========================================================================
    // Layer 1: Use pixels from pixel memory
    // Layer 2: Use activations from layer1_results buffer
    logic signed [7:0] current_activation;  // SIGNED
    
    always_comb begin
        if (!layer1_complete) begin
            // Layer 1: Read from pixel memory
            current_activation = pixel_data;
        end else begin
            // Layer 2: Read from layer1 results (use lower 6 bits of pixel_addr)
            if (ctrl_pixel_addr[5:0] < 64) begin
                current_activation = layer1_results[ctrl_pixel_addr[5:0]];
            end else begin
                current_activation = 8'sh0;
            end
        end
    end
    
    // ========================================================================
    // Layer 1 Results Storage
    // ========================================================================
    always_ff @(posedge clock) begin
        if (reset) begin
            layer1_store_idx <= 6'd0;
            layer1_complete <= 1'b0;
            for (int i = 0; i < 64; i++) begin
                layer1_results[i] <= 8'sh0;
            end
        end else begin
            // Store results during READ_RESULT state for Layer 1
            if (ctrl_quantize_en && !layer1_complete) begin
                layer1_results[layer1_store_idx] <= array_result;
                if (layer1_store_idx < 63) begin
                    layer1_store_idx <= layer1_store_idx + 6'd1;
                end else begin
                    layer1_complete <= 1'b1;
                end
            end
        end
    end
    
    // ========================================================================
    // Module Instantiations
    // ========================================================================
    
    // Weight ROM
    weight_rom weight_rom_inst (
        .clock(clock),
        .addr(ctrl_weight_addr),
        .layer_sel(ctrl_weight_layer_sel),
        .weight_out(weight_data)
    );
    
    // Pixel Memory
    pixel_memory pixel_mem_inst (
        .clock(clock),
        .addr(ctrl_pixel_addr),
        .pixel_out(pixel_data)
    );
    
    // 4-Way PE Array
    pe_array_4way_simple pe_array_inst (
        .clock(clock),
        .reset(reset),
        .clear_acc(ctrl_clear_acc),
        .compute_en(ctrl_compute_en),
        .weights(pe_weights),
        .pixel(current_activation),
        .quantize_en(ctrl_quantize_en),
        .read_sel(ctrl_read_sel),
        .result_out(array_result)
    );
    
    // Inference Controller FSM
    logic signed [7:0] ctrl_final_result;  // Predicted digit from controller
    logic ctrl_result_valid;                // Result valid from controller
    
    inference_controller_simple controller_inst (
        .clock(clock),
        .reset(reset),
        .start(start),
        .busy(busy),
        .done(done),
        .clear_acc(ctrl_clear_acc),
        .compute_en(ctrl_compute_en),
        .quantize_en(ctrl_quantize_en),
        .read_sel(ctrl_read_sel),
        .array_result(array_result),        // Pass PE array result to controller
        .weight_addr(ctrl_weight_addr),
        .weight_layer_sel(ctrl_weight_layer_sel),
        .pixel_addr(ctrl_pixel_addr),
        .final_result(ctrl_final_result),   // Predicted digit (0-9)
        .result_valid(ctrl_result_valid)
    );
    
    // Connect controller result (predicted digit) to output
    assign result = ctrl_final_result;
    assign result_valid = ctrl_result_valid;

endmodule : ai_accelerator_top
