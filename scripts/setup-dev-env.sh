#!/usr/bin/env bash
# =============================================================================
# EEHLSS — Local Dev / Edge-Test Environment Setup
# Target: Intel Core Ultra 5 + 2× Intel Arc B580 · Ubuntu 22.04 / 24.04 LTS
# Installs all repos under: /home/eehlss/Documents/eehlss-medlablis-hemapath-optimized-pathologyai
# =============================================================================
#
# Usage:
#   bash setup-dev-env.sh [--help] [--skip-prereqs] [--skip-intel-gpu]
#
# What this script does
#   1. Verify Ubuntu version and apply system prerequisites
#   2. Install Docker Engine + Compose v2
#   3. Install Intel oneAPI / Level Zero drivers for Arc B580 GPU
#   4. Install Intel OpenVINO 2024 runtime (GPU plugin enabled)
#   5. Install Node.js 22 LTS (medlab-lis, pathologyai, hemapath-frontend)
#   6. Install Python 3.12 + uv (microsoft-ai-app)
#   7. Install Ollama (dev lane — synthetic-cases only, NOT for PHI)
#   8. Clone all 6 EEHLSS repositories into DEV_ROOT
#   9. Configure .env files for each application
#  10. Generate management helpers (dev-start / dev-stop / dev-status)
# =============================================================================

set -euo pipefail

# ── Colours ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()    { echo -e "${CYAN}[INFO]${RESET}  $*"; }
ok()      { echo -e "${GREEN}[ OK ]${RESET}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
error()   { echo -e "${RED}[ERR ]${RESET}  $*"; }
section() { echo -e "\n${BOLD}${CYAN}══ $* ══${RESET}"; }

# ── Flags ────────────────────────────────────────────────────────────────────
SKIP_PREREQS=0
SKIP_INTEL_GPU=0
for arg in "$@"; do
  case $arg in
    --skip-prereqs)   SKIP_PREREQS=1 ;;
    --skip-intel-gpu) SKIP_INTEL_GPU=1 ;;
    --help|-h)
      echo "Usage: $0 [--skip-prereqs] [--skip-intel-gpu]"
      echo "  --skip-prereqs    Skip apt package installation (already done)"
      echo "  --skip-intel-gpu  Skip Intel oneAPI/OpenVINO GPU driver install"
      exit 0 ;;
  esac
done

# ── Config ───────────────────────────────────────────────────────────────────
DEV_ROOT="/home/eehlss/Documents/eehlss-medlablis-hemapath-optimized-pathologyai"
GITHUB_ORG="eehlss"
DEV_BRANCH="claude/local-dev-environment-setup-5nvjgf"
OPENVINO_DEVICE="GPU"          # Arc B580 — OpenVINO GPU plugin
ONEAPI_VER="2025.1"            # Intel oneAPI base toolkit version
NODE_MAJOR="22"                # LTS
PYTHON="python3.12"

REPOS=(
  "hemapath-optimized"
  "pathologyai"
  "medlab-lis"
  "coagulation-interpreter-skills"
  "microsoft-ai-app"
  "lab-interpreter-skills"
)

# ── Pre-flight ────────────────────────────────────────────────────────────────
section "Pre-flight checks"

if [ "$EUID" -eq 0 ]; then
  error "Do not run as root. Run as your regular user (sudo will be called when needed)."
  exit 1
fi

. /etc/os-release
if [[ "${ID}" != "ubuntu" ]] || [[ "${VERSION_ID}" != "22.04" && "${VERSION_ID}" != "24.04" ]]; then
  warn "This script targets Ubuntu 22.04 or 24.04. Detected: ${PRETTY_NAME}"
  warn "Proceeding — but some steps may fail."
fi

info "User:     $(whoami)"
info "Host:     $(hostname)"
info "OS:       ${PRETTY_NAME}"
info "DEV_ROOT: ${DEV_ROOT}"
echo

# ── 1. System prerequisites ───────────────────────────────────────────────────
section "Step 1 — System prerequisites"

