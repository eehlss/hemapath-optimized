# Architectural & Infrastructural Comparison

**HemaPath Interpreter** vs **PathologyAI** vs **HemaPath‑Optimized (v2.0)**

*EEHLSS MedLabAI-LIS Engineering Analysis — April 2026*

---

## 1. Executive Summary

| Dimension | HemaPath Interpreter (original) | PathologyAI | HemaPath‑Optimized v2.0 (this skill) |
|-----------|--------------------------------|-------------|--------------------------------------|
| **Core paradigm** | Skill-first, VLM reasoner + optional MCP tools | Full-stack webapp (React/Node/Postgres) | Tiered skill + tool stack; reasoner at every tier |
| **Primary input** | Any image (JPG/PNG/TIFF/PDF/WSI tile) | Uploaded WSI; case-bound | Same as HemaPath + smartphone capture pipeline |
| **LLM backbone** | Claude 4 / Gemini 3 / Qwen2-VL | OpenAI GPT-4o / GPT-4o-mini (API) | MedGemma-3-4B / Qwen2.5-VL-7B (edge) → Claude 4.7 / Gemini 3 (cloud) |
| **Vision encoders** | YOLO26, DINOBloom, HoVer-Net | Built-in + custom registry | DINOBloom + RedDino + UNI/CONCH + CellViT + HoVer-NeXt + TITAN (slide-level) |
| **WSI backbone** | OpenSlide / cuCIM, slide_open/tile_extract tools | OpenSlide via custom pipeline | **TRIDENT** (Mahmood Lab) + LazySlide + TIAToolbox + CLAM |
| **Offline capability** | Designed offline-first | Requires OpenAI API (online) | **True offline** at Tier 1–2; hybrid at Tier 3; cloud at Tier 4 |
| **Minimum hardware** | Phone / Jetson Orin Nano | Docker-capable server (~8 GB RAM) | **Phone + $15 clip adapter** (Tier 1) |
| **Deployment cost floor** | ~$5K–15K (implied) | Cloud costs + server | **~$50 (Tier 1)** → $200K+ (Tier 4) |
| **Clinical integration** | FHIR R4 DiagnosticReport (generate_fhir_report tool) | Custom case/slide management; no FHIR | **FHIR R4 bidirectional** + HL7 v2 fallback + WhatsApp |
| **Classification standard** | WHO 5th Ed. 2022, BSH, ICSH, CAP | General hematology | WHO 5th Ed. 2022 + **ICC 2022 dual-report** + BSH 2024 + CAP e-checklists |
| **Urgent-flag system** | APL, blast crisis, malaria, HLH | Not defined | Same + extended (TTP schistocytes, severe anemia trigger) |
| **Federated learning** | Mentioned in tool list | Not included | **Flower-based FL coordinator** at Tier 3–4 |
| **Scaling model** | Single-skill, stateless | Docker Compose → Kubernetes HPA | **Horizontal tiered mesh**: edge nodes federate into reference labs |

---

## 2. HemaPath Interpreter (v1.0) — Structural Footprint

### Strengths
- **Skill-first architecture**: The `SKILL.md` file is the reasoner. Tools are optional accelerators. This is a fundamentally **LMIC-friendly** design because it survives on low-compute, zero-network conditions.
- **Comprehensive clinical knowledge**: WHO 2022 classification strings, BSH/ICSH grading, complete differentials, urgent-flag logic (APL, blast crisis, HLH, malaria).
- **Multi-specimen coverage**: PBF, BMA, trephine, lymph node — all with systematic protocols.
- **FHIR-native**: `generate_fhir_report` tool emits R4 `DiagnosticReport` resources directly.
- **Stated context budget**: ~3,000 tokens per full report.

### Gaps
- **No explicit tiered deployment guide** — deployment is described prosaically ("Orin Nano / EVO X2") rather than as an installation protocol.
- **Tool stack is aspirational** rather than production-ready. `run_yolo_detector`, `run_dinobloom_classifier`, and `run_hover_net` are listed but not packaged with installation scripts.
- **Smartphone tier is implied but not built** — no Android/iOS app scaffolding, no TFLite model quantisation, no microscope-clip calibration guide.
- **No federated learning coordinator** — mentioned in tool list but no implementation.
- **No slide-level foundation model integration** (TITAN, PRISM, MUSK, THREADS).
- **No WSI-native toolkit choice** — relies on generic OpenSlide without leveraging **TRIDENT** (the 2025 SOTA successor to CLAM).
- **No explicit cost breakdown per tier**.

---

## 3. PathologyAI — Structural Footprint

