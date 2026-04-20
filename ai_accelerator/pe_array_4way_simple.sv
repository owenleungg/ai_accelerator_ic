// ============================================================================
// 4-Way Parallel PE Array
// MNIST AI Accelerator - Tiny Tapeout 2×2
// ============================================================================

module pe_array_4way_simple (
    input  logic               clock,
    input  logic               reset,
    input  logic               clear_acc,       // Clear all accumulators
    input  logic               compute_en,      // Enable MAC for all PEs
    input  logic signed [7:0]  weights [4],     // 4 weights (one per PE) - SIGNED
    input  logic signed [7:0]  pixel,           // Broadcast pixel to all PEs - SIGNED
    input  logic               quantize_en,     // Enable quantization
    input  logic [1:0]         read_sel,        // Select which PE to read (0-3)
    output logic signed [7:0]  result_out       // Selected PE result - SIGNED
);

    // Per-PE results - SIGNED
    logic signed [7:0] pe_results [4];
    
    // Instantiate 4 processing elements
    genvar i;
    generate
        for (i = 0; i < 4; i++) begin : pe_gen
            pe_simple pe_inst (
                .clock(clock),
                .reset(reset),
                .clear_acc(clear_acc),
                .compute_en(compute_en),
                .weight(weights[i]),
                .pixel(pixel),               // Broadcast to all
                .quantize_en(quantize_en),
                .result(pe_results[i])
            );
        end
    endgenerate
    
    // 4:1 output multiplexer
    always_comb begin
        case (read_sel)
            2'b00: result_out = pe_results[0];
            2'b01: result_out = pe_results[1];
            2'b10: result_out = pe_results[2];
            2'b11: result_out = pe_results[3];
        endcase
    end

endmodule : pe_array_4way_simple
