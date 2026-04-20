// ============================================================================
// Pixel Memory - Stores MNIST test image (784 pixels in Q7 format)
// MNIST AI Accelerator - Tiny Tapeout 2×2
// ============================================================================

module pixel_memory (
    input  logic               clock,
    input  logic [9:0]         addr,         // 10-bit address (0-783 for 784 pixels)
    output logic signed [7:0]  pixel_out     // SIGNED output
);

    // Pixel memory array: 784 bytes for one MNIST image - SIGNED
    logic signed [7:0] pixels [0:783];
    
    // Initialize from hex file
    initial begin
        $readmemh("test_image.hex", pixels);
    end
    
    // Synchronous read
    always_ff @(posedge clock) begin
        if (addr < 784) begin
            pixel_out <= pixels[addr];
        end else begin
            pixel_out <= 8'sh0;
        end
    end

endmodule : pixel_memory
