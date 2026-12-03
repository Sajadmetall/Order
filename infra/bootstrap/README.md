# Bootstrap

Run the scripts with PowerShell 7 and Azure CLI, signed in to the intended tenant.

- `bootstrap.ps1` runs `validate`, `what-if`, or `deploy`. The platform runs at tenant scope and uses `../platform/params/shared.json` by default. The workload runs at subscription scope with the selected environment's settings.
- `bootstrap-and-deploy.ps1` validates, previews, and applies the workload. Add `-DeployPlatform` only when explicitly deploying tenant governance. Use the same subscription for both environments.

Preview tenant governance without changing the existing subscription parent.

```powershell
./infra/bootstrap/bootstrap.ps1 -Target platform -Action what-if -Location westeurope
```

See the [workload runbook](../workloads/order-api/README.md) for the initial environment setup and the application release workflow.
