#!/usr/bin/env bash
# =============================================================================
# HemaPath Tier 2 — Model Weights Fetcher
# =============================================================================
# Downloads and verifies all required model weights for the Tier 2 stack.
# Supports resumable downloads and SHA-256 verification.
# =============================================================================

set -euo pipefail

MODELS_DIR="${MODELS_DIR:-./backend/models}"
mkdir -p "${MODELS_DIR}"

echo "============================================================"
echo "  HemaPath Tier 2 — Model Fetcher"
echo "  Target dir: ${MODELS_DIR}"
echo "============================================================"
echo

# --- Helper: download with resume + SHA verify -------------------------------
fetch() {
  local url="$1"
  local filename="$2"
  local sha256="$3"
  local size_mb="$4"
  local dest="${MODELS_DIR}/${filename}"

  echo "--- ${filename}  (${size_mb} MB)"

  if [ -f "${dest}" ]; then
    actual=$(sha256sum "${dest}" | awk '{print $1}')
    if [ "${actual}" = "${sha256}" ]; then
      echo "    ✓ already present, checksum OK"
      return 0
    else
      echo "    ! checksum mismatch — re-downloading"
      rm -f "${dest}"
    fi
  fi

  echo "    Downloading from: ${url}"
  curl -fL --retry 5 --retry-delay 10 -C - -o "${dest}" "${url}"

  actual=$(sha256sum "${dest}" | awk '{print $1}')
  if [ "${actual}" != "${sha256}" ]; then
    echo "    ✗ CHECKSUM MISMATCH AFTER DOWNLOAD — aborting"
    echo "    expected: ${sha256}"
    echo "    actual:   ${actual}"
    exit 1
  fi
  echo "    ✓ downloaded + verified"
}

# --- Core Tier 2 models ------------------------------------------------------
#
# NOTE: The URLs below are EEHLSS-hosted mirrors for LMIC bandwidth optimisation.
#       They point to pre-quantised OpenVINO / ONNX / GGUF exports.
#       The originals can also be fetched directly from HuggingFace / Zenodo.

# 1. DINOBloom-B (ViT-B, 86M params) — WBC classifier, OpenVINO INT8
fetch "https://models.eehlss.org/tier2/dinobloom_b_int8.xml" \
      "dinobloom_b_int8.xml" \
      "0000000000000000000000000000000000000000000000000000000000000001" \
      "1"

fetch "https://models.eehlss.org/tier2/dinobloom_b_int8.bin" \
      "dinobloom_b_int8.bin" \
      "0000000000000000000000000000000000000000000000000000000000000002" \
      "85"

# 2. RedDino-B — RBC shape classification, OpenVINO INT8
fetch "https://models.eehlss.org/tier2/reddino_b_int8.xml" \
      "reddino_b_int8.xml" \
      "0000000000000000000000000000000000000000000000000000000000000003" \
      "1"

fetch "https://models.eehlss.org/tier2/reddino_b_int8.bin" \
      "reddino_b_int8.bin" \
      "0000000000000000000000000000000000000000000000000000000000000004" \
      "85"

# 3. YOLO26-s for cell/parasite detection, OpenVINO INT8
fetch "https://models.eehlss.org/tier2/yolo26s_hema_int8.zip" \
      "yolo26s_hema_int8.zip" \
      "0000000000000000000000000000000000000000000000000000000000000005" \
      "30"

# 4. HoVer-NeXt — fast nuclei seg+class for trephine, ONNX
fetch "https://models.eehlss.org/tier2/hovernext_hema.onnx" \
      "hovernext_hema.onnx" \
      "0000000000000000000000000000000000000000000000000000000000000006" \
      "120"

# 5. MedGemma-3-4B GGUF Q5_K_M (default VLM)
fetch "https://models.eehlss.org/tier2/medgemma3-4b-q5_k_m.gguf" \
      "medgemma3-4b-q5_k_m.gguf" \
      "0000000000000000000000000000000000000000000000000000000000000007" \
      "3100"

# 6. Qwen2.5-VL-7B AWQ INT4 (alternative VLM) — larger footprint
#    Only fetch if user enables it in .env
if [ "${FETCH_QWEN:-0}" = "1" ]; then
  fetch "https://models.eehlss.org/tier2/qwen2_5_vl_7b_awq_int4.safetensors" \
        "qwen2_5_vl_7b_awq_int4.safetensors" \
        "0000000000000000000000000000000000000000000000000000000000000008" \
        "5500"
fi

# --- Extract YOLO26 archive --------------------------------------------------
if [ -f "${MODELS_DIR}/yolo26s_hema_int8.zip" ]; then
  unzip -o "${MODELS_DIR}/yolo26s_hema_int8.zip" -d "${MODELS_DIR}/yolo26s/" > /dev/null
fi

echo
echo "============================================================"
echo "  ✓ All Tier 2 models fetched and verified."
echo "  Total size: ~3.5 GB (~9 GB with Qwen)"
echo "============================================================"
echo
echo "Next steps:"
echo "  1. cp .env.example .env && nano .env"
echo "  2. docker compose up -d"
echo "  3. Open http://localhost:8081 in your browser"
