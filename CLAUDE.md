# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Architecture Overview
HemaPath Interpreter v2.0 is a tiered, offline-first, federated hematopathology AI platform. It separates clinical reasoning logic from deployment-specific infrastructure.

### Core Components
- **Clinical Reasoning Layer (`SKILL.md`)**: The model-agnostic "brain" of the system. Every tier consumes this protocol for image QC, reading protocols (PBF/BMA/Trephine/Lymph Node), WHO 2022/ICC 2022 classification, and urgent flagging.
- **Tiered Deployment Fabric**:
    - **Tier 1 (Smartphone)**: Android-based, offline, limited to APL, malaria, and 5-part WBC.
    - **Tier 2 (Workstation)**: Jetson/x86, Docker-based local VLM, expanded BMA capabilities.
    - **Tier 3 (Regional)**: High-end GPU (RTX PRO), full foundation models (TRIDENT, UNI-v2), Federated Learning (FL) participant.
    - **Tier 4 (Comprehensive)**: K8s/Helm orchestration, H100/L40S, FL coordinator, NGS integration.
- **Data & Standards**:
    - **FHIR R4**: Uses custom profiles (`fhir/`) for emitting `DiagnosticReport` resources.
    - **Config**: Shared taxonomies and urgent flag thresholds are stored in `configs/`.
- **Cross-Cutting Scripts**:
    - `scripts/deid_gate.py`: HIPAA-18 stripper for cloud VLM calls.
    - `scripts/convert_models.py`: Model format conversion (PyTorch $\rightarrow$ TFLite/OpenVINO/GGUF).

## Common Development Tasks

### Deployment & Installation
Installation is tier-specific. Navigate to the respective tier directory and run the install script:
- **Tier 1**: `cd tier1_smartphone && sudo bash install_tier1.sh` (requires `adb` and Android device)
- **Tier 2**: `cd tier2_workstation && sudo bash install_tier2.sh`
- **Tier 3**: `cd tier3_regional && sudo bash install_tier3.sh`
- **Tier 4**: `cd tier4_comprehensive && sudo bash install_tier4.sh` (supports Docker Compose or K8s/Helm)

### Configuration
- Environment variables are managed via `.env` files in each tier directory (based on `.env.example`).
- Clinical thresholds and taxonomies are managed in the `configs/` directory.

### Data Integration
- To modify FHIR output, refer to `fhir/StructureDefinition-hemapath-DiagnosticReport.json`.
- To update the clinical protocol, modify `SKILL.md`.

## Federated Learning (FL)
- **Mechanism**: FedPerLoRA-Health (per-site personalization).
- **Data Privacy**: Only LoRA adapter deltas ($\le 50$ MB) are transmitted; PHI and slides never leave the site.
- **Cadence**: Weekly training rounds coordinated by Tier 4.
