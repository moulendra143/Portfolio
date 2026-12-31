#!/usr/bin/env bash
# Run once in Azure Cloud Shell (Bash). Creates private storage for the database
# backups and lets the VM write to it without a password.
set -euo pipefail
SUBSCRIPTION="Azure for Students"
VM_GROUP=portfolio-rg
VM=portfolio-vm
GROUP=portfolio-backup-rg   # separate, so deleting the VM's group keeps the backups
LOCATION=centralindia

az account set --subscription "$SUBSCRIPTION"
az vm show -g "$VM_GROUP" -n "$VM" --query name -o tsv > /dev/null

echo "This creates one storage account in $GROUP ($LOCATION), paid from your student credit."
echo "Price: 0.04 USD per GB per month plus tiny request fees; expected total under 0.05 USD a month."
read -r -p "Type yes to create it: " answer
[ "$answer" = yes ] || { echo "Cancelled. Nothing was created."; exit 1; }

az provider register --namespace Microsoft.Storage --wait
az group create -n "$GROUP" -l "$LOCATION" -o none

# Reuse the account if this script is run again
ACCOUNT="$(az storage account list -g "$GROUP" --query "[0].name" -o tsv)"
if [ -z "$ACCOUNT" ]; then
  ACCOUNT="portfoliobkp$(openssl rand -hex 5)"
  az storage account create -g "$GROUP" -n "$ACCOUNT" -l "$LOCATION" --kind StorageV2 --sku Standard_GRS \
    --https-only true --min-tls-version TLS1_2 --allow-blob-public-access false --allow-shared-key-access false -o none
fi
# Deleted or overwritten backups can be recovered for 30 days
az storage account blob-service-properties update -g "$GROUP" --account-name "$ACCOUNT" \
  --enable-delete-retention true --delete-retention-days 30 \
  --enable-container-delete-retention true --container-delete-retention-days 30 -o none
az storage container-rm create -g "$GROUP" --storage-account "$ACCOUNT" -n db --public-access off -o none

az vm identity assign -g "$VM_GROUP" -n "$VM" -o none
PRINCIPAL="$(az vm show -g "$VM_GROUP" -n "$VM" --query identity.principalId -o tsv)"
SCOPE="$(az storage account show -g "$GROUP" -n "$ACCOUNT" --query id -o tsv)/blobServices/default/containers/db"
for attempt in 1 2 3 4 5 6; do   # a new identity can take a minute to appear
  az role assignment create --assignee-object-id "$PRINCIPAL" --assignee-principal-type ServicePrincipal \
    --role "Storage Blob Data Contributor" --scope "$SCOPE" -o none && break
  [ "$attempt" -lt 6 ] || { echo "Could not give the VM access. Run this script again."; exit 1; }
  sleep 15
done
# Blocks deleting the storage by accident
az lock create -n keep-backups --lock-type CanNotDelete -g "$GROUP" -o none

echo
echo "Done. Run this on the VM:"
echo "echo 'BACKUP_STORAGE_ACCOUNT=$ACCOUNT' >> ~/portfolio/.env"
