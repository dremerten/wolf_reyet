#!/usr/bin/env bash
# Build all images and deploy to staging.
# Run from the repo root: ./deploy-staging.sh [TAG]
# TAG defaults to "latest" if omitted.
set -euo pipefail

# Load config and secrets from the root .env.staging file
if [[ ! -f ".env.staging" ]]; then
  echo "ERROR: .env.staging not found. Copy .env.staging.example and fill in values."
  exit 1
fi
set -a && source .env.staging && set +a

TAG="${1:-latest}"

KUBECONFIG="${HOME}/.kube/full-config"
export KUBECONFIG REGISTRY NAMESPACE TAG

# Pin every kubectl call to the staging context
kubectl() { command kubectl --context="$KUBE_CONTEXT" "$@"; }

# ── sanity checks ─────────────────────────────────────────────────────────────
if ! command kubectl config get-contexts -o name | grep -qx "$KUBE_CONTEXT"; then
  echo "ERROR: kube context '$KUBE_CONTEXT' not found in $KUBECONFIG"
  exit 1
fi
echo "✓ kubectl context: $KUBE_CONTEXT"
echo "✓ namespace:       $NAMESPACE"
echo "✓ image tag:       $TAG"
echo "✓ registry:        $REGISTRY"

# ── check registry for existing images (skip build if all found for non-latest tags) ──
SERVICES=(
  emailservice productcatalogservice recommendationservice shoppingassistantservice
  shippingservice checkoutservice paymentservice currencyservice
  cartservice frontend adservice
)

SKIP_BUILD=false
if [[ "$TAG" != "latest" ]]; then
  echo ""
  echo "── Checking registry for tag $TAG ───────────────────────────────────────"
  ALL_EXIST=true
  for svc in "${SERVICES[@]}"; do
    img="$REGISTRY/$svc:$TAG"
    if docker manifest inspect "$img" &>/dev/null; then
      echo "  ✓ found $img"
    else
      echo "  ✗ missing $img"
      ALL_EXIST=false
    fi
  done
  if $ALL_EXIST; then
    echo "All images found — skipping build, deploying existing tag."
    SKIP_BUILD=true
  fi
fi

# ── build & push (skaffold) ───────────────────────────────────────────────────
echo ""
if $SKIP_BUILD; then
  echo "── Deploying tag $TAG (no build) ────────────────────────────────────────"
  skaffold deploy \
    --default-repo="$REGISTRY" \
    --kube-context="$KUBE_CONTEXT" \
    --namespace="$NAMESPACE" \
    --tag="$TAG"
else
  echo "── Building and deploying (skaffold run) ────────────────────────────────"
  skaffold run \
    --default-repo="$REGISTRY" \
    --kube-context="$KUBE_CONTEXT" \
    --namespace="$NAMESPACE" \
    --tag="$TAG"
fi

# ── smoke test ────────────────────────────────────────────────────────────────
echo ""
echo "── Smoke test ───────────────────────────────────────────────────────────"
if curl -sf --max-time 10 "${APP_URL}/" -o /dev/null; then
  echo "  ✓ ${APP_URL}/ responded OK"
else
  echo "  ✗ smoke test failed — ${APP_URL}/ did not respond"
  exit 1
fi

echo ""
echo "✓ Staging deploy complete → ${APP_URL}"
