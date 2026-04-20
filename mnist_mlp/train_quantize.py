"""
MNIST 784-64-10 MLP: Training, Q7 quantization, bit-true hardware simulation, and Verilog hex export.
Target: custom 8-bit Verilog ASIC (per-multiply >> 7, no bias).
"""

import gzip
import os
import shutil
import ssl
import urllib.request

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import datasets, transforms

# Fallback mirror when default MNIST download fails (SSL/404 on some systems).
MNIST_MIRROR = "https://storage.googleapis.com/cvdf-datasets/mnist"
MNIST_FILES = [
    "train-images-idx3-ubyte.gz",
    "train-labels-idx1-ubyte.gz",
    "t10k-images-idx3-ubyte.gz",
    "t10k-labels-idx1-ubyte.gz",
]

# -----------------------------------------------------------------------------
# Device and constants
# -----------------------------------------------------------------------------
DEVICE = torch.device("cuda" if torch.cuda.is_available() else "cpu")
INPUT_SIZE = 784
HIDDEN_SIZE = 64
OUTPUT_SIZE = 10
Q7_SCALE = 127
SHIFT = 7
EPOCHS = 10
BATCH_SIZE = 128
# Layer 1 export size to match weight_rom.sv capacity (first 4k weights, row-major).
LAYER1_EXPORT_SIZE = 4096


# -----------------------------------------------------------------------------
# Model: 784 -> 64 -> 10, no bias, ReLU
# -----------------------------------------------------------------------------
class MLP(nn.Module):
    def __init__(self):
        super().__init__()
        self.layers = nn.Sequential(
            nn.Linear(INPUT_SIZE, HIDDEN_SIZE, bias=False),
            nn.ReLU(),
            nn.Linear(HIDDEN_SIZE, OUTPUT_SIZE, bias=False),
        )

    def forward(self, x):
        return self.layers(x)


# -----------------------------------------------------------------------------
# Data loaders (with fallback mirror if default MNIST download fails)
# -----------------------------------------------------------------------------
def _download_mnist_from_mirror(root="./data"):
    """Download MNIST from mirror into root/MNIST/raw when default download fails.
    torchvision expects extracted files (no .gz); we download .gz and extract.
    """
    raw = os.path.join(root, "MNIST", "raw")
    os.makedirs(raw, exist_ok=True)
    # Use unverified context only for this known mirror to avoid SSL errors on some Macs.
    ctx = ssl.create_default_context()
    try:
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
    except Exception:
        pass
    for name in MNIST_FILES:
        base = os.path.splitext(name)[0]  # e.g. train-images-idx3-ubyte
        extracted = os.path.join(raw, base)
        if os.path.isfile(extracted):
            continue
        path = os.path.join(raw, name)
        url = f"{MNIST_MIRROR}/{name}"
        print(f"  Downloading {name} from mirror...")
        req = urllib.request.Request(url, headers={"User-Agent": "PyTorch"})
        with urllib.request.urlopen(req, context=ctx) as resp:
            with open(path, "wb") as f:
                f.write(resp.read())
        print(f"  Extracting {name}...")
        with gzip.open(path, "rb") as f_in:
            with open(extracted, "wb") as f_out:
                shutil.copyfileobj(f_in, f_out)
        try:
            os.remove(path)
        except OSError:
            pass


def get_loaders():
    # Normalized to [0, 1] for training and bit-true Q7 alignment (1.0 -> 127).
    transform = transforms.ToTensor()
    root = "./data"
    try:
        train_set = datasets.MNIST(root, train=True, download=True, transform=transform)
        test_set = datasets.MNIST(root, train=False, download=True, transform=transform)
    except RuntimeError as e:
        if "download" in str(e).lower() or "404" in str(e) or "certificate" in str(e).lower():
            print("Default MNIST download failed, trying mirror...")
            _download_mnist_from_mirror(root)
            train_set = datasets.MNIST(root, train=True, download=False, transform=transform)
            test_set = datasets.MNIST(root, train=False, download=False, transform=transform)
        else:
            raise
    train_loader = DataLoader(train_set, batch_size=BATCH_SIZE, shuffle=True, num_workers=0)
    test_loader = DataLoader(test_set, batch_size=BATCH_SIZE, shuffle=False, num_workers=0)
    return train_loader, test_loader, test_set


