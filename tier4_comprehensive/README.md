# HemaPath Interpreter v2.0 — Tier 4
## Comprehensive Digital Pathology Centre (~$200K+)

**Anchor deployment:** King Abdulaziz Medical City (KAMC), Riyadh · King Faisal Specialist Hospital (KFSH-Dammam) · EEHLSS Regional Reference (Lagos).

Tier 4 is the **apex node** of the HemaPath federated network. It combines every capability below, serves as the **federated-learning coordinator** for Tier 3 regional anchors, and anchors the GCC + West Africa telepathology mesh.

---

## 1. What Tier 4 adds over Tier 3

| Capability | Tier 3 | Tier 4 |
|---|---|---|
| FL role | Client (participant) | **Coordinator + aggregator** |
| WSI scanners | 0–1 (optional) | **2–6** (high-throughput) |
| Slide throughput | 20–80/day | **500–2 000/day** |
| NGS + AI variant interp | — | **Full Illumina/ONT + AI** |
| EHR/FHIR | One-way | **Bidirectional, real-time** |
| Telepath mesh | Spoke | **Hub** |
| Disaster recovery | Local RAID | **Multi-site replication** |
| Kubernetes | Compose | **K8s + HPA (3–15 app / 1–6 GPU)** |
| 24/7 support | Working hours | **Full on-call + SLO** |
| Accreditation | ISO 15189 aspirant | **CBAHI / CAP / ISO 15189 live** |

---

## 2. Hardware reference configuration

### 2.1 Compute cluster (on-prem or private cloud)

| Role | Nodes | Spec | Approx. cost |
|---|---|---|---|
| Control plane | 3 | 2× Xeon Gold 6438Y, 256 GB RAM, 2× 2 TB NVMe | $45 000 |
| App workers | 3–6 | 2× Xeon Silver 4510, 128 GB RAM, 2 TB NVMe | $48 000 |
| GPU inference | 2–4 | 2× H100 80GB SXM or 4× L40S 48GB per node | $120 000–$280 000 |
| Storage | — | 200 TB Ceph / pure-NVMe hot tier + 1 PB HDD archive | $55 000 |
| Network | — | 25 GbE leaf-spine, redundant | $18 000 |
| UPS + cooling | — | 30 kVA modular UPS, in-row cooling | $40 000 |

### 2.2 Scanning + wet-lab

| Item | Approx. cost |
|---|---|
| Leica Aperio GT 450 DX (or Hamamatsu NanoZoomer S360) | $180 000–$250 000 |
| Motic EasyScan Pro-6 (back-up, high-throughput) | $40 000 |
| Menarini Diagnostics automated slide stainer | $35 000 |
| Illumina NextSeq 2000 + AmpliSeq myeloid panel | $335 000 + reagent |
| Oxford Nanopore PromethION 2 Solo (optional) | $130 000 |

### 2.3 Cost envelope

Entry: **~$200 000** (single H100 node, one GT 450, no NGS).
Full reference build (KAMC-class): **~$1.5 M** capex, ~$350 K/yr opex.

---

## 3. Software stack

### 3.1 Orchestration
- **Kubernetes 1.31** (rke2 / vanilla / openshift)
- **Helm 3** charts published at `oci://ghcr.io/eehlss/charts/hemapath`
- **Argo CD** GitOps deployment
- **Prometheus + Grafana + Loki** observability stack
- **HashiCorp Vault** for secrets

### 3.2 Inference stack (identical to Tier 3 but scaled)
- TRIDENT patch + slide encoders (UNI-v2, CONCH-v1.5, TITAN, DINOBloom-G, RedDino-B)
- CellViT++ SAM-H nuclei decoder · HoVer-NeXt fast mode
- YOLO26-s hematology detectors
- CLAM / ABMIL / TransMIL multiple-instance-learning heads
- **Local VLM:** Qwen2.5-VL-72B AWQ on H100/L40S (production) · MedGemma-3-4B fallback
- **Cloud VLM:** Claude Opus 4.7 · Gemini 3 Ultra (de-ID gated, for rare-morphology second opinion)

