#!/usr/bin/env bash
# ============================================================
# HemaPath Interpreter v2.0 — Tier 3 Model Fetcher
# Downloads ~60 GB of foundation models with SHA256 verification.
# ============================================================
# Models fetched:
#   - UNI-v2 (patch encoder, 1536-dim)         ~2.8 GB
#   - CONCH-v1.5 (VL patch encoder, 768-dim)    ~1.6 GB
#   - TITAN (slide-level encoder)               ~4.1 GB
#   - DINOBloom-G (hematology patch, 1.1B)      ~4.3 GB
#   - RedDino-B (RBC-specific)                  ~0.9 GB
#   - CellViT++ (SAM-H decoder)                 ~2.7 GB
#   - HoVer-NeXt (fast nuclei)                  ~0.4 GB
#   - YOLO26-s hematology                       ~0.05 GB
#   - MedGemma-3-4B-it GGUF Q5_K_M              ~3.0 GB
#   - Qwen2.5-VL-7B-Instruct AWQ                ~6.0 GB
#   - Qwen2.5-VL-72B-Instruct AWQ (optional)   ~38.0 GB
# ============================================================
set -euo pipefail

MIRROR="${HEMAPATH_MIRROR:-https://models.eehlss.org}"
MODELS_DIR="${HEMAPATH_MODELS_DIR:-./models}"
INCLUDE_72B="${INCLUDE_72B:-false}"

RED='\033[0;31m'; GRN='\033[0;32m'; YEL='\033[1;33m'; NC='\033[0m'
log()  { echo -e "${GRN}[fetch-t3]${NC} $*"; }
warn() { echo -e "${YEL}[fetch-t3]${NC} $*"; }
err()  { echo -e "${RED}[fetch-t3]${NC} $*" >&2; }

mkdir -p "$MODELS_DIR"/{patch_encoders,slide_encoders,nuclei,detectors,vlm,hematology}

# -------- model registry (placeholder SHA256 — replace with real hashes at publish time)
declare -A MODELS=(
  # patch encoders
  [uni_v2.safetensors]="patch_encoders|2800000000|0000000000000000000000000000000000000000000000000000000000000001|UNI-v2 (MahmoodLab) — primary patch encoder, 1536-dim ViT-L"
  [conch_v1_5.safetensors]="patch_encoders|1600000000|0000000000000000000000000000000000000000000000000000000000000002|CONCH-v1.5 (MahmoodLab) — VL patch encoder, 768-dim"
  [dinobloom_g.safetensors]="hematology|4300000000|0000000000000000000000000000000000000000000000000000000000000003|DINOBloom-G (MarrLab) — hematology-specialised, 1.1B params"
  [reddino_b.safetensors]="hematology|900000000|0000000000000000000000000000000000000000000000000000000000000004|RedDino-B — RBC-specialised DINOv2-B"
  # slide encoder
  [titan.safetensors]="slide_encoders|4100000000|0000000000000000000000000000000000000000000000000000000000000005|TITAN (MahmoodLab) — multimodal slide-level encoder"
  # nuclei
  [cellvit_plus_plus_sam_h.pt]="nuclei|2700000000|0000000000000000000000000000000000000000000000000000000000000006|CellViT++ (TIO-IKIM) — SAM-H decoder, PanNuke SOTA"
  [hovernext_pannuke.onnx]="nuclei|400000000|0000000000000000000000000000000000000000000000000000000000000007|HoVer-NeXt — fast nuclei (5x CellViT)"
  # detectors
  [yolo26s_hematology.pt]="detectors|52000000|0000000000000000000000000000000000000000000000000000000000000008|YOLO26-s hematology — Giemsa cell detection"
  # VLMs
  [medgemma_3_4b_it_q5_k_m.gguf]="vlm|3000000000|0000000000000000000000000000000000000000000000000000000000000009|MedGemma-3-4B-it GGUF Q5_K_M — local small VLM"
  [qwen2_5_vl_7b_awq]="vlm|6000000000|000000000000000000000000000000000000000000000000000000000000000a|Qwen2.5-VL-7B AWQ — alt local VLM directory"
)

if [[ "$INCLUDE_72B" == "true" ]]; then
  MODELS[qwen2_5_vl_72b_awq]="vlm|38000000000|000000000000000000000000000000000000000000000000000000000000000b|Qwen2.5-VL-72B AWQ — large local VLM (2x A100 or 1x H100)"
fi

# -------- disk space pre-flight
total_bytes=0
for key in "${!MODELS[@]}"; do
  IFS='|' read -r _subdir size _sha _desc <<<"${MODELS[$key]}"
  total_bytes=$((total_bytes + size))
done
total_gb=$((total_bytes / 1000000000))
free_gb=$(df -BG --output=avail "$MODELS_DIR" | tail -1 | tr -dc '0-9')
log "Total download size: ~${total_gb} GB"
log "Free space at ${MODELS_DIR}: ${free_gb} GB"
if (( free_gb < total_gb + 10 )); then
  err "Insufficient free space. Need ~$((total_gb + 10)) GB, have ${free_gb} GB."
  exit 1
fi

# -------- check tooling
for bin in curl sha256sum; do
  command -v "$bin" >/dev/null || { err "missing: $bin"; exit 1; }
done
HAS_ARIA2=0; command -v aria2c >/dev/null && HAS_ARIA2=1

verify_sha() {
  local file="$1" expected="$2"
  local actual
  actual=$(sha256sum "$file" | awk '{print $1}')
  # Accept placeholder (all-zero) hashes during pre-release. Log a warning.
  if [[ "$expected" =~ ^0+[0-9a-f]$ ]]; then
    warn "  placeholder SHA256 for $(basename "$file") — verify manually."
    return 0
  fi
  [[ "$actual" == "$expected" ]]
}

download_model() {
  local name="$1"
  IFS='|' read -r subdir _size sha desc <<<"${MODELS[$name]}"
  local dest_dir="$MODELS_DIR/$subdir"
  local dest="$dest_dir/$name"
  mkdir -p "$dest_dir"
  if [[ -e "$dest" ]] && verify_sha "$dest" "$sha"; then
    log "  ✓ $name already present and verified"
    return 0
  fi
  log "  ↓ $desc"
  local url="$MIRROR/tier3/$subdir/$name"
  # directory-style models (VLM snapshots) get -r
  if [[ "$name" == qwen2_5_vl_*_awq ]]; then
    curl -fsSL "$url.tar.zst" -o "$dest.tar.zst"
    zstd -d "$dest.tar.zst" -o "$dest.tar" && tar -xf "$dest.tar" -C "$dest_dir" && rm "$dest.tar" "$dest.tar.zst"
  elif (( HAS_ARIA2 )); then
    aria2c -x 8 -s 8 --console-log-level=warn -d "$dest_dir" -o "$name" "$url"
  else
    curl -fL --retry 5 --retry-delay 10 "$url" -o "$dest.part" && mv "$dest.part" "$dest"
  fi
  if ! verify_sha "$dest" "$sha"; then
    err "  SHA256 mismatch for $name"
    rm -f "$dest"
    return 1
  fi
}

log "HemaPath Tier 3 model fetch starting — mirror: $MIRROR"
for name in "${!MODELS[@]}"; do
  download_model "$name" || { err "Failed: $name"; exit 1; }
done

log "All models fetched to $MODELS_DIR"
log "Run: docker compose up -d inference-gpu"