if [ "${SKIP_PREREQS}" -eq 0 ]; then
  sudo apt update -q
  sudo apt install -y \
    ca-certificates curl gnupg lsb-release wget apt-transport-https \
    git git-lfs build-essential cmake pkg-config \
    python3.12 python3.12-venv python3.12-dev python3-pip \
    jq unzip htop nvtop \
    libgl1 libglib2.0-0 libgomp1 \
    tesseract-ocr poppler-utils libpoppler-dev \
    clinfo intel-gpu-tools
  ok "System packages installed"
else
  info "Skipping system prerequisites (--skip-prereqs)"
fi

# ── 2. Docker Engine ─────────────────────────────────────────────────────────
section "Step 2 — Docker Engine + Compose v2"

if ! command -v docker &>/dev/null; then
  info "Installing Docker..."
  curl -fsSL https://get.docker.com | sudo bash
  sudo usermod -aG docker "${USER}"
  newgrp docker <<EOF
echo "Docker group applied for current session"
EOF
  ok "Docker installed"
else
  ok "Docker already installed: $(docker --version)"
fi

if ! docker compose version &>/dev/null; then
  sudo apt install -y docker-compose-plugin
fi
ok "Docker Compose: $(docker compose version --short)"

# ── 3. Intel Arc B580 — GPU drivers + oneAPI ─────────────────────────────────
section "Step 3 — Intel Arc B580 GPU drivers + oneAPI compute stack"

if [ "${SKIP_INTEL_GPU}" -eq 0 ]; then

  info "Installing Intel GPU compute runtime (OpenCL + Level Zero)..."
  # Intel GPU drivers for Arc Battlemage
  sudo apt install -y gpg-agent
  wget -qO - https://repositories.intel.com/gpu/intel-graphics.key | \
    sudo gpg --dearmor -o /usr/share/keyrings/intel-graphics.gpg
  echo "deb [arch=amd64 signed-by=/usr/share/keyrings/intel-graphics.gpg] \
https://repositories.intel.com/gpu/ubuntu $(lsb_release -cs) unified" | \
    sudo tee /etc/apt/sources.list.d/intel-gpu.list
  sudo apt update -q
  sudo apt install -y \
    intel-opencl-icd \
    intel-level-zero-gpu \
    level-zero \
    intel-media-va-driver-non-free \
    libmfx1 libmfxgen1 libvpl2

  # Add user to render + video groups (needed for GPU device access)
  sudo usermod -aG render "${USER}"
  sudo usermod -aG video  "${USER}"

  ok "Intel GPU compute runtime installed"
  info "Verifying GPU visibility via clinfo..."
  clinfo -l 2>/dev/null | head -20 || warn "clinfo found no platforms yet — reboot may be required"

  # ── oneAPI Base Toolkit (for SYCL/DPC++ — optional but enables Ollama Arc) ─
  info "Adding Intel oneAPI repository..."
  wget -qO - https://apt.repos.intel.com/intel-gpg-keys/GPG-PUB-KEY-INTEL-SW-PRODUCTS.PUB | \
    sudo gpg --dearmor -o /usr/share/keyrings/oneapi-archive-keyring.gpg
  echo "deb [signed-by=/usr/share/keyrings/oneapi-archive-keyring.gpg] \
https://apt.repos.intel.com/oneapi all main" | \
    sudo tee /etc/apt/sources.list.d/oneAPI.list
  sudo apt update -q

  # Only install the components we actually need
  sudo apt install -y \
    intel-oneapi-dpcpp-cpp-2025.1 \
    intel-oneapi-mkl-2025.1 \
    intel-oneapi-tbb-2025.1

  # Source oneAPI into this shell session (and add to .bashrc if not there)
  if ! grep -q "oneapi/setvars.sh" ~/.bashrc 2>/dev/null; then
    echo 'source /opt/intel/oneapi/setvars.sh --force 2>/dev/null' >> ~/.bashrc
    info "Added oneAPI init to ~/.bashrc"
  fi
  source /opt/intel/oneapi/setvars.sh --force 2>/dev/null || true

  ok "Intel oneAPI compute stack installed"

  # ── OpenVINO runtime with GPU plugin ────────────────────────────────────────
  info "Installing OpenVINO 2024 runtime (pip — GPU plugin included)..."
  pip install --upgrade --quiet \
    "openvino>=2024.6" \
    "openvino-dev[pytorch,onnx,tensorflow]>=2024.6" \
    nncf

  info "Testing OpenVINO GPU device..."
  python3 -c "
