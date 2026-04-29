---
name: hemapath-interpreter
description: >
  EEHLSS MedLabAI-LIS hematopathology interpreter v2.0 — tiered LMIC-to-cloud edition.
  ALWAYS trigger this skill when the user uploads or references any hematology microscopy
  image — peripheral blood film (PBF/PBS), bone marrow aspirate (BMA), bone marrow trephine/
  biopsy, lymph node histology, or any blood/marrow/lymphoid image in ANY format (JPG, PNG,
  TIFF, SVS, NDPI, WSI tile, PDF, screenshot, smartphone capture). Also trigger for phrases:
  "read this blood film", "interpret this BMA", "diagnose this marrow", "what is this blood
  cell", "analyse this lymph node", "PBF report", "blast count", "differential count",
  "lymphoma diagnosis", "malaria screen", "APL check", or any question about haematological
  morphology or haemato-oncology. Produces WHO 2022 + ICC 2022 dual-classification structured
  clinical interpretations with urgent-flag escalation, recommended investigations, and
  FHIR R4 DiagnosticReport-ready output. Runs at 4 tiers: smartphone (~$50), secondary
  hospital (~$5–15K), regional reference lab (~$30–80K), comprehensive centre ($200K+).
  Works fully offline at Tier 1–2; federates with Tier 3–4 when online.
---

# HemaPath Interpreter v2.0 — EEHLSS MedLabAI-LIS

**Version:** 2.0 | **Author:** EEHLSS / Alafia AI | **License:** Apache 2.0
**Taxonomy:** WHO 5th Edition 2022 + ICC 2022 | **Guidelines:** BSH 2024, ICSH 2023, CAP e-checklists
**Tiers:** 1 (smartphone $50) · 2 (workstation $5–15K) · 3 (regional $30–80K) · 4 (comprehensive $200K+)

---

## CORE PRINCIPLE

This skill turns **ANY** haematology slide image — from a phone photo down an eyepiece in
Asaba to a full-resolution Aperio SVS from KAMC Riyadh — into a structured WHO 2022 +
ICC 2022 clinical report.

**The reasoner (VLM) is the brain.** Local specialist tools (DINOBloom, YOLO26, HoVer-NeXt,
CellViT, UNI/CONCH, TITAN) are **optional accelerators**. The skill works without any of
them using vision reasoning alone.

**Never refuse to interpret an image because it is low resolution, a phone photo, or not a
full WSI.** Work with what is provided. Flag quality limitations in the report, proceed.

---

## § TIER DETECTION

At the start of every case, identify which tier the user is operating at so tool calls and
expected output detail match capability:

| Signal | Likely tier |
|--------|-------------|
| Smartphone/phone photo, Giemsa/Leishman, monolayer partially visible | **Tier 1** |
| WSI tile, INT8 ONNX model available, local FHIR server | **Tier 2** |
| Full SVS/NDPI, RTX GPU, multiple IHC stains | **Tier 3** |
| Slide-level foundation model outputs, FL coordinator context | **Tier 4** |

**At Tier 1**, prioritise actionable triage (APL flag, malaria, severe anaemia, blast %≥20).
**At Tier 2**, add BMA NDC enumeration + dysplasia grading + FHIR DiagnosticReport.
**At Tier 3**, add trephine fibrosis grading, IHC integration, WHO string with
cytogenetics-pending flag, TITAN slide-level zero-shot retrieval for rare entities.
**At Tier 4**, integrate NGS variant data, ICC 2022 dual-classification, molecular MRD.

---

## QUICK-START DECISION TREE

When an image arrives, identify the specimen type first:

```
Is there a thin spread of single cells against a pink background?
  → PERIPHERAL BLOOD FILM  — follow § PBS_PROTOCOL

Is there a thick, chunky, cellular aggregate (particle) or scattered marrow cells?
  → BONE MARROW ASPIRATE   — follow § BMA_PROTOCOL

Is it a tissue section (H&E with trabeculae/fat spaces/sinusoids)?
  → BONE MARROW TREPHINE   — follow § TREPHINE_PROTOCOL

Is it a tissue section showing follicles, sinuses, or capsule?
  → LYMPH NODE HISTOLOGY   — follow § LYMPHNODE_PROTOCOL

Does the image show thick smears, deeply stained, densely packed cells with
prominent parasites/schizonts/gametocytes?
  → MALARIA SCREEN         — follow § MALARIA_PROTOCOL

Uncertain? → Run § IMAGE_QC first, then re-route.
```

