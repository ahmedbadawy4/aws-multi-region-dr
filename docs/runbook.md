# Runbook: fail over to the DR region

Read this before you run the drill against a system that matters. Placeholders in angle brackets are values from `terraform output` or from your `terraform.tfvars`.

Sections 1 to 4 are what the drill script automates and tests. Sections 5 to 7 are a manual outline. This repository does not automate them and CI does not run them.

## 1. Decide

Promoting the replica is a one-way step. The old primary stops being the source of truth and replication ends. Fail over when the primary region cannot serve users and you expect that to last longer than you can accept, and when a person with authority has said so.

Do not fail over for a problem in one web server or in one availability zone. The Auto Scaling group replaces a failed web server, and RDS Multi-AZ (`db_multi_az`) covers the loss of the database's availability zone.

## 2. Check

```bash
python drill/dr_drill.py status
```

| Field | What you want |
|-------|---------------|
| `is_replica` | `true`. If it is `false`, the instance was already promoted. |
| `db_status` | `available` |
| `lag_seconds` | At or below `rpo_seconds`. `null` means CloudWatch has no recent data, which is normal when the primary region is down. |
| `dns_forced` | `false` unless someone ran a drill with `--force-dns` |

During a real regional outage the lag metric can be old or missing. The lag you see is then the lag at the last moment the primary was alive. Decide whether to accept that and pass `--accept-data-loss`.

## 3. Fail over

```bash
python drill/dr_drill.py failover                   # checks and the plan, changes nothing
python drill/dr_drill.py failover --execute         # promote, then grow the standby group
```

In order, `--execute` does this:

1. Promotes the replica and sets its backup retention to `backup_retention_days`. It waits until the instance is available and no longer a replica.
2. Sets the desired capacity of the standby group to the primary size and waits until that many instances are in service and healthy.
3. Prints the time each step took, and the total.

DNS needs no step in a real outage. Route 53 answers with the standby load balancer once the health check of the primary fails: `health_check_interval` times `health_check_failures`, 90 seconds by default, plus resolver caching.

During a drill, when the primary is healthy, add `--force-dns`. It inverts the health check of the primary through the Route 53 API, so Route 53 answers with the standby.

If a step stops with an error, nothing after it ran. The message says which check failed or which wait timed out. Fix the cause and run the command again: the checks refuse to promote twice.

## 4. Verify

```bash
curl -s https://<record_name>/healthz
curl -s https://<record_name>/readyz
```

`/readyz` of the sample service shows `"region": "<dr_region>"` and `"database": true` when the web servers in the DR region reach the database port. It does not test a write. A write test needs a client inside the DR VPC. This setup has no bastion, so use your application's own checks.

To see that the replica is now standalone:

```bash
aws rds describe-db-instances --region <dr_region> \
  --db-instance-identifier <dr_db_identifier> \
  --query 'DBInstances[0].[DBInstanceStatus,ReadReplicaSourceDBInstanceIdentifier]'
```

The second value is `null` after the promotion.

## 5. After a failover (manual)

- There is no replica any more. The system runs on one database instance in the DR region until you build protection again.
- The promoted instance is single-AZ unless you set `db_multi_az` for the DR region. Turn Multi-AZ on:

  ```bash
  aws rds modify-db-instance --region <dr_region> --db-instance-identifier <dr_db_identifier> --multi-az --apply-immediately
  ```

- Build a new replica of the promoted instance in the old primary region, or in a third region, as soon as that region is healthy:

  ```bash
  aws rds create-db-instance-read-replica \
    --region <new-replica-region> \
    --source-region <dr_region> \
    --db-instance-identifier <new-replica-identifier> \
    --source-db-instance-identifier arn:aws:rds:<dr_region>:<account-id>:db:<dr_db_identifier> \
    --kms-key-id <key ARN in the new replica region> \
    --db-instance-class <same class as the primary> \
    --db-subnet-group-name <subnet group> \
    --vpc-security-group-ids <security group>
  ```

- **Do not run `terraform apply` while the promoted instance serves traffic.** Terraform still describes it as a replica and would plan changes to it. **Never run `terraform apply -replace` on it**: that deletes the instance that holds your live data.

