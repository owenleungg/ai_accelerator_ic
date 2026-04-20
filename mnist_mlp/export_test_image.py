"""
Export a single MNIST test image to test_image.hex (Q7, one 2-digit hex per line)
and print its correct label for Verilog simulation verification.
No training; only loads test set and exports one sample.
"""

from train_quantize import export_single_test_image

if __name__ == "__main__":
    export_single_test_image(sample_index=0, output_path="test_image.hex")
