# PostgreSQL disaster recovery on Amazon RDS

An e-commerce operator needs to recover orders, payments and stock after a database loss or an accidental deletion. This exercise used synthetic transactions to test whether a restored database could reproduce a known business state within five minutes of data loss and 30 minutes of elapsed recovery time.

**Both Frankfurt restores reproduced their reference data. PITR missed both time targets.** Ireland received an encrypted snapshot copy. Regional service recovery remains untested.

## Architecture

```mermaid
flowchart LR
  Client["Operator / psql"] -->|SSM port forwarding| Runner
  Client -->|Managed credentials| Secrets["Secrets Manager"]
  subgraph Frankfurt["eu-central-1"]
    subgraph VPC["Project VPC"]
      Runner["EC2 runner · public subnet"] -->|TLS 5432| DB["Private RDS PostgreSQL"]
      Runner -->|TLS 5432| Test["Temporary restore"]
    end
    DB --> Logs["CloudWatch PostgreSQL logs"]
    DB --> Manual["Encrypted manual snapshot"]
    DB --> Auto["7-day automated backups and logs"]
    Manual -->|Snapshot restore| Test
    Auto -->|PITR| Test
  end
  subgraph Ireland["eu-west-1"]
    Copy["Encrypted snapshot copy"]
  end
  Manual -->|Cross-region copy| Copy
```

Terraform provisions a Single-AZ PostgreSQL 16.16 source on db.t4g.small with 20 GiB gp3, two private database subnets, and a t4g.micro runner. Recovery instances and manual snapshots are managed separately. The runner has no inbound SSH rule. Security groups restrict database access to the runner. PostgreSQL requires TLS and the SQL wrapper verifies the endpoint hostname against the RDS CA bundle while connecting through loopback. Keep the runner role and local operator credentials separate. The runner role can read the source secret.

## Results

| Exercise | Rows verified | Table hashes | Request to available | Request to SQL validation |
|---|---:|---:|---:|---:|
| Manual snapshot | 300,000 | 8/8 | 8m35s | 17m52s |
| Point-in-time recovery | 300,500 | 8/8 | 14m07s | 47m00s |
| Ireland copy | Untested | Untested | 1m13s | Untested |

Both restores matched seven business metrics with zero violations across six checks. After the snapshot drill, 100 new orders added 500 related rows. The simulated deletion removed 1,000 rows. The selected PITR point was 9m56s old at disaster start. No additional writes occurred in that gap. **Disaster to validation took 49m51s**, including operator delays. The snapshot exercise demonstrated the request-based recovery target only. Its recovery point was about 9m18s old at request time.

See [measurements and evidence](reports/recovery_results.md) and the [incident runbook](docs/runbook.md). These single observations cannot predict production performance. The exercise excluded continuous workload, application cutover, regional restore and failback. The Ireland copy contains the older baseline.

## Reproduce

### Check the evidence offline

From the repository root with Python 3, run

```bash
python3 scripts/verify_integrity.py reports/baseline_integrity.json reports/snapshot_restore_integrity.json 300000
python3 scripts/verify_integrity.py reports/pitr_pre_disaster_integrity.json reports/pitr_restore_integrity.json 300500
```

### Run a fresh lab

Use an isolated account with approved spend and no conflicting resources. The budget goal was USD 3 with an upper target of USD 5. Neither is guaranteed. Instances, storage, snapshots, public IPv4, secrets, logging and transfers can incur charges. Actual charges require billing evidence.

1. Install Terraform 1.17 or later within 1.x, AWS CLI v2, Session Manager plugin, Bash, jq, Python 3 and psql. Install the [RDS global CA bundle](https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem) at `~/.postgresql/global-bundle.pem`. Confirm engine availability and authenticate the named profile. Review the Terraform plan before applying.
2. Use a fresh checkout and empty Terraform state. Never run these steps over an existing incident or damaged source.