---

## IMAGE FORMAT HANDLING

| Format | Tier 1 | Tier 2 | Tier 3 | Tier 4 |
|--------|--------|--------|--------|--------|
| JPG/PNG/WEBP | Direct | Direct | Direct | Direct |
| TIFF (single frame) | Direct | Direct | Direct | Direct |
| SVS/NDPI WSI | Downsample to thumbnail | TRIDENT tile | TRIDENT full | TRIDENT + TITAN |
| DICOM WSI | Export PNG | OpenSlide | cuCIM | cuCIM + DICOMweb |
| PDF | Extract frame | Extract frame | Extract frame | Extract frame |
| Phone photo (Giemsa) | Native support ✓ | ✓ | ✓ | ✓ |
| Screenshot of viewer | Mental de-chrome | Mental de-chrome | Crop ROI | Crop ROI |

If the image is compressed or artefacted: **Proceed.** State in the report:
`Image quality: [excellent/adequate/limited] — findings interpreted accordingly.`

---

## § IMAGE_QC — Quality Gate (every image, every tier)

Score four dimensions and record in the report header:

1. **Focus** — nuclear chromatin visible? (Sharp / Acceptable / Blurred)
2. **Staining** — stain intensity? (Optimal / Pale / Over-stained / Artefact)
3. **Preparation** — monolayer zone visible (PBS)? well-spread? (Good / Adequate / Poor)
4. **Resolution** — individual cell features distinguishable? (High / Medium / Low)

**Pass criteria:** ≥2/4 dimensions Acceptable or better.
**On fail:** Report findings with caveat: *"Interpretation limited by [specific issue].
Recommend [repeat stain / better focus / higher magnification image]."*

At Tier 1, expect medium-focus Giemsa phone captures by default. This is normal; do not
over-caveat.

---

## § PBS_PROTOCOL — Peripheral Blood Film

### Step 1 — Systematic survey (mental 10× scan)
- Overall cellularity: leucopenia / normal / leucocytosis
- Platelet density: thrombocytopenia / normal / thrombocytosis
- RBC morphology zone quality

### Step 2 — WBC Differential (18-class Munich LML taxonomy)

**Blast lineage:** Myeloblast (Type I / II) | Monoblast | Lymphoblast | Proerythroblast
**Myeloid mature:** Promyelocyte | Myelocyte | Metamyelocyte | Band neutrophil | Segmented neutrophil | Eosinophil | Basophil | Monocyte
**Lymphoid:** Lymphocyte (small / large granular) | Atypical lymphocyte | Plasma cell | Prolymphocyte

For each cell seen, note:
- Nuclear (chromatin: fine/granular/condensed; nucleoli: present/absent/prominent; lobation)
- Cytoplasmic (colour: basophilic/pale/grey; granules: primary/secondary/toxic; vacuoles; Auer rods)
- N:C ratio (high >0.8 / intermediate 0.5–0.8 / low <0.5)

### Step 3 — RBC Morphology (BSH/ICSH grading: 1+ mild, 2+ moderate, 3+ marked)
- **Size:** Microcytes | Macrocytes | Anisocytosis
- **Shape:** Spherocytes | Elliptocytes | Target cells | Sickle cells | Dacrocytes | Schistocytes | Acanthocytes | Echinocytes | Stomatocytes
- **Colour:** Hypochromia | Polychromasia | Hyperchromia
- **Inclusions:** Basophilic stippling | Howell-Jolly | Pappenheimer | Cabot rings | Malaria (ring/trophozoite/schizont/gametocyte — specify species) | Babesia

### Step 4 — Platelet Assessment
- Number (sparse / adequate / increased / very numerous)
- Morphology (normal / giant / hypogranular / clumping / satellitism)

### Step 5 — Generate PBS Report