### Strengths
- **Production-grade web stack**: React 18 + TypeScript + Vite frontend; Node/Express backend; PostgreSQL with Drizzle ORM.
- **Multi-environment packaging**: Docker Compose for small labs, Kubernetes with HPA (3–15 app replicas, 1–6 GPU workers) for enterprise.
- **Full case-management layer**: Annotations, VQA chat, model registry, batch processing jobs.
- **Secure secrets handling**: Separate secrets manifests for Postgres and OpenAI/AWS keys.
- **Nginx + MinIO optional services**: Reverse proxy + S3-compatible object storage out of the box.

### Gaps
- **Cloud-dependent LLM layer**: OpenAI GPT-4o / GPT-4o-mini means **no offline operation**. This is a deal-breaker for any Nigerian district hospital or rural Eastern-Province clinic with unreliable internet.
- **No hematology-specific foundation models**: DINOBloom, RedDino, and CellViT are not referenced. Built-in models appear generic.
- **No FHIR layer**: Case management is custom; no apparent HL7/FHIR bridge to existing LIS (MedLabAI, Epic, Synaptiq, Cerner).
- **No WHO 2022 classification scaffolding**: General AI analysis, not hemato-oncology-specific decision support.
- **No urgent-flag system**: PathologyAI does not appear to surface APL-suspicious morphology or blast-crisis thresholds as actionable alerts.
- **Minimum footprint too high**: Even the "local" Docker Compose stack expects a server with persistent Postgres, Redis, and GPU worker — unusable on a Jetson Nano or a smartphone.
- **Single-region deployment assumption**: No federated learning, no telepathology hub pattern.

---

## 4. HemaPath‑Optimized v2.0 — What We Take From Each

### From HemaPath Interpreter (keep)
- Skill-first reasoner architecture
- WHO 2022 / BSH / ICSH / CAP clinical knowledge
- Urgent-flag logic (APL, blast crisis, HLH, malaria)
- Multi-specimen protocols (PBF / BMA / trephine / LN)
- FHIR-native report generation
- Offline-first design philosophy

### From PathologyAI (adapt)
- Containerised deployment (Docker Compose → Kubernetes)
- Model-registry pattern (plug-and-play VLM backbone)
- Case-management + annotation layer (optional at Tier 3+)
- Redis session cache + Postgres persistence (Tier 2+)
- Horizontal Pod Autoscalers (Tier 3–4)

### From recent state-of-the-art (add)
| Component | Source | Purpose |
|-----------|--------|---------|
| **TRIDENT** | mahmoodlab/TRIDENT (Apr 2025) | Modern WSI processing; supports UNIv2, CONCH, TITAN, GigaPath, Virchow2, H-optimus-0, Hibou |
| **LazySlide** | Nat Methods 2026 | Zero-shot classification + SAM2 segmentation + scverse interop |
| **DINOBloom** (S/B/L/G) | marrlab/DinoBloom | First hematology-native foundation model (380k WBC images, 4 sizes) |
| **RedDino** | RBC-specific DINOv2 | RBC morphology classification (sickle, schistocytes, targets, etc.) |
| **UNI / UNIv2** | mahmoodlab/UNI | 100M-image ViT-Large; best general patch encoder (trephine/LN) |
| **CONCH / CONCHv1.5** | mahmoodlab/CONCH | Vision-language model for pathology (1.17M image-text pairs) |
| **TITAN** | mahmoodlab/TITAN | Multimodal slide foundation model — zero-shot rare-entity retrieval |
| **CellViT / CellViT++** | TIO-IKIM/CellViT | SOTA nuclei instance segmentation (SAM-encoder + HoVer decoder) |
| **HoVer-NeXt** | Baumann et al. | 5× faster than CellViT, 17× faster than HoVer-Net |
| **PathoSAM** | Archit et al. 2025 | Interactive nuclei segmentation; SAM-based foundation model |
| **MedGemma-3-4B** | Google | Open-weight medical VLM — **4B params, runs on Jetson Orin Nano** |
| **Qwen2.5-VL-7B** | Alibaba | Open-weight VLM for Tier 2 workstation (INT8 quantised) |
| **MedFoundationHub** | arXiv 2508.20345 | Physician-friendly UI for swapping VLMs; Docker-orchestrated |
| **GenoMed4All FL** | medRxiv 2025 | Open-source federated learning for rare hematological diseases |
| **FedPerLoRA-Health** | Sci Rep 2025 | LoRA-based communication-efficient FL for leukemia diagnosis |
| **YOLO26 (Ultralytics)** | docs.ultralytics.com | Latest detector; NCNN/TFLite/ExecuTorch export for smartphones |
| **Google Coral TPU** | MDPI 2025 | $60 USB TPU — 92% accuracy for malaria on EfficientDet-Lite |
| **Ollama + llama.cpp** | llama.cpp | On-device VLM runtime; 9 tok/s Nemotron-Nano-9B on Jetson |
| **n8n** | n8n.io | Open-source workflow automation — WhatsApp urgent alerts |

