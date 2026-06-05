#!/usr/bin/env bash
# Build all images and deploy wolf-reyet-vintage to production.
# Run from the repo root: ./deploy-prod.sh <TAG>
# TAG must be an explicit semver (e.g. v1.2.3) — "latest" is rejected.
#
# Prerequisites:
#   - ~/.kube/full-config contains the "production" context
#   - docker login (images pushed to DockerHub: docker.io/dremer10/*)
#   - cert-manager installed on production cluster
#   - nginx-gateway-fabric installed with global-gateway in nginx-gateway namespace
#   - wrv-acme-http listener (port 80) managed by this script — no manual setup needed
#   - DNS A record for APP_DOMAIN pointing to production cluster ingress IP
set -euo pipefail

# Load config from .env.prod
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
export KUBECONFIG REGISTRY NAMESPACE TAG APP_DOMAIN EMAIL LISTENER_NAME

# Pin every kubectl call to the production context
kubectl() { command kubectl --context="$KUBE_CONTEXT" "$@"; }

# ── sanity checks ─────────────────────────────────────────────────────────────
if ! command kubectl --kubeconfig="$KUBECONFIG" config get-contexts -o name | grep -qx "$KUBE_CONTEXT"; then
  echo "ERROR: kube context '$KUBE_CONTEXT' not found in $KUBECONFIG"
  exit 1
fi
echo "✓ kubectl context: $KUBE_CONTEXT"
echo "✓ namespace:       $NAMESPACE"
echo "✓ image tag:       $TAG"
echo "✓ registry:        $REGISTRY"
echo "✓ domain:          $APP_DOMAIN"

# ── production confirmation gate ──────────────────────────────────────────────
echo ""
echo "  Context  : $KUBE_CONTEXT"
echo "  Namespace: $NAMESPACE"
echo "  Domain   : $APP_DOMAIN"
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
  echo "All images found — skipping build."
  SKIP_BUILD=true
fi

# ── namespace ─────────────────────────────────────────────────────────────────
echo ""
echo "── Namespace ────────────────────────────────────────────────────────────"
kubectl apply -f k8s/namespace.yaml

# ── Google OAuth secret (upsert) ─────────────────────────────────────────────
echo ""
echo "── Google OAuth secret ──────────────────────────────────────────────────"
kubectl create secret generic google-oauth-secret \
  --from-literal=client-id="${GOOGLE_OAUTH_CLIENT_ID:-}" \
  --from-literal=client-secret="${GOOGLE_OAUTH_CLIENT_SECRET:-}" \
  --from-literal=redirect-url="${GOOGLE_OAUTH_REDIRECT_URL:-https://${APP_DOMAIN}/auth/google/callback}" \
  -n "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -
echo "  ✓ google-oauth-secret applied"

# ── gateway listeners (upsert — always re-apply so dropped listeners are restored) ──
echo ""
echo "── Gateway listeners ────────────────────────────────────────────────────"

upsert_listener() {
  local name="$1" value="$2"
  local idx
  idx=$(kubectl get gateway global-gateway -n nginx-gateway -o json | python3 -c "
import sys, json
listeners = json.load(sys.stdin)['spec']['listeners']
for i, l in enumerate(listeners):
    if l['name'] == '${name}':
        print(i); break
" 2>/dev/null)
  local op path_suffix
  if [[ -n "$idx" ]]; then op="replace"; path_suffix="/$idx"; else op="add"; path_suffix="/-"; fi
  kubectl patch gateway global-gateway -n nginx-gateway --type=json \
    -p="[{\"op\":\"${op}\",\"path\":\"/spec/listeners${path_suffix}\",\"value\":${value}}]"
  echo "  ✓ listener ${name} upserted"
}

upsert_listener "wrv-acme-http" "{
  \"name\": \"wrv-acme-http\",
  \"hostname\": \"*.wolfrayetvintage.com\",
  \"port\": 80,
  \"protocol\": \"HTTP\",
  \"allowedRoutes\": {\"namespaces\": {\"from\": \"All\"}}
}"

upsert_listener "${LISTENER_NAME}" "{
  \"name\": \"${LISTENER_NAME}\",
  \"hostname\": \"${APP_DOMAIN}\",
  \"port\": 443,
  \"protocol\": \"HTTPS\",
  \"tls\": {
    \"mode\": \"Terminate\",
    \"certificateRefs\": [{\"name\": \"${LISTENER_NAME}-tls\", \"kind\": \"Secret\"}]
  },
  \"allowedRoutes\": {\"namespaces\": {\"from\": \"All\"}}
}"

# ── TLS certificate ───────────────────────────────────────────────────────────
echo ""
echo "── TLS certificate ──────────────────────────────────────────────────────"
envsubst < k8s/clusterissuer.yaml | kubectl apply -f -
envsubst < k8s/certificate.yaml  | kubectl apply -f -
echo "  ✓ ClusterIssuer letsencrypt-wrv applied"
echo "  ✓ Certificate ${LISTENER_NAME}-cert applied (cert-manager will issue shortly)"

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
    --module=app \
    --default-repo="$REGISTRY" \
    --kube-context="$KUBE_CONTEXT" \
    --namespace="$NAMESPACE" \
    --tag="$TAG"
fi

# ── HTTPRoutes ────────────────────────────────────────────────────────────────
echo ""
echo "── HTTPRoutes ───────────────────────────────────────────────────────────"
envsubst < k8s/ingress.yaml | kubectl apply -f - -n "$NAMESPACE"
echo "  ✓ HTTPRoutes applied"

# ── smoke test ────────────────────────────────────────────────────────────────
echo ""
echo "── Smoke test ───────────────────────────────────────────────────────────"
echo "  (waiting 10s for TLS cert to propagate...)"
sleep 10
if curl -sf --max-time 15 "${APP_URL}/" -o /dev/null; then
  echo "  ✓ ${APP_URL}/ responded OK"
else
  echo "  ✗ ${APP_URL}/ did not respond — TLS cert may still be issuing"
  echo "  Run: kubectl --context=$KUBE_CONTEXT get certificate ${LISTENER_NAME}-cert -n nginx-gateway"
fi

echo ""
echo "✓ Production deploy complete → ${APP_URL}"
