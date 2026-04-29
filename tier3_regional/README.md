# Tier 3 — Regional Reference Lab

**Cost range: $30K – $80K** · **Target: LUTH, UNTH, Cape Town, Kenyatta — federated-learning anchors**

Tier 3 is the **regional hub**. It runs the full modern computational pathology stack:
TRIDENT for WSI processing, UNI/CONCH/TITAN foundation models, CellViT++ for nuclei seg,
federated-learning participation, and acts as a **telepathology hub** for Tier 1 and Tier 2
sites that escalate difficult cases.

---

## What you get at Tier 3

- Everything in Tier 2, plus:
- **Whole-slide image (WSI) processing** via TRIDENT (SVS, NDPI, MRXS, Leica SCN, DICOM WSI)
- **Full foundation model zoo**: UNI-v2, CONCH-v1.5, TITAN slide-level
- **CellViT++** — SOTA nuclei instance seg + classification
- **DINOBloom-G (1.1B)** full-precision or INT8 — best hematology foundation
- **Multiple Instance Learning (MIL)** via CLAM / ABMIL for trephine slide classification
- **IHC co-registration** and WHO lymphoma decision algorithm automation
- **Cloud VLM fallback**: Claude 4.7 / Gemini 3 for the hardest cases
- **Telepathology hub**: receive escalations from Tier 1/2, send second opinions
- **Federated Learning node**: Flower client participating in GenoMed4All-style rounds

---

## Hardware bill of materials

### Core GPU workstation

| Item | Cost (USD) |
|------|-----------|
| Workstation chassis (Threadripper 7960X or Xeon W-2400) | $3,000 |
| 128 GB DDR5 ECC RAM | $1,000 |
| NVIDIA RTX PRO 4000 (20 GB) *or* RTX 5060 Ti 16 GB | $1,500 |
| 4 TB NVMe Gen4 SSD (case data) | $400 |
| 20 TB HDD RAID-1 (WSI archive) | $600 |
| 10 GbE NIC + switch | $500 |
| UPS 3 kVA online double-conversion | $1,200 |
| **Core subtotal** | **~$8,200** |

### Optional WSI scanner (if funded)

| Item | Cost (USD) |
|------|-----------|
| Motic EasyScan Pro-6 / Grundium Ocus40 / Huron TissueScope LE120 | $18,000 – $60,000 |
| *(or use existing scanner via DICOMweb)* | — |

### Total tier range: **$30K – $80K** (depending on scanner choice)

---

## Software stack

```
┌──────────────────────────────────────────────────────────────────────┐
│  HemaPath Tier 3 Regional Hub (Ubuntu 24.04 LTS + CUDA 12.4)        │
│  ┌─────────────────────────────────────────────────────────────────┐ │
│  │  Web UI (Nuxt 3 / Tailwind / OpenSeadragon WSI viewer)          │ │
│  │    - Case queue (local + escalations from Tier 1/2)             │ │
│  │    - WSI viewer with overlay (cellViT nuclei, TITAN heatmaps)   │ │
│  │    - Annotation + second-opinion workflow                       │ │
│  │    - FL round status + model version                            │ │
│  └──────────┬──────────────────────────────────────────────────────┘ │
│             │                                                        │
│  ┌──────────▼──────────────────────────────────────────────────────┐ │
│  │  FastAPI backend + Celery workers                               │ │
│  │  ┌──────────────────────────────────────────────────────────┐   │ │
│  │  │ WSI I/O:       TRIDENT + LazySlide + cuCIM + OpenSlide   │   │ │
│  │  │ Tissue seg:    TRIDENT DeepLabV3 (tissue vs background)  │   │ │
│  │  │ Patch encoder: UNI-v2 (ViT-L, 0.3B), CONCH-v1.5          │   │ │
│  │  │ Slide encoder: TITAN (1.1B, multimodal)                  │   │ │
│  │  │ Nuclei:        CellViT++ (SOTA on PanNuke)               │   │ │
│  │  │ Hema:          DINOBloom-G (1.1B, full precision)        │   │ │
│  │  │                DINOBloom-B INT8 (fallback for speed)     │   │ │
│  │  │ VLM (local):   Qwen2.5-VL-72B-AWQ / Llama-3.2-90B-AWQ    │   │ │
│  │  │ VLM (cloud):   Claude 4.7 (via Anthropic API)            │   │ │
│  │  │                Gemini 3 (via GCP)                        │   │ │
│  │  │ MIL:           CLAM (attention MIL, ABMIL)               │   │ │
│  │  │ FL client:     Flower 1.8 / FedPerLoRA-Health            │   │ │
│  │  └──────────────────────────────────────────────────────────┘   │ │
│  └──────────┬──────────────────────────────────────────────────────┘ │
│             │                                                        │
│  ┌──────────▼──────────────────────────────────────────────────────┐ │
│  │  Postgres 16 + TimescaleDB + Redis + MinIO (S3 WSI tile store)  │ │
│  └─────────────────────────────────────────────────────────────────┘ │
│                                                                      │
│  Telepathology endpoints:                                            │
│    - /api/v1/escalate (inbound from Tier 1/2)                        │
│    - /api/v1/second-opinion (outbound to Tier 4)                     │
│    - FHIR DiagnosticReport bidirectional                             │
└──────────────────────────────────────────────────────────────────────┘
```

---

## Installation