import openvino as ov
core = ov.Core()
devices = core.available_devices
print('OpenVINO available devices:', devices)
assert 'GPU' in devices, 'GPU device not found — check driver install and group membership'
" 2>&1 || warn "OpenVINO GPU not yet visible — you may need to reboot/re-login for group changes"

  ok "OpenVINO ready"

else
  info "Skipping Intel GPU setup (--skip-intel-gpu)"
fi

# ── 4. Node.js 22 LTS ────────────────────────────────────────────────────────
section "Step 4 — Node.js ${NODE_MAJOR} LTS"

if ! command -v node &>/dev/null || [[ "$(node --version | cut -d. -f1 | tr -d v)" -lt "${NODE_MAJOR}" ]]; then
  curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | sudo -E bash -
  sudo apt install -y nodejs
  ok "Node.js installed: $(node --version)"
else
  ok "Node.js already OK: $(node --version)"
fi

# ── 5. Python + uv ───────────────────────────────────────────────────────────
section "Step 5 — Python 3.12 + uv"

if ! command -v uv &>/dev/null; then
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="${HOME}/.local/bin:${PATH}"
  if ! grep -q '.local/bin' ~/.bashrc 2>/dev/null; then
    echo 'export PATH="${HOME}/.local/bin:${PATH}"' >> ~/.bashrc
  fi
  ok "uv installed: $(uv --version)"
else
  ok "uv already installed: $(uv --version)"
fi

# ── 6. Ollama (dev lane — synthetic cases only) ────────────────────────────
section "Step 6 — Ollama (dev / synthetic cases ONLY)"

if ! command -v ollama &>/dev/null; then
  info "Installing Ollama..."
  curl -fsSL https://ollama.com/install.sh | sh
  ok "Ollama installed: $(ollama --version 2>/dev/null || echo 'see: ollama --version')"
else
  ok "Ollama already installed"
fi

# Check if systemd service should be enabled
if systemctl list-unit-files ollama.service &>/dev/null; then
  sudo systemctl enable --now ollama
  info "Ollama service enabled and started"
fi

# Pull a lightweight model for local dev testing (CPU-friendly)
info "Pulling nemotron-mini:4b for dev lane testing (CPU fallback model)..."
ollama pull nemotron-mini:4b 2>/dev/null || \
  info "Model pull deferred — run: ollama pull nemotron-mini:4b"

# ── 7. Clone all repos ────────────────────────────────────────────────────────
section "Step 7 — Clone EEHLSS repositories"

mkdir -p "${DEV_ROOT}"
cd "${DEV_ROOT}"

for repo in "${REPOS[@]}"; do
  target="${DEV_ROOT}/${repo}"
  if [ -d "${target}/.git" ]; then
    info "Updating existing: ${repo}"
    git -C "${target}" fetch origin
    git -C "${target}" checkout "${DEV_BRANCH}" 2>/dev/null || \
      git -C "${target}" checkout -b "${DEV_BRANCH}" "origin/${DEV_BRANCH}" 2>/dev/null || \
      warn "${repo}: branch ${DEV_BRANCH} not found remotely, staying on current branch"
    git -C "${target}" pull --ff-only 2>/dev/null || warn "${repo}: could not fast-forward"
  else
    info "Cloning ${repo}..."
    git clone "https://github.com/${GITHUB_ORG}/${repo}.git" "${target}"
    cd "${target}"
    git checkout "${DEV_BRANCH}" 2>/dev/null || \
      git checkout -b "${DEV_BRANCH}" "origin/${DEV_BRANCH}" 2>/dev/null || \
      warn "${repo}: dev branch not yet on remote — working on default branch"
    cd "${DEV_ROOT}"
  fi
  ok "${repo} ready"