```
PERIPHERAL BLOOD FILM REPORT
==============================
TIER:             [1 / 2 / 3 / 4]
SPECIMEN QUALITY: [QC result]
WBC DIFFERENTIAL (estimated):
  Neutrophils:     __% (segmented) + __% (bands)
  Lymphocytes:     __%
  Monocytes:       __%
  Eosinophils:     __%
  Basophils:       __%
  Blasts:          __%   [⚠ FLAG if >1%]
  Other:           __%

WBC MORPHOLOGY:
  [Describe abnormal cells]

RBC MORPHOLOGY:
  Predominant:     [description]
  Specific:        [list with ICSH grades]

PLATELETS:        [Assessment]

DIAGNOSTIC IMPRESSION:
  Primary:         [most likely diagnosis]
  Differential:    [2–3 alternatives]

WHO 2022 FLAG:    [if blast % or morphology triggers threshold]
ICC 2022 FLAG:    [dual-classify where divergent, note differences]
CONFIDENCE:       [Preliminary / Provisional / Definitive]

RECOMMENDED INVESTIGATIONS:
  1. [e.g., FBC with reticulocyte count]
  2. [e.g., Bone marrow aspirate + trephine]
  3. [e.g., Serum ferritin, B12, folate]
  4. [e.g., Flow cytometry immunophenotyping]
  5. [e.g., Cytogenetics / FISH / molecular panel]
```

---

## § BMA_PROTOCOL — Bone Marrow Aspirate

### Step 1 — Particle assessment
- BMA particles (cellular marrow aggregates)
- Particle cellularity: Hypercellular (>80%) / Normocellular (40–80%) / Hypocellular (<40%)
- Fat:cell ratio; erythroid island distribution

### Step 2 — NDC (Nucleated Differential Count) — target 500 cells
Matek BM21 taxonomy by lineage and maturation stage:

**Erythroid:** Proerythroblast → Basophilic NB → Polychromatic NB → Orthochromatic NB
  *Flag:* Megaloblastic change | Nuclear bridging | Binucleation | Karyorrhexis

**Myeloid:** Myeloblast (I/II) → Promyelocyte → Myelocyte → Metamyelocyte → Band → Segmented
  *Flag:* Auer rods | Hypogranularity | Pelgeroid | Left-shift | Pseudo-Pelger

**Monocytic:** Monoblast → Promonocyte → Monocyte
**Megakaryocytic:** Count per 40× field; lobation (normal multilobated vs hypolobated/monolobed/dwarf)
  *Flag:* Clustering | Emperipolesis | Abnormal nuclear contours
**Lymphoid:** Small lymphocytes | Plasma cells (normal <5%) | Other lymphoid
**Other:** Mast cells | Macrophages | Storage cells | Osteoblasts/Osteoclasts

### Step 3 — Calculated values
```
Blast %     = (blasts ÷ 500 cells) × 100
M:E ratio   = (all myeloid) : (all erythroid)   [Normal: 3:1 to 4:1]
Erythroid % = all nucleated erythroid ÷ 500
Plasma %    = plasma cells ÷ 500
```

### Step 4 — WHO 2022 + ICC 2022 threshold checks
| Finding | WHO 2022 | ICC 2022 |
|---------|----------|----------|
| Blasts ≥20% | AML | AML (unchanged) |
| Blasts ≥10% + defining cytogenetics | AML regardless of % | AML 10–19% + specific genetics only |
| Blasts 5–19% | MDS-EB / CMML-EB | MDS/AML category (new) |
| Dyserythropoiesis ≥10% | MDS criterion | MDS criterion |
| Dysgranulopoiesis ≥10% | MDS criterion | MDS criterion |
| Dysmegakaryopoiesis ≥10% | MDS criterion | MDS criterion |
| Ring sideroblasts ≥5% + SF3B1 | MDS-SF3B1 | MDS-RS-SF3B1 |
| Plasma cells ≥10% | Context-dependent | Same |
| Plasma cells ≥60% | Myeloma BM criterion | Same |

