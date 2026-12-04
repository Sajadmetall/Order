# Platform

Commerce v0 uses one Microsoft Entra tenant and one Azure subscription. The existing subscription parent is the source of truth. This tenant-scoped template can create explicitly requested management groups and contains no subscription assignments.

The shared parameters file targets the existing management group with ID `dev` under the existing `landingzones` parent and sets its display name to `Workloads` (formerly `Development`). Its ID and parent stay unchanged; no subscription assignment is performed. This configuration is intended for the existing Commerce tenant, not a greenfield tenant. Before applying it, verify both management groups exist with the expected parent and review the tenant deployment what-if. The template is create-or-update and can create a group if its ID does not exist.

To create a different hierarchy, use an operator-owned parameter file and deploy parents before children. Existing parents can be referenced by management group ID. Tenant governance is optional for workload deployment and uses an operator identity separate from GitHub Actions.

Dev and Prod use separate resource groups and workload resources in the same subscription. Subscription-level role assignments and quotas apply to both environments.
