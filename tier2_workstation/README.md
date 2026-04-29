# Tier 2 — Secondary Hospital Workstation

**Cost range: $5K – $15K** · **Target: State teaching hospitals, secondary hospitals**

This tier is the **workhorse** of the HemaPath fleet. It runs a dedicated hematology
workstation — either a Jetson Orin Nano Super (edge) or an 8–16 GB CPU+iGPU workstation —
that performs full WBC differential + BMA NDC enumeration + parasite screening + urgent-flag
alerting with true offline operation.

---

## What you get at Tier 2

- Everything in Tier 1, plus:
- Full **BMA nucleated differential count** (NDC, target 500 cells)
- Blast enumeration with **WHO 2022 + ICC 2022 dual-classification**
- Dysplasia grading (erythroid / myeloid / megakaryocytic)
- HoVer-NeXt nuclei segmentation for trephine tiles
- Local **MedGemma-3-4B** or **Qwen2.5-VL-7B-INT8** VLM for narrative reports
- FHIR R4 `DiagnosticReport` posted to the LIS
- **n8n workflow:** WhatsApp urgent-alert dispatch
- MedLabAI-LIS integration (push results, pull patient context)

---

## Hardware option A — Jetson Orin Nano Super (recommended)

| Item | Cost (USD) |
|------|-----------|
| NVIDIA Jetson Orin Nano Super Developer Kit (67 TOPS, 8 GB) | $250 |
| NVMe SSD 512 GB | $60 |
| PSU + active cooling | $40 |
| 1 TB backup HDD | $50 |
| 4K monitor + peripherals | $350 |
| UPS (1 kVA) | $150 |
| Microscope with camera port (existing or ~$3–8K) | $0 – $8000 |
| **Total** | **~$900 + microscope** |

## Hardware option B — x86 workstation (if Jetson unavailable)

| Item | Cost (USD) |
|------|-----------|
| Mini PC / SFF desktop, Intel i5-12400 + iGPU, 16 GB RAM, 512 GB SSD | $600 |
| NVIDIA RTX 3050 6 GB (optional, accelerates DINOBloom-B) | $200 |
| Monitor + peripherals | $350 |
| UPS | $150 |
| Microscope | $0 – $8000 |
| **Total** | **~$1,300 + microscope** |

---

## Software stack

```
┌─────────────────────────────────────────────────────────────┐
│  HemaPath Tier 2 Workstation (Ubuntu 24.04 LTS)             │
│  ┌───────────────────────────────────────────────────────┐  │
│  │  Web UI (Vue 3 / Vite / Tailwind)                     │  │
│  │      - Case management                                │  │
│  │      - Slide capture (microscope-camera)              │  │
│  │      - Annotation viewer                              │  │
│  └──────────┬────────────────────────────────────────────┘  │
│             │                                               │
│  ┌──────────▼────────────────────────────────────────────┐  │
│  │  FastAPI backend (Python 3.12)                        │  │
│  │  ┌──────────────────────────────────────────────────┐ │  │
│  │  │ Detector: YOLO26-s OpenVINO INT8                 │ │  │
│  │  │ WBC cls:  DINOBloom-B OpenVINO INT8 (86M)        │ │  │
│  │  │ RBC cls:  RedDino-B OpenVINO INT8                │ │  │
│  │  │ Nuclei:   HoVer-NeXt ONNX (trephine)             │ │  │
│  │  │ VLM:      MedGemma-3-4B (llama.cpp GGUF Q5)      │ │  │
│  │  │           OR Qwen2.5-VL-7B-AWQ (via vLLM)        │ │  │
│  │  │ FHIR:     HAPI FHIR client (R4)                  │ │  │
│  │  │ Alerts:   n8n webhook → WhatsApp Business API    │ │  │
│  │  └──────────────────────────────────────────────────┘ │  │
│  └──────────┬────────────────────────────────────────────┘  │
│             │                                               │
│  ┌──────────▼────────────────────────────────────────────┐  │
│  │  Postgres 16 + Redis 7   (case state, session cache)  │  │
│  │  MinIO (S3-compatible image store, optional)          │  │
│  └───────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
```

All components run in Docker Compose. **Zero internet dependency at runtime.**

---

## Installation — Docker Compose (recommended)

