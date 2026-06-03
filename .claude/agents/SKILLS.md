# Skills Index

---

## Agents (`agents/`)

Spawnable sub-agents with isolated context and restricted toolsets.

### planner

**File:** `agents/planner.md`

Reads files you reference with `@<path>`, produces a structured plan, and
writes it to `tmp/plan_agent/proposal.md` for you to review and edit.
Pass the edited proposal back to the primary Claude to implement.
Writes ONLY to that path — nowhere else.

---

### k8s-platform-expert

**File:** `agents/k8s-platform-expert.md`

A principal-level infrastructure and platform engineer specialising in
Kubernetes, containerization, Linux, YAML, and security. Spawn this agent
when you need expert-level debugging of production K8s issues — cluster
troubleshooting, RBAC auditing, network policy analysis, performance
investigation, and incident root-cause analysis. Works alongside you
(the human operator) — reads manifests and logs, explains what it finds,
and asks permission before every `kubectl` command. Never mutates the
cluster or modifies project files.

---

### security-expert

**File:** `agents/security-expert.md`

A security research agent. Scans the entire project for all software dependencies,
researches CVEs and security concerns for each one via web search, fetches the
latest stable/LTS versions from official registries and vendor sites, and writes
a consolidated report to `tmp/sec_exp_research_summary.md`. Read-only against the
project — never modifies any source file.

---

### maydaylabs-dev

**File:** `agents/maydaylabs-dev.md`

A maydaylabs developer agent. Reads `tmp/plan_agent/proposal.md` and
implements the approved tasks — editing source files, manifests, Dockerfiles,
and frontend code within the project directory.

**Permitted:** Read/write/edit any file under the project root. Local builds
(`docker build`, `npm run build`, `tsc --noEmit`). Read-only kubectl
(`--dry-run=client`, `auth can-i`). Read-only shell (`ls`, `find`, `grep`).

**Blocked:** `./deploy-staging.sh`, `docker push`, `kubectl apply/delete/patch`
against staging, any `git` command, writes outside the project directory.

**Deploy handoff:** When all tasks are complete the agent outputs a
"Ready for staging" section listing all changed files and the exact manual
steps (deploy script, kubectl apply commands) for the user to run.

---

## Slash Commands (`commands/`)

### /k8s-studyguide-plan

**File:** `commands/k8s-studyguide-plan.md`
**Usage:** `/k8s-studyguide-plan`

Reads all 50 `debrief.md` files across `worlds/` and produces the full planned
content for `master_k8s_studyguide.md`. Plan-only — never writes files. Run
this to regenerate the study guide plan after debrief files are updated.