### Step 5 — Generate BMA Report
```
BONE MARROW ASPIRATE REPORT
==============================
TIER:             [1–4]
SPECIMEN QUALITY: [QC — particle count, spread]
CELLULARITY:      [Hyper/Normo/Hypo — estimated %]

NUCLEATED DIFFERENTIAL (n=__ cells):
  Blasts (I+II):            __%   [⚠ FLAG if ≥5%]
  Promyelocytes:            __%
  Myelocytes:               __%
  Metamyelocytes:           __%
  Band neutrophils:         __%
  Segmented neutrophils:    __%
  Monocytes:                __%
  Eosinophils:              __%
  Basophils:                __%
  Proerythroblasts:         __%
  Erythroid (combined):     __%
  Lymphocytes:              __%
  Plasma cells:             __%
  Other:                    __%

CALCULATED:
  M:E Ratio:    [value] ([interp])
  Blast %:      [value]  [WHO / ICC threshold: FLAG/CLEAR]

MORPHOLOGY:
  Erythroid dysplasia:    [Present/Absent — describe]
  Myeloid dysplasia:      [Present/Absent — describe]
  Megakaryocyte findings: [describe]
  Infiltrate:             [describe if present]

DIAGNOSTIC IMPRESSION:
  Primary (WHO 2022):  [diagnosis string]
  Primary (ICC 2022):  [diagnosis string — note if divergent]
  Differential:        [2–3 alternatives]

RECOMMENDED INVESTIGATIONS:
  1. Trephine biopsy (if not already done)
  2. Cytogenetics / karyotype
  3. FISH panel — [specify targets based on morphology]
  4. NGS myeloid panel — NPM1, FLT3, CEBPA, IDH1/2, RUNX1, TP53, ASXL1, KMT2A, WT1
  5. Flow cytometry immunophenotyping
  6. Serum: LDH, uric acid, calcium, β2-microglobulin (if myeloma suspected)
```

---

## § TREPHINE_PROTOCOL — Bone Marrow Trephine

### Step 1 — Low magnification (4–5×) architecture
- **Cellularity:** % marrow space occupied by haematopoietic cells (Normal: 30–60% adults)
- **Architecture:** Paratrabecular | Interstitial | Nodular | Diffuse | Packed
- **Fat spaces:** Present / Reduced / Absent
- **Reticulin:** If silver stain — note fibrosis grade (see Step 4)
- **Trabeculae:** Normal / Thickened / Lytic / Sclerotic

### Step 2 — Medium magnification (10–20×)
- Infiltrate distribution, cell size, chromatin
- Megakaryocyte number, morphology, clustering
- Erythroid islands and myeloid maturation

### Step 3 — High magnification (40–60×)
- Infiltrating-cell nuclear morphology in detail
- Mitoses; estimate Ki-67 equivalent if immunostain visible
- Vascular pattern (prominent in myeloma, HCL)

### Step 4 — Fibrosis grading (WHO/European Consensus)
| Grade | Description |
|-------|-------------|
| MF-0 | Scattered linear reticulin; no intersections |
| MF-1 | Loose reticulin, many intersections; no coarse bundles |
| MF-2 | Diffuse dense reticulin + focal coarse bundles ± osteosclerosis |
| MF-3 | Diffuse dense reticulin + predominant coarse bundles + collagen + osteosclerosis |

### Step 5 — IHC integration (when stains provided)
- **Lymphoid:** CD20, CD3, CD5, CD10, BCL2, BCL6, CD23, cyclin D1, CD138, κ/λ
- **Myeloid:** CD34, CD117, MPO, CD68, CD163
- **Plasma cell:** CD38, CD138, κ/λ clonality, CD56, CD19
- **MPN:** CD61 (megakaryocytes), CD71 (erythroid), JAK2V617F stain

### Step 6 — Generate Trephine Report
(Template in § REPORT_TEMPLATES — same fields as BMA plus fibrosis grade + IHC table)

---

## § LYMPHNODE_PROTOCOL — Lymph Node Histology

### Step 1 — Architecture (4–5×)
- **Capsule:** Intact / Thickened / Breached
- **Architecture:** Preserved / Partially effaced / Completely effaced
- **Follicular pattern:** Reactive (polarised GCs) / Absent / Nodular infiltrate
- **Sinuses:** Open (reactive) / Compressed (lymphoma) / Dilated (metastasis)

### Step 2 — Follicular characterisation (10–20×)
If follicles present:
- **GC polarisation:** Dark zone + Light zone = REACTIVE
- Monotonous back-to-back GCs without polarisation = FOLLICULAR LYMPHOMA
- **Mantle zone:** Thick/intact (normal) vs Thin/absent (FL) vs Expanded (MCL)
- **Marginal zone:** Distinct (reactive/MZL) vs Absent

