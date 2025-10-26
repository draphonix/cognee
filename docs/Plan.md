# Cognee GCP Production Deployment Plan

**Document Version:** 1.0  
**Last Updated:** October 21, 2025  
**Owner:** Infrastructure Team  
**Status:** Planning

---

## Table of Contents

1. [Executive Summary](#executive-summary)
2. [Architecture Overview](#architecture-overview)
3. [Component Specifications](#component-specifications)
4. [Terraform Module Structure](#terraform-module-structure)
5. [Implementation Phases](#implementation-phases)
6. [Security & Compliance](#security--compliance)
7. [Migration Strategy](#migration-strategy)
8. [Monitoring & Operations](#monitoring--operations)
9. [Cost Estimation](#cost-estimation)
10. [Risks & Mitigations](#risks--mitigations)
11. [Future Enhancements](#future-enhancements)

---

## Executive Summary

### Objective
Deploy Cognee to Google Cloud Platform (GCP) with a production-ready, secure, and scalable infrastructure managed entirely through Terraform.

### Recommended Architecture
- **Compute:** GKE Autopilot (private nodes, public control plane with authorized networks)
- **Database:** Cloud SQL PostgreSQL (HA) with pgvector extension + **PgBouncer connection pooling**
- **Graph Storage:** Kuzu (embedded) on Persistent Disk (single replica - scale-out path: Neo4j)
- **File Storage:** **GCS buckets with signed URLs** (preferred over local filesystem)
- **Load Balancing:** L4 LoadBalancer (initial) → HTTPS Load Balancer with managed certificates + **Cloud Armor WAF**
- **Security:** Workload Identity, Secret Manager, **VPC Service Controls**, **Binary Authorization**, private networking
- **Networking:** VPC-native with **Private Service Connect**, Cloud NAT for egress

### Timeline Estimate
- **Simple Path:** 1-2 days (L) - Core infrastructure + basic app deployment
- **Advanced Path:** 3+ days (XL) - With managed Neo4j, multi-env CI/CD, full SRE guardrails

### Initial Configuration (No Domain Required)
- Start with 1 API replica (Kuzu file-based limitations)
- **Access Mode:** HTTP via L4 LoadBalancer with IP allowlisting (upgrade to HTTPS when domain available)
- Cloud SQL: db-custom-2-7680 (2 vCPU, 7.5 GB RAM), **ZONAL** (upgrade to REGIONAL HA later)
- **Storage:** Persistent Disk (RWO) instead of Filestore (save ~$200/mo)
- GKE Autopilot: Regional cluster in 2-3 zones, **public control plane with authorized networks**
- Region: asia-southeast1 (Singapore - nearest to Vietnam)

---

## Architecture Overview

### High-Level Architecture Diagram

```
Internet (Allowed IPs only)
   │
   ▼
[L4 LoadBalancer - HTTP]
   │ (Regional Static IP + Source IP Allowlisting)
   │ (Upgradeable to HTTPS Ingress when domain available)
   ▼
[GKE Autopilot Cluster]
   │ (Public control plane with authorized networks)
   │
   ├─► [cognee-api Deployment]
   │      │ (1 replica initially)
   │      │
   │      ├─► [Cloud SQL PostgreSQL]
   │      │      │ (Private IP, ZONAL)
   │      │      └─► Relational DB + pgvector
   │      │
   │      ├─► [Persistent Disk Volume]
   │      │      │ (RWO, 50GB-100GB)
   │      │      ├─► /data/system (Kuzu graph DB)
   │      │      └─► /data/storage (File storage)
   │      │
   │      └─► [Secret Manager]
   │             └─► DB credentials, API keys, user secrets
   │
   └─► [Cloud NAT]
          └─► Egress to LLM providers (OpenAI, Anthropic, etc.)

Monitoring:
- Cloud Logging
- Cloud Monitoring
- Uptime Checks
- Alert Policies

CI/CD:
- Artifact Registry (Docker images)
- Cloud Build / GitHub Actions
```

### Application Components

Based on codebase analysis, Cognee consists of:

1. **Backend API** (FastAPI)
   - Main application: `cognee.api.client:app`
   - Served by gunicorn/uvicorn
   - Runs Alembic migrations on startup (`entrypoint.sh`)
   - **Connection Pooling:** PgBouncer sidecar (transaction mode)

2. **Data Layers**
   - **Relational DB:** SQLite (default) → PostgreSQL (production)
   - **Vector DB:** LanceDB file-based (default) → pgvector (production)
   - **Graph DB:** Kuzu embedded (default) → Future: Neo4j (scale-out)
   - **File Storage:** Local filesystem → **GCS buckets with signed URLs (recommended)** or Persistent Disk

3. **Optional Components**
   - **Frontend:** Next.js (cognee-frontend/)
   - **MCP Server:** Model Context Protocol server (cognee-mcp/)

4. **Health Checks**
   - `/health` - Basic health check
   - `/health/detailed` - Checks all data layer connections

5. **Observability**
   - Structured JSON logging → Cloud Logging
   - OpenTelemetry → Cloud Trace & Cloud Monitoring
   - **SLOs:** p95 latency, availability, error rate

---

## Component Specifications

### 1. Google Kubernetes Engine (GKE)

**Configuration:**
```hcl
Type: Autopilot
Region: asia-southeast1 (Singapore)
Zones: 3 (multi-zone HA)
Network: VPC-native with secondary ranges
Control Plane: Public endpoint with authorized networks (your IPs)
Workload Identity: Enabled
Release Channel: Regular
IP Allocation Policy: VPC-native with secondary ranges
```

**Rationale:**
- Autopilot reduces operational overhead (Google manages nodes)
- Public control plane with authorized networks allows kubectl access without bastion (can switch to private later)
- Multi-zone provides high availability
- Workload Identity enables secure GCP service access

**Additional Security:**
```hcl
enable_binary_authorization = true
enable_shielded_nodes = true  # Enabled by default in Autopilot
deletion_protection = true
```

### 2. Cloud SQL PostgreSQL

**Configuration:**
```hcl
Engine: PostgreSQL 15 or 16
Tier: db-custom-2-7680 (start small, scale up)
High Availability: ZONAL (upgrade to REGIONAL later for cost savings)
Network: Private IP only (VPC peering)
Storage: 20 GB SSD (auto-scaling enabled)
Backups: Automated daily + Point-in-Time Recovery (PITR)
Extensions: pgvector (for vector embeddings)
```

**Databases & Users:**
- Database: `cognee_db`
- User: `cognee` (requires `cloudsqlsuperuser` role for pgvector extension creation)
- Password: Stored in Secret Manager

**Rationale:**
- Consolidates relational + vector storage
- Managed service reduces maintenance
- Private IP prevents public exposure
- ZONAL initially saves cost (~40%), upgrade to REGIONAL HA when needed

**Critical: Connection Pooling Required**
- Deploy **PgBouncer** as sidecar container (transaction mode)
- Without pooling, connection exhaustion is high risk when scaling
- Default max_connections: 200 → Monitor and tune
- PgBouncer configuration:
  ```
  pool_mode = transaction
  default_pool_size = 25
  max_client_connections = 500
  max_db_connections = 100
  ```

### 3. File Storage

**Recommended: Cloud Storage (GCS) - Production Best Practice**
```hcl
Type: GCS Regional or Dual-Region bucket
Access: Signed URLs for client upload/download
Kuzu Storage: Persistent Disk (PD) - single writer only
Mount Points:
  - /data/system (Kuzu DB) - Persistent Disk RWO
  - User files → GCS bucket (avoids app egress costs)
```

**Rationale:**
- **GCS for user files:** Lower cost, higher durability, avoids egress through app
- **Signed URLs:** Direct client-to-GCS upload/download (reduce app load)
- **Persistent Disk for Kuzu:** File-based DB requires block storage
- Single replica limitation due to Kuzu's file-locking behavior

**Alternative: Persistent Disk for Both (Cost-Optimized)**
```hcl
Type: Persistent Disk (GCE PD)
Access Mode: RWO (ReadWriteOnce)
Capacity: 50-100 GB (adjustable)
Storage Class: pd-balanced (Regional SSD)
Mount Points:
  - /data/system (SYSTEM_ROOT_DIRECTORY - Kuzu DB files)
  - /data/storage (DATA_ROOT_DIRECTORY - User files)
```

**Limitation:** Single replica only; no horizontal scaling until migrating to:
- **Graph:** Neo4j Aura or self-hosted cluster
- **Files:** GCS with signed URLs

### 4. Artifact Registry

**Configuration:**
```hcl
Format: Docker
Repository: cognee
Region: Same as GKE cluster
```

**Images:**
- `cognee-backend:${GIT_SHA}`
- `cognee-frontend:${GIT_SHA}` (optional)
- `cognee-mcp:${GIT_SHA}` (optional)

### 5. Networking

**VPC Configuration:**
```hcl
VPC: cognee-vpc
Subnets:
  - Primary: 10.0.0.0/20 (nodes)
  - Secondary: 10.1.0.0/16 (pods)
  - Secondary: 10.2.0.0/16 (services)

Cloud SQL Private IP Range: 10.3.0.0/16
Cloud NAT: Enabled for egress
```

**Firewall Rules:**
- Default deny ingress
- Allow health checks from Google Load Balancer
- Allow egress to LLM providers

**Private Service Connect:**
```hcl
# Access Google APIs via private endpoints
Private access to:
  - restricted.googleapis.com (GCS, Secret Manager)
  - Cloud SQL via private IP
  - Artifact Registry via private endpoint
```

**VPC Service Controls (Phase 2 - Enhanced Security):**
- Security perimeter around project
- Restrict data exfiltration
- Enforce private connectivity only

### 6. Security (Secrets & IAM)

**Secret Manager Secrets:**
```
cognee-db-password
cognee-default-user-email
cognee-default-user-password
cognee-llm-api-keys (OpenAI, Anthropic, etc.)
cognee-sentry-dsn (optional)
```

**Workload Identity Setup:**
- Kubernetes Service Account: `cognee-api` (namespace: `cognee`)
- Google Service Account: `cognee-api@PROJECT.iam.gserviceaccount.com`
- Bindings (least privilege - no Editor/Owner roles):
  - `roles/secretmanager.secretAccessor` on specific secrets only
  - `roles/cloudsql.client` (for Cloud SQL Auth Proxy)
  - `roles/storage.objectAdmin` on specific GCS buckets only (if using GCS)
  - `roles/monitoring.metricWriter` (for custom metrics)

**IAM Best Practices:**
- No service account key exports (use Workload Identity)
- Separate service accounts per component
- Audit logs enabled for IAM changes
- Regular access reviews (quarterly)

### 7. Load Balancing & Ingress

**Phase 1: L4 LoadBalancer (No Domain Required)**
```hcl
Type: Service type LoadBalancer (L4)
Protocol: HTTP on port 80
IP: Regional static IP in asia-southeast1
Security: loadBalancerSourceRanges (IP allowlisting)
Access: http://<STATIC_IP>
```

**Rationale:**
- No domain or TLS certificate required initially
- IP allowlisting restricts access to authorized IPs only
- Simple, fast deployment
- Easy upgrade path to HTTPS when domain available

**Phase 2: HTTPS Ingress (When Domain Available)**
```hcl
Type: GKE Ingress (creates HTTPS Load Balancer)
Certificate: Google-managed (ManagedCertificate CRD)
IP: Global static IP
Domain: api.cognee.yourdomain.com
HTTP → HTTPS redirect: Enabled
Cloud Armor: Enabled (rate limiting, OWASP rules, DDoS protection)
```

**Cloud Armor Security Policy:**
```hcl
Rules:
  - Rate limiting: 100 requests/minute per IP
  - Ban duration: 10 minutes on exceed
  - OWASP ModSecurity Core Rule Set
  - Geo-based blocking (optional)
  - Adaptive protection (ML-based DDoS)
```

**Toggle Variable:**
- `ingress_mode = "l4"` (Phase 1: HTTP LoadBalancer)
- `ingress_mode = "https"` (Phase 2: HTTPS Ingress with domain)

---

## Terraform Module Structure

### Directory Layout

```
terraform/
├── modules/
│   ├── project_services/
│   │   └── main.tf              # Enable GCP APIs
│   ├── artifact_registry/
│   │   ├── main.tf              # Docker repository
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── network/
│   │   ├── main.tf              # VPC, subnets, NAT
│   │   ├── cloud_sql_peering.tf # Private Service Connect
│   │   ├── static_ips.tf        # Regional + Global IPs
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── gke_autopilot/
│   │   ├── main.tf              # GKE cluster with authorized networks
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── sql/
│   │   ├── main.tf              # Cloud SQL instance, DB, user
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── iam/
│   │   ├── main.tf              # Workload Identity bindings
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── secrets/
│   │   ├── main.tf              # Secret Manager secrets
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── k8s_app/
│   │   ├── main.tf              # K8s resources
│   │   ├── namespace.tf
│   │   ├── storage.tf           # PVC with PD + GCS bucket
│   │   ├── secrets.tf           # SecretProviderClass (CSI)
│   │   ├── deployment.tf        # Cognee API deployment
│   │   ├── pgbouncer.tf         # PgBouncer sidecar/deployment
│   │   ├── service_l4.tf        # L4 LoadBalancer (ingress_mode=l4)
│   │   ├── ingress_https.tf     # HTTPS Ingress (ingress_mode=https)
│   │   ├── backendconfig.tf     # Cloud Armor integration
│   │   ├── hpa.tf               # HorizontalPodAutoscaler
│   │   ├── pdb.tf               # PodDisruptionBudget
│   │   ├── jobs.tf              # Migration jobs
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── gcs_storage/
│   │   ├── main.tf              # GCS buckets for file storage
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── security/
│   │   ├── vpc_sc.tf            # VPC Service Controls (optional)
│   │   ├── binary_auth.tf       # Binary Authorization policy
│   │   ├── variables.tf
│   │   └── outputs.tf
│   └── monitoring/
│       ├── main.tf              # Uptime checks, alerts
│       ├── slos.tf              # Service Level Objectives
│       ├── dashboards.tf        # Custom dashboards
│       ├── variables.tf
│       └── outputs.tf
│
└── envs/
    ├── prod/
    │   ├── main.tf              # Root module for production
    │   ├── backend.tf           # GCS backend config
    │   ├── terraform.tfvars
    │   └── outputs.tf
    └── staging/
        ├── main.tf
        ├── backend.tf
        ├── terraform.tfvars
        └── outputs.tf
```

### Module Dependencies

```
project_services (enable APIs)
    ↓
artifact_registry + network (VPC, NAT, static IPs)
    ↓
gke_autopilot + sql + secrets
    ↓
iam (Workload Identity)
    ↓
k8s_app (deployments, L4 service or HTTPS ingress)
    ↓
monitoring
```

### Key Variables (terraform.tfvars)

```hcl
# Global
project_id      = "cognee-prod"
region          = "asia-southeast1"
environment     = "prod"

# Network
vpc_cidr              = "10.0.0.0/20"
pods_cidr             = "10.1.0.0/16"
services_cidr         = "10.2.0.0/16"
sql_private_ip_range  = "10.3.0.0/16"

# GKE
gke_zones                  = ["asia-southeast1-a", "asia-southeast1-b", "asia-southeast1-c"]
gke_authorized_networks    = ["YOUR_OFFICE_IP/32"]  # Replace with your IP
gke_public_control_plane   = true

# Cloud SQL
sql_tier                = "db-custom-2-7680"
sql_availability_type   = "ZONAL"  # REGIONAL for HA later
sql_disk_size           = 20
sql_database_name       = "cognee_db"
sql_user_name           = "cognee"

# Storage
storage_type            = "gcs_and_pd"  # "pd" (all local) or "gcs_and_pd" (recommended)
kuzu_disk_size_gb       = 100           # Persistent Disk for Kuzu
storage_class           = "pd-balanced"
gcs_bucket_location     = "ASIA"        # Regional or dual-region
gcs_lifecycle_enabled   = true          # Move to Nearline after 90 days

# Load Balancing
ingress_mode            = "l4"  # "l4" or "https"
allowed_source_ips      = ["YOUR_OFFICE_IP/32"]  # For L4 LoadBalancer

# Application
app_image              = "asia-southeast1-docker.pkg.dev/cognee-prod/cognee/cognee-backend"
replicas               = 1

# Domain (when available, for ingress_mode="https")
app_domain             = ""  # Set when domain available
frontend_domain        = ""  # Set when domain available

# Secrets (references, not values)
secrets_to_create = [
  "cognee-db-password",
  "cognee-default-user-email",
  "cognee-default-user-password",
  "cognee-openai-api-key",
  "cognee-anthropic-api-key"
]
```

---

## Implementation Phases

### Phase 0: Prerequisites (Day 0)

**Tasks:**
- [ ] Create GCP project: `cognee-prod`
- [ ] Enable billing
- [ ] Set up Terraform Cloud or GCS backend for state
- [ ] Configure GitHub/Cloud Build integration
- [ ] Reserve static IPs:
  - [ ] Regional static IP (asia-southeast1) for L4 LoadBalancer
  - [ ] Global static IP (for future HTTPS Ingress when domain available)
- [ ] Identify your office/VPN IP address for allowlisting

**Deliverables:**
- GCP project ready
- Terraform backend configured
- Static IPs reserved
- Authorized IP addresses documented

---

### Phase 1: Core Infrastructure (Day 1)

**Tasks:**
- [ ] Initialize Terraform workspace
- [ ] Deploy `project_services` module (enable APIs)
- [ ] Deploy `artifact_registry` module
- [ ] Deploy `network` module (VPC, subnets, NAT, SQL peering, static IPs)
- [ ] Deploy `gke_autopilot` module (with authorized networks)
- [ ] Deploy `sql` module (Cloud SQL ZONAL instance, database, user with cloudsqlsuperuser role)
- [ ] Deploy `secrets` module (create secrets, populate manually)
- [ ] Deploy `iam` module (Workload Identity bindings)

**Validation:**
```bash
# Verify GKE cluster
gcloud container clusters get-credentials cognee-cluster --region asia-southeast1
kubectl get nodes

# Verify Cloud SQL
gcloud sql instances describe cognee-sql-instance

# Verify static IPs
gcloud compute addresses list --filter="region:asia-southeast1"
gcloud compute addresses list --global

# Verify secrets
gcloud secrets list | grep cognee

# Verify authorized networks on GKE
gcloud container clusters describe cognee-cluster --region asia-southeast1 --format="get(masterAuthorizedNetworksConfig)"
```

**Deliverables:**
- GKE cluster operational with authorized network access
- Cloud SQL ZONAL instance ready
- Static IPs reserved (regional and global)
- Secrets stored in Secret Manager

---

### Phase 2: Database Setup (Day 1-2)

**Tasks:**
- [ ] Create Kubernetes Job: `pgvector-setup` (runs as user with cloudsqlsuperuser role)
  ```sql
  CREATE EXTENSION IF NOT EXISTS vector;
  ```
- [ ] Grant necessary permissions to cognee user
  ```sql
  GRANT ALL PRIVILEGES ON DATABASE cognee_db TO cognee;
  ```
- [ ] **Deploy PgBouncer** as sidecar or separate deployment
- [ ] Configure connection pooling limits
- [ ] Run Alembic migrations (via Job or initial deployment)
- [ ] Verify database schema
- [ ] Create pgvector indexes (IVFFlat for balanced performance)
  ```sql
  CREATE INDEX ON embeddings USING ivfflat (embedding vector_cosine_ops)
  WITH (lists = 100);
  ```

**Validation:**
```bash
# Connect to Cloud SQL from GKE pod
kubectl run -it --rm psql-client --image=postgres:15 --restart=Never -- \
  psql -h <CLOUD_SQL_PRIVATE_IP> -U cognee -d cognee_db

# Check pgvector extension
\dx

# Verify tables and indexes
\dt
\di

# Test PgBouncer connection
kubectl port-forward -n cognee svc/pgbouncer 5432:5432
psql -h localhost -p 5432 -U cognee -d cognee_db
\dt
```

**Deliverables:**
- Database schema initialized
- pgvector extension enabled
- User permissions configured

---

### Phase 3: Application Deployment (Day 2)

**Tasks:**
- [ ] Build and push Docker image to Artifact Registry
  ```bash
  # Authenticate Docker
  gcloud auth configure-docker asia-southeast1-docker.pkg.dev
  
  # Build and push
  docker build -t asia-southeast1-docker.pkg.dev/cognee-prod/cognee/cognee-backend:v1.0.0 .
  docker push asia-southeast1-docker.pkg.dev/cognee-prod/cognee/cognee-backend:v1.0.0
  ```
- [ ] Deploy `gcs_storage` module (if using GCS for files)
  - [ ] Create GCS buckets (regional or dual-region)
  - [ ] Configure lifecycle policies
  - [ ] Set IAM bindings for service account
- [ ] Deploy `k8s_app` module with `ingress_mode="l4"`
  - Namespace: `cognee`
  - StorageClass + PVC (Persistent Disk for Kuzu only, ~100GB)
  - SecretProviderClass (Secret Manager CSI)
  - Deployment: `cognee-api` with PgBouncer sidecar
  - PodDisruptionBudget (minAvailable: 1 when scaling > 1)
  - HorizontalPodAutoscaler (if scaling enabled)
  - Service: L4 LoadBalancer with source IP allowlisting
- [ ] Wait for LoadBalancer IP assignment (2-5 minutes)
- [ ] Update environment variables with LoadBalancer IP and GCS bucket:
  - `CORS_ALLOWED_ORIGINS=http://<LB_IP>`
  - `UI_APP_URL=http://<LB_IP>`
  - `GCS_BUCKET_NAME=cognee-prod-files` (if using GCS)
- [ ] Redeploy with updated env vars
- [ ] Test GCS signed URL generation (if using GCS)

**Validation:**
```bash
# Check pods
kubectl get pods -n cognee

# Check service and get LoadBalancer IP
kubectl get svc -n cognee cognee-api-service -o wide
export LB_IP=$(kubectl get svc -n cognee cognee-api-service -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "LoadBalancer IP: $LB_IP"

# Check PVC
kubectl get pvc -n cognee

# Test health endpoint (from allowed IP)
curl http://$LB_IP/health
curl http://$LB_IP/health/detailed
```

**Deliverables:**
- Application running with 1 replica
- HTTP endpoint accessible from allowed IPs
- Health checks passing
- LoadBalancer IP documented

---

### Phase 4: Monitoring & Observability (Day 2-3)

**Tasks:**
- [ ] Deploy `monitoring` module with **SLOs**
  - [ ] Define Service Level Objectives:
    - [ ] **Availability:** 99.5% (3.6h downtime/month budget)
    - [ ] **Latency:** p95 < 500ms, p99 < 1000ms
    - [ ] **Error Rate:** < 1% of requests
  - [ ] Create Uptime Check: `/health` endpoint (from multiple regions)
  - [ ] Create Alert Policies:
    - [ ] **SLO burn rate alerts** (high burn: page, low burn: ticket)
    - [ ] High CPU/memory usage (GKE pods > 80%)
    - [ ] High database CPU (Cloud SQL > 70%)
    - [ ] **Database connections** (> 70% of max)
    - [ ] Database replication lag (if HA)
    - [ ] Disk space warnings (> 80%)
    - [ ] HTTP 5xx error rate spike
    - [ ] PgBouncer connection saturation
  - [ ] Set up notification channels (email, Slack, PagerDuty)
  - [ ] Create custom dashboards:
    - [ ] Golden signals (latency, traffic, errors, saturation)
    - [ ] Database performance (queries/sec, connections, replication)
    - [ ] Kuzu disk usage and I/O
- [ ] Configure structured logging (JSON format)
- [ ] Set up log-based metrics (error rates, slow queries, auth failures)
- [ ] Enable Cloud Trace for request tracing (OpenTelemetry)
- [ ] Configure Cloud Profiler for CPU/memory profiling

**Validation:**
```bash
# List uptime checks
gcloud monitoring uptime-checks list

# List alert policies
gcloud alpha monitoring policies list
```

**Deliverables:**
- Monitoring dashboards configured
- Alert policies active
- On-call runbooks documented

---

### Phase 5: CI/CD Pipeline (Day 2-3)

**Tasks:**
- [ ] Set up Cloud Build triggers or GitHub Actions
- [ ] Build pipeline:
  1. Lint & test
  2. Build Docker image
  3. Push to Artifact Registry (tag: `git-${SHORT_SHA}`)
  4. Update Terraform variable or K8s deployment image
- [ ] Deploy pipeline:
  1. Run Terraform plan
  2. Require manual approval (production)
  3. Terraform apply
  4. Run smoke tests

**Deliverables:**
- Automated build pipeline
- Automated deployment pipeline (with approval gate)

---

### Phase 6: Testing & Validation (Day 3-4)

**Tasks:**
- [ ] Functional Testing
  - [ ] Test API endpoints (CRUD operations)
  - [ ] Test vector search (pgvector)
  - [ ] Test graph queries (Kuzu)
  - [ ] Test file upload/download (via GCS signed URLs)
  - [ ] Test LLM integration (OpenAI, Anthropic)
  - [ ] Test PgBouncer connection pooling
- [ ] Performance Testing
  - [ ] Load test with realistic traffic to 2x expected peak (e.g., k6, Locust)
  - [ ] Monitor database query performance and connection pool usage
  - [ ] Check response times under load (verify p95 < 500ms)
  - [ ] Test concurrent users (watch connection count, PgBouncer stats)
  - [ ] Verify HPA scales pods appropriately
- [ ] Resilience Testing
  - [ ] Test pod restart (delete pod, watch recreation)
  - [ ] Test database failover (if REGIONAL HA) - measure RTO
  - [ ] Test node failure (cordon node, drain, watch rescheduling)
  - [ ] Test PgBouncer restart (verify graceful connection handling)
- [ ] **Backup & Restore Testing (CRITICAL)**
  - [ ] Verify automated backups are created
  - [ ] **Perform test restore to new Cloud SQL instance (monthly drill)**
  - [ ] Test Persistent Disk snapshot and restore
  - [ ] **Test Kuzu data integrity after restore**
  - [ ] Verify PITR works (restore to specific timestamp)
  - [ ] Document restore RTO/RPO achieved
- [ ] Security Testing
  - [ ] Test unauthorized access (should be blocked)
  - [ ] Verify IP allowlisting works
  - [ ] Test secret rotation without downtime
  - [ ] Verify Binary Authorization blocks unsigned images
  - [ ] Test Cloud Armor rate limiting (trigger ban, verify 429)
  - [ ] Scan for open ports and services

**Deliverables:**
- Test report with results
- Performance benchmarks (baseline metrics)
- **Restore runbook with tested procedures**
- Identified issues and remediation plan
- Load test results showing autoscaling behavior

---

### Phase 7: Production Launch (Day 4-5)

**Pre-Launch Checklist:**
- [ ] All tests passed
- [ ] **SLOs defined and alerts configured**
- [ ] Monitoring and alerting verified (test alerts work)
- [ ] **Backups configured and restore drill completed**
- [ ] Security controls in place (Binary Auth, Cloud Armor if HTTPS, VPC-SC optional)
- [ ] **Runbooks documented:**
  - [ ] Database failover procedure
  - [ ] Kuzu corruption recovery
  - [ ] Application rollback
  - [ ] Secret rotation
  - [ ] Scaling procedures
  - [ ] Incident response playbook
- [ ] Documentation complete (architecture diagrams, ADRs)
- [ ] Rollback plan documented and tested
- [ ] On-call rotation established
- [ ] **PgBouncer tested under load**
- [ ] **Error budget policy defined** (when to freeze deploys)

**Launch:**
- [ ] Final Terraform apply in production
- [ ] Announce maintenance window (if migrating from existing system)
- [ ] **Blue-green or canary deployment** (if possible)
- [ ] Migrate data (if applicable):
  - [ ] Use logical replication for near-zero downtime (PostgreSQL)
  - [ ] Snapshot and restore Kuzu data
  - [ ] Sync files to GCS
- [ ] Switch traffic to new infrastructure (gradual: 5% → 25% → 100%)
- [ ] Monitor SLO burn rate and golden signals
- [ ] **Monitor closely for 72 hours** (not just 24-48h)
- [ ] Address any issues immediately
- [ ] Keep rollback plan ready for first week

**Post-Launch:**
- [ ] Verify all services healthy
- [ ] Check logs for errors and unexpected patterns
- [ ] Review monitoring dashboards and SLO compliance
- [ ] **Verify first automated backup completed successfully**
- [ ] Collect feedback from users
- [ ] Schedule retrospective meeting
- [ ] Document lessons learned
- [ ] Update runbooks based on actual launch experience

**Deliverables:**
- Production system live
- Launch report with metrics (error rate, latency, SLO compliance)
- **Incident log** (even if no major incidents)
- Post-launch support plan
- Updated runbooks with real-world learnings

---

## Security & Compliance

### Security Best Practices

1. **Network Security**
   - Private GKE cluster (no public control plane)
   - Cloud SQL private IP only
   - Cloud NAT for controlled egress
   - VPC firewall rules (default deny)

2. **Identity & Access Management**
   - Workload Identity (no service account keys)
   - Least privilege IAM roles
   - Secret Manager for sensitive data
   - Cloud Audit Logs enabled

3. **Data Protection**
   - Cloud SQL automated backups (7-day retention)
   - Point-in-Time Recovery (PITR) enabled
   - Filestore snapshots (scheduled)
   - Encryption at rest (Google-managed keys)
   - Encryption in transit (TLS everywhere)

4. **Application Security**
   - CORS configured (`CORS_ALLOWED_ORIGINS`)
   - Authentication tokens (`AUTH_TOKEN_COOKIE_NAME`)
   - Default user credentials in Secret Manager
   - No secrets in environment variables or code
   - Container image scanning (Artifact Registry)

5. **Compliance Considerations**
   - Cloud Logging retention (90 days)
   - Audit logs for all API calls
   - Data residency controls (region selection)
   - GDPR/CCPA considerations for user data

### Security Checklist

- [ ] All secrets stored in Secret Manager
- [ ] No public IPs on Cloud SQL or GKE nodes
- [ ] Workload Identity configured (no SA keys)
- [ ] **L4 LoadBalancer restricted by source IP allowlisting** (upgrade to TLS when domain available)
- [ ] Container images scanned for vulnerabilities
- [ ] IAM roles follow least privilege
- [ ] GKE control plane access restricted by authorized networks
- [ ] Audit logging enabled for all services
- [ ] Backup and restore procedures tested
- [ ] Incident response plan documented
- [ ] Default admin credentials rotated after first login

---

## Deployment Strategy

### Fresh Deployment (Greenfield)

Since this is a fresh deployment with no existing data to migrate:

**Steps:**

1. **Deploy Infrastructure** (Phase 1)
   - Provision GKE, Cloud SQL, Filestore, networking
   - Create secrets in Secret Manager

2. **Initialize Database** (Phase 2)
   - Create PostgreSQL database: `cognee_db`
   - Enable pgvector extension
   - Run Alembic migrations: `alembic upgrade head`

3. **Deploy Application** (Phase 3)
   - Build and push Docker image to Artifact Registry
   - Deploy Kubernetes resources (deployment, service, ingress)
   - Wait for managed certificate provisioning

4. **Bootstrap System** (Phase 3)
   - Application auto-creates default user on first start (from env vars)
   - Verify health endpoints: `/health` and `/health/detailed`

5. **Verification** (Phase 6)
   - Run smoke tests (add data, cognify, search)
   - Monitor logs and metrics
   - Confirm all data layers operational

6. **Go Live**
   - Update DNS to point to Load Balancer IP
   - Enable monitoring alerts
   - Begin production usage

---

## Monitoring & Operations

### Key Metrics to Monitor

#### Application Metrics
- **Request Rate:** Requests per second
- **Error Rate:** 4xx and 5xx responses
- **Latency:** p50, p95, p99 response times
- **Health Check Status:** `/health` endpoint availability

#### Infrastructure Metrics
- **GKE:**
  - Pod CPU/memory utilization
  - Pod restart count
  - Node availability
- **Cloud SQL:**
  - CPU utilization (target: < 70%)
  - Memory utilization
  - Disk utilization (auto-scaling enabled)
  - Connection count (target: < 80% of max)
  - Replication lag (HA setup)
- **Filestore:**
  - Disk utilization
  - IOPS and throughput
- **Load Balancer:**
  - Request count
  - Backend latency
  - 5xx error rate

### Dashboards

**Cloud Monitoring Dashboard:**
- Overview: Request rate, error rate, latency
- GKE: Pod status, resource utilization
- Cloud SQL: CPU, memory, connections, queries/sec
- Filestore: Disk usage, IOPS
- Alerts: Active incidents

**Optional: Grafana + Prometheus**
- Deploy Prometheus Operator on GKE
- Custom application metrics (if instrumented)
- Business metrics (cognify operations, searches)

### Alerts

| Alert | Condition | Severity | Action |
|-------|-----------|----------|--------|
| API Down | Health check fails 3 consecutive times | Critical | Page on-call |
| High Error Rate | 5xx errors > 5% for 5 minutes | Critical | Page on-call |
| High Latency | p95 latency > 2s for 10 minutes | Warning | Investigate |
| Pod Restart Loop | Pod restarts > 3 in 10 minutes | Critical | Check logs |
| SQL CPU High | CPU > 80% for 15 minutes | Warning | Consider scaling |
| SQL Disk Full | Disk > 85% capacity | Warning | Expand disk |
| SQL Connection Limit | Connections > 80% max | Warning | Check connection pooling |

### Runbooks

#### Incident: High API Latency

1. Check Cloud Monitoring dashboard for spike in latency
2. Identify slow component:
   - Cloud SQL: Check slow query logs
   - Filestore: Check IOPS limits
   - External LLM: Check provider status
3. Temporary mitigation:
   - Scale Cloud SQL vertically (increase machine type)
   - Add read replicas if read-heavy
4. Long-term fix:
   - Optimize queries (add indexes)
   - Implement caching layer (Redis)
   - Scale application horizontally (if Kuzu bottleneck resolved)

#### Incident: Pod CrashLoopBackOff

1. Check pod logs: `kubectl logs -n cognee <pod-name> --previous`
2. Common causes:
   - Database connection failure (check Cloud SQL status, credentials)
   - Missing secrets (verify Secret Manager CSI mount)
   - Filestore mount failure (check CSI driver, PVC status)
   - Alembic migration failure (check migration logs)
3. Resolution:
   - Fix root cause
   - Restart deployment: `kubectl rollout restart deployment/cognee-api -n cognee`

#### Incident: Database Connection Pool Exhausted

1. Check Cloud SQL connections: `gcloud sql operations list --instance=cognee-sql-instance`
2. Identify source of connection leak:
   - Check application logs for connection errors
   - Review connection pooling configuration
3. Temporary mitigation:
   - Restart application pods to reset connections
   - Increase `max_connections` on Cloud SQL (requires restart)
4. Long-term fix:
   - Implement connection pooling (e.g., PgBouncer)
   - Fix application code leaking connections

#### Procedure: Rolling Back a Deployment

1. Identify last known good version:
   ```bash
   kubectl rollout history deployment/cognee-api -n cognee
   ```
2. Rollback to previous version:
   ```bash
   kubectl rollout undo deployment/cognee-api -n cognee
   ```
3. Or rollback to specific revision:
   ```bash
   kubectl rollout undo deployment/cognee-api -n cognee --to-revision=<N>
   ```
4. Verify pods are healthy:
   ```bash
   kubectl get pods -n cognee
   kubectl logs -n cognee <pod-name>
   ```
5. Test health endpoint:
   ```bash
   curl https://api.cognee.yourdomain.com/health
   ```

#### Procedure: Scaling Cloud SQL Vertically

1. Update Terraform variable: `sql_tier = "db-custom-4-15360"` (4 vCPU, 15 GB)
2. Run Terraform plan:
   ```bash
   cd terraform/envs/prod
   terraform plan
   ```
3. Apply (causes brief downtime ~2-5 minutes):
   ```bash
   terraform apply
   ```
4. Verify instance is healthy:
   ```bash
   gcloud sql instances describe cognee-sql-instance
   ```

#### Procedure: Database Backup & Restore

**Manual Backup:**
```bash
gcloud sql backups create --instance=cognee-sql-instance
```

**List Backups:**
```bash
gcloud sql backups list --instance=cognee-sql-instance
```

**Restore from Backup:**
```bash
# Restore to same instance (careful: overwrites data)
gcloud sql backups restore <BACKUP_ID> --backup-instance=cognee-sql-instance

# Or restore to new instance for testing (RECOMMENDED)
gcloud sql backups restore <BACKUP_ID> --backup-instance=cognee-sql-instance --restore-instance=cognee-sql-restore
```

**Point-in-Time Recovery:**
```bash
gcloud sql instances clone cognee-sql-instance cognee-sql-pitr \
  --point-in-time='2025-10-20T10:00:00.000Z'
```

**Kuzu Backup & Restore:**
```bash
# Snapshot Persistent Disk
gcloud compute disks snapshot cognee-kuzu-disk \
  --snapshot-names=kuzu-backup-$(date +%Y%m%d-%H%M%S) \
  --zone=asia-southeast1-a

# List snapshots
gcloud compute snapshots list --filter="name~kuzu-backup"

# Restore from snapshot (create new disk)
gcloud compute disks create cognee-kuzu-restored \
  --source-snapshot=kuzu-backup-20251023-120000 \
  --zone=asia-southeast1-a \
  --type=pd-balanced

# Update PVC to use restored disk (requires pod restart)
```

**CRITICAL: Monthly Restore Drill**
- Schedule: First Sunday of each month
- Restore both Cloud SQL and Kuzu to staging
- Verify data integrity and application functionality
- Measure and document RTO (Recovery Time Objective)
- Update runbooks based on findings

---

## Cost Estimation

### Monthly Cost Breakdown (Estimated)

| Service | Configuration | Estimated Cost (USD) |
|---------|--------------|---------------------|
| **GKE Autopilot** | 2 vCPU, 4 GB RAM (avg) | $70 - $100 |
| **Cloud SQL** | db-custom-2-7680, ZONAL, 20 GB SSD | $90 - $120 |
| **Persistent Disk** | 100 GB pd-balanced (Kuzu only) | $10 - $15 |
| **GCS Storage** | 100 GB regional, Class A/B ops | $2 - $10 |
| **Load Balancer** | L4, 1 forwarding rule | $18 - $25 |
| **Cloud NAT** | 1 gateway, reduced egress (GCS direct) | $30 - $50 |
| **Networking** | Inter-zone traffic, reduced egress | $10 - $30 |
| **Secret Manager** | 5 secrets, ~100 access/day | < $1 |
| **Artifact Registry** | 10 GB storage, moderate traffic | $1 - $5 |
| **Logging & Monitoring** | 10 GB logs/month | $5 - $20 |
| **Cloud Armor** | 1 policy, moderate traffic | $5 - $15 |
| **PgBouncer** | Included in GKE pod resources | $0 |
| **LLM API Costs** | OpenAI, Anthropic (variable) | $100 - $1000+ |
| **Total (Infrastructure)** | | **~$241 - $406/month** |
| **Total (with LLM)** | | **~$341 - $1406+/month** |

**Savings vs. Original Plan:**
- ZONAL SQL vs REGIONAL HA: Save ~$60-80/month
- GCS + Small PD vs Large Filestore: Save ~$180-195/month
- Reduced Cloud NAT egress (GCS direct): Save ~$20-30/month
- **Total Monthly Savings: ~$260-305/month (~60% reduction)**

**Cost Optimization Impact:**
- Using GCS with signed URLs reduces app egress costs
- PgBouncer prevents over-provisioning Cloud SQL connections
- Right-sized pod requests in Autopilot (be precise)
- Structured logging with sampling reduces log volume

### Cost Optimization Strategies

1. **Committed Use Discounts**
   - Purchase 1-year or 3-year CUDs for GKE and Cloud SQL (save 20-50%)

2. **Right-Sizing**
   - Start small (db-custom-2-7680) and scale based on actual usage
   - Monitor CPU/memory utilization and adjust

3. **Filestore Alternatives**
   - Consider GCS FUSE (cheaper for infrequent access)
   - Or migrate graph DB to Neo4j Aura (pay-per-use)

4. **Logging & Monitoring**
   - Reduce log retention from 90 days to 30 days
   - Exclude verbose logs (e.g., debug level in production)

5. **Network Optimization**
   - Deploy all resources in same region to reduce egress
   - Use private IPs everywhere

6. **Reserved Capacity**
   - For predictable workloads, use preemptible VMs (not available in Autopilot, but consider Standard GKE)

7. **Scheduled Scaling**
   - Scale down non-production environments outside business hours

### Cost Monitoring

- Set up Budget Alerts:
  - Alert at 50%, 80%, 100% of monthly budget
  - Notification channels: Email, Slack
- Use Cloud Billing Reports to track costs by service and label
- Tag all resources with `environment=prod`, `project=cognee`, `cost-center=engineering`

---

## Risks & Mitigations

### Technical Risks

| Risk | Impact | Probability | Mitigation |
|------|--------|-------------|------------|
| **Kuzu Single-Writer Limitation** | Cannot scale horizontally; bottleneck | High | **CRITICAL:** Accept 1 replica or migrate to Neo4j/GCS strategy; document limitation clearly |
| **Kuzu File Corruption** | Data loss, crash recovery issues | Medium | Regular snapshots; preStop hooks for graceful shutdown; integrity checks; test restore monthly |
| **HTTP without TLS (Phase 1)** | Credentials exposed in transit | Medium | Restrict to allowed IPs only; rotate admin creds; upgrade to HTTPS quickly |
| **Cloud SQL Connection Exhaustion** | API requests fail; cascading failure | High | **Deploy PgBouncer immediately**; monitor connections < 70%; HPA with connection limits |
| **Backups Not Restorable** | False sense of security; data loss | High | **Monthly restore drills mandatory**; automate restore tests; alert on backup failures |
| **pgvector Extension Permission** | Deployment fails | Medium | Ensure cognee user has cloudsqlsuperuser role before deployment; test in staging |
| **Vector Index Build Locks** | Long maintenance windows; app blocked | Medium | Build indexes offline or on shadow tables; schedule maintenance windows; monitor bloat |
| **Large File Uploads via App** | High egress costs; app saturation | Medium | **Use GCS signed URLs for direct upload**; validate size/type; rate limit uploads |
| **Cost Overrun** | Budget exceeded | Low | Set budget alerts at 50/80/100%; monitor daily; right-size resources; use committed use discounts |
| **LLM Provider Outage** | Core functionality degraded | Medium | Implement fallback providers; cache responses; circuit breaker pattern |
| **Secret Exposure in Logs** | Security breach | Medium | Structured logging with redaction; no SA keys; audit log access; Secret Manager only |
| **Single Zone SQL Failure (ZONAL)** | Database downtime 2-5 min | Medium | Automated backups + PITR; monitor failover; upgrade to REGIONAL HA when required |
| **No Workload Identity** | Service account key exposure | High | **Use Workload Identity only**; never export SA keys; enforce org policy |
| **Unsigned Container Images** | Supply chain attack | Medium | **Enable Binary Authorization**; require signed images; scan for vulnerabilities |

### Operational Risks

| Risk | Impact | Probability | Mitigation |
|------|--------|-------------|------------|
| **Insufficient Monitoring** | Incidents detected late | Medium | **Define SLOs and burn-rate alerts**; test alerting; multi-region uptime checks |
| **Lack of Runbooks** | Slow incident resolution; downtime | High | **Document runbooks during deployment**; conduct tabletop exercises; test procedures |
| **Team Knowledge Gaps** | Cannot maintain infrastructure | Medium | Conduct knowledge transfer; maintain up-to-date docs; pair on operations |
| **No Disaster Recovery Plan** | Data loss in catastrophic failure | Medium | **Test backup/restore monthly**; document DR procedures; measure RTO/RPO |
| **Alert Fatigue** | Real incidents missed | Medium | Tune alert thresholds; use SLO burn rates; route by severity |
| **Deploy Freeze Ignored** | Break production during high burn | Low | Automate freeze policy; require override approval; feature flags |
| **Untested Rollback** | Cannot recover from bad deploy | Medium | Test rollback in staging; document procedure; keep N-1 version ready |

---

## Operational Runbooks

### Runbook: Database Failover (REGIONAL HA)

**When:** Primary Cloud SQL instance fails or manual failover needed

**Steps:**
1. Verify failover occurred automatically (check Cloud SQL console)
2. Check application logs for connection errors (should reconnect via PgBouncer)
3. Verify DNS/private IP resolves to new primary
4. Monitor replication lag (should be 0 after failover)
5. Check for any failed transactions during failover window
6. Alert on-call if failover takes > 2 minutes

**Expected RTO:** 30-120 seconds for automatic failover

---

### Runbook: Kuzu Corruption Recovery

**Symptoms:** Graph queries fail, file corruption errors, pod crash loop

**Steps:**
1. Stop all write operations (scale deployment to 0 replicas)
2. Check recent snapshot availability:
   ```bash
   gcloud compute snapshots list --filter="name~kuzu-backup" --sort-by=~creationTimestamp
   ```
3. Create new PVC from latest healthy snapshot
4. Update deployment to use new PVC
5. Scale deployment back to 1 replica
6. Verify graph queries work
7. Run integrity check queries
8. Document data loss window (time between snapshot and failure)

**Expected RTO:** 10-30 minutes (depending on disk size)

---

### Runbook: Application Rollback

**When:** Bad deployment causes errors, performance degradation, or SLO burn

**Steps:**
1. Identify last known good revision:
   ```bash
   kubectl rollout history deployment/cognee-api -n cognee
   ```
2. Rollback to previous version:
   ```bash
   kubectl rollout undo deployment/cognee-api -n cognee
   ```
3. Monitor rollout status:
   ```bash
   kubectl rollout status deployment/cognee-api -n cognee
   ```
4. Verify health endpoint returns 200
5. Check error rate returns to baseline
6. If rollback fails, scale to 0 and redeploy last known good image manually

**Expected RTO:** 2-5 minutes

---

### Runbook: Cloud SQL Connection Exhaustion

**Symptoms:** Connection timeout errors, "too many connections" errors

**Steps:**
1. Check current connection count:
   ```sql
   SELECT count(*) FROM pg_stat_activity WHERE state = 'active';
   ```
2. Check PgBouncer stats:
   ```bash
   kubectl exec -it -n cognee <pgbouncer-pod> -- psql -p 6432 -U pgbouncer pgbouncer
   SHOW POOLS;
   SHOW CLIENTS;
   ```
3. If PgBouncer saturated, scale PgBouncer pods
4. If Cloud SQL saturated:
   - Kill idle connections: `SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE state = 'idle' AND state_change < now() - interval '10 minutes';`
   - Increase Cloud SQL tier (requires downtime)
   - Reduce app connection pool size
5. Restart app pods to reset connection pools
6. Monitor connection count for 30 minutes

---

### Runbook: High SLO Burn Rate

**When:** Alert fires indicating error budget will exhaust quickly

**Steps:**
1. Check dashboards for root cause (errors, latency, saturation)
2. Review recent changes (deploys, config changes, traffic spikes)
3. If caused by recent deploy → Rollback immediately
4. If caused by external dependency (LLM API) → Enable circuit breaker, increase timeouts
5. If caused by database → Check slow query log, kill long-running queries
6. If caused by traffic spike → Verify HPA scaling, manually scale if needed
7. **Implement deploy freeze** until burn rate returns to normal
8. Post-incident review after resolution

---

## Future Enhancements

### Phase 8: Upgrade to HTTPS with Domain

**When to Consider:**
- Domain is acquired and DNS is configured
- Need to expose API to external users or partners
- Security compliance requires TLS encryption

**Steps:**
1. **Acquire Domain**
   - Purchase domain from registrar
   - Configure DNS to point to Google Cloud DNS

2. **Update Terraform Configuration**
   ```hcl
   ingress_mode = "https"
   app_domain = "api.cognee.yourdomain.com"
   frontend_domain = "app.cognee.yourdomain.com"
   ```

3. **Deploy HTTPS Ingress**
   - Terraform will create GKE Ingress with ManagedCertificate
   - Wait 5-15 minutes for certificate provisioning
   - Update DNS A record to global static IP

4. **Update Application Configuration**
   ```bash
   CORS_ALLOWED_ORIGINS=https://api.cognee.yourdomain.com
   UI_APP_URL=https://app.cognee.yourdomain.com
   # Re-enable Secure flag on auth cookies
   ```

5. **Redeploy Application**
   - Apply Terraform changes
   - Test HTTPS endpoint
   - Verify certificate is valid

**Cost Impact:** Minimal (~$5/month for global load balancer vs regional)

---

### Phase 9: Neo4j Migration (Optional, for Scale-Out)

**When to Consider:**
- API requires > 1 replica due to traffic
- Graph write concurrency becomes bottleneck
- Multi-region deployment needed

**Approach:**
- Provision Neo4j AuraDB (managed) or deploy on GKE with Helm
- Update environment: `GRAPH_DATABASE_PROVIDER=neo4j`
- Migrate Kuzu data to Neo4j (one-time migration script)
- Remove Filestore dependency for graph storage
- Scale API replicas to 3+

**Cost Impact:** ~$200-$500/month for managed Neo4j

---

### Phase 10: Upgrade to REGIONAL HA Cloud SQL

**When to Consider:**
- Production traffic requires higher uptime SLA
- Single-zone failures are unacceptable
- Business impact of database downtime is high

**Steps:**
1. **Update Terraform Configuration**
   ```hcl
   sql_availability_type = "REGIONAL"
   ```

2. **Apply Changes**
   - Terraform will trigger instance recreation with HA
   - Expect ~5-10 minutes of downtime during transition
   - Alternatively, create new REGIONAL instance and migrate data

3. **Validation**
   - Verify failover replicas are healthy
   - Test automatic failover (simulate zone failure)

**Cost Impact:** Additional ~$60-80/month

---

### Phase 11: Multi-Region Deployment

**When to Consider:**
- Global user base with latency requirements
- Disaster recovery across regions
- Compliance requirements (data residency)

**Approach:**
- Deploy GKE clusters in multiple regions (asia-southeast1, europe-west1, us-central1)
- Use Global HTTPS Load Balancer with traffic routing policies
- Replicate Cloud SQL across regions (read replicas)
- Implement eventual consistency for graph database (conflict resolution)
- Use Cloud CDN for static assets

**Cost Impact:** 2-3x infrastructure costs per region

---

### Phase 12: Enhanced Observability

**Features:**
- Distributed tracing (Cloud Trace or Jaeger)
- Application Performance Monitoring (APM) with Datadog or New Relic
- Business metrics dashboard (Langfuse integration)
- User analytics (Segment or Mixpanel)
- Cost allocation by customer (if multi-tenant)

**Cost Impact:** ~$100-$500/month for APM tools

---

### Phase 13: Advanced Security

**Features:**
- VPC Service Controls (security perimeter)
- Customer-managed encryption keys (CMEK)
- Web Application Firewall (WAF) rules with Cloud Armor
- DDoS protection (enhanced tier)
- Security scanning in CI/CD (Snyk, Trivy)
- Secrets rotation automation

**Cost Impact:** Minimal (mostly configuration)

---

### Phase 14: CI/CD Enhancements

**Features:**
- Canary deployments (gradual rollout with automatic rollback)
- Blue-green deployments (zero-downtime migrations)
- Automated smoke tests post-deployment
- Integration tests in staging environment
- GitOps with ArgoCD or Flux
- Drift detection and remediation

**Cost Impact:** Minimal (mostly tooling)

---

## Appendices

### Appendix A: Environment Variables

Full list of environment variables for Cognee API:

```bash
# Environment
ENV=prod

# Database (Relational) - via PgBouncer
DB_PROVIDER=postgres
DB_HOST=127.0.0.1  # PgBouncer sidecar on localhost
DB_PORT=6432       # PgBouncer port (not 5432)
DB_NAME=cognee_db
DB_USERNAME=cognee
DB_PASSWORD=<from Secret Manager>

# PgBouncer Configuration (sidecar env vars)
PGBOUNCER_POOL_MODE=transaction
PGBOUNCER_DEFAULT_POOL_SIZE=25
PGBOUNCER_MAX_CLIENT_CONN=500
PGBOUNCER_MAX_DB_CONNECTIONS=100
PGBOUNCER_UPSTREAM_HOST=10.3.0.2  # Cloud SQL private IP
PGBOUNCER_UPSTREAM_PORT=5432

# Vector Database (via PgBouncer)
VECTOR_DB_PROVIDER=pgvector
VECTOR_DB_HOST=127.0.0.1  # Same as DB_HOST (PgBouncer)
VECTOR_DB_PORT=6432
VECTOR_DB_NAME=cognee_db
VECTOR_DB_USERNAME=cognee
VECTOR_DB_PASSWORD=<from Secret Manager>

# Graph Database
GRAPH_DATABASE_PROVIDER=kuzu
SYSTEM_ROOT_DIRECTORY=/data/system  # Persistent Disk mount

# File Storage (Recommended: GCS)
STORAGE_PROVIDER=gcs  # or "local"
GCS_BUCKET_NAME=cognee-prod-files
GCS_SIGNED_URL_EXPIRY=3600  # 1 hour

# Fallback: Local Storage (if not using GCS)
# DATA_ROOT_DIRECTORY=/data/storage

# LLM Providers
LLM_PROVIDER=openai  # or anthropic
OPENAI_API_KEY=<from Secret Manager>
ANTHROPIC_API_KEY=<from Secret Manager>

# Authentication
AUTH_TOKEN_COOKIE_NAME=auth_token
DEFAULT_USER_EMAIL=<from Secret Manager>
DEFAULT_USER_PASSWORD=<from Secret Manager>

# CORS (use LoadBalancer IP initially)
CORS_ALLOWED_ORIGINS=http://<LOAD_BALANCER_IP>  # Update to https://domain when available

# Observability
LOG_LEVEL=info
LOG_FORMAT=json  # Structured logging for Cloud Logging
OTEL_ENABLED=true
OTEL_EXPORTER_OTLP_ENDPOINT=https://cloudtrace.googleapis.com
OTEL_SERVICE_NAME=cognee-api
OTEL_SERVICE_VERSION=${GIT_SHA}

# Optional: Monitoring
SENTRY_REPORTING_URL=<from Secret Manager>
SENTRY_ENVIRONMENT=prod
SENTRY_TRACES_SAMPLE_RATE=0.1  # 10% of traces
LANGFUSE_PUBLIC_KEY=<from Secret Manager>
LANGFUSE_SECRET_KEY=<from Secret Manager>

# Optional: Frontend
UI_APP_URL=http://<LOAD_BALANCER_IP>  # Update to https://domain when available

# Resource Limits (for application-level awareness)
MAX_CONCURRENT_REQUESTS=100
REQUEST_TIMEOUT_SECONDS=30
```

---

### Appendix B: GCP APIs to Enable

```bash
# Compute & Containers
container.googleapis.com
compute.googleapis.com

# Artifact Registry
artifactregistry.googleapis.com

# Cloud SQL
sqladmin.googleapis.com
servicenetworking.googleapis.com

# Security
secretmanager.googleapis.com
iamcredentials.googleapis.com

# Networking
dns.googleapis.com

# Monitoring
logging.googleapis.com
monitoring.googleapis.com
cloudtrace.googleapis.com

# CI/CD
cloudbuild.googleapis.com
cloudresourcemanager.googleapis.com
```

---

### Appendix C: Terraform State Backend Configuration

**GCS Backend (Recommended):**

```hcl
terraform {
  backend "gcs" {
    bucket  = "cognee-terraform-state"
    prefix  = "envs/prod"
    # Optional: enable state locking with Terraform Cloud
  }
}
```

**State Bucket Creation:**
```bash
gsutil mb -p cognee-prod -l asia-southeast1 gs://cognee-terraform-state
gsutil versioning set on gs://cognee-terraform-state
```

---

### Appendix D: Useful Commands

**GKE:**
```bash
# Connect to cluster
gcloud container clusters get-credentials cognee-cluster --region asia-southeast1

# View pods
kubectl get pods -n cognee

# View logs
kubectl logs -f -n cognee deployment/cognee-api

# Shell into pod
kubectl exec -it -n cognee <pod-name> -- /bin/bash

# Port forward for local testing
kubectl port-forward -n cognee service/cognee-api-service 8000:8000
```

**Cloud SQL:**
```bash
# Connect via Cloud SQL Proxy
cloud_sql_proxy -instances=cognee-prod:us-central1:cognee-sql-instance=tcp:5432

# Or connect directly (from GKE pod)
psql -h 10.3.0.2 -U cognee -d cognee_db
```

**Terraform:**
```bash
# Initialize
terraform init

# Plan
terraform plan -out=tfplan

# Apply
terraform apply tfplan

# Destroy (careful!)
terraform destroy
```

**Artifact Registry:**
```bash
# Authenticate Docker
gcloud auth configure-docker asia-southeast1-docker.pkg.dev

# Build and push
docker build -t asia-southeast1-docker.pkg.dev/cognee-prod/cognee/cognee-backend:v1.0.0 .
docker push asia-southeast1-docker.pkg.dev/cognee-prod/cognee/cognee-backend:v1.0.0
```

---

### Appendix E: Glossary

- **GKE Autopilot:** Fully managed Kubernetes service where Google manages nodes
- **Cloud SQL:** Fully managed relational database service (PostgreSQL, MySQL, SQL Server)
- **pgvector:** PostgreSQL extension for vector similarity search
- **Filestore:** Fully managed network file storage (NFS)
- **Workload Identity:** Secure way for GKE pods to access GCP services without service account keys
- **Secret Manager:** Service for storing API keys, passwords, certificates
- **Cloud NAT:** Managed network address translation for private GKE nodes
- **VPC Peering:** Connect VPCs to allow private communication
- **ManagedCertificate:** Google-managed TLS certificates for Load Balancers
- **Cloud Armor:** DDoS protection and WAF for Load Balancers
- **PITR:** Point-in-Time Recovery for databases

---

## Change Log

| Version | Date | Author | Changes |
|---------|------|--------|---------|
| 1.0 | 2025-10-21 | Infrastructure Team | Initial production deployment plan |
| 1.1 | 2025-10-23 | Infrastructure Team | Added: PgBouncer, GCS storage, SLOs, runbooks, Cloud Armor, Binary Auth, VPC-SC, enhanced security |

---

## Approval & Sign-Off

| Role | Name | Signature | Date |
|------|------|-----------|------|
| Engineering Lead | | | |
| DevOps Lead | | | |
| Security Lead | | | |
| Product Owner | | | |

---

**Next Steps:**
1. Review and approve this plan
2. Provision GCP project and prerequisites (Phase 0)
3. Begin Phase 1 implementation
4. Schedule weekly progress reviews

For questions or concerns, contact: [Infrastructure Team Email]