done

# ── 8. Per-repo setup ────────────────────────────────────────────────────────
section "Step 8 — Configure each application"

# ── 8a. hemapath-optimized (Tier 2 — Arc B580 mode) ─────────────────────────
info "[hemapath-optimized] Setting up Tier 2 for Arc B580..."
HP_DIR="${DEV_ROOT}/hemapath-optimized/tier2_workstation"
if [ -f "${HP_DIR}/.env.arc-b580.example" ]; then
  cp "${HP_DIR}/.env.arc-b580.example" "${HP_DIR}/.env"
  ok "hemapath .env set from Arc B580 template"
elif [ -f "${HP_DIR}/.env.example" ]; then
  cp "${HP_DIR}/.env.example" "${HP_DIR}/.env"
  # Override for Arc B580
  sed -i 's|^OPENVINO_DEVICE=.*|OPENVINO_DEVICE=GPU|' "${HP_DIR}/.env"
  sed -i 's|^DOCKER_RUNTIME=.*|DOCKER_RUNTIME=runc|'  "${HP_DIR}/.env"
  sed -i 's|^LLAMA_CPP_DEVICE=.*|LLAMA_CPP_DEVICE=cpu|' "${HP_DIR}/.env"
  ok "hemapath .env created and patched for Arc B580"
else
  cat > "${HP_DIR}/.env" <<'HPENV'
# HemaPath Tier 2 — Dev/Edge (Intel Arc B580)
HEMAPATH_TIER=2
SITE_NAME=EEHLSS-DEV
POSTGRES_PASSWORD=hemapath_dev_secret
HEMAPATH_VLM_BACKEND=medgemma3_4b
OPENVINO_DEVICE=GPU
DOCKER_RUNTIME=runc
LLAMA_CPP_DEVICE=cpu
FHIR_SERVER_URL=http://localhost:8090/fhir
FHIR_AUTH_TOKEN=
N8N_USER=admin
N8N_PASSWORD=changeme_dev
TZ=Africa/Lagos
MINIO_ROOT_USER=hemapath
MINIO_ROOT_PASSWORD=hemapath_minio_dev
ONCALL_WHATSAPP_NUMBERS=
HPENV
  ok "hemapath .env created (from defaults)"
fi

# ── 8b. medlab-lis (Node.js) ─────────────────────────────────────────────────
info "[medlab-lis] Installing Node dependencies..."
MLL_DIR="${DEV_ROOT}/medlab-lis"
cd "${MLL_DIR}"

if [ ! -f ".env" ]; then
  cat > ".env" <<'MLENV'
# MedLab LIS — Dev environment
NODE_ENV=development
PORT=5000
# Local Postgres (via Docker Compose)
DATABASE_URL=postgresql://medlab:medlab_dev_pw@localhost:5432/medlab_lis
PGHOST=localhost
PGPORT=5432
PGUSER=medlab
PGPASSWORD=medlab_dev_pw
PGDATABASE=medlab_lis
SESSION_SECRET=dev-session-secret-change-in-prod
# OpenAI-compatible endpoint (point at Ollama for local dev)
OPENAI_API_BASE=http://localhost:11434/v1
OPENAI_API_KEY=ollama
MLENV
  ok "medlab-lis .env created"
fi

npm install --silent
ok "medlab-lis npm install done"

cd "${DEV_ROOT}"

# ── 8c. pathologyai (Node.js) ─────────────────────────────────────────────────
info "[pathologyai] Installing Node dependencies..."
PAI_DIR="${DEV_ROOT}/pathologyai/pathologyai-v1.0.0"
# Handle both possible structures
if [ ! -d "${PAI_DIR}" ]; then
  PAI_DIR="${DEV_ROOT}/pathologyai"