# -----------------------------------------------------------------------------
# Export one test image to Q7 hex (no training)
# -----------------------------------------------------------------------------
def export_single_test_image(sample_index=0, output_path="test_image.hex", data_root="./data"):
    """Load one MNIST test image, quantize to 8-bit Q7, export to hex file, print correct label."""
    transform = transforms.ToTensor()
    try:
        test_set = datasets.MNIST(data_root, train=False, download=True, transform=transform)
    except RuntimeError as e:
        if "download" in str(e).lower() or "404" in str(e) or "certificate" in str(e).lower():
            print("Default MNIST download failed, trying mirror...")
            _download_mnist_from_mirror(data_root)
            test_set = datasets.MNIST(data_root, train=False, download=False, transform=transform)
        else:
            raise
    img, label = test_set[sample_index]
    x = img.numpy().flatten()
    q = np.clip(np.round(x * Q7_SCALE).astype(np.int32), 0, Q7_SCALE)
    with open(output_path, "w") as f:
        for v in q:
            f.write(to_hex_q7(v) + "\n")
    print(f"Correct Label: {label}")
    print(f"Wrote {len(q)} hex values to {output_path}")
    return label


# -----------------------------------------------------------------------------
# Training and FP evaluation
# -----------------------------------------------------------------------------
def train(model, train_loader, test_loader):
    model.to(DEVICE)
    optimizer = torch.optim.Adam(model.parameters(), lr=1e-3)
    criterion = nn.CrossEntropyLoss()

    for epoch in range(EPOCHS):
        model.train()
        for data, target in train_loader:
            data, target = data.to(DEVICE), target.to(DEVICE)
            data = data.view(-1, INPUT_SIZE)
            optimizer.zero_grad()
            out = model(data)
            loss = criterion(out, target)
            loss.backward()
            optimizer.step()
        print(f"  Epoch {epoch + 1}/{EPOCHS}, Loss: {loss.item():.4f}")

    # Floating-point accuracy on test set
    model.eval()
    correct = 0
    total = 0
    with torch.no_grad():
        for data, target in test_loader:
            data = data.to(DEVICE).view(-1, INPUT_SIZE)
            pred = model(data).argmax(dim=1)
            correct += (pred == target).sum().item()
            total += target.size(0)
    fp_accuracy = 100.0 * correct / total
    return fp_accuracy


# -----------------------------------------------------------------------------
# Q7 quantization: float 1.0 -> 127, -1.0 -> -128
# -----------------------------------------------------------------------------
def quantize_weights_q7(model):
    """Return (W1, W2) as numpy int8-range arrays (out_features, in_features)."""
    w1 = model.layers[0].weight.detach().cpu().numpy()
    w2 = model.layers[2].weight.detach().cpu().numpy()
    q1 = np.clip(np.round(w1 * Q7_SCALE).astype(np.int32), -128, 127)
    q2 = np.clip(np.round(w2 * Q7_SCALE).astype(np.int32), -128, 127)
    return q1, q2