### 3.3 NGS + AI variant interpretation
- **nf-core/sarek** pipeline for WGS/WES
- **nf-core/fastquorum + haemoncology panel** myeloid/lymphoid targeted NGS
- **EEHLSS variant-ai** module: GPT-4-Medprompt-style reasoning over ClinVar + COSMIC + CIViC + OncoKB
- ACMG/AMP + VICC 2022 classification
- Automatic integration of morphology + IHC + cytogenetics + molecular → **WHO 2022 integrated diagnosis**

### 3.4 Federated-learning coordinator (FL-0)
- **Flower 1.8** server
- Aggregation strategies: **FedAvg** · **FedProx** · **FedPerLoRA-Health** (default)
- Round cadence: weekly (168 h) with differential privacy (ε=8, δ=1e-5)
- **Secure aggregation** via homomorphic encryption (Paillier via `pyfhel`)
- Coordinates Tier 3 nodes: LUTH · UNTH · Kenyatta · Cape Town · KFSH-Dammam · Lagos RR
- Publishes aggregated checkpoints to `oci://ghcr.io/eehlss/fl-checkpoints`

### 3.5 EHR / FHIR integration
- **HAPI FHIR 7** server (R4 + R5-ready) as canonical EHR-facing interface
- Bidirectional HL7 v2.x + FHIR R4 with hospital HIS (Epic, Cerner/Oracle Health, Wellsoft, Hayyan)
- **IHE PaLM** (Pathology & Laboratory Medicine) + **IHE SET** (Specimen Event Tracking) profiles
- DICOM-SR for morphology + DICOM WSI (Supplement 145) for slides
- Bidirectional order/result flow with LIS (**MedLabAI-LIS** from EEHLSS)

### 3.6 Telepath network hub
- Acts as central hub for 20–100 Tier 1–3 spoke sites
- OpenSeadragon-based real-time collaborative viewer (Deep Zoom over NVMe)
- Case queue with SLA-driven routing
- Integrated messaging (Matrix homeserver) + video (Jitsi)

---

## 4. Federated-learning coordinator — how it works

```
                     ┌─────────────────────────────┐
                     │  Tier 4 FL Coordinator      │
                     │  (KAMC Riyadh / Lagos RR)   │
                     │                             │
                     │  - Aggregation strategy     │
                     │  - Secure aggregation (HE)  │
                     │  - Differential privacy     │
                     │  - Model registry           │
                     └──────┬──────────┬──────────┘
                            │          │
              TLS + mTLS + FedPerLoRA adapters (≤50 MB/round)
                            │          │
     ┌──────────────────────┼──────────┼──────────────────────┐
     │                      │          │                      │
 ┌───▼───┐              ┌───▼───┐  ┌───▼───┐              ┌───▼───┐
 │ LUTH  │              │ UNTH  │  │Cape   │    ...       │KFSH-  │
 │ T3    │              │ T3    │  │Town T3│              │Dammam │
 └───────┘              └───────┘  └───────┘              └───────┘
    │                      │          │                      │
 Tier 1/2               Tier 1/2    Tier 1/2              Tier 1/2
 spokes                 spokes      spokes                spokes
```

**Training rounds:** weekly. Only LoRA adapter weights (rank 16) travel on the wire — raw slides, patient data, labels **never leave the site**. The coordinator performs homomorphic addition of adapter deltas, applies DP noise, and publishes the new global adapter.

---

## 5. Deployment workflow (Kubernetes)

