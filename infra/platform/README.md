# Platform

Commerce v0 uses one Microsoft Entra tenant and one Azure subscription. The existing subscription parent is the source of truth. This tenant-scoped template can create explicitly requested management groups and contains no subscription assignments.

The shared parameters file creates no groups by default. To create a hierarchy, use an operator-owned parameter file and deploy parents before children. Existing parents can be referenced by management group ID. Tenant governance is optional for workload deployment and uses an operator identity separate from GitHub Actions.

Dev and Prod use separate resource groups and workload resources in the same subscription. Subscription-level role assignments and quotas apply to both environments.
