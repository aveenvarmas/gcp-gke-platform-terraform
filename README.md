# GCP GKE platform with Terraform

A portfolio / reference implementation of the GKE platform layer I would
start a team on: a custom-mode VPC with VPC-native pod addressing,
private nodes behind Cloud NAT, Workload Identity instead of node
credentials, Dataplane V2, managed Prometheus, opt-in scheduled
backups, and a control plane
endpoint you have to make a deliberate decision about.

It is deliberately one flat root module built from plain GCP resources,
not a wrapper around a community module. When something breaks at 2am I
want to read the actual resources, not three layers of module variables.
Split this into modules when a second team needs to reuse pieces
independently, not before. The same layout runs the AKS and EKS versions
of this platform in my other repositories.

## Architecture

```mermaid
flowchart TB
    subgraph vpc["Custom VPC"]
        subgraph subnet["Node subnet (private Google access, flow logs)"]
            nodes["Node pool<br/>private nodes, autoscaling, shielded"]
            pods["Pods secondary range<br/>alias IPs, routable in the VPC"]
            svcs["Services secondary range"]
        end
        nat["Cloud NAT<br/>egress for private nodes"]
        api["GKE control plane<br/>REGULAR release channel<br/>private nodes always"]
    end
    wi["Workload Identity pool<br/>pods get their own GCP identities"]
    sa["Node service account<br/>logs, metrics, image pulls only"]
    mon["Cloud Monitoring<br/>managed Prometheus"]
    nodes --> nat
    api --> nodes
    api --> wi
    nodes --> sa
    api --> mon
```

## What is in here

| File | Purpose |
| --- | --- |
| `network.tf` | Custom-mode VPC, node subnet with pods/services secondary ranges and flow logs, Cloud Router and NAT for private-node egress |
| `cluster.tf` | GKE cluster (private nodes, Workload Identity, Dataplane V2, CSI driver, managed Prometheus, maintenance window) and the separately managed node pool |
| `backup.tf` | Opt-in Backup for GKE plan: all namespaces on a cron schedule, volume data included, secrets excluded unless asked for, retention and delete-lock controls |
| `iam.tf` | Least-privilege node service account: log writer, metric writer/viewer, Artifact Registry reader. Never the default Compute Engine account |
| `variables.tf` | Typed, validated inputs. `project_id` has no default on purpose |
| `outputs.tf` | Cluster name, location, endpoint and CA (sensitive), get-credentials command, Workload Identity pool |
| `versions.tf` | Pinned Terraform and provider versions |
| `environments/dev.tfvars.example` | Example inputs. Copy it, never commit the real file |
| `.github/workflows/terraform.yml` | `fmt -check`, `validate`, tflint on every push and PR |

## Design decisions

- **Private nodes, always.** Nodes get no external IPs. Egress goes
  through Cloud NAT; Google APIs are reached over private Google access
  and never touch the NAT.
- **The endpoint is a decision, not a default.** `enable_private_endpoint`
  removes the public endpoint entirely. If you keep it public outside
  dev, a precondition refuses to plan until `master_authorized_networks`
  names who may reach it, and an allow-everything `0.0.0.0/0` entry is
  rejected in validation. IAM still applies either way; this is about
  not offering the door to the whole internet.
- **VPC-native addressing.** Pod IPs are alias IPs from a secondary
  range, so firewall rules, flow logs and peered networks see real pod
  addresses. The pods range is a /16 because every node reserves a /24
  of it; undersizing this is the classic way to cap a cluster early.
- **Workload Identity, and the metadata server is closed.** Pods
  authenticate as their own GCP service accounts; `GKE_METADATA` mode
  means a pod cannot reach the node's credentials at all. Binding a
  workload looks like:

  ```bash
  gcloud iam service-accounts add-iam-policy-binding app@PROJECT.iam.gserviceaccount.com \
    --role roles/iam.workloadIdentityUser \
    --member "serviceAccount:PROJECT.svc.id.goog[NAMESPACE/KSA_NAME]"
  # then annotate the Kubernetes service account:
  # iam.gke.io/gcp-service-account: app@PROJECT.iam.gserviceaccount.com
  ```

