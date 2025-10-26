#!/bin/bash

# Cognee Production Deployment Script
# This script deploys the Cognee application to GKE

set -e

echo "🚀 Starting Cognee production deployment..."

# Set GCP project
echo "📍 Setting GCP project to cognee-prod..."
gcloud config set project cognee-prod

# Get GKE cluster credentials
echo "🔗 Getting GKE cluster credentials..."
gcloud container clusters get-credentials prod-cluster --region asia-southeast1

# Note: Using environment variables for secrets instead of CSI driver
# to avoid GKE Autopilot restrictions on kube-system namespace
echo "🔐 Skipping Secret Store CSI driver installation (not needed for env var approach)"

# Deploy Cognee application
echo "🐳 Deploying Cognee application..."
kubectl apply -k k8s/

# Wait for deployment to be ready
echo "⏳ Waiting for Cognee deployment to be ready..."
kubectl wait --for=condition=available --timeout=600s deployment/cognee-api -n cognee

# Get service information
echo "📊 Getting service information..."
kubectl get svc cognee-api-service -n cognee

echo "✅ Cognee deployment completed successfully!"
echo ""
echo "🌐 Application will be available at:"
kubectl get svc cognee-api-service -n cognee -o jsonpath='{.status.loadBalancer.ingress[0].ip}'
echo ""
echo "🔍 Check application health:"
echo "curl http://<LOAD_BALANCER_IP>/health"
echo ""
echo "📝 View logs:"
echo "kubectl logs -f deployment/cognee-api -n cognee"