---

## 5. Tiered Structural Footprint (Target Architecture)

```
┌─────────────────────────────────────────────────────────────────────────────┐
│  TIER 4 — Comprehensive Centre (KAMC Riyadh)                                │
│  $200K+     Full WSI scanners · NGS · FL coordinator · Telepath anchor      │
│             Claude 4.7 / Gemini 3 cloud · Full model zoo · Bidir EHR/FHIR   │
└─────────────────────────────────▲───────────────────────────────────────────┘
                                  │  federates
┌─────────────────────────────────┴───────────────────────────────────────────┐
│  TIER 3 — Regional Reference Lab (LUTH, UNTH, Cape Town)                    │
│  $30K–80K   RTX PRO 4000 / 5060 Ti · Optional WSI scanner                   │
│             DINOBloom-B/G · TRIDENT · CLAM · TITAN · Cloud VLM fallback     │
│             Telepathology hub · FL node                                     │
└─────────────────────────────────▲───────────────────────────────────────────┘
                                  │  consults
┌─────────────────────────────────┴───────────────────────────────────────────┐
│  TIER 2 — Secondary Hospital (State teaching, secondary hospitals)          │
│  $5K–15K    Jetson Orin Nano Super OR 8-16 GB workstation                   │
│             DINOBloom-B INT8 · YOLO26 + HoVer-NeXt · MedGemma-3-4B local    │
│             FHIR R4 DiagnosticReport · n8n WhatsApp alerts                  │
└─────────────────────────────────▲───────────────────────────────────────────┘
                                  │  escalates
┌─────────────────────────────────┴───────────────────────────────────────────┐
│  TIER 1 — Minimum Viable (District & primary health facilities, Nigeria)    │
│  ~$50       Smartphone (≥32 MP) + $15–50 clip adapter                       │
│             DINOBloom-S on NPU · TFLite · Offline · Giemsa-compatible       │
│             5-part diff + RBC flags + P. falciparum + APL flag              │
│             FHIR-lite → WhatsApp report                                     │
└─────────────────────────────────────────────────────────────────────────────┘
```

### Data & model flow (offline-first)

1. **Tier 1** captures and infers locally. Reports delivered via WhatsApp or stored-and-forward to Tier 2/3 when connectivity returns.
2. **Tier 2** runs full DINOBloom + YOLO26 + HoVer-NeXt pipeline offline; a local VLM (MedGemma-3-4B / Qwen2.5-VL-7B) generates the narrative report. A lightweight FHIR client syncs `DiagnosticReport` resources to the MedLabAI-LIS at Tier 3 when online.
3. **Tier 3** runs the full TRIDENT stack with slide-level foundation models (TITAN), acts as a telepathology hub for Tier 1/2 cases escalated for senior review, and participates in federated-learning rounds (Flower / FedPerLoRA).
4. **Tier 4** coordinates FL rounds, holds the aggregated global model, and provides frontier-model VLM fallback (Claude 4.7 / Gemini 3) for the hardest cases.

---

## 6. Why This Architecture Wins for LMIC Hemato-Oncology

- **No device left behind**: a Tier 1 phone-only deployment covers what 80% of Nigerian PHCs need (malaria, iron-deficiency triage, APL red-flag). No hospital is excluded because they lack a scanner.
- **Graceful degradation**: Tier 2 sites can run fully offline for weeks; they sync FHIR reports when connectivity returns. This matches real clinical conditions in sub-Saharan Africa and rural GCC.
- **Respects the pathologist workforce crisis**: Sub-Saharan Africa has <1 pathologist per 100,000 people. Tier 3 telepathology hubs multiply a single specialist's reach 100×.
- **Protects data sovereignty**: FL keeps patient data on-site; only model gradients move. Aligns with Nigeria's NDPR, Saudi PDPL, and EU GDPR.
- **Standards-compliant out of the box**: WHO 2022, ICC 2022, BSH, ICSH, CAP for clinical; FHIR R4, HL7 v2.5, DICOM WSI for interop.
- **Cost curve matches funding reality**: Nigeria's per-facility IT budgets for PHCs rarely exceed $100. Secondary hospitals are $10K-scale. Federal teaching hospitals and the KAMC anchor each can absorb $50K–$200K+.

---

*EEHLSS / Alafia AI · Ibusa (Delta State, Nigeria) · Al-Hufūf (Al-Ahsa, Saudi Arabia)*
*Document version: 2.0 | Date: 24 April 2026*
