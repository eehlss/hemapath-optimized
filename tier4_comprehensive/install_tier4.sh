#!/usr/bin/env bash
# ============================================================
# HemaPath Interpreter v2.0 — Tier 4 Comprehensive Centre
# Installer (dual-path: Compose single-node OR rke2 + Helm cluster)
# ============================================================
# Interactive. Choose:
#   1) Single-node reference build (docker compose, 1 host with 1–3 GPUs)
#   2) Production cluster (rke2 + Helm, 3 control + N workers + GPU nodes)
#
# KAMC-class production should pick option 2.
# ============================================================
set -euo pipefail

RED='\033[0;31m'; GRN='\033[0;32m'; YEL='\033[1;33m'; BLU='\033[0;34m'; NC='\033[0m'
log()     { echo -e "${GRN}[hemapath-t4]${NC} $*"; }
warn()    { echo -e "${YEL}[hemapath-t4]${NC} $*"; }
err()     { echo -e "${RED}[hemapath-t4]${NC} $*" >&2; }
section() { echo -e "\n${BLU}━━━ $* ━━━${NC}"; }

REPO_URL="${HEMAPATH_REPO:-https://github.com/eehlss/hemapath-tier4.git}"
INSTALL_DIR="${HEMAPATH_INSTALL_DIR:-/opt/hemapath-tier4}"
[[ $EUID -eq 0 ]] || { err "Run with sudo"; exit 1; }

section "HemaPath Tier 4 — installation mode"
echo "  1) Single-node Compose reference build"
echo "  2) Production K8s cluster (rke2 + Helm)"
read -rp "Select [1/2]: " MODE

if [[ "$MODE" == "1" ]]; then
  # ============================================================
  # PATH A: single-node Compose
  # ============================================================
  section "Path A: Compose single-node (reference build)"

  # Reuse Tier 3 primitives where possible
  log "Prerequisites: NVIDIA driver + CUDA + Docker + nvidia-container-toolkit"
  log "Running Tier 3 prerequisites installer subroutine..."
  if [[ -x "$(dirname "$0")/../tier3_regional/install_tier3.sh" ]]; then
    HEMAPATH_INSTALL_DIR="$INSTALL_DIR" HEMAPATH_REPO="$REPO_URL" \
      bash "$(dirname "$0")/../tier3_regional/install_tier3.sh"
  else
    warn "Tier 3 installer not found at expected path — bootstrapping manually."
    apt-get update -qq
    apt-get install -y curl git jq wget zstd docker.io docker-compose-plugin
  fi

  # Tier 4-specific additions
  cd "$INSTALL_DIR"
  if [[ ! -f .env ]]; then
    cp .env.example .env
    warn "Edit $INSTALL_DIR/.env. Critical: SITE_ID, secrets, ANTHROPIC_API_KEY,"
    warn "       ONCOKB_TOKEN, HEMAPATH_DEID_SALT, EHR_* creds."
    read -rp "Press Enter after editing .env..."
  fi

  section "Fetch Tier 4 models (Qwen2.5-VL-72B ~38 GB + Tier 3 models ~60 GB)"
  INCLUDE_72B=true bash fetch_models_tier4.sh

  section "Launch stack"
  local_profiles=()
  . ./.env
  [[ "${FL_COORDINATOR_ROLE:-false}" == "true" ]] && local_profiles+=(fl-coordinator)
  [[ "${NGS_ENABLED:-false}" == "true" ]]         && local_profiles+=(ngs)
  profile_args=""
  for p in "${local_profiles[@]:-}"; do profile_args+=" --profile $p"; done

  docker compose $profile_args up -d
  sleep 20

  log ""
  log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  log "Tier 4 (single-node) installed at: $INSTALL_DIR"
  log "UI:       https://$(hostname -I | awk '{print $1}'):443"
  log "Grafana:  http://$(hostname -I | awk '{print $1}'):3000"
  log "FHIR:     http://$(hostname -I | awk '{print $1}'):8088/fhir"
  log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  exit 0
fi

if [[ "$MODE" != "2" ]]; then
  err "Invalid selection."; exit 1
fi

# ============================================================
# PATH B: Kubernetes cluster (rke2 + Helm)
# ============================================================
section "Path B: Production Kubernetes (rke2 + Helm)"

section "B1. rke2 installation"
if ! command -v rke2 >/dev/null; then
  log "Installing rke2 server (this node will be a control-plane node)..."
  curl -sfL https://get.rke2.io | INSTALL_RKE2_TYPE=server sh -
  systemctl enable --now rke2-server
  export KUBECONFIG=/etc/rancher/rke2/rke2.yaml
  ln -sf /var/lib/rancher/rke2/bin/kubectl /usr/local/bin/kubectl
  log "Waiting for control plane..."
  until kubectl get nodes 2>/dev/null | grep -q Ready; do sleep 5; done
fi
log "rke2 ready ✓"

section "B2. GPU device plugin + cert-manager + ingress-nginx"
kubectl apply -f https://raw.githubusercontent.com/NVIDIA/k8s-device-plugin/v0.15.0/deployments/static/nvidia-device-plugin.yml || true

if ! command -v helm >/dev/null; then
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
fi

helm repo add jetstack https://charts.jetstack.io 2>/dev/null || true
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx 2>/dev/null || true
helm repo update
helm upgrade --install cert-manager jetstack/cert-manager \
  --namespace cert-manager --create-namespace --set installCRDs=true
helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
  --namespace ingress-nginx --create-namespace

section "B3. HemaPath Helm chart"
helm registry login ghcr.io 2>/dev/null || true
VALUES_FILE="${HEMAPATH_VALUES:-helm/values-kamc.yaml}"
if [[ ! -f "$VALUES_FILE" ]]; then
  err "Helm values file not found: $VALUES_FILE"
  err "Clone the Tier 4 repo first: git clone $REPO_URL $INSTALL_DIR"
  exit 1
fi

helm upgrade --install hemapath oci://ghcr.io/eehlss/charts/hemapath-tier4 \
  --version 2.0.0 \
  --namespace hemapath --create-namespace \
  --values "$VALUES_FILE" \
  --wait --timeout 20m

section "B4. Bootstrap FL coordinator"
kubectl -n hemapath rollout status deploy/fl-coordinator --timeout=5m

section "B5. Register with EEHLSS federation registry"
kubectl -n hemapath exec deploy/fl-coordinator -- \
  python -m hemapath.fl.admin register \
    --registry https://federation.eehlss.org \
    --site-id "$(grep '^SITE_ID' "$VALUES_FILE" | awk '{print $2}' | tr -d '"')" \
    --role coordinator

log ""
log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
log "Tier 4 Kubernetes deployment complete."
log "Run:  kubectl -n hemapath get pods,svc,ing"
log "Logs: kubectl -n hemapath logs -f deploy/backend"
log "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
