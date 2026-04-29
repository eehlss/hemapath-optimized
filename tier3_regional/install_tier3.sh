#!/usr/bin/env bash
# ============================================================
# HemaPath Interpreter v2.0 — Tier 3 Regional Reference Lab
# Master Installer
# ============================================================
# Target: GPU workstation with Ubuntu 24.04 LTS
# Prerequisites:
#   - NVIDIA GPU (RTX 3060 12GB minimum; RTX PRO 4000 or RTX
#     5060 Ti 16GB recommended; RTX 4090 or A6000 for 72B VLM)
#   - 64 GB RAM minimum, 128 GB recommended
#   - 2 TB NVMe (models + cache) + 20 TB HDD RAID-1 (slides)
#   - 10 GbE network to LIS/PACS
#   - 3 kVA online UPS
#
# What this script does:
#   1. Pre-flight checks (GPU, RAM, disk, OS)
#   2. Install NVIDIA driver 570+ and CUDA 12.4 toolkit
#   3. Install Docker CE + nvidia-container-toolkit
#   4. Clone HemaPath Tier 3 repo
#   5. Download foundation models (~60 GB)
#   6. Initialise Postgres schema + MinIO buckets
#   7. Register with EEHLSS federated-learning coordinator
#   8. Launch stack and run health checks
# ============================================================
set -euo pipefail

RED='\033[0;31m'; GRN='\033[0;32m'; YEL='\033[1;33m'; BLU='\033[0;34m'; NC='\033[0m'
log()    { echo -e "${GRN}[hemapath-t3]${NC} $*"; }
warn()   { echo -e "${YEL}[hemapath-t3]${NC} $*"; }
err()    { echo -e "${RED}[hemapath-t3]${NC} $*" >&2; }
section(){ echo -e "\n${BLU}━━━ $* ━━━${NC}"; }

REPO_URL="${HEMAPATH_REPO:-https://github.com/eehlss/hemapath-tier3.git}"
INSTALL_DIR="${HEMAPATH_INSTALL_DIR:-/opt/hemapath-tier3}"
REQUIRE_SUDO() { [[ $EUID -eq 0 ]] || { err "run as root or with sudo"; exit 1; } }

# ============================================================
# 1. Pre-flight
# ============================================================
section "1. Pre-flight checks"
REQUIRE_SUDO

. /etc/os-release
if [[ "$ID" != "ubuntu" ]] || [[ "${VERSION_ID%.*}" -lt 22 ]]; then
  err "Ubuntu 22.04 or 24.04 required. Found: $PRETTY_NAME"; exit 1
fi
log "OS: $PRETTY_NAME ✓"

if ! lspci | grep -qi nvidia; then
  err "No NVIDIA GPU detected."; exit 1
fi
GPU_MODEL=$(lspci | grep -i 'vga\|3d' | grep -i nvidia | head -1 | sed 's/.*: //')
log "GPU: $GPU_MODEL ✓"

RAM_GB=$(free -g | awk '/^Mem:/{print $2}')
(( RAM_GB >= 60 )) || { err "Need ≥64 GB RAM, found ${RAM_GB} GB"; exit 1; }
log "RAM: ${RAM_GB} GB ✓"

FREE_GB=$(df -BG --output=avail /opt | tail -1 | tr -dc '0-9')
(( FREE_GB >= 200 )) || { err "Need ≥200 GB free at /opt, found ${FREE_GB} GB"; exit 1; }
log "Disk: ${FREE_GB} GB free at /opt ✓"

# ============================================================
# 2. NVIDIA driver + CUDA 12.4
# ============================================================
section "2. NVIDIA driver + CUDA 12.4"
if ! command -v nvidia-smi >/dev/null; then
  log "Installing NVIDIA driver 570 (open kernel modules)..."
  apt-get update -qq
  apt-get install -y ubuntu-drivers-common
  ubuntu-drivers install --gpgpu
  warn "Reboot required after driver install. Re-run this script after reboot."
  read -rp "Reboot now? [y/N] " ans
  [[ "$ans" == "y" || "$ans" == "Y" ]] && systemctl reboot
  exit 0
else
  DRIVER_VER=$(nvidia-smi --query-gpu=driver_version --format=csv,noheader | head -1)
  log "NVIDIA driver: $DRIVER_VER ✓"
fi

if ! dpkg -l | grep -q cuda-toolkit-12-4; then
  log "Installing CUDA 12.4 toolkit..."
  wget -qO /tmp/cuda-keyring.deb \
    https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/cuda-keyring_1.1-1_all.deb
  dpkg -i /tmp/cuda-keyring.deb
  apt-get update -qq
  apt-get install -y cuda-toolkit-12-4
  echo 'export PATH=/usr/local/cuda-12.4/bin:$PATH' > /etc/profile.d/cuda.sh
  echo 'export LD_LIBRARY_PATH=/usr/local/cuda-12.4/lib64:${LD_LIBRARY_PATH:-}' >> /etc/profile.d/cuda.sh
fi
log "CUDA 12.4 ✓"

