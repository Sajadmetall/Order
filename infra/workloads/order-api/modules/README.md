# Order API workload modules

The workload assembles a Linux App Service plan, container app, private Azure SQL database, VNet and private endpoints, authenticated container registry, managed identities, and monitoring. The Key Vault module grants the app identity secret-level access to runtime settings. The separate job identity can pull deployment images from the registry.