- **Dataplane V2.** eBPF dataplane with native NetworkPolicy enforcement
  and policy visibility in flow logs, instead of kube-proxy plus the
  Calico addon.
- **Release channel over pinned versions.** `REGULAR` with auto-upgrade
  on the node pool and a daily maintenance window. Pinning a minor
  version and forgetting it is how clusters end up on end-of-life
  releases; the channel makes upgrades routine and the window makes
  them predictable.
- **Backups are opt-in, and secrets are out by default.**
  `enable_cluster_backup` turns on the Backup for GKE agent and a daily
  plan covering all namespaces, persistent volume data included.
  Kubernetes Secrets are excluded unless `backup_include_secrets` is
  set: when secrets come from a secret manager, that system is the
  source of truth and a restored copy is only a second, staler one.
  Retention defaults to 14 days; `backup_delete_lock_days` can lock
  backups against deletion (including by someone holding delete
  permission) and is refused at plan time if it exceeds retention. A
  backup nobody has restored is a hope, not a control: restore into a
  scratch cluster on a schedule and time it.
- **Deletion protection defaults to true.** Destroying a cluster should
  take two deliberate steps. The dev example turns it off so throwaway
  clusters stay throwaway.
- **No broad firewall rules.** GKE manages the rules it needs; the
  implied deny does the rest. Add narrow tagged rules for real
  requirements.

## Security notes

- Nodes run as a dedicated service account with four narrow roles, not
  the default Compute Engine account.
- Shielded nodes: secure boot and integrity monitoring on, legacy
  metadata endpoints disabled, Container-Optimized OS with containerd.
- Subnet flow logs at 50% sampling with full metadata; NAT logs errors
  only, which is where the signal is.
- System and workload logs go to Cloud Logging; managed Prometheus
  collects metrics without running a Prometheus server. Alerting on top
  of that lives in my `sre-observability-runbooks` repository.
- Nothing here grants anyone cluster-admin. Grant access through IAM
  (`roles/container.clusterViewer` / `roles/container.developer`) and
  Kubernetes RBAC, per person or group, outside this module.

## Cost notes

- The control plane is the fixed cost; a zonal cluster is the cheap way
  to develop against this. Regional control planes are for clusters a
  team depends on.
- Nodes dominate everything else. `e2-standard-4` with a 1-3 autoscaling
  range is a starting point, not a sizing exercise: set requests
  honestly and let the autoscaler earn its keep. `node_preemptible`
  switches the pool to Spot VMs for batch-shaped work.
- Cloud NAT charges per gateway hour and per GB. Private Google access
  keeps Google API traffic off it; image pulls from Artifact Registry
  in the same project stay private too.
- Flow log sampling at 0.5 and error-only NAT logs keep log volume
  proportional to incidents, not traffic.
- Backups, when enabled, charge for stored backup data. Volume data is
  the bulk of it; retention days multiply it directly, so 14 days is a
  starting point to argue with, not a law.

## Usage

```bash
cp environments/dev.tfvars.example environments/dev.tfvars
# edit project_id and the authorized network, then:
terraform init
terraform plan -var-file=environments/dev.tfvars
terraform apply -var-file=environments/dev.tfvars

# from the outputs:
gcloud container clusters get-credentials gke-platform-dev \
  --location us-central1-a --project my-gcp-project
```

Before using this for anything shared, configure a remote backend with
state locking. A GCS bucket with versioning is enough:

```hcl
terraform {
  backend "gcs" {
    bucket = "my-terraform-state"
    prefix = "gke-platform/dev"
  }
}
```

CI runs `fmt -check`, `init -backend=false`, `validate` and tflint on
every push and pull request. It does not plan against a real project:
that needs credentials in CI, and a reference implementation should not
teach anyone to hand a pipeline project keys for a formatting check.
Use Workload Identity Federation for the pipeline when you wire up real
plans.

## What this is not

No ingress controller, no service mesh, no restore automation, no
policy engine. Those are platform choices that depend on the team; this is the
floor they stand on. Workloads and delivery live in my
`kubernetes-gitops-delivery` repository.
