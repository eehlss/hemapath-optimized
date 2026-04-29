# HemaPath Interpreter v2.0 — Master Install & Usage Guide

> **A tiered, offline-first, federated hematopathology AI platform
> for low- and middle-income settings and beyond.**
> EEHLSS / Alafia AI · Apache 2.0 · April 2026

---

## 0. What is HemaPath Interpreter v2.0?

HemaPath Interpreter v2.0 is an integrated clinical-AI platform for **peripheral blood film (PBF/PBS)**, **bone marrow aspirate (BMA)**, **bone marrow trephine biopsy**, and **lymph node histology** interpretation. It pairs a **protocol-driven reasoning skill** with an **ensemble of state-of-the-art open-source pathology foundation models** (TRIDENT · UNI-v2 · CONCH-v1.5 · TITAN · DINOBloom · RedDino · CellViT++ · HoVer-NeXt · YOLO26), and is deployable from **a $50 smartphone** up to a **$200K+ comprehensive digital-pathology centre**.

It supersedes two earlier reference architectures:

| Predecessor | Strength | Weakness |
|---|---|---|
| **HemaPath v1 skill** (this repo) | Rich clinical reasoning protocol | No deployment paths for low-resource sites |
| **PathologyAI deploy bundle** (React/Node/K8s + OpenAI) | Full web app + K8s auto-scale | Online-only; OpenAI-dependent; wrong fit for LMIC edge |

v2.0 merges the clinical depth of v1 with a **tier-aware deployment fabric** that runs **offline-first at Tier 1–2**, **hybrid at Tier 3**, and **fully orchestrated at Tier 4**.

See `docs/01_ARCHITECTURE_COMPARISON.md` for the full three-way comparison.

---

## 1. Pick your tier

```
┌──────────────────────────────────────────────────────────────────────────┐
│                         WHICH TIER IS RIGHT FOR ME?                      │
├──────────────────────────────────────────────────────────────────────────┤
│                                                                          │
│  Do you have any computer with a GPU or can you buy a $250 Jetson?       │
│                                                                          │
│      No  ─► Tier 1 (Smartphone)                                          │
│             $50 floor · Android · offline · APL + malaria + 5-part WBC   │
│                                                                          │
│      Yes, budget ≤ $15K                                                  │
│         └─► Tier 2 (Secondary Hospital)                                  │
│             Jetson Orin Nano OR x86 + RTX 3050 · Docker · local VLM      │
│                                                                          │
│      Yes, budget $30K–$80K, regional referral role                       │
│         └─► Tier 3 (Regional Reference Lab)                              │
│             RTX PRO 4000 · TRIDENT + UNI-v2 · optional WSI scanner · FL  │
│                                                                          │
│      Full tertiary digital pathology centre, $200K+                      │
│         └─► Tier 4 (Comprehensive Centre)                                │
│             K8s + Helm · H100/L40S · NGS + variant AI · FL coordinator   │
│                                                                          │
└──────────────────────────────────────────────────────────────────────────┘
```

### Cross-tier capability summary

| Capability | T1 | T2 | T3 | T4 |
|---|:-:|:-:|:-:|:-:|
| Smartphone camera or microscope clip input | ✔ | ✔ | ✔ | ✔ |
| WSI scanner input | — | opt | ✔ | ✔ |
| Offline operation | ✔ | ✔ | degraded | degraded |
| 5-part WBC differential (PBF) | ✔ | ✔ | ✔ | ✔ |
| Malaria species + parasitaemia | ✔ | ✔ | ✔ | ✔ |
| APL / blast-crisis urgent flag | ✔ | ✔ | ✔ | ✔ |
| BMA 21-class differential + blast enumeration | — | ✔ | ✔ | ✔ |
| Trephine fibrosis grading + MIL (CLAM/TITAN) | — | — | ✔ | ✔ |
| Lymph node histology (IHC-aware) | — | — | ✔ | ✔ |
| Local VLM reasoning | 1B (Gemma-3-1B) | 4–7B (MedGemma/Qwen) | 7B / 72B | 72B + Cloud |
| Cloud VLM (Claude 4.7 · Gemini 3) — de-ID gated | — | — | ✔ | ✔ |
| WHO 2022 + ICC 2022 integrated classification | basic | intermediate | full | full |
| NGS + AI variant interpretation | — | — | — | ✔ |
| FHIR R4 DiagnosticReport emit | lite | ✔ | ✔ | ✔ |
| Bidirectional LIS/EHR integration | — | one-way | one-way | bidirectional |
| Federated learning participant | — | opt | ✔ | ✔ (coordinator) |
| WhatsApp urgent alerts | ✔ | ✔ | ✔ | ✔ |
| Kubernetes + HPA | — | — | — | ✔ |