```bash
# 1. Provision K8s cluster (rke2 example, 3 control + 6 workers + 4 GPU)
curl -sfL https://get.rke2.io | sh -
systemctl enable --now rke2-server

# 2. Install cluster prerequisites
kubectl apply -f https://github.com/NVIDIA/k8s-device-plugin/releases/latest/download/nvidia-device-plugin.yml
helm install cert-manager jetstack/cert-manager --create-namespace -n cert-manager --set installCRDs=true
helm install ingress-nginx ingress-nginx/ingress-nginx -n ingress-nginx --create-namespace

# 3. Deploy HemaPath Tier 4 via Helm
helm repo add eehlss oci://ghcr.io/eehlss/charts
helm install hemapath eehlss/hemapath-tier4 \
  --namespace hemapath --create-namespace \
  -f values-kamc.yaml

# 4. Bootstrap the FL coordinator
kubectl apply -f manifests/fl-coordinator.yaml
kubectl apply -f manifests/fl-coordinator-secret.yaml

# 5. Enroll Tier 3 clients (one-shot per site)
kubectl exec -n hemapath deploy/fl-coordinator -- \
  python -m hemapath.fl.admin enroll \
    --site-id luth-lagos --country NG --contact oncologist@luth.gov.ng
```

See `install_tier4.sh` for an end-to-end script and `k8s/` for all manifests.

---

## 6. Regulatory & accreditation alignment

| Framework | Region | Tier 4 status |
|---|---|---|
| **CBAHI hospital standards** | Saudi Arabia | Anchored |
| **SCFHS laboratory standards** | Saudi Arabia | Anchored |
| **SFDA medical device classification** | Saudi Arabia | Class C SaMD track |
| **CAP laboratory accreditation** | International | Compliant-ready |
| **ISO 15189:2022** | International | Compliant-ready |
| **ISO 13485** | International | QMS target for Alafia AI |
| **MLSCN (Nigeria)** | Nigeria | Compliant for LUTH/UNTH |
| **NAFDAC Premarket** | Nigeria | Class B SaMD registration track |
| **WHO Global Digital Health Strategy 2020-2025** | Global | Aligned |
| **IMDRF SaMD N41** | Global | Risk categorisation applied |

---

## 7. Roles & operations (KAMC-class staffing)

- **Laboratory director (MD/PhD hematopathologist)** — final sign-out authority
- **2–4 consultant hematopathologists** — primary reporting
- **4–8 medical laboratory scientists (BMAS-trained)** — slide prep, first-pass QC
- **2 digital-pathology technologists** — scanner operations, image QC
- **1 clinical informatics officer** — FHIR/HL7, LIS/EHR integration
- **1–2 AI/ML site liaisons** — model QA, FL round monitoring, drift alerts
- **Bioinformatician** — NGS pipeline + variant interpretation
- **Shared infrastructure team** — SRE, security, compliance

---

## 8. SLOs

| Metric | Target |
|---|---|
| Slide-to-draft-report TAT (routine) | ≤ 4 h |
| Slide-to-draft-report TAT (urgent — APL, blast crisis) | ≤ 20 min |
| Platform availability | 99.9 % (≤ 8.8 h/yr downtime) |
| AI decision latency (PBF, end-to-end) | p95 ≤ 15 s |
| AI decision latency (trephine WSI, end-to-end) | p95 ≤ 180 s |
| Cross-site telepath response | ≤ 2 h (working hours) |
| FL round completion | ≤ 6 h from kickoff |

---

## 9. Files in this tier

- `install_tier4.sh` — end-to-end K8s installer (uses rke2 + Helm)
- `docker-compose.yml` — Compose fallback for single-node reference builds
- `.env.example` — environment template
- `k8s/` — Kubernetes manifests (namespace, HPA, ingress, FL coordinator, PVCs)
- `helm/values-kamc.yaml` — reference Helm values for KAMC-class deployment
- `helm/values-lagosRR.yaml` — reference Helm values for EEHLSS Lagos Reference

---

© EEHLSS / Alafia AI · Apache 2.0 · HemaPath Interpreter v2.0 Tier 4
