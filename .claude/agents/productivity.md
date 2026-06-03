---
name: productivity
description: Operational notes and runbook snippets for day-to-day maydaylabs tasks — kubectl access, API testing, Redis session injection, and other recurring workflows.
---

# Productivity Runbook

## kubectl access — MUST READ BEFORE RUNNING ANY COMMAND

**Always use `~/.kube/full-config` as the kubeconfig.** Never use the default `~/.kube/config`.

**MANDATORY: Before running any kubectl command or set of kubectl commands, ask the user which context to use and wait for explicit confirmation.** Do not assume. Do not default silently.

Example prompt to user:
> "I'm about to run kubectl commands. Which context should I use?
> - `k3s-k8squest` (local cluster — default)
> - `staging`
> - `production`"

Once the user confirms, use:
```bash
KUBECONFIG=~/.kube/full-config kubectl --context <confirmed-context> <cmd>
```

Available contexts in `~/.kube/full-config`:
- `k3s-k8squest` — local k3s cluster **(default — ask first)**
- `staging`       — staging cluster at 89.116.212.35
- `production`    — production cluster (never mutate without explicit user approval)

## Inject E2E test session into Redis

Use this to get an auth cookie for API testing without going through OAuth.
Ask the user which context to use before running.

```bash
KUBECONFIG=~/.kube/full-config bash webapp/k8s/tests/e2e/inject-test-session.sh
# Outputs: export E2E_AUTH_COOKIE=e2e-<timestamp>-<hex>
```

The token is valid for 3600 seconds. Use it as:
```bash
curl -H "Cookie: k8squest_session=${E2E_AUTH_COOKIE}" ...
```

## Flush rate-limit counters in Redis

Required before E2E tests if previous CI runs left counters at max (causes 429).
Ask the user which context to use before running.

```bash
REDIS_POD=$(KUBECONFIG=~/.kube/full-config kubectl --context <context> get pod -n maydaylabs-system -l app=redis -o jsonpath='{.items[0].metadata.name}')
KUBECONFIG=~/.kube/full-config kubectl --context <context> exec -n maydaylabs-system "$REDIS_POD" -- redis-cli DEL maydaylabs:sessions:total
```

## Test launching a level via API

```bash
API_URL="https://maydaylabs.dremer10.com"
# Replace with a fresh E2E_AUTH_COOKIE from inject-test-session.sh
curl -s -w "\nHTTP_CODE:%{http_code}" \
  -X POST \
  -H "Content-Type: application/json" \
  -H "Cookie: k8squest_session=${E2E_AUTH_COOKIE}" \
  -d '{"level": "level-32-volume-mount", "player_name": "test-bot"}' \
  "${API_URL}/api/sessions"
```

Expected: `HTTP_CODE:201` with a JSON body containing `session_id` and `status: provisioning`.

## Apply RBAC or policy changes

Ask the user which context to use before running.

```bash
KUBECONFIG=~/.kube/full-config kubectl --context <context> apply -f webapp/k8s/rbac-backend.yaml
KUBECONFIG=~/.kube/full-config kubectl --context <context> apply -f webapp/k8s/kyverno-policy.yaml
```

Note: `kyverno-policy.yaml` is NOT auto-applied by `deploy-staging.sh` — must be applied manually after each change.
