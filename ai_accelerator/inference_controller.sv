// ============================================================================
// Inference Controller FSM
// AI Inference Accelerator - IEEE IC Hackathon 2026
// ============================================================================
// Description:
//   Top-level FSM controller that orchestrates MNIST inference using the
//   8-way PE array. Manages weight loading, pixel streaming, and output
//   collection in a re-entrant design for processing multiple neuron groups.
//
// Usage Flow (for 784→64 layer):
//   1. Load 8 weights for neurons 0-7
//   2. Stream 784 pixels (one MNIST image)
//   3. Read 8 outputs
//   4. Repeat 7 more times for neurons 8-15, 16-23, ..., 56-63
//
// Performance:
//   - 8 weights: 8 cycles
//   - 784 pixels: 785 cycles (1 clear + 784 compute)
//   - 8 outputs: 9 cycles (1 enable + 8 readout)
//   - Total per pass: ~802 cycles
//   - Full 64-neuron layer: 8 passes × 802 = 6,416 cycles
// ============================================================================

module inference_controller (
    input  logic        clock,              // System clock
    input  logic        reset,              // Active-high synchronous reset
    
    // External control interface
    input  logic        start,              // Start inference (pulse)
    input  logic [9:0]  num_pixels,         // Number of pixels to stream (e.g., 784 for MNIST)
    
    // Weight loading interface
    input  logic [7:0]  weight_data_in,     // Weight data from external source
    output logic [2:0]  weight_addr,        // Which PE to load (0-7)
    output logic        weight_write,       // Enable weight loading
    
    // Pixel streaming interface
    input  logic [7:0]  pixel_data_in,      // Pixel data from external memory
    output logic [9:0]  pixel_addr,         // Pixel address for memory read
    output logic        pixel_read_req,     // Request next pixel from memory
    
    // PE array control
    output logic        array_load_weight,  // Load weight signal to array
    output logic [2:0]  array_weight_addr,  // Weight address for array
    output logic [7:0]  array_weight_data,  // Weight data for array
    output logic        array_compute_en,   // Enable computation
    output logic        array_clear_acc,    // Clear accumulators
    output logic [7:0]  array_activation,   // Activation input to array
    output logic        array_apply_relu,   // Apply ReLU
    output logic        array_output_en,    // Enable output latching
    output logic [2:0]  array_output_sel,   // Output select (0-7)
    
    // Output interface
    input  logic [7:0]  array_output_data,  // Output from selected PE
    input  logic        array_output_valid, // Output valid from array
    output logic [7:0]  result_data_out,    // Result to external interface
    output logic [2:0]  result_addr,        // Which result (0-7)
    output logic        result_valid,       // Result valid signal
    
    // Status signals
    output logic        busy,               // Controller is busy
    output logic        done                // Inference pass complete
);

    // ========================================================================
    // FSM State Definitions
    // ========================================================================
    typedef enum logic [2:0] {
        IDLE           = 3'b000,  // Wait for start signal
        LOAD_WEIGHTS   = 3'b001,  // Load 8 weights into PE array
        COMPUTE_STREAM = 3'b010,  // Stream pixels and compute
        READ_OUTPUT    = 3'b011,  // Read 8 outputs from PE array
        DONE_STATE     = 3'b100   // Signal completion
    } state_t;

    state_t current_state, next_state;

    // ========================================================================
    // Internal Registers and Counters
    // ========================================================================
    logic [2:0]  weight_counter;      // Counts 0-7 for weight loading
    logic [9:0]  pixel_counter;       // Counts 0 to num_pixels-1
    logic [2:0]  output_counter;      // Counts 0-7 for output readout
    logic        first_pixel;         // Flag for first pixel (clear_acc)
    
    // Pipeline registers for external inputs
    logic [7:0]  weight_data_reg;
    logic [7:0]  pixel_data_reg;
    logic [9:0]  num_pixels_reg;

    // ========================================================================
    // FSM State Register
    // ========================================================================
    always_ff @(posedge clock) begin
        if (reset) begin
            current_state <= IDLE;
        end else begin
            current_state <= next_state;
        end
    end

    // ========================================================================
    // FSM Next State Logic
    // ========================================================================
    always_comb begin
        // Default: stay in current state
        next_state = current_state;
        
        case (current_state)
            IDLE: begin
                if (start) begin
                    next_state = LOAD_WEIGHTS;
                end
            end
            
            LOAD_WEIGHTS: begin
                // Load 8 weights (counter 0-7)
                if (weight_counter == 3'd7) begin
                    next_state = COMPUTE_STREAM;
                end
            end
            
            COMPUTE_STREAM: begin
                // Stream pixels until we've processed num_pixels
                if (pixel_counter == num_pixels_reg) begin
                    next_state = READ_OUTPUT;
                end
            end
            
            READ_OUTPUT: begin
                // Read 8 outputs + 1 cycle for output_enable
                if (output_counter == 3'd7 && array_output_valid) begin
                    next_state = DONE_STATE;
                end
            end
            
            DONE_STATE: begin
                // Stay in DONE for one cycle, then return to IDLE
                next_state = IDLE;
            end
            
            default: begin
                next_state = IDLE;
            end
        endcase
    end

    // ========================================================================
    // Counter Management
    // ========================================================================
    always_ff @(posedge clock) begin
        if (reset) begin
            weight_counter <= 3'd0;
            pixel_counter <= 10'd0;
            output_counter <= 3'd0;
            first_pixel <= 1'b1;
        end else begin
            case (current_state)
                IDLE: begin
                    weight_counter <= 3'd0;
                    pixel_counter <= 10'd0;
                    output_counter <= 3'd0;
                    first_pixel <= 1'b1;
                end
                
                LOAD_WEIGHTS: begin
                    weight_counter <= weight_counter + 3'd1;
                end
                
                COMPUTE_STREAM: begin
                    if (pixel_counter < num_pixels_reg) begin
                        pixel_counter <= pixel_counter + 10'd1;
                        first_pixel <= 1'b0;
                    end
                end
                
                READ_OUTPUT: begin
                    if (array_output_valid && output_counter < 3'd7) begin
                        output_counter <= output_counter + 3'd1;
                    end
                end
                
                default: begin
                    // Hold counters
                end
            endcase
        end
    end

    // ========================================================================
    // Input Pipeline Registers
    // ========================================================================
    always_ff @(posedge clock) begin
        if (reset) begin
            weight_data_reg <= 8'h00;
            pixel_data_reg <= 8'h00;
            num_pixels_reg <= 10'd784;  // Default MNIST size
        end else begin
            // Latch inputs on start
            if (current_state == IDLE && start) begin
                num_pixels_reg <= num_pixels;
            end
            
            // Latch weight data during loading
            if (current_state == LOAD_WEIGHTS) begin
                weight_data_reg <= weight_data_in;
            end
            
            // Latch pixel data during streaming
            if (current_state == COMPUTE_STREAM) begin
                pixel_data_reg <= pixel_data_in;
            end
        end
    end

    // ========================================================================
    // PE Array Control Signal Generation
    // ========================================================================
    always_comb begin
        // Default values
        array_load_weight = 1'b0;
        array_weight_addr = 3'b000;
        array_weight_data = 8'h00;
        array_compute_en = 1'b0;
        array_clear_acc = 1'b0;
        array_activation = 8'h00;
        array_apply_relu = 1'b1;  // Always apply ReLU for hidden layers
        array_output_en = 1'b0;
        array_output_sel = 3'b000;
        
        case (current_state)
            LOAD_WEIGHTS: begin
                array_load_weight = 1'b1;
                array_weight_addr = weight_counter;
                array_weight_data = weight_data_reg;
            end
            
            COMPUTE_STREAM: begin
                // Clear accumulator on first pixel
                if (first_pixel) begin
                    array_clear_acc = 1'b1;
                end else begin
                    array_compute_en = 1'b1;
                    array_activation = pixel_data_reg;
                end
            end
            
            READ_OUTPUT: begin
                // Enable output latch on first cycle
                if (output_counter == 3'd0 && !array_output_valid) begin
                    array_output_en = 1'b1;
                end
                array_output_sel = output_counter;
            end
            
            default: begin
                // All signals at default
            end
        endcase
    end

    // ========================================================================
    // External Interface Signal Generation
    // ========================================================================
    
    // Weight loading interface
    assign weight_addr = weight_counter;
    assign weight_write = (current_state == LOAD_WEIGHTS);
    
    // Pixel streaming interface
    assign pixel_addr = pixel_counter;
    assign pixel_read_req = (current_state == COMPUTE_STREAM);
    
    // Output interface
    assign result_data_out = array_output_data;
    assign result_addr = output_counter;
    assign result_valid = (current_state == READ_OUTPUT) && array_output_valid;
    
    // Status signals
    assign busy = (current_state != IDLE) && (current_state != DONE_STATE);
    assign done = (current_state == DONE_STATE);

    // ========================================================================
    // Assertions for Verification
    // ========================================================================
    `ifdef SIMULATION
        // Check that we don't overflow counters
        assert property (@(posedge clock) disable iff (reset)
            pixel_counter <= num_pixels_reg)
        else $error("CTRL: pixel_counter overflow");
        
        // Check that we don't load and compute simultaneously
        assert property (@(posedge clock) disable iff (reset)
            !(array_load_weight && array_compute_en))
        else $error("CTRL: simultaneous load and compute");
        
        // Check that clear_acc and compute_en are mutually exclusive
        assert property (@(posedge clock) disable iff (reset)
            !(array_clear_acc && array_compute_en))
        else $error("CTRL: simultaneous clear and compute");
    `endif

endmodule : inference_controller
