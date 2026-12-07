# Validation and rollout checklist

Run these locally before any apply:

```bash
terraform fmt -recursive
terraform -chdir=bootstrap/state-backend init -backend=false
terraform -chdir=bootstrap/state-backend validate
terraform -chdir=stacks/foundation init -backend=false
terraform -chdir=stacks/foundation validate
terraform -chdir=stacks/workloads init -backend=false
terraform -chdir=stacks/workloads validate
bash -n lifecycle/scripts/*.sh
```

A meaningful foundation plan requires AWS credentials and the remote state backend after bootstrap. A meaningful workloads plan requires an existing reachable EKS cluster and valid Kubernetes credentials. Do not apply from a local workstation until the plan is reviewed and approved.

## Microservice repository integration

In each microservice repository, call the reusable workflow in this repository and provide its service name, Docker build context, Dockerfile, and Docker Hub image repository. Configure `DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN` as GitHub Actions secrets. Add SonarQube scanning in the service repository once a SonarQube server URL and token are available. Use the DAST workflow only against an authorized staging URL.