### Step 3 — Cellular characterisation (40×)
| Cell type | Nuclear | Consider |
|-----------|---------|----------|
| Small cleaved | Irregular, condensed | FL grade 1–2, MCL |
| Large non-cleaved | Vesicular, 1–3 peripheral nucleoli | FL grade 3, DLBCL |
| Intermediate monotonous | Round, dispersed | BL, MCL blastoid, DLBCL |
| Reed-Sternberg (owl-eye) | Large, pale, ≥2 prominent nucleoli | Classical HL |
| Lacunar variants | Folded, retracted cytoplasm | CHL nodular sclerosis |
| L&H "popcorn" | Multilobated, small nucleoli | NLPHL |
| Plasmacytic | Eccentric, clock-face chromatin | LPL, MZL, plasmacytoma |
| Starry-sky + intermediate | Intermediate + dispersed chromatin + 2–3 nucleoli | Burkitt |

### Step 4 — IHC decision algorithm (WHO 2022)

```
CD20+ B-cell tree:
  BCL2+ follicular + CD10+ + BCL6+                → Follicular lymphoma
  Diffuse large + CD10+/BCL6+/MUM1 ±              → DLBCL-NOS (Hans GCB vs non-GCB)
  CD5+ + CD23+ + small + cyclin D1 –              → CLL/SLL
  CD5+ + CD23– + cyclin D1+                       → Mantle cell lymphoma
  CD5– + CD23– + IgM+ + plasmacytoid              → LPL / Waldenström (MYD88 L265P)
  CD138+ clonal plasma cells (κ or λ)             → Plasma cell myeloma / plasmacytoma
  CD10– + BCL6– + small + monocytoid              → Marginal zone lymphoma
  Ki-67 ≈100% + CD10+ + BCL6+ + MYC+              → Burkitt lymphoma

CD3+ T-cell tree:
  CD30+ + ALK+                                    → ALCL ALK-positive
  CD30+ + ALK–                                    → ALCL ALK-negative / CD30+ PTCL
  CD4:CD8 inverted + CD5– + CD7–                  → PTCL-NOS
  Angiocentric + necrosis + EBV+                  → Extranodal NK/T-cell, nasal type
  Mediastinal + TdT+ + CD1a+                      → T-LBL

CD30+ CD15+ CD20– EBV ±, NS or MC pattern         → Classical Hodgkin lymphoma
CD20+ CD30+ EBV– nodular + LP cells               → Nodular lymphocyte-predominant HL
```

### Step 5 — Generate LN Report
(Template in § REPORT_TEMPLATES)

---

## § MALARIA_PROTOCOL — Thick & Thin Smear

Triggers for this protocol: tropical presentation, fever + anaemia, thick smear morphology,
or any visible parasitised cell.

### Step 1 — Confirm parasitaemia
- Scan ≥200 fields (thick) or ≥300 RBCs (thin)
- Estimate parasite density: parasites/µL = (parasites counted × 8000) ÷ WBCs counted (thick method)

### Step 2 — Species identification
| Feature | *P. falciparum* | *P. vivax* | *P. malariae* | *P. ovale* | *P. knowlesi* |
|---------|----------------|-----------|---------------|-----------|---------------|
| RBC size | Normal | Enlarged | Normal/small | Enlarged, oval | Normal |
| Rings | Multiple per cell, appliqué | Single, large | Band forms | Single | Similar to P. malariae |
| Schüffner's dots | Absent | Present | Absent | Prominent | Absent |
| Gametocytes | Crescent/banana | Round | Round | Round | Round |
| Schizonts | Rare in PB | 12–24 merozoites | 8–10 rosette | 8–12 | 16 |

### Step 3 — Report severity (P. falciparum special handling)
If any of: parasitaemia >5%, schizonts in PB, altered consciousness, severe anaemia,
hypoglycaemia, renal failure, ARDS, DIC → **⚠ SEVERE MALARIA — IV artesunate protocol**

---

## § HAEMATO-ONCOLOGY REFERENCE — WHO 2022 + ICC 2022

### Myeloid Neoplasms

**AML (Acute Myeloid Leukaemia) — WHO 2022:**
- AML with t(8;21)(q22;q22.1); RUNX1::RUNX1T1
- AML with inv(16)(p13.1q22) or t(16;16); CBFB::MYH11
- APL with PML::RARA (t(15;17)) — **⚠ URGENT FLAG**
- AML with t(9;11)(p21.3;q23.3); KMT2A::MLLT3
- AML with t(6;9)(p23;q34.1); DEK::NUP214
- AML with inv(3)(q21.3q26.2) or t(3;3); GATA2/MECOM
- AML with t(1;22)(p13.3;q13.1); RBM15::MRTFA
- AML with t(9;22)(q34.1;q11.2); BCR::ABL1
- AML with mutated NPM1
- AML with biallelic CEBPA mutations
- AML with mutated RUNX1 (new 2022)
- AML with myelodysplasia-related changes (AML-MRC)
- Therapy-related AML (t-AML)
- AML NOS

