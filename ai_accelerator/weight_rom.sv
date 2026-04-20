// ============================================================================
// Weight ROM - Stores pre-trained Q7 weights for MNIST
// MNIST AI Accelerator - Tiny Tapeout 2×2
// ============================================================================

module weight_rom (
    input  logic               clock,
    input  logic [10:0]        addr,        // 11-bit address (up to 2048 weights)
    input  logic               layer_sel,   // 0=Layer1, 1=Layer2
    output logic signed [7:0]  weight_out   // SIGNED output
);

    // Weight memory arrays - SIGNED
    // Layer 1: 784 inputs × 64 neurons = 50,176 weights (too large!)
    // Simplified: Store 64×64 = 4,096 weights for demo
    // Layer 2: 64 inputs × 10 neurons = 640 weights
    
    logic signed [7:0] layer1_weights [0:4095];  // 4K weights for layer 1 - SIGNED
    logic signed [7:0] layer2_weights [0:639];   // 640 weights for layer 2 - SIGNED
    
    // Initialize from hex files
    initial begin
        $readmemh("layer1_weights.hex", layer1_weights);
        $readmemh("layer2_weights.hex", layer2_weights);
    end
    
    // Synchronous read
    always_ff @(posedge clock) begin
        if (layer_sel == 1'b0) begin
            // Layer 1 weights
            if (addr < 4096) begin
                weight_out <= layer1_weights[addr];
            end else begin
                weight_out <= 8'sh0;
            end
        end else begin
            // Layer 2 weights
            if (addr < 640) begin
                weight_out <= layer2_weights[addr];
            end else begin
                weight_out <= 8'sh0;
            end
        end
    end

endmodule : weight_rom
