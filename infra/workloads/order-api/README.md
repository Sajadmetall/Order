# Commerce API on Azure

Dev and Prod share one subscription and have separate resource groups, networks, App Services, registries, databases and broker configuration. The workload keeps the subscription under its current management group. Each app uses the .NET 10 image built from the root Dockerfile. App Service and Azure SQL accept traffic on private endpoints with VNet-linked DNS. An authenticated Basic registry accepts pushes from GitHub-hosted runners and allows pulls by managed identity. An external RabbitMQ broker is an environment prerequisite and uses AMQPS with certificate validation.

## Bootstrap each environment

1. Confirm the Azure region supports App Service VNet integration and Azure Container Instances in a VNet. Check the names and network ranges in `params/{dev,prod}.json` against existing resources. The `jobs` subnet uses a NAT Gateway and public IP for outbound access. App Service and SQL have public inbound access disabled.
2. Create an RBAC-enabled Key Vault for each environment in the same subscription. Enable Azure Resource Manager template deployment access. The vault must be reachable by App Service and ARM. Populate the secrets before deployment. Use the SQL server and database names in the parameters file for connection strings.

   | Secret | Consumer |
   | --- | --- |
   | `sql-admin-login` and `sql-admin-password` | ARM when provisioning the SQL logical server |
   | `sql-app-connection` | App Service using its managed identity |
   | `sql-migration-connection` | The temporary private migration job through an ARM Key Vault reference |
   | `rabbitmq-username` and `rabbitmq-password` | App Service using its managed identity |

3. Run the bootstrap with an operator account that can provision subscription resources and assign roles in the workload resource group and the Key Vault resource group.

   ```powershell
   ./infra/bootstrap/bootstrap-and-deploy.ps1 `
     -Environment dev `
     -SubscriptionId '<subscription-id>' `
     -KeyVaultName '<dev-vault>' `
     -KeyVaultResourceGroup '<dev-vault-resource-group>' `
     -RabbitMqHost '<dev-broker-fqdn>'
   ```

   The defaults are TLS port `5671` and vhost `/`. Specify `-RabbitMqPort` or `-RabbitMqVirtualHost` when needed. The broker and vhost must already exist and be reachable from the app. The App Service initially points at a bootstrap tag until the first release. On subsequent infrastructure runs, the bootstrap reads the current Commerce image tag by default.
4. From a host with private SQL connectivity, create the application database principal corresponding to `sql-app-connection`. The runtime needs read and write access to the Commerce and outbox tables, for example `db_datareader` and `db_datawriter` in a dedicated Commerce database. Use a separate principal with schema migration permissions for `sql-migration-connection`. Use the logical server FQDN and encrypted connections with server certificate validation for both. The job applies existing EF migrations before deployment, and the Azure API runs without Development seeding.
5. In GitHub, create `dev` and `prod` environments. Restrict deployments to `master` and configure the production environment approval policy. Use a distinct federated Entra identity per GitHub environment, with the OIDC subject `repo:Sajadmetall/Order:environment:<environment>`. Grant each identity resource-group-scoped deployment permissions for ACI, including permission to join the jobs subnet and attach the job identity, read/update permissions on its App Service, `AcrPush` with registry read, and `Microsoft.KeyVault/vaults/deploy/action` on its environment vault for the ARM reference. Reserve subscription bootstrap and role assignment permissions for the operator.

   | GitHub environment variable | Value |
   | --- | --- |
   | `AZURE_CLIENT_ID` | Federated deployment identity's client ID |
   | `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID` | Shared tenant and subscription IDs |
   | `AZURE_RESOURCE_GROUP` and `AZURE_WEBAPP_NAME` | Workload outputs `resourceGroupName` and `appServiceName` |
   | `AZURE_REGISTRY_NAME` | Workload output `registryName` |
   | `AZURE_JOBS_SUBNET_ID` and `AZURE_JOBS_IDENTITY_ID` | Workload outputs `jobsSubnetId` and `jobsIdentityId` |
   | `AZURE_KEY_VAULT_NAME` and `AZURE_KEY_VAULT_RESOURCE_GROUP` | Environment's existing Key Vault |

## Release and verify

After merging, dispatch **Deploy Commerce to Azure** from `master` and select `dev`. The workflow publishes a uniquely tagged image, applies EF migrations from the private jobs subnet, and updates the App Service only after migration succeeds. A second private job waits for readiness and the exact deployed image tag, then creates and reads a synthetic order. The workflow removes both container groups and records the previous App Service image setting in the log.

If migration fails, the previous image stays configured. If verification fails after the switch, inspect App Service and Azure SQL diagnostics. Switching back to the previous tag is safe only when that image is compatible with the new database schema. Plan compatible migrations before releasing and keep database recovery separate from image rollback. Review failed or cancelled runs for leftover container groups and remove only the group names from that run.