# -----------------------------------------------------------------------------
# Bit-true inference: 8-bit weights, (a*w)>>7 per multiply, ReLU, 8-bit hidden
# -----------------------------------------------------------------------------
def verify_hardware_accuracy(model, test_set, q1, q2):
    """
    Simulate Verilog MAC: 8-bit operands, multiply, arithmetic right shift by 7
    after every multiplication. Inputs and hidden activations in 8-bit range.
    """
    correct = 0
    n = len(test_set)

    for idx in range(n):
        img, label = test_set[idx]
        # img: (1, 28, 28), normalize already applied; use raw [0,1] for Q7 input
        x = img.numpy().flatten()
        # Quantize input to Q7 non-negative: 1.0 -> 127, 0.0 -> 0
        x = np.clip(np.round(x * Q7_SCALE).astype(np.int32), 0, Q7_SCALE)

        # Layer 1: (64, 784). For each output neuron, sum (x[i]*w[j,i])>>7
        hidden = np.zeros(HIDDEN_SIZE, dtype=np.int32)
        for j in range(HIDDEN_SIZE):
            acc = 0
            for i in range(INPUT_SIZE):
                prod = int(x[i]) * int(q1[j, i])
                acc += (prod >> SHIFT)
            hidden[j] = acc

        # ReLU then clip to 8-bit non-negative [0, 127] for next layer
        hidden = np.maximum(hidden, 0)
        hidden = np.minimum(hidden, Q7_SCALE).astype(np.int32)

        # Layer 2: (10, 64)
        logits = np.zeros(OUTPUT_SIZE, dtype=np.int32)
        for j in range(OUTPUT_SIZE):
            acc = 0
            for i in range(HIDDEN_SIZE):
                prod = int(hidden[i]) * int(q2[j, i])
                acc += (prod >> SHIFT)
            logits[j] = acc

        pred = int(np.argmax(logits))
        if pred == label:
            correct += 1

    return 100.0 * correct / n


# -----------------------------------------------------------------------------
# Verilog export: one hex value per line for $readmemh (Q7 signed 8-bit, 2's complement)
# Order: row-major by output index (all input weights for output 0, then 1, ...)
# Layer 1 is downsampled to LAYER1_EXPORT_SIZE (first 4k weights) to match weight_rom.sv.
# -----------------------------------------------------------------------------
def to_hex_q7(x):
    """Q7 signed 8-bit to 2's complement hex (1.0 -> 127 -> 7F, -1.0 -> -128 -> 80)."""
    return f"{(int(x) & 0xFF):02X}"


def export_weights_hex(q1, q2, path1="layer1_weights.hex", path2="layer2_weights.hex"):
    # Layer 1: export first LAYER1_EXPORT_SIZE weights (row-major) for weight_rom.sv capacity
    flat1 = q1.flatten(order="C")
    n_export = min(LAYER1_EXPORT_SIZE, flat1.size)
    with open(path1, "w") as f:
        for k in range(n_export):
            f.write(to_hex_q7(flat1[k]) + "\n")
    with open(path2, "w") as f:
        for j in range(q2.shape[0]):
            for i in range(q2.shape[1]):
                f.write(to_hex_q7(q2[j, i]) + "\n")
    print(f"Exported {path1} ({n_export} lines, downsampled from {q1.size}) and {path2} ({q2.size} lines).")


# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------
def main():
    print("Loading data...")
    train_loader, test_loader, test_set = get_loaders()

    print("Building model (784-64-10, bias=False, ReLU)...")
    model = MLP()

    print("Training...")
    fp_accuracy = train(model, train_loader, test_loader)

    print("Quantizing weights to Q7 (signed 8-bit)...")
    q1, q2 = quantize_weights_q7(model)

    print("Running bit-true hardware simulation (>>7 per multiply)...")
    bit_true_accuracy = verify_hardware_accuracy(model, test_set, q1, q2)

    print("Exporting Verilog hex weight files...")
    export_weights_hex(q1, q2)

    print("Exporting test image (Q7 hex)...")
    export_single_test_image(sample_index=0, output_path="test_image.hex")

    # Inference on the exported test image (sample 0)
    img, correct_label = test_set[0]
    x = img.unsqueeze(0).to(DEVICE).view(1, -1)
    model.eval()
    with torch.no_grad():
        logits = model(x)
        pred = logits.argmax(dim=1).item()
    print("\n--- Inference on test_image.hex (sample index 0) ---")
    print(f"  Predicted: {pred}")
    print(f"  Correct:   {correct_label}")

    print("\n" + "=" * 50)
    print("Accuracy comparison (target ~98%)")
    print("=" * 50)
    print(f"  Floating Point Accuracy:    {fp_accuracy:.2f}%")
    print(f"  Bit-True Hardware Accuracy: {bit_true_accuracy:.2f}%")
    print("=" * 50)


if __name__ == "__main__":
    main()
