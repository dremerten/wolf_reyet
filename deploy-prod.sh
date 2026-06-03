#!/usr/bin/env bash
# Build all images and deploy to production.
# Run from the repo root: ./deploy-prod.sh <TAG>
# TAG must be an explicit semver (e.g. v1.2.3) — "latest" is rejected.
set -euo pipefail

# Load config and secrets from the root .env.prod file
if [[ ! -f ".env.prod" ]]; then
  echo "ERROR: .env.prod not found. Copy .env.prod.example and fill in values."
  exit 1
fi
set -a && source .env.prod && set +a

TAG="${1:-latest}"

# Reject latest — production must always deploy a pinned semver tag
if [[ "$TAG" == "latest" ]]; then
  echo "ERROR: 'latest' tag is not allowed for production. Provide an explicit semver tag (e.g. v1.2.3)."
  exit 1
fi

KUBECONFIG="${HOME}/.kube/full-config"
export KUBECONFIG REGISTRY NAMESPACE TAG

# Pin every kubectl call to the production context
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
echo "✓ domain:          $APP_URL"

# ── production confirmation gate ──────────────────────────────────────────────
echo ""
echo "  Context  : $KUBE_CONTEXT"
echo "  Namespace: $NAMESPACE"
echo "  Domain   : $APP_URL"
echo "  Tag      : $TAG"
echo ""
read -rp "Deploy to PRODUCTION? [y/N] " CONFIRM
[[ "$CONFIRM" == "y" || "$CONFIRM" == "Y" ]] || { echo "Aborted."; exit 0; }

# ── check registry for existing images ────────────────────────────────────────
SERVICES=(
  emailservice productcatalogservice recommendationservice shoppingassistantservice
  shippingservice checkoutservice paymentservice currencyservice
  cartservice frontend adservice
)

echo ""
echo "── Checking registry for tag $TAG ───────────────────────────────────────"
ALL_EXIST=true
SKIP_BUILD=false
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
echo "✓ Production deploy complete → ${APP_URL}"