fi

if [ -f "${PAI_DIR}/package.json" ]; then
  cd "${PAI_DIR}"

  if [ ! -f ".env" ]; then
    cat > ".env" <<'PAENV'
# PathologyAI — Dev environment
NODE_ENV=development
PORT=3000
DATABASE_URL=postgresql://pathology:pathology_dev_pw@localhost:5433/pathology_ai
PGHOST=localhost
PGPORT=5433
PGUSER=pathology
PGPASSWORD=pathology_dev_pw
PGDATABASE=pathology_ai
SESSION_SECRET=pathology-dev-secret-change-in-prod
OPENAI_API_BASE=http://localhost:11434/v1
OPENAI_API_KEY=ollama
PAENV
    ok "pathologyai .env created"
  fi

  npm install --silent
  ok "pathologyai npm install done"
  cd "${DEV_ROOT}"
else
  warn "pathologyai package.json not found at expected path — check repo structure"
fi

# ── 8d. microsoft-ai-app (Python/Streamlit) ───────────────────────────────────
info "[microsoft-ai-app] Creating Python venv + installing deps..."
MAI_DIR="${DEV_ROOT}/microsoft-ai-app"
cd "${MAI_DIR}"

if [ ! -d ".venv" ]; then
  uv venv --python 3.12 .venv
fi
source .venv/bin/activate

# Install from requirements.txt
uv pip install -r requirements.txt --quiet

# Additional Intel-optimised packages
uv pip install --quiet \
  openvino \
  "torch>=2.4" \
  pillow \
  tesserocr 2>/dev/null || true

deactivate

if [ ! -f ".env" ]; then
  cat > ".env" <<'MAIENV'
# Microsoft-AI-App (Streamlit/Hemoglobinopathy) — Dev
# Ollama local endpoint for local AI inference
OPENAI_API_BASE=http://localhost:11434/v1
OPENAI_API_KEY=ollama
OPENAI_MODEL=nemotron-mini:4b
# Twilio / WhatsApp (optional — leave blank for dev)
TWILIO_ACCOUNT_SID=
TWILIO_AUTH_TOKEN=
TWILIO_WHATSAPP_NUMBER=
MAIENV
  ok "microsoft-ai-app .env created"
fi

ok "microsoft-ai-app Python venv ready"
cd "${DEV_ROOT}"

# ── 8e. lab-interpreter-skills (no runtime setup needed) ──────────────────────
info "[lab-interpreter-skills] Skill files cloned — no build step needed"

# ── 8f. coagulation-interpreter-skills ────────────────────────────────────────
info "[coagulation-interpreter-skills] Skill files cloned — no build step needed"

# ── 9. Generate management scripts ───────────────────────────────────────────
section "Step 9 — Generate dev-start / dev-stop / dev-status"

# dev-start.sh
cat > "${DEV_ROOT}/dev-start.sh" <<'STARTSCRIPT'
#!/usr/bin/env bash
# Start all EEHLSS dev services
set -euo pipefail
DEV_ROOT="$(cd "$(dirname "$0")" && pwd)"
echo "Starting EEHLSS dev environment..."

# HemaPath Tier 2 (Docker Compose)
echo "→ HemaPath Tier 2..."
cd "${DEV_ROOT}/hemapath-optimized/tier2_workstation"
docker compose up -d
cd "${DEV_ROOT}"

# MedLab LIS Postgres (Docker)
echo "→ MedLab LIS Postgres..."
cd "${DEV_ROOT}/medlab-lis"
docker compose up -d db
sleep 3
docker compose up -d migrate 2>/dev/null || true
cd "${DEV_ROOT}"

# PathologyAI Postgres (Docker)
echo "→ PathologyAI Postgres..."
PAI_DIR="${DEV_ROOT}/pathologyai"
[ -d "${PAI_DIR}/pathologyai-v1.0.0" ] && PAI_DIR="${PAI_DIR}/pathologyai-v1.0.0"
if [ -f "${PAI_DIR}/docker-compose.yml" ]; then
  cd "${PAI_DIR}"
  docker compose up -d db 2>/dev/null || true
  cd "${DEV_ROOT}"
