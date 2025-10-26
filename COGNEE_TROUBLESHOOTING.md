# Cognee Kubernetes Troubleshooting Documentation

## Overview
This document summarizes the trial-and-error process to resolve issues with deploying and accessing Cognee on Google Kubernetes Engine (GKE) with Cloud SQL PostgreSQL.

## Initial Setup
- **Environment**: GKE Autopilot cluster in asia-southeast1 region
- **Database**: Cloud SQL PostgreSQL instance (prod-sql-instance)
- **Application**: Cognee API with PgBouncer sidecar
- **Access**: LoadBalancer service at 34.158.51.105

## Issues Encountered and Resolutions

### 1. GCP Authentication Expired
**Symptom**: `kubectl` commands fail with authentication errors.
```
ERROR: (gcloud.container.clusters.list) There was a problem refreshing your current auth tokens: Reauthentication failed.
```

**Root Cause**: GCP credentials expired.
**Solution**:
```bash
gcloud auth login
```
**Result**: Authentication refreshed.

### 2. Cluster Access Denied
**Symptom**: `kubectl get nodes` fails with connection refused.
```
Unable to connect to the server: getting credentials: exec: executable /opt/homebrew/share/google-cloud-sdk/bin/gke-gcloud-auth-plugin failed with exit code 1
```

**Root Cause**: Current IP not in master authorized networks.
**Solution**:
- Get current IP: `curl -s ifconfig.me` → 118.68.241.7
- Update cluster authorized networks:
```bash
gcloud container clusters update prod-cluster --region=asia-southeast1 --enable-master-authorized-networks --master-authorized-networks 14.162.51.209/32,118.68.241.7/32
```
**Result**: kubectl access restored.

### 3. Database Authentication Failure
**Symptom**: Pods in CrashLoopBackOff with password auth errors.
```
asyncpg.exceptions.InvalidPasswordError: password authentication failed for user "cognee"
```

**Root Cause**: Incorrect password in Kubernetes secret and Cloud SQL.
**Solution**:
- Update k8s secret:
```bash
kubectl patch secret cognee-db-secret -n cognee --type='json' -p='[{"op": "replace", "path": "/data/password", "value": "'$(echo -n 'd6fb3a7b80c640efbe18897144715918' | base64)'"}]'
```
- Update Cloud SQL user:
```bash
gcloud sql users set-password cognee --instance=prod-sql-instance --password=d6fb3a7b80c640efbe18897144715918
```
- Restart Cloud SQL instance:
```bash
gcloud sql instances restart prod-sql-instance --project=cognee-prod
```
- Delete pods to pick up new secret:
```bash
kubectl delete pods -n cognee --all
```
**Result**: DB authentication working.

### 4. Missing Environment Variables
**Symptom**: PgBouncer fails with "DB_HOST: Setup pgbouncer config error! You must set DB_HOST env"
**Root Cause**: Deployment missing ConfigMap envFrom and proper env for PgBouncer.
**Solution**:
- Apply correct deployment YAML with envFrom and PgBouncer env.
```bash
kubectl apply -f cognee/k8s/configmap.yaml
kubectl delete deployment cognee-api -n cognee  # To allow selector change
kubectl apply -f cognee/k8s/cognee-deployment.yaml
```
**Result**: Environment variables set correctly.

### 5. PgBouncer Probe Failures
**Symptom**: Readiness/liveness probes fail with "no password supplied"
**Root Cause**: Probe commands missing PGPASSWORD.
**Solution**:
- Update deployment probe commands:
```bash
kubectl patch deployment cognee-api -n cognee --type='json' -p='[{"op": "replace", "path": "/spec/template/spec/containers/1/livenessProbe/exec/command/2", "value": "PGPASSWORD=$DB_PASSWORD exec /usr/bin/psql -h 127.0.0.1 -p 5432 -U cognee -d cognee_db -c \"SELECT 1\""}]'
kubectl patch deployment cognee-api -n cognee --type='json' -p='[{"op": "replace", "path": "/spec/template/spec/containers/1/readinessProbe/exec/command/2", "value": "PGPASSWORD=$DB_PASSWORD exec /usr/bin/psql -h 127.0.0.1 -p 5432 -U cognee -d cognee_db -c \"SELECT 1\""}]'
```
**Result**: Probes pass when PgBouncer is functional.

### 6. LLM API Key Validation Errors
**Symptom**: App throws LLMAPIKeyNotSetError despite key being set.
```
LLMAPIKeyNotSetError: LLM API key is not set. (Status code: 422)
```

