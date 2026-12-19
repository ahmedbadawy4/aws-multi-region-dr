# Multi-region disaster recovery on AWS with Terraform

A Terraform reference setup for a warm standby in a second AWS region. A small web tier runs in two regions behind Route 53 failover, and a PostgreSQL database on Amazon RDS replicates from the primary region to the DR region. A Python drill script checks the replica and runs the failover.

It is a reference setup, not a production platform. [Design limits](#design-limits) lists what it leaves out.

## How it works

```mermaid
flowchart LR
  user([Users]) --> dns["Route 53<br/>failover records"]
  dns -->|normal| albp["Primary load balancer<br/>(eu-west-1)"]
  dns -.->|primary health check fails| albs["Standby load balancer<br/>(eu-central-1)"]
  albp --> asgp["Web servers<br/>(2)"]
  albs --> asgs["Web servers<br/>(1, warm)"]
  asgp --> dbp[("PostgreSQL<br/>primary")]
  asgs --> dbr[("PostgreSQL<br/>read replica")]
  dbp ==>|asynchronous replication| dbr
  dbp -.->|automated backups copied| bk[("Backups in DR region")]
  kms["KMS multi-Region key<br/>primary + replica"] -.-> dbp
  kms -.-> dbr
  sec["Secrets Manager<br/>secret + replica"] -.-> asgp
  sec -.-> asgs
```

In normal operation the primary region serves all traffic. The standby runs one web server and a read-only replica, so it is already built, patched and tested when it is needed.

| Part | What happens in a failure |
|------|---------------------------|
| Traffic | Automatic. Route 53 checks the primary load balancer. When the check fails, it answers with the standby load balancer. |
| Web servers | The standby group is already running. The drill grows it to the primary size. |
| Database | By hand. You promote the replica with the drill script. Promotion cannot be undone and loses the transactions the replica has not received yet, so a person decides. |
| Encryption keys | Nothing to do. The multi-Region key has a replica key in the DR region with the same key material. |
| Credentials | Nothing to do. Secrets Manager keeps a copy of the secret in the DR region, encrypted with the replica key. |
| Backups | Nothing to do. RDS copies the automated backups of the primary to the DR region, as a second way to recover. |

## RPO and RTO

Both are targets that you set and measure. This repository does not claim a number.

- **RPO** (data you may lose) is the replica lag. The variable `rpo_seconds` (default 300) sets the threshold of a CloudWatch alarm on the `ReplicaLag` metric. The drill refuses to promote when the lag is above it, unless you pass `--accept-data-loss`.
- **RTO** (time to recover) is the sum of four things: detection (the health check interval times the failure threshold, 30 s times 3 by default), the decision of a person, the promotion of the replica, and the time the extra web servers need to pass the load balancer check. The drill prints how long each step took, so you can measure the sum in your own account.

## What it creates

In the primary region:

- A VPC with two public subnets (load balancer only) and two private subnets (web servers and database). The private subnets have no route to the internet.
- An internet-facing application load balancer with an HTTPS listener (TLS 1.3 policy) and an HTTP listener that redirects to HTTPS.
- An Auto Scaling group of web servers on Amazon Linux 2023: IMDSv2 required, encrypted root volume, no SSH, no public address.
- An RDS PostgreSQL 17 instance, encrypted, not public, with automated backups.
- A multi-Region KMS key and a Secrets Manager secret with the database credentials.

In the DR region:

- The same network and load balancer, and a smaller Auto Scaling group.
- A cross-region read replica, encrypted with the replica key, with the same instance class as the primary.
- Copies of the automated backups, the replica key and the secret.
- A CloudWatch alarm on replica lag.

Global:

- A Route 53 health check of the primary load balancer and two failover alias records (PRIMARY and SECONDARY) for your host name.

## Layout

| Path | What it holds |
|------|---------------|
| `versions.tf`, `providers.tf` | Terraform and provider versions, the S3 backend, default tags |
| `variables.tf`, `main.tf`, `outputs.tf` | The root module that wires the modules together |
| `modules/kms` | Multi-Region key and its replica |
| `modules/network` | VPC, subnets, routes, security groups of the load balancer and the web servers |
| `modules/secret` | Database credentials in Secrets Manager, replicated |
| `modules/db_primary` | The primary PostgreSQL instance |
| `modules/db_replica` | The cross-region replica, the copied backups and the lag alarm |
| `modules/web` | Load balancer, launch template, Auto Scaling group, instance role, sample service |
| `modules/dns` | Health check and failover records |
| `tests/`, `modules/*/tests/` | Terraform tests that run against a mock AWS provider |
| `drill/` | The failover drill script and its tests |
| `docs/runbook.md` | Failover, verification, re-protection, fail back, drill IAM policy |

## Prerequisites

- Terraform 1.11 or newer. The database password is a write-only argument, which needs 1.11. The S3 backend uses native state locking, which needs 1.10.
- AWS credentials in your shell with permission to create the resources above in both regions.
- An S3 bucket for the state, with versioning on. Keep it in the DR region, or replicate it, so that the state is reachable when the primary region is not.
- A public Route 53 hosted zone and a host name inside it.
- An ACM certificate for that host name in each region. Certificates are regional.

## Usage

```bash
cp terraform.tfvars.example terraform.tfvars
# edit terraform.tfvars: zone_id, record_name and the two certificate ARNs

terraform init \
  -backend-config="bucket=<state-bucket>" \
  -backend-config="key=dr/dev/terraform.tfstate" \
  -backend-config="region=<state-bucket-region>"
```

The database password is not in `terraform.tfvars`. Generate it in your shell and pass it as an environment variable. Terraform sends it to RDS and to Secrets Manager and does not store it in the state or in a plan file.

```bash
export TF_VAR_db_password="$(aws secretsmanager get-random-password \
  --password-length 32 --exclude-punctuation --query RandomPassword --output text)"

terraform plan
terraform apply
```

- The first apply takes a while: RDS creates the primary first, and the replica only after that.
- Later applies do not need `TF_VAR_db_password`. To change the password, set a new value and raise `db_password_version` by one.
- Apply the whole stack once with Terraform. After a failover, do not apply again before you have read [the runbook](docs/runbook.md).

## Run the drill

The drill reads the settings that Terraform exports.

```bash
terraform output -json drill_config > drill.json
pip install --require-hashes -r drill/requirements.txt

python drill/dr_drill.py status                  # read-only
python drill/dr_drill.py failover                # checks and the plan, changes nothing
python drill/dr_drill.py failover --execute      # promotes the replica and grows the standby group
python drill/dr_drill.py failover --execute --force-dns   # also moves DNS during a drill
python drill/dr_drill.py reset-dns               # takes DNS back after a drill
```

- `status` exits with 0 when the replica is healthy and within the RPO, and with 1 otherwise.
- `failover` stops before any change when the instance is not a replica, is not available, has lag above the RPO or no lag data, or when the standby group cannot grow to the target size.
- `--force-dns` inverts the health check of the primary through the Route 53 API. In a real outage you do not need it: the check fails by itself.
- `.github/workflows/drill.yml` runs the same commands from GitHub Actions by hand, with OIDC and an approval on the `dr-drill` environment. It needs the AWS setup in [the runbook](docs/runbook.md). CI does not run it.

## Variables

| Name | Default | Description |
|------|---------|-------------|
| `application` | none, required | Application name. Lowercase letters, digits and single hyphens, up to 21 characters. |
| `environment` | none, required | Environment name such as `dev`. Same rules, up to 8 characters. |
| `zone_id` | none, required | ID of an existing public Route 53 hosted zone. |
| `record_name` | none, required | Host name of the application, inside the zone. |
| `primary_certificate_arn` | none, required | ACM certificate for `record_name` in the primary region. |
| `dr_certificate_arn` | none, required | ACM certificate for `record_name` in the DR region. |
| `db_password` | `null` | Database password, ephemeral. Needed on the first apply, see [Usage](#usage). |
| `db_password_version` | `1` | Raise it to write `db_password` again. |
| `primary_region` | `eu-west-1` | Region that serves traffic. |
| `dr_region` | `eu-central-1` | Region that takes over. Must differ. |
| `primary_vpc_cidr`, `dr_vpc_cidr` | `10.10.0.0/16`, `10.20.0.0/16` | VPC ranges. Must not overlap. |
| `instance_type` | `t3.micro` | EC2 instance type, x86_64. |
| `primary_capacity` | `2` | Web servers in the primary region. |
| `standby_capacity` | `1` | Web servers kept running in the DR region. At least 1. |
| `db_instance_class` | `db.t3.micro` | RDS instance class, also used by the replica. |
| `db_allocated_storage` | `20` | Database storage in GiB. |
| `db_name`, `db_username` | `app`, `app_admin` | First database and master user. |
| `db_multi_az` | `false` | Standby of the primary database in a second zone of the primary region. |
| `backup_retention_days` | `7` | Days to keep automated backups, in both regions. |
| `rpo_seconds` | `300` | The most replica lag you accept. |
| `health_check_interval` | `30` | Seconds between health checks, 10 or 30. |
| `health_check_failures` | `3` | Failed checks before DNS moves to the standby. |
| `alarm_topic_arns` | `[]` | SNS topics in the DR region for the lag alarm. |
| `deletion_protection` | `false` | Block deletion of the databases and load balancers. Set it to `true` for anything real. |

## Checks

| Where | What runs |
|-------|-----------|
| `.github/workflows/ci.yaml`, `terraform` job | `terraform fmt -check`, `terraform validate`, `terraform test` for the root module and for every module, `tflint` with the Terraform and AWS rule sets, and an advisory Checkov scan |
| `.github/workflows/ci.yaml`, `drill` job | `ruff`, `mypy --strict` and 18 `pytest` tests of the drill script, with the AWS clients replaced by fakes |
| `.github/workflows/ci.yaml`, `pre-commit` job | `terraform_fmt` and the file hooks: merge conflict markers, trailing whitespace, file endings, YAML syntax, private keys, AWS credentials |

The Terraform tests use a mock AWS provider. They check the design rules, for example that the replica is encrypted with the key of the DR region, that the secret value is written write-only, that the failover records are PRIMARY and SECONDARY, and that the standby group has at least one instance. They need no AWS account.

CI has no AWS credentials. It checks the code and the drill logic. It does not deploy, and it does not run a failover.

## Design limits

- **Warm standby, not active-active.** One region writes. The other region waits.
- **Database promotion is manual and final.** Replication is asynchronous, so a promotion loses what the replica has not received. After a failover there is no replica until you build one, see [the runbook](docs/runbook.md). The Terraform code does not swap the roles of the two regions.
- **DNS fails over on the web tier only.** The health check watches the primary load balancer. A broken database in a healthy region does not move DNS.
- **The sample service is a placeholder.** It answers `/healthz` and `/readyz` and checks that the database port answers. It does not read the secret or run a query. Replace it with your application.
- **Web servers cannot reach AWS APIs.** There is no NAT gateway and there are no VPC endpoints. An application that reads the secret needs a Secrets Manager endpoint, and a KMS endpoint, in each VPC.
- **No access to the servers.** There is no SSH and no Session Manager, which would also need endpoints.
- **The password does not rotate.** There is no rotation function. You rotate it by raising `db_password_version`.
- **One account.** A copy of the data in a separate account, for ransomware or account loss, is not included.
- **Only a database and a web tier.** No object storage, queues, caches, WAF or CDN, and no private DNS.
- **Cost.** You pay for two load balancers, the standby servers, the replica, the copied backups and cross-region data transfer, whether or not a failover happens.

## License

Copyright 2026 Ahmed Badawy. Licensed under the GNU Affero General Public License v3.0 (AGPL-3.0-only). You may use, change and share it under those terms, and if you run a changed version as a network service you must offer its source to the users of that service. See [LICENSE](LICENSE).