```bash
# 1. System prereqs (Ubuntu 24.04 LTS)
sudo apt update && sudo apt upgrade -y
sudo apt install -y docker.io docker-compose-plugin nvidia-container-toolkit git curl

# 2. Install CUDA 12.4 + cuDNN 9 (NVIDIA driver 550+)
wget https://developer.download.nvidia.com/compute/cuda/12.4.1/local_installers/cuda_12.4.1_550.54.15_linux.run
sudo sh cuda_12.4.1_550.54.15_linux.run --silent --toolkit

# 3. Configure Docker for GPU
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker

# 4. Clone Tier 3 bundle
git clone https://github.com/EEHLSS/hemapath-tier3.git
cd hemapath-tier3

# 5. Fetch models (~60 GB, plan ahead)
bash scripts/fetch_models_tier3.sh

# 6. Configure
cp .env.example .env && nano .env
# Required:
#   - SITE_NAME (e.g., "LUTH Ibadan Regional Hematopathology Hub")
#   - FHIR_SERVER_URL
#   - ANTHROPIC_API_KEY (optional, for Claude 4.7 fallback)
#   - GOOGLE_VERTEX_PROJECT (optional, for Gemini 3 fallback)
#   - FL_COORDINATOR_URL (your Tier 4 anchor, e.g., KAMC)
#   - TIER12_ESCALATION_SHARED_SECRET (for inbound escalations)

# 7. Launch
docker compose --profile fl up -d

# 8. Initialise
docker compose exec backend python manage.py migrate
docker compose exec backend python manage.py create_admin
docker compose exec backend python manage.py register_with_fl_coordinator

# 9. Verify
curl http://localhost:8080/health
# {"status":"ok","tier":3,"gpu":"RTX PRO 4000","models":14,"fl_connected":true}
```

---

## TRIDENT WSI pipeline

TRIDENT (Mahmood Lab, April 2025) is the default WSI processor. It supports 25+ foundation
models out of the box. The Tier 3 bundle configures TRIDENT with:

```python
# trident_config.yaml
slide_encoder: titan            # or threads, gigapath
patch_encoder: uni_v2           # or conch_v1_5, virchow2, h_optimus_0, hibou, dinobloom_g
magnification: 20               # 20× default for hematology; 40× available
patch_size: 256
tissue_segmentation: deeplabv3  # default; more robust than Otsu
nested_wsi_search: true         # scan subdirectories of the slide dir
```

See `configs/trident_hematology.yaml` for the full hematology-tuned config.

---

## Cloud-VLM fallback configuration

Hardest cases (confidence below 0.6, rare entity flagged, or manual escalation) route to
cloud VLMs for second-pass reasoning:

```python
# cloud_vlm_fallback.yaml
primary_local: qwen2_5_vl_72b_awq
triggers_for_cloud:
  - local_confidence < 0.6
  - rare_entity_flagged   # e.g., hairy cell leukaemia, systemic mastocytosis
  - manual_user_request
cloud_providers:
  - name: claude-4.7
    model: claude-opus-4-7
    api_key_env: ANTHROPIC_API_KEY
  - name: gemini-3
    model: gemini-3-pro
    api_key_env: GOOGLE_VERTEX_API_KEY
deidentify_before_sending: true   # always strip PHI before cloud call
```

Data governance: the de-identification layer is HIPAA-style (removes 18 identifiers) +
adds a site-specific salt. Cloud providers see only pixel data + clinical history
category, never names, MRNs, addresses, or dates.

---

## Federated Learning

Tier 3 is a **Flower client** in the EEHLSS Federation. It participates in rounds
coordinated by the Tier 4 anchor (default: KAMC Riyadh).

**What is federated:** the DINOBloom-B fine-tune for Nigerian/GCC populations, the
AML-subtype MIL classifier, the malaria species detector.

**What is NOT federated:** raw patient images, case-level FHIR reports, identifiers.
Only model gradients move. Uses FedPerLoRA-Health (LoRA adapters, 10× communication
efficiency vs full-model FL).

```bash
# Check FL status
docker compose exec backend python -m fl_client status
# Expected output:
#   Coordinator: kamc-anchor.eehlss.org
#   Last round:  2026-04-20 14:32 UTC (round 47)
#   Local delta: 2.3 MB uploaded
#   Global model: v0.14.2 (downloaded)
```

---

## Telepathology hub function

Incoming escalations from Tier 1/2 sites arrive at:
```
POST /api/v1/escalate
  Auth: HMAC-signed with shared secret
  Body: { case_id, specimen_type, image_b64|image_url, tier1_or_2_findings, site_id }
```

The backend:
1. Verifies HMAC
2. De-identifies the case
3. Creates a Tier 3 case in the queue, tagged "escalated"
4. Routes to on-call haematopathologist via web UI notification
5. Second opinion rendered as FHIR DiagnosticReport, sent back to the referring site
6. Original case remains on the Tier 1/2 site (sovereign data)

---

## Staffing model

Tier 3 is designed around **one consultant haematopathologist** (the single rarest
resource in SSA) multiplying reach 100× via the AI + telepathology stack.

Typical workload:
- 80% of cases auto-resolved by AI + FHIR report dispatched directly to LIS
- 15% need brief pathologist validation (swipe-to-approve UI)
- 5% need full pathologist interpretation + second opinion from Tier 4

---

## Backups & disaster recovery

Nightly:
- WAL shipping of Postgres to MinIO
- WSI archive rsync to offsite target (KAMC Tier 4 or regional MoH backup)
- FL model snapshot committed to Git-LFS

---

## Support

- **Architecture lead:** EEHLSS CompBio team
- **Field support (Nigeria):** LUTH Ibadan hub coordinator
- **Field support (GCC):** KAMC Riyadh AI Clinical Ops desk
- **GitHub issues:** github.com/EEHLSS/hemapath-tier3/issues
- **Telepath SLA:** 4-hour second-opinion turnaround (business hours), 24h otherwise

---

*Tier 3 README v2.0 · 24 April 2026 · Apache 2.0*