# ============================================================
# 3. Docker + nvidia-container-toolkit
# ============================================================
section "3. Docker CE + NVIDIA container runtime"
if ! command -v docker >/dev/null; then
  log "Installing Docker CE..."
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
    https://download.docker.com/linux/ubuntu $VERSION_CODENAME stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update -qq
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
log "Docker: $(docker --version) ✓"

if ! dpkg -l | grep -q nvidia-container-toolkit; then
  log "Installing nvidia-container-toolkit..."
  curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
    | gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
  curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
    | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
    > /etc/apt/sources.list.d/nvidia-container-toolkit.list
  apt-get update -qq
  apt-get install -y nvidia-container-toolkit
  nvidia-ctk runtime configure --runtime=docker
  systemctl restart docker
fi
docker run --rm --gpus all nvidia/cuda:12.4.0-base-ubuntu22.04 nvidia-smi >/dev/null \
  && log "NVIDIA container runtime ✓" \
  || { err "nvidia-container-toolkit health check failed"; exit 1; }

# ============================================================
# 4. Clone repo
# ============================================================
section "4. Clone Tier 3 repository"
if [[ ! -d "$INSTALL_DIR" ]]; then
  git clone --depth 1 "$REPO_URL" "$INSTALL_DIR"
else
  log "Repo already present, pulling latest..."
  git -C "$INSTALL_DIR" pull --ff-only
fi
cd "$INSTALL_DIR"

# ============================================================
# 5. Environment
# ============================================================
section "5. Environment configuration"
if [[ ! -f .env ]]; then
  cp .env.example .env
  warn "Edit $INSTALL_DIR/.env to set SITE_ID, secrets, API keys, LIS URL."
  warn "Required: POSTGRES_PASSWORD, REDIS_PASSWORD, MINIO_ROOT_PASSWORD,"
  warn "          JWT_SECRET, HEMAPATH_DEID_SALT, TIER12_ESCALATION_SHARED_SECRET"
  read -rp "Press Enter after editing .env, or Ctrl-C to abort..."
fi

# ============================================================
# 6. Fetch models
# ============================================================
section "6. Fetch foundation models (~60 GB)"
if [[ ! -d models/patch_encoders ]] || [[ -z "$(ls -A models/patch_encoders 2>/dev/null)" ]]; then
  bash fetch_models_tier3.sh
else
  log "Models already present, skipping fetch."
fi

# ============================================================
# 7. Bootstrap stack
# ============================================================
section "7. Bootstrap database and object store"
docker compose up -d postgres redis minio
sleep 10
docker compose exec -T postgres pg_isready -U hemapath || { err "postgres not ready"; exit 1; }
docker compose run --rm backend python -m hemapath.db.migrate
docker compose run --rm backend python -m hemapath.minio.init
log "DB schema + buckets initialised ✓"

# ============================================================
# 8. Federated-learning enrollment (optional)
# ============================================================
section "8. Federated learning enrollment"
. ./.env
if [[ "${FL_ENABLED:-false}" == "true" ]]; then
  if [[ ! -f certs/${SITE_ID}-node.pem ]]; then
    log "Requesting FL node certificate from coordinator..."
    mkdir -p certs
    docker compose run --rm fl-client \
      python -m hemapath.fl.enroll \
        --coordinator "${FL_COORDINATOR_URL}" \
        --site-id "${SITE_ID}" \
        --out certs/
    log "FL node certificate issued ✓"
  else
    log "FL node certificate present ✓"
  fi
else
  log "FL disabled — skipping enrollment"
fi

# ============================================================
# 9. Launch full stack
# ============================================================
section "9. Launch HemaPath Tier 3 stack"
PROFILES=()
[[ "${FL_ENABLED:-false}" == "true" ]] && PROFILES+=("fl")
[[ "${HEMAPATH_FHIR_LOCAL:-false}" == "true" ]] && PROFILES+=("fhir")
PROFILE_ARGS=""
for p in "${PROFILES[@]:-}"; do PROFILE_ARGS+=" --profile $p"; done

docker compose $PROFILE_ARGS up -d
sleep 15

# ============================================================
# 10. Health checks
# ============================================================
section "10. Health checks"
for svc in backend frontend inference-gpu postgres redis minio; do
  status=$(docker compose ps --format json "$svc" 2>/dev/null | jq -r '.State' || echo "unknown")
  if [[ "$status" == "running" ]]; then
    log "  ✓ $svc"
  else
    warn "  ✗ $svc ($status)"
  fi
done

GPU_AVAIL=$(docker compose exec -T inference-gpu python -c \
  "import torch; print(torch.cuda.is_available())" 2>/dev/null || echo "false")
[[ "$GPU_AVAIL" == "True" ]] && log "CUDA visible inside inference-gpu ✓" \
                            || warn "CUDA not visible inside inference-gpu"

log ""
log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
log "HemaPath Tier 3 installed at: $INSTALL_DIR"
log "Web UI:     http://$(hostname -I | awk '{print $1}'):8080"
log "MinIO:      http://$(hostname -I | awk '{print $1}'):9001"
log "n8n:        http://$(hostname -I | awk '{print $1}'):5678"
log "Logs:       docker compose -f $INSTALL_DIR/docker-compose.yml logs -f"
log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
