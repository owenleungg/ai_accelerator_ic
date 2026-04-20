// ============================================================================
// 8-Way Parallel Processing Element Array
// AI Inference Accelerator - IEEE IC Hackathon 2026
// ============================================================================
// Description:
//   Spatial dataflow architecture with 8 parallel PEs for neural network
//   inference acceleration. Computes 8 different neurons simultaneously
//   using the same input activation (broadcast).
//
// Architecture:
//   - 8 Processing Elements in parallel
//   - Broadcast input activation to all PEs
//   - Individual weight storage per PE (weight-stationary)
//   - Lock-step synchronous computation
//   - Sequential output readout via 8:1 multiplexer
//
// Typical Usage for MNIST MLP:
//   Layer computation (e.g., 784 → 64):
//   1. Load 8 unique weights into PEs 0-7 (for neurons 0-7)
//   2. Stream 784 input pixels (broadcast to all PEs)
//   3. Each PE accumulates its dot product
//   4. Read out 8 results sequentially
//   5. Repeat for next 8 neurons (8-15, 16-23, etc.)
// ============================================================================

module pe_array_8way (
    input  logic        clock,              // System clock
    input  logic        reset,              // Active-high synchronous reset
    
    // Weight loading interface (addressed)
    input  logic        load_weight,        // Enable weight loading
    input  logic [2:0]  weight_addr,        // PE address for weight load (0-7)
    input  logic [7:0]  weight_data,        // Weight value to load (Q7 format)
    
    // Computation interface (broadcast to all PEs)
    input  logic        compute_enable,     // Enable MAC computation (all PEs)
    input  logic        clear_acc,          // Clear accumulators (all PEs)
    input  logic [7:0]  activation_in,      // Input activation (Q7, broadcast)
    
    // Output control (per-PE access)
    input  logic        apply_relu,         // Apply ReLU to outputs
    input  logic        output_enable,      // Latch outputs and assert valid
    input  logic [2:0]  output_select,      // Select which PE output to read (0-7)
    
    // Output interface (multiplexed)
    output logic [7:0]  activation_out,     // Selected PE output (Q7 format)
    output logic        out_valid           // Output valid signal
);

    // ========================================================================
    // Internal Signals
    // ========================================================================
    
    // Per-PE weight load enables (one-hot decoded from address)
    logic [7:0] pe_load_enable;
    
    // Per-PE output activations (before multiplexing)
    logic [7:0] pe_outputs [8];
    
    // Per-PE output valid signals
    logic [7:0] pe_out_valid;

    // ========================================================================
    // Weight Load Address Decoder (3-to-8)
    // ========================================================================
    // Decode 3-bit address to select which PE receives the weight
    // This allows us to load 8 unique weights using a single data bus
    always_comb begin
        pe_load_enable = 8'h00;  // Default: no PE selected
        
        if (load_weight) begin
            case (weight_addr)
                3'b000: pe_load_enable = 8'b0000_0001;  // PE 0
                3'b001: pe_load_enable = 8'b0000_0010;  // PE 1
                3'b010: pe_load_enable = 8'b0000_0100;  // PE 2
                3'b011: pe_load_enable = 8'b0000_1000;  // PE 3
                3'b100: pe_load_enable = 8'b0001_0000;  // PE 4
                3'b101: pe_load_enable = 8'b0010_0000;  // PE 5
                3'b110: pe_load_enable = 8'b0100_0000;  // PE 6
                3'b111: pe_load_enable = 8'b1000_0000;  // PE 7
            endcase
        end
    end

    // ========================================================================
    // Processing Element Array (8 Parallel PEs)
    // ========================================================================
    // Instantiate 8 PEs with:
    //   - Individual weight storage (addressed loading)
    //   - Broadcast activation input (same for all)
    //   - Shared control signals (lock-step operation)
    //   - Individual outputs (multiplexed later)
    
    genvar i;
    generate
        for (i = 0; i < 8; i++) begin : pe_gen
            processing_element pe_inst (
                .clock(clock),
                .reset(reset),
                
                // Weight loading (individually addressed)
                .load_weight(pe_load_enable[i]),
                .weight_in(weight_data),
                
                // Computation (broadcast & synchronized)
                .compute_enable(compute_enable),
                .clear_acc(clear_acc),
                .activation_in(activation_in),      // Broadcast to all PEs
                
                // Output control (synchronized)
                .apply_relu(apply_relu),
                .output_enable(output_enable),
                
                // Outputs (per-PE)
                .activation_out(pe_outputs[i]),
                .out_valid(pe_out_valid[i])
            );
        end
    endgenerate

    // ========================================================================
    // Output Multiplexer (8:1)
    // ========================================================================
    // Select one of 8 PE outputs based on output_select address
    // This allows sequential readout of all 8 results with minimal pins
    always_comb begin
        case (output_select)
            3'b000: activation_out = pe_outputs[0];
            3'b001: activation_out = pe_outputs[1];
            3'b010: activation_out = pe_outputs[2];
            3'b011: activation_out = pe_outputs[3];
            3'b100: activation_out = pe_outputs[4];
            3'b101: activation_out = pe_outputs[5];
            3'b110: activation_out = pe_outputs[6];
            3'b111: activation_out = pe_outputs[7];
        endcase
    end

    // Multiplex valid signal as well
    always_comb begin
        case (output_select)
            3'b000: out_valid = pe_out_valid[0];
            3'b001: out_valid = pe_out_valid[1];
            3'b010: out_valid = pe_out_valid[2];
            3'b011: out_valid = pe_out_valid[3];
            3'b100: out_valid = pe_out_valid[4];
            3'b101: out_valid = pe_out_valid[5];
            3'b110: out_valid = pe_out_valid[6];
            3'b111: out_valid = pe_out_valid[7];
        endcase
    end

    // ========================================================================
    // Assertions for Verification
    // ========================================================================
    `ifdef SIMULATION
        // Check that load_weight and compute_enable aren't both active
        assert property (@(posedge clock) disable iff (reset)
            !(load_weight && compute_enable))
        else $warning("PE_ARRAY: Loading weights during computation may cause timing issues");
        
        // Check that we don't try to load and compute in same cycle
        assert property (@(posedge clock) disable iff (reset)
            !(compute_enable && clear_acc))
        else $error("PE_ARRAY: compute_enable and clear_acc asserted simultaneously");
    `endif

endmodule : pe_array_8way
