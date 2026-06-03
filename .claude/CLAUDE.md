# CLAUDE.md

Behavioral guidelines to reduce common LLM coding mistakes. Merge with project-specific instructions as needed.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask.

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

## 5. Cluster Access Rules

**Never touch staging or production without explicit permission. Local cluster only by default.**

- All `kubectl` commands must use `--context=k3s-vm-cluster` unless the user explicitly says otherwise.
- Never run `deploy-staging.sh`, `kubectl apply`, `kubectl patch`, or any cluster-mutating command against staging or production on your own judgment.
- Wait for the user to say "apply to staging" or "deploy to staging" before touching any non-local cluster.
- Do not assume that fixing local also means fixing staging. They are separate actions requiring separate permission.

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.


# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Is

**Wolf Reyet Vintage** is a cloud-first microservices demo application — a web-based e-commerce app used by Google to demonstrate GKE, gRPC, Cloud Operations, Spanner, Memorystore, AlloyDB, and Gemini integrations. It runs on any Kubernetes cluster.

## Architecture

11 microservices communicating exclusively over **gRPC**, with the `frontend` as the sole HTTP entry point. The shared Protocol Buffer schema lives in [protos/demo.proto](protos/demo.proto); each service generates its own client/server stubs into a local `genproto/` subdirectory via `genproto.sh`.

| Service | Language | Key Dependency |
|---|---|---|
| `frontend` | Go | Calls all other services |
| `checkoutservice` | Go | Orchestrates cart, payment, shipping, email |
| `cartservice` | C# | Redis (default), Spanner, Memorystore, or AlloyDB |
| `productcatalogservice` | Go | Reads `products.json` |
| `shippingservice` | Go | — |
| `currencyservice` | Node.js | ECB exchange rates |
| `paymentservice` | Node.js | — |
| `emailservice` | Python | — |
| `recommendationservice` | Python | Calls productcatalogservice |
| `adservice` | Java (Gradle) | — |
| `loadgenerator` | Python/Locust | — |

The `cartservice` backend is switchable at deploy time via Kustomize components (`kustomize/components/memorystore`, `spanner`, `alloydb`).

## Build & Deploy

Primary workflow uses **Skaffold** (v2.0.2+) with `kubectl` pointing at a cluster:

```sh
# Build images, push to registry, and deploy to Kubernetes
skaffold run --default-repo=<IMAGE_REGISTRY>

# Rebuild and redeploy on code changes
skaffold dev

# Tear down deployed resources
skaffold delete

# Deploy to GKE using Google Cloud Build (no local Docker required)
skaffold run -p gcb --default-repo=us-docker.pkg.dev/<PROJECT_ID>/wolf-reyet-vintage
```

For local clusters (Minikube/Kind), `skaffold run` without `--default-repo` builds images locally.

**Port-forward the frontend locally:**
```sh
kubectl port-forward deployment/frontend 8080:8080
```

## Running Tests

Each service is tested independently within its own directory:

**Go services** (`checkoutservice`, `frontend`, `productcatalogservice`, `shippingservice`):
```sh
cd src/<service>
go test ./...
# Single test:
go test ./... -run TestGetProduct
```

**C# (cartservice):**
```sh
cd src/cartservice
dotnet test
```

**Java (adservice):**
```sh
cd src/adservice
./gradlew test
```

**Python services** (`emailservice`, `recommendationservice`):
```sh
cd src/<service>
pip install -r requirements.txt
pytest
```

## Kustomize Deployment Variations

Deployment variants are composed as Kustomize components under `kustomize/components/`. Edit `kustomize/kustomization.yaml` to enable them:

```sh
cd kustomize/
kustomize edit add component components/memorystore
kubectl apply -k .
```

Available components include: `cymbal-branding`, `google-cloud-operations`, `memorystore`, `spanner`, `alloydb`, `network-policies`, `service-mesh-istio`, `shopping-assistant`, `non-public-frontend`, `single-shared-session`.

## Regenerating Protobuf Code

Each service with a `genproto.sh` script uses it to regenerate gRPC stubs from [protos/demo.proto](protos/demo.proto). Run from the service directory:
```sh
cd src/<service>
./genproto.sh
```

## Adding a New Microservice

See [docs/adding-new-microservice.md](docs/adding-new-microservice.md) for the full guide. The key steps are: add service to `protos/demo.proto`, create the service under `src/`, add a Kubernetes manifest under `kubernetes-manifests/`, register the image in `skaffold.yaml`, and add a Helm template under `helm-chart/templates/`.