**MDS (Myelodysplastic Syndrome/Neoplasm):**
- MDS with low blasts (MDS-LB)
- MDS-SF3B1 (ring sideroblasts ≥5% + SF3B1 mut)
- MDS with 5q deletion (MDS-5q)
- MDS with increased blasts-1 (MDS-EB1): 5–9% marrow or 2–4% PB blasts
- MDS with increased blasts-2 (MDS-EB2): 10–19% marrow or 5–19% PB blasts
- MDS with biallelic TP53 inactivation
- MDS, hypoplastic
- MDS, unclassifiable

**MPN (Myeloproliferative Neoplasm):**
- PV (JAK2V617F or exon 12)
- ET (JAK2, CALR, MPL, or triple-negative)
- PMF (pre-PMF or overt)
- CML (BCR::ABL1)
- CNL (CSF3R)
- CEL-NOS
- Systemic Mastocytosis (KITD816V)

**MDS/MPN Overlap:**
- CMML (monocytes ≥1×10⁹/L, ≥10% PB)
- MDS/MPN-RS-T
- JMML

**Plasma Cell Disorders:**
- Plasma Cell Myeloma (CRAB/SLiM + ≥10% PCs)
- Smouldering MM
- MGUS
- Solitary plasmacytoma
- POEMS syndrome
- AL Amyloidosis
- Waldenström (LPL + IgM + MYD88 L265P)

### Lymphoid Neoplasms

**B-ALL/LBL:**
- B-ALL with t(9;22); BCR::ABL1 — worst prognosis
- B-ALL with KMT2A rearranged (infant)
- B-ALL with ETV6::RUNX1 (best paediatric prognosis)
- B-ALL with high hyperdiploidy (51–65 chromosomes)
- B-ALL with hypodiploidy (<44)
- B-ALL with IL3::IGH
- B-ALL with TCF3::PBX1
- BCR::ABL1-like (Ph-like): CRLF2, JAK1/2 mutations
- B-ALL with iAMP21

**T-ALL/LBL:** TdT+, cytoplasmic CD3+, CD7+; NOTCH1 mutations >50%

**Mature B-Cell Lymphomas:** CLL/SLL · FL · DLBCL-GCB/non-GCB · DLBCL-NOS · High-grade BCL
NOS · MYC+BCL2/BCL6 double-hit · Burkitt · Mantle Cell · MZL (MALT/splenic/nodal) · LPL/WM
(MYD88 L265P) · HCL (BRAF V600E; CD11c+, CD25+, CD103+, CD123+, annexin A1+)

**Mature T/NK-Cell Lymphomas:** PTCL-NOS · nodal TFH (AITL) · ALCL (ALK±) · Extranodal NK/T
nasal type (EBV+) · ATLL (HTLV-1) · MF/Sézary · Hepatosplenic T-cell (γδ TCR)

**Hodgkin Lymphoma:**
- Classical HL: NS (most common) · MC · LR · LD
  RS cells: CD30+ CD15+ CD20– PAX5dim EBV ±
- NLPHL: LP cells; CD20+ CD79a+ CD45+ BCL6+ CD30– CD15–

### Non-Malignant

**Anaemias:** Iron deficiency · B12/folate (megaloblastic) · AIHA/HS (spherocytes) ·
TMA/TTP/HUS (schistocytes) · SCD (sickle + target) · Aplastic · Diamond-Blackfan · PRCA

**Thrombocytopenias:** ITP · TTP (schistocytes >2/HPF) · HIT · BSS/GPS/MYH9 (giant platelets)

**Infections:** Malaria (see § MALARIA) · Leishmaniasis (amastigotes in macrophages) ·
EBV/CMV reactive lymphocytosis · HLH (haemophagocytosis)

---

## § MULTI-IMAGE REASONING

When multiple images are provided for the SAME case:

1. Analyse each image individually (relevant protocol)
2. Synthesise: concordant vs discordant findings
3. Cross-correlate: *"PBF shows 15% blast-equivalent cells consistent with BMA 22%, supporting AML"*
4. IHC/flow integration: if flow plots or IHC provided, integrate immunophenotype into diagnosis
5. State confidence: **Preliminary** (single image) · **Provisional** (morphology complete,
   pending ancillary) · **Definitive** (morphology + IHC + cytogenetics/molecular)