fi

# MedLab LIS dev server (background)
echo "→ MedLab LIS dev server (port 5000)..."
cd "${DEV_ROOT}/medlab-lis"
nohup npm run dev > /tmp/medlab-lis.log 2>&1 &
echo $! > /tmp/medlab-lis.pid
cd "${DEV_ROOT}"

echo ""
echo "════════════════════════════════════════════════"
echo "  EEHLSS Dev Environment — All services started"
echo "════════════════════════════════════════════════"
echo "  HemaPath Web UI   →  http://localhost:8081"
echo "  HemaPath API      →  http://localhost:8080"
echo "  HemaPath n8n      →  http://localhost:5678"
echo "  MedLab LIS        →  http://localhost:5000"
echo "  PathologyAI       →  (run: cd pathologyai/pathologyai-v1.0.0 && npm run dev)"
echo "  Microsoft AI App  →  (run: dev-start-streamlit.sh)"
echo ""
echo "  Logs:  docker compose logs -f  (in each service dir)"
echo "         tail -f /tmp/medlab-lis.log"
STARTSCRIPT
chmod +x "${DEV_ROOT}/dev-start.sh"

# dev-stop.sh
cat > "${DEV_ROOT}/dev-stop.sh" <<'STOPSCRIPT'
#!/usr/bin/env bash
# Stop all EEHLSS dev services
set -euo pipefail
DEV_ROOT="$(cd "$(dirname "$0")" && pwd)"
echo "Stopping EEHLSS dev environment..."

# Kill Node dev servers
for pid_file in /tmp/medlab-lis.pid /tmp/pathologyai.pid; do
  if [ -f "${pid_file}" ]; then
    pid=$(cat "${pid_file}")
    kill "${pid}" 2>/dev/null && echo "  Stopped PID ${pid}" || true
    rm -f "${pid_file}"
  fi
done

# Docker Compose stacks
for service_dir in \
    "${DEV_ROOT}/hemapath-optimized/tier2_workstation" \
    "${DEV_ROOT}/medlab-lis" \
    "${DEV_ROOT}/pathologyai/pathologyai-v1.0.0" \
    "${DEV_ROOT}/pathologyai"; do
  if [ -f "${service_dir}/docker-compose.yml" ]; then
    echo "  Stopping Docker stack in: ${service_dir}"
    docker compose -f "${service_dir}/docker-compose.yml" down 2>/dev/null || true
  fi
done

echo "All services stopped."
STOPSCRIPT
chmod +x "${DEV_ROOT}/dev-stop.sh"

# dev-status.sh
cat > "${DEV_ROOT}/dev-status.sh" <<'STATUSSCRIPT'
#!/usr/bin/env bash
# Status check for all EEHLSS dev services
DEV_ROOT="$(cd "$(dirname "$0")" && pwd)"

check_http() {
  local label="$1"; local url="$2"
  if curl -sf --max-time 3 "${url}" >/dev/null 2>&1; then
    printf "  %-28s  \e[32m✓ UP\e[0m  %s\n" "${label}" "${url}"
  else
    printf "  %-28s  \e[31m✗ DOWN\e[0m  %s\n" "${label}" "${url}"
  fi
}

check_docker() {
  local name="$1"
  if docker inspect --format '{{.State.Status}}' "${name}" 2>/dev/null | grep -q running; then
    printf "  %-28s  \e[32m✓ running\e[0m\n" "${name}"
  else
    printf "  %-28s  \e[31m✗ not running\e[0m\n" "${name}"
  fi
}

