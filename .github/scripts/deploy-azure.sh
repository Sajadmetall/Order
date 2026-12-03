#!/usr/bin/env bash
set -euo pipefail

: "${AZURE_TARGET_ENVIRONMENT:?Set the target Azure environment}"
: "${AZURE_RESOURCE_GROUP:?Set AZURE_RESOURCE_GROUP in the GitHub environment}"
: "${AZURE_WEBAPP_NAME:?Set AZURE_WEBAPP_NAME in the GitHub environment}"
: "${AZURE_REGISTRY_NAME:?Set AZURE_REGISTRY_NAME in the GitHub environment}"
: "${AZURE_KEY_VAULT_NAME:?Set AZURE_KEY_VAULT_NAME in the GitHub environment}"
: "${AZURE_KEY_VAULT_RESOURCE_GROUP:?Set AZURE_KEY_VAULT_RESOURCE_GROUP in the GitHub environment}"
: "${AZURE_JOBS_SUBNET_ID:?Set AZURE_JOBS_SUBNET_ID in the GitHub environment}"
: "${AZURE_JOBS_IDENTITY_ID:?Set AZURE_JOBS_IDENTITY_ID in the GitHub environment}"

app=(--resource-group "$AZURE_RESOURCE_GROUP" --name "$AZURE_WEBAPP_NAME")
app_info=$(az webapp show "${app[@]}" --query '{host:defaultHostName, location:location, environment:tags.environment}' --output json)
hostname=$(jq -er '.host | select(length > 0)' <<< "$app_info")
location=$(jq -er '.location | select(length > 0) | ascii_downcase | gsub(" "; "")' <<< "$app_info")
registry_info=$(az acr show --resource-group "$AZURE_RESOURCE_GROUP" --name "$AZURE_REGISTRY_NAME" \
  --query '{host:loginServer, environment:tags.environment}' --output json)
registry=$(jq -er '.host | select(length > 0)' <<< "$registry_info")
if [[ $(jq -r '.environment' <<< "$app_info") != "$AZURE_TARGET_ENVIRONMENT" ||
  $(jq -r '.environment' <<< "$registry_info") != "$AZURE_TARGET_ENVIRONMENT" ]]; then
  printf 'The App Service and registry must both match environment %s.\n' "$AZURE_TARGET_ENVIRONMENT" >&2
  exit 1
fi
subscription=$(az account show --query id --output tsv)
vault_id="/subscriptions/$subscription/resourceGroups/$AZURE_KEY_VAULT_RESOURCE_GROUP/providers/Microsoft.KeyVault/vaults/$AZURE_KEY_VAULT_NAME"
deployment="$GITHUB_SHA-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
api_image="$registry/commerce-api:$deployment"
smoke_image="$registry/commerce-smoke:$deployment"

temp_dir=$(mktemp -d)
job_name=
cleanup() {
  if [[ -n "$job_name" ]]; then
    az container delete --resource-group "$AZURE_RESOURCE_GROUP" --name "$job_name" --yes --output none || true
  fi
  rm -rf -- "$temp_dir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
export DOCKER_CONFIG="$temp_dir/docker"
mkdir "$DOCKER_CONFIG"

az acr login --name "$AZURE_REGISTRY_NAME" --output none
docker build --platform linux/amd64 --build-arg "COMMERCE_DEPLOYMENT=$deployment" --tag "$api_image" .
docker push "$api_image"
docker build --platform linux/amd64 --target smoke --tag "$smoke_image" .
docker push "$smoke_image"

# ARM resolves the secret from Key Vault and passes it as an ACI secure value.
jq -n --arg vault "$vault_id" '{
  "$schema": "https://schema.management.azure.com/schemas/2019-04-01/deploymentParameters.json#",
  contentVersion: "1.0.0.0",
  parameters: {
    migrationConnection: {reference: {keyVault: {id: $vault}, secretName: "sql-migration-connection"}}
  }
}' > "$temp_dir/migration.json"

run_private_job() {
  local mode=$1 image=$2
  shift 2
  job_name="commerce-$mode-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
  az deployment group create --resource-group "$AZURE_RESOURCE_GROUP" --name "$job_name" \
    --template-file infra/workloads/order-api/job.bicep \
    --parameters "$@" "name=$job_name" "location=$location" "jobsSubnetId=$AZURE_JOBS_SUBNET_ID" \
      "jobsIdentityId=$AZURE_JOBS_IDENTITY_ID" "registryHost=$registry" "mode=$mode" "image=$image" \
    --only-show-errors --output none

  local deadline=$((SECONDS + 720)) state
  while (( SECONDS < deadline )); do
    state=$(az container show --resource-group "$AZURE_RESOURCE_GROUP" --name "$job_name" \
      --query 'containers[0].instanceView.currentState' --output json)
    if jq -e '.state == "Terminated"' <<< "$state" > /dev/null; then
      if ! jq -e '.exitCode == 0' <<< "$state" > /dev/null; then
        printf '%s failed in container group %s.\n' "$mode" "$job_name" >&2
        if [[ "$mode" == smoke ]]; then
          az container logs --resource-group "$AZURE_RESOURCE_GROUP" --name "$job_name" || true
        fi
        return 1
      fi
      az container delete --resource-group "$AZURE_RESOURCE_GROUP" --name "$job_name" --yes --output none
      job_name=
      return 0
    fi
    sleep 5
  done
  printf '%s did not finish in container group %s.\n' "$mode" "$job_name" >&2
  return 1
}

run_private_job migrate "$api_image" "@$temp_dir/migration.json"
previous_image=$(az webapp config show "${app[@]}" --query linuxFxVersion --output tsv)
printf 'Previous App Service image setting: %s\n' "$previous_image"
az webapp config set "${app[@]}" --linux-fx-version "DOCKER|$api_image" --output none
run_private_job smoke "$smoke_image" "apiUrl=https://$hostname" "deployment=$deployment"
printf 'Verified %s on %s.\n' "$deployment" "$hostname"
