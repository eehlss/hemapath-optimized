# Tier 1 — Minimum Viable Smartphone Deployment

**Cost floor: ~$50** · **Target: District & primary health facilities, Nigeria**

This tier turns any Android smartphone (≥32 MP camera) and a ~$15–50 microscope clip adapter
into a functional haematology triage station. It is designed for **pure offline operation**:
zero internet is required during inference.

---

## What you get at Tier 1

- 5-part WBC differential (neutrophils, lymphocytes, monocytes, eosinophils, basophils)
- RBC morphology flags (microcytes, macrocytes, sickle cells, schistocytes, target cells)
- *P. falciparum* ring form detection (thin & thick smears)
- **⚠ APL urgent flag** (hypergranular promyelocytes + faggot cells)
- **⚠ Blast crisis flag** (blasts ≥20%)
- FHIR-lite `DiagnosticReport` generated on-device
- WhatsApp delivery of report to referring clinician or Tier 2 hub

---

## Hardware bill of materials

| Item | Cost (USD) | Source | Notes |
|------|-----------|--------|-------|
| Android smartphone (≥32 MP, Android 10+, 4GB RAM) | $0 (BYOD) | Any | Used device is fine |
| Microscope clip adapter (universal) | $15–50 | Jiji, Konga, AliExpress | Universal eyepiece clamp |
| Power bank (optional) | $10 | Local | For off-grid clinic days |
| **Total floor** | **~$15–50** | | Plus BYOD phone |

Recommended smartphones (based on NPU availability):
- **Tecno Camon 30 / Infinix Note 40** (common in Nigeria) — Mediatek Dimensity NPU OK
- **Samsung Galaxy A25/A35** — Mali NPU OK
- **Pixel 6a or newer** — Edge TPU (best Tier 1 performance)
- **Xiaomi Redmi Note 13 Pro** — Snapdragon NPU excellent

---

## Software stack

```
┌──────────────────────────────────────────────────┐
│  HemaPath Mobile (Android APK)                   │
│  ┌────────────────────────────────────────────┐  │
│  │  Capture module (Camera2 API)              │  │
│  │  QC gate (focus/stain/prep/resolution)     │  │
│  │  Cell detector: YOLO26-n-TFLite (INT8)     │  │
│  │  WBC classifier: DINOBloom-S-TFLite (22M)  │  │
│  │  RBC flagger: RedDino-S-TFLite             │  │
│  │  Parasite: EfficientDet-Lite4-TFLite       │  │
│  │  Report generator: Gemma-3-1B-GGUF (local) │  │
│  │  FHIR-lite emitter                         │  │
│  │  WhatsApp share intent                     │  │
│  └────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────┘
```

All model weights bundled in the APK (~95 MB total). **No external API calls.**

---

## Installation — Option A (end-user, Android APK)

```bash
# 1. Download the APK (from a trusted source: local MoH server or ZIP from Tier 3)
#    File: hemapath-tier1-v2.0.apk   (signed release, ~95 MB)

# 2. On the phone:
#    Settings → Apps → Special access → Install unknown apps → enable for your file manager
#    Tap the APK file → Install

# 3. Launch HemaPath → accept microphone/camera/storage permissions
#    NO network permission required — the app works entirely offline

# 4. Attach the microscope clip adapter to the phone
#    Align camera over eyepiece, lock clamp
#    Set phone in Pro mode: ISO 100, 1/60s, WB=daylight (5500K)
```

For local MoH bulk distribution, the APK is distributed by sideloading over the clinic's
WhatsApp group or local ADB-deploy kiosk.

---

## Installation — Option B (build from source, developer path)

Requirements: Android Studio Hedgehog+, JDK 17, NDK r26, Python 3.11.

```bash
git clone https://github.com/EEHLSS/hemapath-mobile.git
cd hemapath-mobile

# Fetch pre-quantized model weights
bash scripts/fetch_models.sh    # pulls DINOBloom-S-INT8.tflite, YOLO26-n.tflite, etc.

# Build release APK
./gradlew assembleRelease
# Output: app/build/outputs/apk/release/hemapath-tier1-v2.0.apk

# Install on connected device
adb install -r app/build/outputs/apk/release/hemapath-tier1-v2.0.apk
```