```bash
# 1. Install prerequisites (Ubuntu 24.04 LTS)
sudo apt update && sudo apt upgrade -y
sudo apt install -y docker.io docker-compose-plugin git curl

# 2. For Jetson Orin Nano: install JetPack 6.2
#    (skip if using x86 workstation)
sudo apt install nvidia-jetpack

# 3. Clone the HemaPath Tier 2 bundle
git clone https://github.com/EEHLSS/hemapath-tier2.git
cd hemapath-tier2

# 4. Fetch model weights (one-time, ~4 GB)
bash scripts/fetch_models_tier2.sh

# 5. Configure env — edit .env (LIS endpoint, FHIR server URL, WhatsApp webhook)
cp .env.example .env
nano .env

# 6. Launch the stack
docker compose up -d

# 7. Initialise database
docker compose exec backend python manage.py migrate
docker compose exec backend python manage.py create_admin

# 8. Verify
curl http://localhost:8080/health
# expected: {"status":"ok","tier":2,"models_loaded":6}
```

Access the web UI at `http://<workstation-ip>:8080`.

---

## Installation — bare metal (for performance-critical setups)

If you need the last 10% of throughput (useful for high-volume state teaching hospitals),
skip Docker and run directly on the host. See `scripts/install_bare_metal.sh`.

---

## Model selection at Tier 2

The stack ships with two interchangeable local VLMs. Choose based on RAM / use-case:

| VLM | Size | Strengths | RAM req | When to pick |
|-----|------|-----------|---------|--------------|
| **MedGemma-3-4B** | 4B | Medical-domain tuning, 128K context | ~6 GB | Default for Jetson Orin Nano |
| **Qwen2.5-VL-7B (INT8)** | 7B | Stronger general visual reasoning | ~8 GB | Default for 16 GB workstation |

Swap by editing `.env`:
```bash
HEMAPATH_VLM_BACKEND=medgemma3_4b     # or qwen2_5_vl_7b
```

---

## FHIR integration

The stack posts WHO 2022 + ICC 2022 `DiagnosticReport` resources directly to your FHIR
server. Default targets:

- **HAPI FHIR R4** (open-source, if you run your own)
- **MedLabAI-LIS** (EEHLSS's own LIS)
- **Epic / Cerner / Synaptiq** (via their FHIR R4 endpoint)

Template resources are in `fhir/` — profile: `eehlss.hemapath.tier2.DiagnosticReport`.

---

## n8n WhatsApp urgent-alert workflow

When an urgent flag (APL, blast crisis, severe malaria, TMA, HLH, severe anaemia) fires,
the n8n workflow triggers automatically:

1. HemaPath backend emits `webhook/urgent` POST to local n8n
2. n8n formats a WhatsApp-ready message (patient ID redacted, only case number + flag)
3. n8n pushes via WhatsApp Business Cloud API to the on-call haematologist
4. A matching FHIR `Communication` resource is logged

Workflow JSON included at `n8n/urgent_alert_workflow.json` — import into n8n.

---

## Upgrading from Tier 1

If you already have Tier 1 phones in the field:

- Point Tier 1 phones' WhatsApp share to the Tier 2 workstation's WhatsApp number
- Tier 2 receives cases, re-runs them through the full pipeline, and escalates to Tier 3
  if the case meets escalation criteria.
- This gives hub-and-spoke coverage: one Tier 2 workstation covers 10–50 Tier 1 phones.

---

## Expected throughput

| Workload | Jetson Orin Nano Super | x86 i5-12400 + RTX 3050 |
|----------|------------------------|-------------------------|
| PBF interpretation (single field) | 3–5 s | 2–3 s |
| PBF full scan (5 fields + differential) | 15–25 s | 10–15 s |
| BMA NDC (500 cells) | 40–60 s | 25–35 s |
| Trephine tile (HoVer-NeXt nuclei) | 8–12 s | 5–8 s |
| VLM report generation | 5–10 s | 4–7 s |

---

## Offline behaviour

The stack is designed for weeks of offline operation:

- Queue of pending FHIR posts persists in Postgres
- When connectivity returns, queue drains to LIS
- n8n stores pending WhatsApp alerts in Redis; sends when network returns
- A local copy of all reports is saved as PDF + JSON on the NVMe SSD

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| "DINOBloom model not found" | Run `bash scripts/fetch_models_tier2.sh` |
| Slow inference on Jetson | Enable Super Mode: `sudo nvpmodel -m 2 && sudo jetson_clocks` |
| VLM OOM on 8 GB Orin | Switch to MedGemma-3-4B (don't use Qwen2.5-VL-7B on 8 GB) |
| FHIR POST fails | Check LIS URL in `.env`; verify network reachability |
| WhatsApp alerts not firing | Import `n8n/urgent_alert_workflow.json` and set credentials |

---

## Support

- **Field support (Nigeria):** EEHLSS Delta State office, Asaba
- **Field support (GCC):** KAMC Riyadh AI Clinical Ops desk
- **GitHub issues:** github.com/EEHLSS/hemapath-tier2/issues

---

*Tier 2 README v2.0 · 24 April 2026 · Apache 2.0*
