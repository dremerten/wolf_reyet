#!/usr/bin/env bash
# Offline deploy for wolf-reyet — for use on flights / no internet.
# Does NOT rebuild images. Uses images already in the local cluster registry
# (192.168.x.x:30500) pushed by the last 'deploy.sh' run.
# Forces DISABLE_AUTH=true so login works without Google OAuth.
# Run from repo root: bash local-cluster/airplane_mode_deploy.sh

#The only requirement before the flight: run bash local-cluster/deploy.sh DISABLE_AUTH=true 
#once with internet so images are in the local registry. After that, bash local-cluster/airplane_mode_deploy.sh works fully offline.

set -euo pipefail

if [[ ! -f ".env.local" ]]; then
  echo "ERROR: .env.local not found at repo root."
  exit 1
fi
set -a && source .env.local && set +a

echo "✓ kubectl context: $KUBE_CONTEXT"
echo "✓ namespace:       $NAMESPACE"
echo "✓ registry:        $REGISTRY"
echo "✓ auth:            DISABLED (offline mode)"

# ── Pre-flight: verify local registry is reachable (VM network, not internet) ─
echo ""
echo "── Checking local registry ──────────────────────────────────────────────"
if curl -sf --max-time 3 "http://${REGISTRY}/v2/" -o /dev/null; then
  echo "  ✓ ${REGISTRY} reachable"
else
  echo "  ✗ Cannot reach local registry at ${REGISTRY}"
  echo "    Make sure the VM cluster is running."
  exit 1
fi

# ── Google OAuth secret (kubectl only — no internet needed) ───────────────────
echo ""
echo "── Google OAuth secret ──────────────────────────────────────────────────"
kubectl --context="$KUBE_CONTEXT" create secret generic google-oauth-secret \
  --from-literal=client-id="${GOOGLE_OAUTH_CLIENT_ID:-}" \
  --from-literal=client-secret="${GOOGLE_OAUTH_CLIENT_SECRET:-}" \
  --from-literal=redirect-url="${GOOGLE_OAUTH_REDIRECT_URL:-}" \
  -n "$NAMESPACE" --dry-run=client -o yaml \
  | kubectl --context="$KUBE_CONTEXT" apply -f -
echo "  ✓ google-oauth-secret applied"

# ── Restart deployments (nodes pull from local registry — no internet needed) ─
echo ""
echo "── Restarting deployments ───────────────────────────────────────────────"
DEPLOYMENTS=(
  frontend checkoutservice cartservice currencyservice emailservice
  paymentservice productcatalogservice recommendationservice shippingservice
  adservice redis-cart
)
for dep in "${DEPLOYMENTS[@]}"; do
  kubectl --context="$KUBE_CONTEXT" rollout restart deployment/"$dep" -n "$NAMESPACE" 2>/dev/null \
    && echo "  ✓ $dep" \
    || echo "  - $dep (skipped — not found)"
done

echo ""
echo "── Waiting for rollout ──────────────────────────────────────────────────"
for dep in "${DEPLOYMENTS[@]}"; do
  kubectl --context="$KUBE_CONTEXT" rollout status deployment/"$dep" \
    --timeout=120s -n "$NAMESPACE" 2>/dev/null || true
done

# ── Disable auth ──────────────────────────────────────────────────────────────
echo ""
echo "── Auth mode ────────────────────────────────────────────────────────────"
kubectl --context="$KUBE_CONTEXT" set env deployment/frontend \
  DISABLE_AUTH=true \
  -n "$NAMESPACE"
kubectl --context="$KUBE_CONTEXT" rollout status deployment/frontend \
  --timeout=60s -n "$NAMESPACE"
echo "  ✓ DISABLE_AUTH=true"

echo ""
echo "✓ Airplane mode deploy complete."
echo ""
echo "  UI  →  http://${APP_DOMAIN}:30903"
echo "  Signed in as: Dev User (dev@local)"
