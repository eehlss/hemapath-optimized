#!/usr/bin/env bash
# =============================================================================
# HemaPath Tier 2 — One-shot installer
# Target: Jetson Orin Nano Super OR x86 workstation (Ubuntu 24.04 LTS)
# =============================================================================

set -euo pipefail

echo "============================================================"
echo "  HemaPath Tier 2 Installer — v2.0"
echo "  EEHLSS MedLabAI-LIS"
echo "============================================================"
echo

# --- 0. Detect platform ------------------------------------------------------
ARCH=$(uname -m)
OS=$(. /etc/os-release && echo "${NAME}")
IS_JETSON=0
if [ -f /etc/nv_tegra_release ]; then
  IS_JETSON=1
fi

echo "[INFO] Platform: ${OS} (${ARCH})"
if [ ${IS_JETSON} -eq 1 ]; then
  echo "[INFO] Detected NVIDIA Jetson hardware"
  JETSON_MODEL=$(cat /proc/device-tree/model 2>/dev/null | tr -d '\0' || echo "Unknown Jetson")
  echo "[INFO] Jetson model: ${JETSON_MODEL}"
fi
echo

# --- 1. System prerequisites -------------------------------------------------
echo "[1/7] Installing system prerequisites..."
sudo apt update
sudo apt install -y \
  ca-certificates curl gnupg lsb-release git unzip \
  python3.12 python3.12-venv python3-pip \
  build-essential cmake

# Docker
if ! command -v docker &> /dev/null; then
  echo "[1/7] Installing Docker..."
  curl -fsSL https://get.docker.com | sudo bash
  sudo usermod -aG docker "${USER}"
  echo "[INFO] Docker installed. You may need to log out and back in."
fi

# Docker Compose v2 is bundled; verify
if ! docker compose version &> /dev/null; then
  sudo apt install -y docker-compose-plugin
fi

# --- 2. NVIDIA container toolkit on Jetson ----------------------------------
if [ ${IS_JETSON} -eq 1 ]; then
  echo "[2/7] Installing NVIDIA container toolkit for Jetson..."
  if ! dpkg -l | grep -q nvidia-container-toolkit; then
    sudo apt install -y nvidia-container-toolkit
    sudo nvidia-ctk runtime configure --runtime=docker
    sudo systemctl restart docker
  fi
else
  echo "[2/7] Skipping NVIDIA toolkit (not Jetson)"
fi

# --- 3. Super Mode for Jetson Orin Nano --------------------------------------
if [ ${IS_JETSON} -eq 1 ]; then
  echo "[3/7] Enabling Super Mode (67 TOPS) on Jetson..."
  sudo nvpmodel -m 2 || echo "[WARN] nvpmodel Super Mode not available on this Jetson"
  sudo jetson_clocks || echo "[WARN] jetson_clocks not available"
fi

# --- 4. Clone HemaPath Tier 2 repo -------------------------------------------
INSTALL_DIR="${INSTALL_DIR:-$HOME/hemapath-tier2}"
if [ -d "${INSTALL_DIR}" ]; then
  echo "[4/7] Updating existing install at ${INSTALL_DIR}"
  cd "${INSTALL_DIR}"
  git pull
else
  echo "[4/7] Cloning to ${INSTALL_DIR}"
  git clone https://github.com/EEHLSS/hemapath-tier2.git "${INSTALL_DIR}"
  cd "${INSTALL_DIR}"
fi

# --- 5. Fetch model weights --------------------------------------------------
echo "[5/7] Fetching model weights (~3.5 GB, ~10-30 min on LMIC bandwidth)..."
bash scripts/fetch_models_tier2.sh

# --- 6. Environment configuration --------------------------------------------
echo "[6/7] Configuring environment..."
if [ ! -f .env ]; then
  cp .env.example .env

  # Auto-set DOCKER_RUNTIME based on platform
  if [ ${IS_JETSON} -eq 1 ]; then
    sed -i 's/^DOCKER_RUNTIME=.*/DOCKER_RUNTIME=nvidia/' .env
    sed -i 's/^LLAMA_CPP_DEVICE=.*/LLAMA_CPP_DEVICE=cuda/' .env
  fi

  echo
  echo "[IMPORTANT] A default .env file has been created."
  echo "            You MUST edit it to set:"
  echo "              - SITE_NAME"
  echo "              - POSTGRES_PASSWORD"
  echo "              - FHIR_SERVER_URL  (your LIS endpoint)"
  echo "              - ONCALL_WHATSAPP_NUMBERS"
  echo
  read -rp "Open .env now in nano? [Y/n] " edit
  edit=${edit:-Y}
  if [[ ${edit} =~ ^[Yy]$ ]]; then
    nano .env
  fi
else
  echo "[INFO] .env already exists — leaving unchanged"
fi

# --- 7. Launch stack ---------------------------------------------------------
echo "[7/7] Launching Docker Compose stack..."
docker compose pull
docker compose up -d

# Wait for health endpoint
echo -n "[INFO] Waiting for backend health check"
for i in {1..60}; do
  if curl -sf http://localhost:8080/health > /dev/null 2>&1; then
    echo " ✓"
    break
  fi
  echo -n "."
  sleep 2
done
echo

# Initialise database
echo "[INFO] Initialising database..."
docker compose exec -T backend python manage.py migrate || true
docker compose exec -T backend python manage.py create_admin || true

# Import n8n workflow
echo "[INFO] Importing n8n urgent-alert workflow..."
docker compose exec -T n8n n8n import:workflow --input=/workflows/urgent_alert_workflow.json || echo "[WARN] n8n workflow import deferred — do this manually via UI"

echo
echo "============================================================"
echo "  ✓ Tier 2 installation complete."
echo "============================================================"
echo
echo "Access points:"
echo "  Web UI:        http://$(hostname -I | awk '{print $1}'):8081"
echo "  Backend API:   http://$(hostname -I | awk '{print $1}'):8080"
echo "  n8n:           http://$(hostname -I | awk '{print $1}'):5678"
echo "                 (login with N8N_USER / N8N_PASSWORD from .env)"
echo
echo "Next steps:"
echo "  1. Open the web UI and complete the first-case walkthrough"
echo "  2. Configure n8n WhatsApp credentials (n8n → Credentials → WhatsApp)"
echo "  3. Run a test PBS interpretation to verify end-to-end pipeline"
echo "  4. Register this workstation with your Tier 3 hub (if applicable)"
echo
echo "Support: github.com/EEHLSS/hemapath-tier2/issues"
