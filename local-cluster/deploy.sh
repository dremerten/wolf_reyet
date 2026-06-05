#!/usr/bin/env bash
# Build all images and deploy wolf-reyet-vintage to the local k3s cluster.
# Run from the repo root: ./local-cluster/deploy.sh
set -euo pipefail

# ── args ──────────────────────────────────────────────────────────────────────
DISABLE_AUTH=false
for arg in "$@"; do
  if [[ "$arg" == "DISABLE_AUTH=true" ]]; then
    DISABLE_AUTH=true
  fi
done

# ── config ────────────────────────────────────────────────────────────────────
if [[ ! -f ".env.local" ]]; then
  echo "ERROR: .env.local not found. Copy .env.local.example and fill in values."
  exit 1
fi
set -a && source .env.local && set +a

echo "✓ kubectl context: $KUBE_CONTEXT"
echo "✓ namespace:       $NAMESPACE"
echo "✓ registry:        $REGISTRY"
echo "✓ domain:          $APP_DOMAIN"

# ── Google OAuth secret (upsert) ──────────────────────────────────────────────
echo ""
echo "── Google OAuth secret ──────────────────────────────────────────────────"
kubectl --context="$KUBE_CONTEXT" create secret generic google-oauth-secret \
  --from-literal=client-id="${GOOGLE_OAUTH_CLIENT_ID:-}" \
  --from-literal=client-secret="${GOOGLE_OAUTH_CLIENT_SECRET:-}" \
  --from-literal=redirect-url="${GOOGLE_OAUTH_REDIRECT_URL:-}" \
  -n "$NAMESPACE" --dry-run=client -o yaml \
  | kubectl --context="$KUBE_CONTEXT" apply -f -
echo "  ✓ google-oauth-secret applied"

# ── build & deploy ────────────────────────────────────────────────────────────
echo ""
echo "── Build & deploy ───────────────────────────────────────────────────────"
skaffold run --default-repo="$REGISTRY" --namespace="$NAMESPACE" --kube-context="$KUBE_CONTEXT"

# ── auth mode ─────────────────────────────────────────────────────────────────
echo ""
echo "── Auth mode ────────────────────────────────────────────────────────────"
kubectl --context="$KUBE_CONTEXT" set env deployment/frontend \
  DISABLE_AUTH="$DISABLE_AUTH" \
  -n "$NAMESPACE"
echo "  ✓ frontend DISABLE_AUTH=$DISABLE_AUTH"