---

## Model conversion (for maintainers)

```bash
# Export DINOBloom-S to ONNX → TFLite INT8
python scripts/export_dinobloom_tflite.py \
  --ckpt dinobloom_s.pth \
  --output models/dinobloom_s_int8.tflite \
  --quantize int8 \
  --calib_dataset data/mll18_calib/

# Export YOLO26-nano for cell + parasite detection
yolo export model=yolo26n-hema.pt format=tflite int8=True imgsz=640

# Export Gemma-3-1B to GGUF (Q4_K_M)
python -m llama_cpp.convert_hf_to_gguf google/gemma-3-1b-it \
  --outfile gemma3-1b-q4_k_m.gguf --outtype q4_k_m
```

---

## Field-use workflow

1. **Prep slide.** Standard Giemsa, Leishman, or Romanowsky. Dry completely.
2. **Focus microscope.** Start at 10×, confirm monolayer zone. Move to 100× (oil or dry).
3. **Clip phone over eyepiece.** Lock clamp. Center field in phone viewfinder.
4. **Open HemaPath app → Capture.** App guides through 3–5 fields.
5. **Review QC.** App shows focus/stain/prep/resolution gauge. If any is red, retake.
6. **Tap Interpret.** On-device inference runs. Expected time: 2–8 s per field.
7. **Review report.** Tap Urgent Flags panel if red.
8. **Share via WhatsApp** (or Bluetooth/offline-sync) to referring clinician or Tier 2 hub.

Report arrives as a one-page PDF + a FHIR-lite JSON attachment.

---

## Calibration

The app includes a 20-slide calibration deck (Giemsa reference cards). On first launch,
the user photographs each reference card to calibrate white-balance and scale. This takes
~10 minutes one-time and dramatically improves downstream model accuracy on the operator's
specific microscope + phone combo.

---

## Escalation

Any of these findings triggers automatic escalation (the app prompts the user to send the
case to the Tier 2/3 hub via WhatsApp):

- ⚠ Possible APL (PML::RARA rule-out required urgently)
- ⚠ Blasts ≥20% (blast crisis / acute leukaemia)
- ⚠ *P. falciparum* parasitaemia >5% or severity criteria
- ⚠ Severe anaemia (estimated Hb <5 g/dL from PBF)
- ⚠ TMA/TTP pattern (schistocytes >2/HPF + thrombocytopenia)
- ⚠ HLH pattern (haemophagocytosis)

---

## Privacy & data governance

- **All inference is on-device.** No image leaves the phone unless the user explicitly
  taps Share.
- Patient identifiers are stored in a local SQLite DB, optionally passphrase-encrypted.
- When escalated to Tier 2/3, only de-identified image crops + report JSON are sent.
- The app has no telemetry, no analytics SDK, no third-party libraries that phone home.

This design complies with Nigeria NDPR 2019, Saudi PDPL 2021, and EU GDPR Article 9
(health data).

---

## Limits (honest disclosure)

- Sub-classification of B-cell lymphomas and precise leukaemia subtyping **cannot be done
  from a smartphone photo alone**. The app flags these as "requires Tier 3 escalation".
- WSI-level tasks (panoramic scanning, 20×/40× stitching) are out of scope at Tier 1.
- For BMA interpretation, Tier 1 provides a preliminary impression only. Definitive
  NDC requires Tier 2+.

---

## Support

- **Field support (Nigeria):** EEHLSS Delta State office, Asaba
- **Field support (GCC):** KAMC Riyadh AI Clinical Ops desk
- **GitHub issues:** github.com/EEHLSS/hemapath-mobile/issues
- **WhatsApp hotline:** +234-xxx-xxxx (Nigeria), +966-xxx-xxxx (KSA)

---

*Tier 1 README v2.0 · 24 April 2026 · Apache 2.0*