## 6. Fail back (manual outline)

Fail back only when the old primary region is healthy and stable. The old primary instance holds data that is older than the promoted instance. Do not send traffic to it.

1. Keep the system on the DR region until the old region is stable.
2. Build a replica of the promoted instance in the old region, as in section 5. To keep the host name that the web servers use, delete the stale old primary first, after you have taken a snapshot of it, and give the new replica its identifier.
3. Wait until the replica lag is close to zero. Stop writes in the application.
4. Promote the new replica, then run `python drill/dr_drill.py reset-dns` if you forced DNS, and scale the standby group back down.
5. Rebuild the DR replica from the new primary.
6. Reconcile the Terraform state with what now exists. This is a planned change: read `terraform plan` line by line and use `terraform import` or `terraform state rm` where it differs. Do it when traffic is stable, not during the incident.

## 7. Recover from the copied backups (manual outline)

If the replica is lost or damaged too, the automated backups of the primary are copied to the DR region. You can restore from them to a new instance, to the latest restorable time or to a point in time:

```bash
aws rds describe-db-instance-automated-backups --region <dr_region>

aws rds restore-db-instance-to-point-in-time \
  --region <dr_region> \
  --source-db-instance-automated-backups-arn <automated backup ARN from the command above> \
  --target-db-instance-identifier <new-identifier> \
  --use-latest-restorable-time \
  --db-subnet-group-name <subnet group> \
  --vpc-security-group-ids <security group>
```

The restored instance has a new host name. Point the web servers at it.

## Run a drill

The failover is real: it promotes your DR replica. A drill on the live pair leaves you without a replica until you rebuild one. Rehearse on a copy of the stack instead.

1. Create a second stack with its own state key and a different `environment`, for example `drill`, with a host name in your hosted zone.
2. Run `status`, then `failover --execute --force-dns`, and write down the step times that it prints.
3. Verify as in section 4.
4. Run `reset-dns`, then `terraform destroy` for the drill stack.
5. Compare the total with your RTO, and the lag you saw with your RPO. Change `rpo_seconds`, `standby_capacity` or the health check settings if they do not fit.

## Run the drill from GitHub Actions

`.github/workflows/drill.yml` runs the same commands by hand. Set up in your AWS account and in GitHub first:

1. **An IAM role for GitHub OIDC** (an OIDC identity provider for `token.actions.githubusercontent.com` must exist in the account). Trust policy:

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Principal": { "Federated": "arn:aws:iam::<account-id>:oidc-provider/token.actions.githubusercontent.com" },
         "Action": "sts:AssumeRoleWithWebIdentity",
         "Condition": {
           "StringEquals": {
             "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
             "token.actions.githubusercontent.com:sub": "repo:<owner>/<repo>:environment:dr-drill"
           }
         }
       }
     ]
   }
   ```

2. **Permissions** of the role. They cover what the drill calls and nothing else:

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       {
         "Effect": "Allow",
         "Action": ["rds:DescribeDBInstances", "cloudwatch:GetMetricStatistics", "autoscaling:DescribeAutoScalingGroups"],
         "Resource": "*"
       },
       {
         "Effect": "Allow",
         "Action": "rds:PromoteReadReplica",
         "Resource": "arn:aws:rds:<dr_region>:<account-id>:db:<dr_db_identifier>"
       },
       {
         "Effect": "Allow",
         "Action": "autoscaling:SetDesiredCapacity",
         "Resource": "arn:aws:autoscaling:<dr_region>:<account-id>:autoScalingGroup:*:autoScalingGroupName/<dr_asg_name>"
       },
       {
         "Effect": "Allow",
         "Action": ["route53:GetHealthCheck", "route53:UpdateHealthCheck"],
         "Resource": "arn:aws:route53:::healthcheck/<health_check_id>"
       }
     ]
   }
   ```

3. **A GitHub environment named `dr-drill`** with required reviewers, so that nobody can start a failover without a second person.
4. **Environment variables** on that environment: `AWS_DRILL_ROLE_ARN` (the role), `DR_REGION`, and `DRILL_CONFIG` (the output of `terraform output -json drill_config`).