```bash
export AWS_PROFILE=rds-backup-dr AWS_REGION=eu-central-1 AWS_PAGER=""
aws sts get-caller-identity
terraform -chdir=infrastructure init
terraform -chdir=infrastructure validate
terraform -chdir=infrastructure plan -out=deployment.tfplan
terraform -chdir=infrastructure apply deployment.tfplan
python3 scripts/generate_data.py
run=$(mktemp -d)
```

3. Load the shell functions from the [runbook](docs/runbook.md) in the appropriate terminals. Confirm the runner is online in Systems Manager. Use `open_tunnel "$(describe_db "$source_id" | jq -er .Endpoint.Address)" 15432` in a dedicated terminal. In the operator shell run the following once on the empty lab database.

```bash
select_database "$source_id" 15432
bash scripts/run_sql.sh -c '\conninfo'
bash scripts/run_sql.sh -f sql/01_create_schema.sql
bash scripts/run_sql.sh -f sql/02_load_data.sql
bash scripts/run_sql.sh -qAt -f sql/03_integrity_report.sql > "$run/baseline.json"
snapshot=rds-backup-dr-baseline-snapshot
aws rds create-db-snapshot --db-instance-identifier "$source_id" --db-snapshot-identifier "$snapshot" --query DBSnapshot.Status
aws rds wait db-snapshot-available --db-snapshot-identifier "$snapshot"
```

4. Follow the snapshot restore path with `reference="$run/baseline.json"` and `rows=300000`. Preserve the validated report before reusing its filename. Remove the disposable restore after successful checks. Keep the original snapshot.
5. Reselect the lab source with `select_database "$source_id" 15432`. Run `bash scripts/run_sql.sh -f sql/04_generate_new_transactions.sql`. Capture a new report with SQL 03 into `"$run/pre.json"`. Record `safe_utc=$(date -u +%FT%TZ)` after commit. Wait until the restorable window includes it. Only on the authorized disposable source, deliberately run `bash scripts/run_sql.sh -f sql/05_simulate_accidental_deletion.sql` and preserve its timestamps. Follow the PITR runbook path with `reference="$run/pre.json"` and `rows=300500`. Leave the damaged source unchanged.
6. Verify the baseline is available and encrypted. In Ireland check `aws kms describe-key --region eu-west-1 --key-id alias/aws/rds` and confirm the alias target matches the enabled AWS-managed encryption key. Stop if unresolved. Never assume a placeholder alias is usable. Check destination name availability before copying.

```bash
arn=$(aws rds describe-db-snapshots --db-snapshot-identifier "$snapshot" --query 'DBSnapshots[0].DBSnapshotArn' --output text)
copy=rds-backup-dr-baseline-ireland
aws rds copy-db-snapshot --region eu-west-1 --source-region eu-central-1 \
  --source-db-snapshot-identifier "$arn" --target-db-snapshot-identifier "$copy" \
  --kms-key-id alias/aws/rds --query DBSnapshot.Status
aws rds wait db-snapshot-available --region eu-west-1 --db-snapshot-identifier "$copy"
```

Verify the copy's source, status, encryption and KMS key using describe-db-snapshots. Obtain separate approval before creating a customer-managed key or deploying regional infrastructure.

## Cleanup and evidence

[Cleanup inventory](reports/cleanup.md) · Approved teardown completed and verified in both regions on 30 December 2026. All 24 Terraform resources and both manual snapshots were removed.

Preserve sanitized evidence first. Check both regions against Terraform state, project tags and exact resource identities. After explicit disposal approval, close tunnels, remove validated temporary instances, review `terraform -chdir=infrastructure plan -destroy` and run `terraform -chdir=infrastructure destroy`. The source configuration skips a final snapshot and deletes automated backups. Separately delete only the two confirmed manual snapshots after confirming retention requirements. Verify empty Terraform state and repeat the service inventory, including managed secrets, retained backups, log groups, volumes, interfaces, networks and global IAM. Record delayed deletions and revisit them.

Keep local state, plans, credentials, generated CSVs, private logs and operator notes outside Git. Review all candidate files for sensitive values before staging.