---

## 2. Repository layout

```
hemapath-optimized/
├── SKILL.md                          # Core clinical reasoning skill (all tiers)
├── README.md                         # ← YOU ARE HERE
├── docs/
│   └── 01_ARCHITECTURE_COMPARISON.md # HemaPath v1 vs PathologyAI vs v2.0
│
├── tier1_smartphone/                 # ≈ $50
│   ├── README.md                     # Build, sideload, calibrate
│   ├── install_tier1.sh              # adb bulk-sideload
│   └── model_manifest.yaml           # 6 bundled INT8 models (~95 MB)
│
├── tier2_workstation/                # ≈ $5K–15K
│   ├── README.md
│   ├── install_tier2.sh              # Jetson or x86 auto-detect installer
│   ├── docker-compose.yml            # 7-service stack
│   ├── .env.example
│   ├── fetch_models_tier2.sh         # ~9 GB of models
│   └── n8n_urgent_alert_workflow.json
│
├── tier3_regional/                   # ≈ $30K–80K
│   ├── README.md
│   ├── install_tier3.sh              # CUDA 12.4 + NVIDIA container + FL enrol
│   ├── docker-compose.yml            # 9-service stack w/ GPU inference
│   ├── .env.example
│   ├── fetch_models_tier3.sh         # ~60 GB foundation models
│   └── trident_hematology.yaml       # TRIDENT pipeline config
│
├── tier4_comprehensive/              # ≈ $200K+
│   ├── README.md
│   ├── install_tier4.sh              # Compose fallback OR rke2+Helm
│   ├── docker-compose.yml            # Reference single-node build
│   ├── .env.example
│   └── k8s-hpa.yaml                  # HPAs for app (3-15) and GPU (1-6)
│
├── fhir/                             # FHIR profiles + examples
│   ├── StructureDefinition-hemapath-DiagnosticReport.json
│   ├── CodeSystem-who2022-hematolymphoid.json
│   ├── example-DiagnosticReport-tier1-apl.json
│   └── example-DiagnosticReport-tier3-aml.json
│
├── configs/                          # Shared, all tiers
│   ├── urgent_flags.yaml             # APL / blast / malaria / TMA / anaemia thresholds
│   ├── munich_lml_18_taxonomy.yaml   # 18-class WBC taxonomy (DINOBloom head)
│   └── bm21_bma_taxonomy.yaml        # 21-class BMA taxonomy
│
└── scripts/
    ├── deid_gate.py                  # HIPAA-18 stripper for cloud VLM calls
    └── convert_models.py             # PyTorch→TFLite/OpenVINO/GGUF helpers
```

---

## 3. Quick-start per tier

### Tier 1 — Smartphone (~$50)

```bash
# Prerequisites: Android phone (Tecno Camon 30, Infinix Note 40, Pixel 6a,
# or Redmi Note 13 Pro recommended). USB cable + developer mode on.
cd tier1_smartphone
# Enable Unknown Sources / sideload APK
# Option A: single phone
adb install HemaPath-2.0.apk
# Option B: MoH field deployment, multi-phone
sudo bash install_tier1.sh
```

Then: attach microscope clip, open **HemaPath** → follow on-screen calibration
(20 slides with known results) → start scanning.
See `tier1_smartphone/README.md` for hardware picks and stain protocols.

### Tier 2 — Workstation (~$5K–15K)

```bash
cd tier2_workstation
cp .env.example .env && $EDITOR .env     # set SITE_NAME, secrets, LIS URL
sudo bash install_tier2.sh               # auto-detects Jetson vs x86
```

The installer handles Docker, NVIDIA container toolkit, model fetch (~9 GB),
Postgres/Redis/MinIO bootstrap, n8n WhatsApp workflow import. Web UI at
`http://<host>:8080`. See `tier2_workstation/README.md`.

### Tier 3 — Regional Reference Lab (~$30K–80K)

```bash
cd tier3_regional
cp .env.example .env && $EDITOR .env     # set SITE_ID, FL coordinator URL, API keys
sudo bash install_tier3.sh               # CUDA 12.4 + models (~60 GB) + FL enrol
```

