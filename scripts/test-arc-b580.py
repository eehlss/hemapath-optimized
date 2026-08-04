#!/usr/bin/env python3
"""
Intel Arc B580 validation script for EEHLSS dev environment.

Verifies:
  1. OpenVINO can see the Arc B580 as a GPU device
  2. A small INT8 inference pass works on the GPU
  3. Ollama is reachable for the dev-lane fallback chain

Run:
    python3 scripts/test-arc-b580.py
"""

import sys
import time
import json
import urllib.request
import urllib.error

PASS = "\033[32m✓\033[0m"
FAIL = "\033[31m✗\033[0m"
WARN = "\033[33m!\033[0m"

def section(title):
    print(f"\n\033[1m\033[36m── {title} ──\033[0m")

def check(label, ok, detail=""):
    sym = PASS if ok else FAIL
    line = f"  {sym}  {label}"
    if detail:
        line += f"  [{detail}]"
    print(line)
    return ok

# ── 1. OpenVINO ──────────────────────────────────────────────────────────────
section("OpenVINO + Intel Arc B580")

try:
    import openvino as ov
    core = ov.Core()
    devices = core.available_devices

    check("OpenVINO importable", True, f"v{ov.__version__}")
    gpu_visible = "GPU" in devices
    check("Intel Arc B580 visible as GPU", gpu_visible,
          ", ".join(devices) if devices else "no devices found")

    if gpu_visible:
        gpu_name = core.get_property("GPU", "FULL_DEVICE_NAME")
        gpu_mem  = core.get_property("GPU", "DEVICE_TOTAL_MEM_SIZE") // (1024**2)
        check(f"  Device name",  True, gpu_name)
        check(f"  VRAM reported", True, f"{gpu_mem} MB")

        # Quick synthetic inference to confirm GPU pipeline end-to-end
        import numpy as np
        import openvino.runtime as runtime

        # Build a tiny 1-layer model (matmul) and run on GPU
        from openvino.runtime import Core, Model, Type, Shape
        from openvino.runtime.op import Parameter
        from openvino.runtime.passes import Manager

        try:
            import openvino.runtime.opset13 as ops
            param = Parameter(Type.f32, Shape([1, 64]))
            weights = ops.constant(np.random.randn(64, 32).astype(np.float32))
            mm = ops.matmul(param, weights, False, False)
            model = Model([mm], [param], "arc_test")

            compiled = core.compile_model(model, "GPU")
            inp = np.random.randn(1, 64).astype(np.float32)
            t0 = time.perf_counter()
            result = compiled(inp)
            dt = (time.perf_counter() - t0) * 1000
            check("Synthetic GPU inference (matmul 64×32)", True, f"{dt:.1f} ms")
        except Exception as e:
            check("Synthetic GPU inference", False, str(e))

    else:
        print(f"\n  {WARN}  GPU not in available_devices — check:")
        print("      sudo usermod -aG render,video $USER  (then re-login)")
        print("      clinfo -l   (verify OpenCL platform visible)")
        print("      ls /dev/dri  (must show renderD128 etc.)")

except ImportError:
    check("OpenVINO importable", False, "pip install openvino>=2024.6")
except Exception as e:
    check("OpenVINO", False, str(e))

# ── 2. Ollama dev-lane ───────────────────────────────────────────────────────
section("Ollama (dev lane — synthetic cases only)")

try:
    req = urllib.request.Request("http://localhost:11434/api/tags")
    with urllib.request.urlopen(req, timeout=3) as resp:
        data = json.loads(resp.read())
    models = [m["name"] for m in data.get("models", [])]
    check("Ollama API reachable", True, "localhost:11434")
    if models:
        check(f"Models available ({len(models)})", True, ", ".join(models[:5]))
    else:
        check("Models pulled", False, "run: ollama pull nemotron-mini:4b")
except urllib.error.URLError:
    check("Ollama API reachable", False, "start: sudo systemctl start ollama")
except Exception as e:
    check("Ollama", False, str(e))

# ── 3. Docker ────────────────────────────────────────────────────────────────
section("Docker")
import subprocess

try:
    r = subprocess.run(["docker", "info", "--format", "{{.ServerVersion}}"],
                       capture_output=True, text=True, timeout=5)
    ok = r.returncode == 0
    check("Docker daemon", ok, r.stdout.strip() if ok else r.stderr.strip())
except FileNotFoundError:
    check("Docker daemon", False, "docker not in PATH")
except subprocess.TimeoutExpired:
    check("Docker daemon", False, "timeout — is daemon running?")

# ── 4. HemaPath Tier 2 health ────────────────────────────────────────────────
section("HemaPath Tier 2 (Docker stack)")

for label, url in [
    ("Backend API /health", "http://localhost:8080/health"),
    ("Frontend Web UI",     "http://localhost:8081"),
]:
    try:
        with urllib.request.urlopen(url, timeout=3) as resp:
            check(label, True, f"HTTP {resp.status}")
    except Exception:
        check(label, False, "not running — run dev-start.sh first")

# ── 5. Node.js (MedLab LIS / PathologyAI) ───────────────────────────────────
section("Node.js runtime")
try:
    r = subprocess.run(["node", "--version"], capture_output=True, text=True)
    ver = r.stdout.strip()
    major = int(ver.lstrip("v").split(".")[0])
    check("Node.js ≥ 22", major >= 22, ver)
except FileNotFoundError:
    check("Node.js", False, "not installed")

for label, url in [
    ("MedLab LIS", "http://localhost:5000"),
]:
    try:
        with urllib.request.urlopen(url, timeout=3) as resp:
            check(label, True)
    except Exception:
        check(label, False, "run dev-start.sh")

print("\n")