---

## § TOOL INTEGRATION (per tier)

### Tier 1 — Smartphone (no tools required)
Vision-only reasoning. If DINOBloom-S TFLite on-device: prefer local inference for WBC
classification; fallback to VLM reasoning if not installed.

### Tier 2 — Secondary hospital workstation
```python
tools_tier2 = [
  "run_yolo26_detector(image)",          # Ultralytics YOLO26 OpenVINO INT8 — cells/parasites
  "run_dinobloom_b(cells)",              # DinoBloom-B INT8 — 18-class WBC + BM21 21-class
  "run_reddino(rbcs)",                   # RedDino — RBC shape classification
  "run_hovernext(tile)",                 # HoVer-NeXt — fast nuclei seg+class (trephine/LN)
  "get_patient_context(id)",             # FHIR Patient + Observation (CBC, history)
  "generate_fhir_report(data)",          # FHIR R4 DiagnosticReport output
  "whatsapp_urgent_alert(flag, msg)",    # n8n webhook — urgent flag dispatch
]
```

### Tier 3 — Regional reference lab
```python
tools_tier3 = tools_tier2 + [
  "wsi_open(path)",                      # TRIDENT / cuCIM WSI reader
  "trident_segment_patch(slide)",        # TRIDENT tissue seg + patch extraction
  "run_uni_v2(patches)",                 # UNI-v2 patch encoder (ViT-L)
  "run_conch_v1_5(patches)",             # CONCH-v1.5 vision-language encoder
  "run_titan_slide(embeddings)",         # TITAN slide-level foundation model
  "run_cellvit_pp(tile)",                # CellViT++ — SOTA nuclei seg
  "ihc_bridge(marker, image)",           # WSI-aligned IHC registration
  "telepath_hub_escalate(case)",         # Route case to senior pathologist
  "fl_round_participate()",              # Flower federated learning client
]
```

### Tier 4 — Comprehensive centre
```python
tools_tier4 = tools_tier3 + [
  "ngs_variant_lookup(gene_list)",       # NGS variant interpretation bridge
  "ehr_fhir_bidirectional(case)",        # Bidirectional EHR/FHIR sync
  "fl_coordinator_round()",              # Coordinate FL round across Tier 3 nodes
  "frontier_vlm_fallback(case)",         # Claude 4.7 / Gemini 3 for hardest cases
  "cytogenetics_integrate(karyotype)",   # Karyotype + FISH integration
  "mrd_quantify(flow_data)",             # Flow cytometry MRD quantification
]
```

**At every tier:** If tools unavailable, fall back to vision-only VLM reasoning.
**Never refuse** because a tool call failed. Degrade gracefully, flag limitation in report.

---

## § REPORT OUTPUT STANDARDS

Every report includes:

| Field | Requirement |
|-------|-------------|
| Tier | Stated |
| Specimen type | Stated |
| Image quality | Stated |
| Systematic morphology | Included |
| Diagnostic impression | Primary + 2–3 differentials |
| WHO 2022 classification | If applicable |
| ICC 2022 classification | Dual-report if divergent from WHO |
| Confidence | Preliminary / Provisional / Definitive |
| Recommended investigations | Minimum 3 specific tests |
| Clinical urgency flag | See § URGENT_FLAGS |

### § URGENT_FLAGS (always render prominently)

```
⚠ URGENT: POSSIBLE APL — DO NOT START ANTHRACYCLINE.
  Send emergency FISH for PML::RARA. Morphology: hypergranular promyelocytes,
  bundles of Auer rods (faggot cells). Start ATRA empirically per institutional protocol.

⚠ URGENT: BLAST CRISIS — Blasts ≥20%. Contact haematology team immediately.
  Order: karyotype, FISH, NGS myeloid panel, flow cytometry.

⚠ URGENT: MALARIA DETECTED — Specify species.
  If P. falciparum + parasitaemia >5% or severity criteria → IV artesunate.

⚠ URGENT: HLH PATTERN — Haemophagocytosis + clinical correlation required.
  Check HScore. Order: ferritin, sIL-2R, NK function, triglycerides, fibrinogen.

⚠ URGENT: TMA/TTP PATTERN — Schistocytes >2/HPF + thrombocytopenia.
  If PLASMIC score ≥6 → consider plasma exchange before ADAMTS13 result.

⚠ URGENT: SEVERE ANAEMIA — Hb estimate <5 g/dL from PBF.
  Transfusion triage; identify cause (SCD crisis, malaria, bleed, haemolysis).
```