The installer bootstraps NVIDIA driver 570+, Docker + nvidia-container-toolkit,
downloads TRIDENT + UNI-v2 + CONCH-v1.5 + TITAN + DINOBloom-G + CellViT++ +
MedGemma-3-4B + optional Qwen2.5-VL-72B, registers the node with the EEHLSS
FL coordinator, and launches the stack. See `tier3_regional/README.md`.

### Tier 4 — Comprehensive Centre (~$200K+)

```bash
cd tier4_comprehensive
cp .env.example .env && $EDITOR .env
sudo bash install_tier4.sh
# Choose: 1 = single-node Compose, 2 = Kubernetes (rke2 + Helm)
```

For KAMC-class production (Riyadh), select option 2. For EEHLSS Lagos Reference
Lab (running as FL coordinator only, not K8s), option 1 is fine.
See `tier4_comprehensive/README.md`.

---

## 4. The skill (clinical reasoning layer)

`SKILL.md` is the shared clinical reasoning protocol consumed by **every tier**.
It drives:

- **Image QC gates** before any inference
- **Systematic PBF / BMA / trephine / lymph node reading protocols**
- **WHO 2022 + ICC 2022 integrated classification** (dual coding)
- **Tier-aware tool selection** — same skill, different tool budget per tier
- **Urgent flags** (APL · blast crisis · severe malaria · TMA/TTP · severe anaemia)
- **FHIR-native report emission**
- **Escalation logic** — Tier 1/2 → Tier 3 hub → Tier 4 coordinator

The skill is model-agnostic. It works with Anthropic Claude (cloud), Google
Gemini (cloud), MedGemma / Qwen / Phi-3 (local), or any other VLM the operator
plugs in.

---

## 5. Federated learning (how Tier 3 + Tier 4 cooperate)

Training rounds are **weekly**. Only **LoRA adapter deltas** (rank 16, ≤ 50 MB)
move across the wire. **Slides, labels, and PHI never leave the originating site.**
Homomorphic aggregation at the Tier 4 coordinator, DP noise (ε=8, δ=1e-5), then
the aggregated global adapter is published to the OCI registry for all Tier 3
nodes to pull. Strategy: **FedPerLoRA-Health** (per-site personalisation on top
of the federated base).

Network:
```
Tier 4 FL Coordinator  ←────  Tier 3 nodes  ←────  Tier 1/2 spokes (escalate only)
   (KAMC / Lagos RR)          (LUTH, UNTH, ...)      (district clinics, PHC)
```

---

## 6. Regulatory compliance tracks

| Tier | Primary target | Regulatory framework |
|---|---|---|
| T1 | District / PHC, Nigeria | MLSCN listing · NAFDAC Class A–B SaMD · WHO guidance |
| T2 | State teaching hospital | NAFDAC Class B SaMD · MLSCN + CAP-ready |
| T3 | Federal teaching hospital | NAFDAC Class B SaMD · MLSCN + CAP-track · ISO 15189 |
| T4 | Tertiary DP centre / GCC anchor | CBAHI · SCFHS · SFDA Class C SaMD · CAP · ISO 15189 · ISO 13485 |

---

## 7. Support & escalation

- **EEHLSS Clinical Services** — medical-questions@eehlss.org
- **Alafia AI Engineering** — support@alafia.ai
- **Security / incident response** — security@eehlss.org
- **WhatsApp oncall (24/7 for Tier 3+)** — configured per-site

---

## 8. Licence & attribution

Apache License 2.0.

Incorporated open-source components (non-exhaustive):
TRIDENT · UNI/UNIv2 · CONCH/CONCHv1.5 · TITAN — Mahmood Lab (Harvard/BWH);
DINOBloom · RedDino — Marr Lab (Helmholtz Munich);
CellViT · CellViT++ — TIO-IKIM;
HoVer-NeXt — MONAI community;
MedGemma — Google;
Qwen2.5-VL — Alibaba Qwen;
YOLO26 / Ultralytics — Ultralytics;
MONAI · TIAToolbox · LazySlide — respective communities;
Flower · FedPerLoRA-Health — respective authors;
HAPI FHIR — Smile Digital Health / HAPI project;
n8n — n8n GmbH.

© 2026 EEHLSS / Alafia AI. Built for the world's most under-served haematology
labs, and built right for everywhere else.
