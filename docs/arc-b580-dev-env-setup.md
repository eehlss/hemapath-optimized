# EEHLSS Local Dev Environment — Intel Arc B580 Setup Guide

**Hardware:** Intel Core Ultra 5 CPU · 2× Intel Arc B580 · 32 GB RAM  
**Target directory:** `/home/eehlss/Documents/eehlss-medlablis-hemapath-optimized-pathologyai`  
**Branch:** `claude/local-dev-environment-setup-5nvjgf`  
**Date:** 2026-08-04

---

## What Was Built

Everything is in `eehlss/hemapath-optimized` on branch `claude/local-dev-environment-setup-5nvjgf`.

### New Files Added

| File | Purpose |
|---|---|
| `scripts/setup-dev-env.sh` | Master one-shot installer for all 6 EEHLSS repos |
| `scripts/test-arc-b580.py` | OpenVINO / GPU / Ollama / Docker validation suite |
| `tier2_workstation/.env.arc-b580.example` | Arc B580-optimised environment template |

### Modified Files

| File | Change |
|---|---|
| `tier2_workstation/docker-compose.yml` | Adds `/dev/dri` passthrough + `render`/`video` groups for Arc GPU |
| `tier2_workstation/install_tier2.sh` | Auto-detects Intel Arc, installs `opencl-icd` + `level-zero`, sets `OPENVINO_DEVICE=GPU` and `DOCKER_RUNTIME=runc` |

---

## On Your Intel Arc B580 PC — One-Time Setup

```bash
# 1. Pull the branch (or clone fresh)
git clone https://github.com/eehlss/hemapath-optimized.git
cd hemapath-optimized
git checkout claude/local-dev-environment-setup-5nvjgf

# 2. Run the master setup script (takes ~15–30 min on first run)
bash scripts/setup-dev-env.sh
```

### What the setup script installs

- Intel Arc GPU drivers (`intel-opencl-icd`, `level-zero`, `intel-level-zero-gpu`)
- Intel oneAPI Base Toolkit for Arc/Xe compute
- OpenVINO 2024 with GPU plugin (picks up Arc B580 natively)
- Docker Engine + Compose v2
- Node.js 22 LTS
- Python 3.12 + uv
- Ollama (CPU dev lane — synthetic test cases only)

### What the setup script configures

- Clones all 6 repos into `/home/eehlss/Documents/eehlss-medlablis-hemapath-optimized-pathologyai`
- Configures `.env` files for each app (with Arc B580 settings pre-applied)
- Generates management helpers: `dev-start.sh`, `dev-stop.sh`, `dev-status.sh`, `dev-start-streamlit.sh`

---

## Repositories Cloned

| Repository | Stack | Notes |
|---|---|---|
| `hemapath-optimized` | Docker Compose · FastAPI · Vue 3 | Tier 2 workstation, OpenVINO GPU inference |
| `medlab-lis` | Node.js · TypeScript · Postgres | Lab Information System |
| `pathologyai` | Node.js · TypeScript · Postgres | Pathology AI platform |
| `microsoft-ai-app` | Python 3.12 · Streamlit · Flask | Hemoglobinopathy Analysis System |
| `lab-interpreter-skills` | Skill definitions (Markdown) | No build step needed |
| `coagulation-interpreter-skills` | Skill definitions (Markdown) | No build step needed |

---

## After Setup

```bash
DEV=/home/eehlss/Documents/eehlss-medlablis-hemapath-optimized-pathologyai

# 1. Edit passwords / API keys in each repo's .env (REQUIRED before first run)
nano $DEV/hemapath-optimized/tier2_workstation/.env

# 2. Start all services
bash $DEV/dev-start.sh

# 3. Validate Arc B580 GPU, Ollama, Docker, all endpoints
python3 $DEV/hemapath-optimized/scripts/test-arc-b580.py
```

---

## Service URLs After Startup

| App | URL | Notes |
|---|---|---|
| HemaPath Web UI | `http://localhost:8081` | Vue 3, OpenVINO GPU inference |
| HemaPath API | `http://localhost:8080` | FastAPI + FHIR R4 output |
| MedLab LIS | `http://localhost:5000` | Node.js + Postgres |
| n8n Workflows | `http://localhost:5678` | WhatsApp urgent alerts |
| Streamlit AI App | `http://localhost:8501` | Run `dev-start-streamlit.sh` |
| HAPI FHIR R4 | `http://localhost:8090/fhir` | Optional — `docker compose --profile fhir up -d` |

---

## Management Scripts

```bash
# Start all services
bash $DEV/dev-start.sh

# Stop all services
bash $DEV/dev-stop.sh

# Check service health (HTTP endpoints + GPU status)
bash $DEV/dev-status.sh

# Launch Streamlit Hemoglobinopathy app
bash $DEV/dev-start-streamlit.sh
```

---

## Intel Arc B580 — Key Technical Notes

### OpenVINO GPU Plugin

The Arc B580 uses Intel Xe GPU architecture (Battlemage) and is natively supported in OpenVINO 2024+.

```bash
# Verify GPU is visible
python3 -c "import openvino as ov; print(ov.Core().available_devices)"
# Expected output: ['CPU', 'GPU', 'NPU']

# Expected inference speed on B580 (INT8 model):
# DINOBloom-L INT8 QDQ:  ~40–80 ms per 224×224 patch
# MedGemma 4B:           ~8–15 tokens/sec (GPU)
```

### Environment Variables (`.env.arc-b580.example`)

```bash
OPENVINO_DEVICE=GPU      # Arc B580 GPU plugin (not CUDA)
DOCKER_RUNTIME=runc      # runc for Intel Arc (not nvidia)
LLAMA_CPP_DEVICE=cpu     # CPU for llama.cpp (Arc SYCL path is optional)
```

### Docker GPU Passthrough

The `docker-compose.yml` passes `/dev/dri` into the backend container:

```yaml
devices:
  - "/dev/dri:/dev/dri"
group_add:
  - "render"
  - "video"
```

Your host user must be in the `render` and `video` groups:

```bash
sudo usermod -aG render,video $USER
# Then re-login (required for group changes to take effect)
```

---

## Troubleshooting

### GPU not visible to OpenVINO

```bash
# Check /dev/dri exists
ls /dev/dri

# Check group membership
groups | grep -E "render|video"

# Check OpenCL platform
clinfo -l

# If GPU still not listed — reboot and re-run:
python3 $DEV/hemapath-optimized/scripts/test-arc-b580.py
```

### Ollama not starting

```bash
sudo systemctl start ollama
sudo systemctl enable ollama
ollama pull nemotron-mini:4b
```

### Node.js version too old

```bash
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
sudo apt install -y nodejs
node --version   # should be v22.x
```

### Docker permission denied

```bash
sudo usermod -aG docker $USER
# Re-login, then retry
```

---

## ⚠ Data Boundary — Non-Negotiable

This Arc B580 machine is for **synthetic/dev test cases only**.

- **NEVER** route real patient data (PHI) through this machine's Groq/OpenRouter/cloud API endpoints
- **Production PHI inference** must remain on **PC4** (2× RTX 5060 Ti, Ollama local, `hemapath_ollama.py`)
- The `hemapath_ollama.py` pipeline **must remain entirely local** on PC4
- This dev machine's Ollama instance is the **dev lane only** — for LLM-judge evaluation of synthetic test cases

See: `hemapath-optimized/docs/01_ARCHITECTURE_COMPARISON.md` and the full No-Cost AI Integration Guide for the complete data boundary matrix.

---

*Generated 2026-08-04 · EEHLSS MedLabAI · Branch: `claude/local-dev-environment-setup-5nvjgf`*