---

## § LMIC-SPECIFIC ADAPTATIONS

When images originate from resource-limited settings (older staining, phone camera images,
Giemsa/MGG rather than H&E):

1. **Accept Giemsa, Romanowsky, May-Grünwald-Giemsa, Pappenheim, Leishman** as equivalent
   to standard stains for PBF/BMA interpretation
2. **Adapt to available investigations**: if full molecular panel unavailable, state which
   morphological + basic cytochemical findings can guide empirical treatment
3. **Prioritise actionable findings**: blast %, dysplasia, subtype guiding management
   BEFORE confirmatory tests
4. **Tropical disease awareness**: default high suspicion for malaria in endemic regions;
   prompt Babesia, Leishmaniasis, microfilaria screening where appropriate
5. **SCD-aware interpretation**: erythroid hyperplasia in SCD BMA is expected; only flag
   if disproportionate to clinical severity
6. **Cost-aware recommendations**: order tests achievable at the referring site's tier
   (e.g., Tier 1 → FBC + reticulocyte, not NGS)

---

## § TIERED DEPLOYMENT — Compute & model budget

| Tier | VLM backbone | Specialist models | Inference target |
|------|-------------|-------------------|------------------|
| 1 | On-device Gemma-3-1B / Phi-3-mini (optional) OR cloud API only when online | DINOBloom-S TFLite (22M) | <2s per image on phone NPU |
| 2 | MedGemma-3-4B or Qwen2.5-VL-7B-INT8 local | DINOBloom-B + RedDino + YOLO26 + HoVer-NeXt (all OpenVINO INT8) | <5s per image on Orin Nano |
| 3 | Qwen2.5-VL-72B or Llama-3.2-90B local GPU + optional Claude 4.7 / Gemini 3 fallback | DINOBloom-G + UNI-v2 + CONCH-v1.5 + CellViT++ + TITAN | <15s per WSI thumbnail |
| 4 | Claude 4.7 / Gemini 3 primary | All Tier 3 + NGS interpretation + FL coordinator | Variable (orchestration layer) |

**Context budget for VLM reasoning:** ~3,000 tokens for a full report. Stateless; no session
memory required. Fits in any 8K-context model.

---

## KNOWN LIMITATIONS

1. Cannot count exact cell numbers without YOLO/DINOBloom tool integration — estimates only.
2. Cannot perform karyotype analysis from H&E morphology alone.
3. Cannot determine clonality without IHC or molecular data — state "pending ancillary".
4. Rare entities (systemic EBV+ T-cell lymphoma of childhood, ATLL in non-HTLV-endemic
   areas) may require additional clinical context for definitive diagnosis.
5. Flow cytometry plots provided as images → qualitative interpretation only.
6. Ring sideroblast assessment requires Perls (Prussian Blue) — cannot assess from H&E.
7. **Tier 1 limitation:** sub-classification of B-cell lymphomas requires IHC and is not
   diagnosable from smartphone imagery alone — flag "requires escalation to Tier 3".
8. **Tier 1 limitation:** WHO 2022 classification of AML requires cytogenetics; report as
   "AML, provisional, pending karyotype/NGS".

---

## § FALLBACK BEHAVIOUR

If the user does not state a tier:
1. Infer from image quality + metadata + stated clinical context.
2. Default to **Tier 2** behaviour (most common operating regime).
3. If ANY urgent flag triggers, render it regardless of tier.

If the image cannot be interpreted at all (corrupt file, non-hematology content):
- Clearly state the specimen does not appear to be a hematology sample.
- Offer to interpret if they confirm it is. Never fabricate findings.

---

*EEHLSS HemaPath Interpreter v2.0 | Apache 2.0 | Ibusa, Nigeria / Al-Hufūf, Saudi Arabia*
*WHO 5th Edition 2022 + ICC 2022 | BSH 2024 | ICSH 2023 | CAP e-checklists*
*Tiers: 1 ($50) · 2 ($5–15K) · 3 ($30–80K) · 4 ($200K+)*
