// Quick test to verify signed arithmetic is working
`timescale 1ns/1ps

module test_signed_arithmetic;
    
    logic signed [7:0] weight;
    logic signed [7:0] pixel;
    logic signed [15:0] product;
    logic signed [23:0] accumulator;
    logic signed [15:0] shifted;
    logic signed [7:0] result;
    logic signed [7:0] val1, val2, val3, val4;
    
    initial begin
        $display("Testing Signed Arithmetic");
        $display("========================");
        
        // Test 1: Positive × Positive
        weight = 8'sd64;  // 0.5 in Q7
        pixel = 8'sd64;   // 0.5 in Q7
        product = weight * pixel;
        accumulator = 24'(product);
        shifted = accumulator >>> 7;
        result = shifted[7:0];
        
        $display("Test 1: 0.5 × 0.5");
        $display("  weight=%0d, pixel=%0d", $signed(weight), $signed(pixel));
        $display("  product=%0d (0x%04X)", $signed(product), product);
        $display("  shifted=%0d (0x%04X)", $signed(shifted), shifted);
        $display("  result=%0d (0x%02X)", $signed(result), result);
        $display("  Expected: 32 (0x20)");
        $display("");
        
        // Test 2: Negative × Positive
        weight = -8'sd64; // -0.5 in Q7
        pixel = 8'sd64;   // 0.5 in Q7
        product = weight * pixel;
        accumulator = 24'(product);
        shifted = accumulator >>> 7;
        result = shifted[7:0];
        
        $display("Test 2: -0.5 × 0.5");
        $display("  weight=%0d, pixel=%0d", $signed(weight), $signed(pixel));
        $display("  product=%0d (0x%04X)", $signed(product), product);
        $display("  shifted=%0d (0x%04X)", $signed(shifted), shifted);
        $display("  result=%0d (0x%02X)", $signed(result), result);
        $display("  Expected: -32 (0xE0)");
        $display("");
        
        // Test 3: Hex interpretation
        val1 = 8'h40;  // Should be +64
        val2 = 8'hC0;  // Should be -64
        val3 = 8'h7F;  // Should be +127
        val4 = 8'h80;  // Should be -128
        
        $display("Test 3: Hex interpretation");
        $display("  0x40 → %0d (expected +64)", $signed(val1));
        $display("  0xC0 → %0d (expected -64)", $signed(val2));
        $display("  0x7F → %0d (expected +127)", $signed(val3));
        $display("  0x80 → %0d (expected -128)", $signed(val4));
        
        $finish;
    end
    
endmodule
