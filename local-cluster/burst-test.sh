#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="microservices-demo"
USERS="${1:-200}"
RATE="${2:-200}"

echo "=== Spike test: $USERS users all at once (rate=$RATE/s) ==="
echo "Increasing load generator..."

kubectl set env -n "$NAMESPACE" deployment/loadgenerator \
  USERS="$USERS" RATE="$RATE"

echo ""
echo "Watch scaling in another terminal:"
echo "  watch -n2 kubectl get pods,hpa -n $NAMESPACE"
echo ""
echo "Watch response times:"
echo "  watch -n1 curl -so /dev/null -w \"%{http_code} %{time_total}s\n\" http://192.168.122.99:30903/"
echo ""
echo "To also scale loadgen across pods: kubectl scale -n $NAMESPACE deployment/loadgenerator --replicas=N"
echo ""
echo "To restore normal load:   kubectl set env -n $NAMESPACE deployment/loadgenerator USERS=10 RATE=1"
echo "To scale loadgen down:    kubectl scale -n $NAMESPACE deployment/loadgenerator --replicas=1"