echo ""
echo "═══════════════════════════════════════════════"
echo "  EEHLSS Dev Environment — Status"
echo "═══════════════════════════════════════════════"
echo ""
echo "Docker containers:"
check_docker "hemapath-backend"
check_docker "hemapath-frontend"
check_docker "hemapath-postgres"
check_docker "hemapath-redis"
check_docker "hemapath-n8n"
check_docker "medlab-db"
echo ""
echo "HTTP endpoints:"
check_http "HemaPath API health"   "http://localhost:8080/health"
check_http "HemaPath Web UI"       "http://localhost:8081"
check_http "HemaPath n8n"          "http://localhost:5678"
check_http "MedLab LIS"            "http://localhost:5000"
check_http "Ollama API"            "http://localhost:11434/api/tags"
echo ""
echo "GPU / OpenVINO:"
python3 -c "
import openvino as ov
core = ov.Core()
devs = core.available_devices
for d in devs:
    name = core.get_property(d, 'FULL_DEVICE_NAME')
    print(f'  {d:10s}  {name}')
" 2>/dev/null || echo "  OpenVINO not available in this shell"
echo ""
STATUSSCRIPT
chmod +x "${DEV_ROOT}/dev-status.sh"

# Streamlit launcher for microsoft-ai-app
cat > "${DEV_ROOT}/dev-start-streamlit.sh" <<'STSCRIPT'
#!/usr/bin/env bash
# Launch microsoft-ai-app (Hemoglobinopathy Streamlit UI)
DEV_ROOT="$(cd "$(dirname "$0")" && pwd)"
MAI_DIR="${DEV_ROOT}/microsoft-ai-app"
cd "${MAI_DIR}"
set -a; source .env; set +a
source .venv/bin/activate
exec streamlit run app.py --server.port 8501 --server.headless true
STSCRIPT
chmod +x "${DEV_ROOT}/dev-start-streamlit.sh"

# ── 10. Final summary ─────────────────────────────────────────────────────────
section "Setup complete"
cat <<EOF

${GREEN}${BOLD}╔══════════════════════════════════════════════════════════════╗
║     EEHLSS Dev Environment — Setup Complete                  ║
╚══════════════════════════════════════════════════════════════╝${RESET}

${BOLD}Hardware:${RESET}   Intel Core Ultra 5 + 2× Intel Arc B580 (OpenVINO GPU plugin)
${BOLD}DEV_ROOT:${RESET}   ${DEV_ROOT}

${BOLD}Repositories cloned:${RESET}
  hemapath-optimized        → Tier 2 (Docker Compose, OpenVINO GPU)
  medlab-lis                → Node.js + Postgres
  pathologyai               → Node.js + Postgres
  microsoft-ai-app          → Python 3.12 + Streamlit
  lab-interpreter-skills    → Skill definitions (no build)
  coagulation-interpreter-skills  → Skill definitions (no build)

${BOLD}Management scripts:${RESET}
  ${DEV_ROOT}/dev-start.sh          — start all services
  ${DEV_ROOT}/dev-stop.sh           — stop all services
  ${DEV_ROOT}/dev-status.sh         — check service health
  ${DEV_ROOT}/dev-start-streamlit.sh — launch Streamlit AI App

${BOLD}Next steps:${RESET}
  1. ${YELLOW}Review and edit .env files${RESET} in each repo directory
     (passwords, WhatsApp numbers, FHIR endpoint, API keys)
  2. ${YELLOW}Reboot or re-login${RESET} if this is a fresh Intel GPU driver install
     (needed for render/video group membership to take effect)
  3. Run:  ${CYAN}bash ${DEV_ROOT}/dev-start.sh${RESET}
  4. Verify Intel Arc B580 is visible to OpenVINO:
     ${CYAN}python3 -c "import openvino as ov; print(ov.Core().available_devices)"${RESET}

${BOLD}⚠  Data Boundary Reminder:${RESET}
  ${RED}hemapath-optimized Tier 2 is for SYNTHETIC TEST CASES ONLY on this PC.${RESET}
  Production PHI inference must remain on PC4 (2× RTX 5060 Ti, Ollama local).
  Never route real patient data through Groq/OpenRouter/any cloud API.

${CYAN}Support: github.com/eehlss/hemapath-optimized/issues${RESET}
EOF