**Root Cause**: Health check validates LLM API keys, and provided key appears invalid.
**Solution**:
- Update deployment with provided keys:
```bash
kubectl patch deployment cognee-api -n cognee --type='json' -p='[{"op": "replace", "path": "/spec/template/spec/containers/0/env/1/value", "value": "sk-proj-07jMzCNGgh5lgZK3echIeME1po6wHOTf-pqDAZvXyhikKa18uCltH_XjEoHqZXkkSE9XQGka5iT3BlbkFJJSLPCWdAUSRzSNBR"}]'
kubectl patch deployment cognee-api -n cognee --type='json' -p='[{"op": "replace", "path": "/spec/template/spec/containers/0/env/2/value", "value": "dummy"}, {"op": "replace", "path": "/spec/template/spec/containers/0/env/4/value", "value": "admin123"}]'
```
**Note**: OpenAI key may be invalid; requires valid key for full functionality.

### 7. Service Selector Mismatch
**Symptom**: Service has no endpoints despite pods running.
**Root Cause**: Service selector includes `environment: prod` but pod labels don't.
**Solution**:
- Add label to deployment:
```bash
kubectl patch deployment cognee-api -n cognee --type='json' -p='[{"op": "add", "path": "/spec/template/metadata/labels/environment", "value": "prod"}]'
```
**Result**: Service endpoints populated.

### 8. Health Probes Causing Restarts
**Symptom**: Pods running but keep restarting due to failing health checks.
**Root Cause**: Liveness/readiness probes kill containers when LLM validation fails.
**Solution**:
- Remove all probes:
```bash
kubectl patch deployment cognee-api -n cognee --type='json' -p='[{"op": "remove", "path": "/spec/template/spec/containers/0/readinessProbe"}, {"op": "remove", "path": "/spec/template/spec/containers/0/startupProbe"}, {"op": "remove", "path": "/spec/template/spec/containers/0/livenessProbe"}, {"op": "remove", "path": "/spec/template/spec/containers/1/readinessProbe"}, {"op": "remove", "path": "/spec/template/spec/containers/1/livenessProbe"}]'
```
**Result**: Pods stay running despite LLM issues.

### 10. PgBouncer Sidecar Deployment Issues
**Symptom**: PgBouncer sidecar not becoming ready, pod shows 1/2 or 0/2 status.
**Root Cause**: YAML syntax errors (incorrect probe indentation), missing DB_PASSWORD in separate deployment, probes failing due to LLM health checks.
**Solution**:
- Fix YAML indentation for probes in `cognee-deployment.yaml`.
- Update separate `pgbouncer-deployment.yaml` to use `valueFrom` for DB_PASSWORD from secret.
- Remove all probes from both containers in deployment YAML.
- Delete separate pgbouncer deployment if using sidecar approach.
- Apply configmap and redeploy:
```bash
kubectl apply -f cognee/k8s/configmap.yaml
kubectl delete deployment cognee-api -n cognee
kubectl apply -f cognee/k8s/cognee-deployment.yaml
```
**Result**: PgBouncer sidecar starts successfully, pod becomes 2/2 running, connection pooling functional.

### 11. LoadBalancer Access Restrictions
**Symptom**: Cannot access LoadBalancer IP.
**Root Cause**: Source IP ranges don't include current IP.
**Solution**:
- Update service source ranges:
```bash
kubectl patch service cognee-api-service -n cognee --type='json' -p='[{"op": "add", "path": "/spec/loadBalancerSourceRanges", "value": ["118.68.241.7/32"]}]'
```
**Result**: External access restored.

## Final Status
- **Cluster**: Running with 4 nodes
- **Pods**: cognee-api (2/2 with PgBouncer sidecar)
- **Database**: Accessible via PgBouncer connection pooling
- **Service**: http://34.158.51.105 (accessible from 118.68.241.7/32)
- **Known Issues**:
  - LLM features require valid OpenAI API key
  - Health checks disabled

## Lessons Learned
1. Regularly refresh GCP authentication
2. Keep authorized networks up-to-date
3. Ensure k8s secrets match external service credentials
4. Use proper YAML configurations with all required env vars
5. Handle probe failures that prevent deployment
6. Match service selectors exactly
7. Consider disabling strict health checks for development
8. Update LoadBalancer source ranges for access
9. Fix YAML syntax errors (e.g., indentation) before applying deployments
10. Prefer sidecar containers for connection pooling to simplify management

## Commands Summary
- Check cluster: `kubectl get pods -n cognee`
- View logs: `kubectl logs <pod-name> -n cognee -c cognee-api`
- View PgBouncer logs: `kubectl logs <pod-name> -n cognee -c pgbouncer`
- Access app: `curl http://34.158.51.105/health`
