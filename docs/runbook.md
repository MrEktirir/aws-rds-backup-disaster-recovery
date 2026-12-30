# OMDRS recovery runbook

## Declare and contain

The incident lead records the first known impact in UTC, freezes writes, suspends workers and assigns a database operator and an independent reviewer. Preserve transaction evidence and identify the earliest corrupting commit. Track a five-minute data loss budget and a 30-minute service recovery budget. Notify stakeholders at declaration, on likely breach and after business sign-off. Escalate immediately if the safe restore window is uncertain.

Work from the repository root in an authorized shell. Disable tracing. Confirm the account against the deployment record privately and check the source identifier, tags, encryption, status and restorable window. Never paste credentials or raw AWS output into tickets.

```bash
set -euo pipefail
export AWS_PROFILE=rds-backup-dr AWS_REGION=eu-central-1 AWS_PAGER=""
aws sts get-caller-identity
source_id=$(terraform -chdir=infrastructure output -raw database_identifier)
test "$source_id" = rds-backup-dr-source
describe_db() {
  aws rds describe-db-instances --db-instance-identifier "$1" \
    --query 'DBInstances[0]' --output json
}
source_db=$(describe_db "$source_id")
jq '{DBInstanceStatus,TagList,StorageEncrypted,EarliestRestorableTime,LatestRestorableTime}' <<<"$source_db"
```

## Select a recovery point

* For accidental deletion, choose the last confirmed clean UTC timestamp inside the source window. Verify it predates the harmful transaction. If logs lag, wait and recheck. Record any lost good writes and obtain business acceptance before proceeding.
* For instance loss, find an available encrypted snapshot with verified provenance and a corresponding integrity report. The lab baseline predates the extra orders. If the source is gone, recover subnet, security group and parameter settings from deployment records.
* For a regional outage, inspect the last completed Ireland copy and its key. A transfer in progress is unusable. Obtain approval for regional networking, parameter group, access path and database spend. Restore from the local copy using regional IDs and a regional secret, then perform the same validation against the baseline. If unavailable, escalate to the incident lead. Never reuse Frankfurt network IDs in Ireland.

## Restore to an isolated instance

The examples assume a live Frankfurt source. Verify the proposed target is absent using the RDS inventory. Record request time immediately before running **one** restore command. Use a new target for each drill. Confirm engine compatibility, capacity and KMS access first.

```bash
snapshot=rds-backup-dr-baseline-snapshot
common=(--db-instance-class db.t4g.small --no-publicly-accessible --no-multi-az
  --db-subnet-group-name "$(jq -er .DBSubnetGroup.DBSubnetGroupName <<<"$source_db")"
  --vpc-security-group-ids "$(terraform -chdir=infrastructure output -raw database_security_group_id)"
  --db-parameter-group-name "$(terraform -chdir=infrastructure output -raw database_parameter_group)")
aws rds describe-db-instances --query 'DBInstances[].DBInstanceIdentifier'
```

Snapshot path

```bash
target=rds-backup-dr-snapshot-restore
date -u
aws rds restore-db-instance-from-db-snapshot --db-instance-identifier "$target" \
  --db-snapshot-identifier "$snapshot" "${common[@]}" --query DBInstance.DBInstanceStatus
```

PITR path

```bash
target=rds-backup-dr-pitr-restore
date -u
aws rds restore-db-instance-to-point-in-time --source-db-instance-identifier "$source_id" \
  --target-db-instance-identifier "$target" --restore-time "${safe_utc:?set verified recovery timestamp}" \
  "${common[@]}" --query DBInstance.DBInstanceStatus
```

Wait with `aws rds wait db-instance-available --db-instance-identifier "$target"` and record UTC availability. Check RDS events on timeout before retrying. If MasterUserSecret is absent, enable independent credentials on the new target with `aws rds modify-db-instance --db-instance-identifier "$target" --manage-master-user-password --apply-immediately --query DBInstance.DBInstanceStatus`. Wait again. Confirm the secret is active, pending changes empty, parameters in sync, encryption enabled, access private and sizing correct. Review backup retention separately. Zero days is acceptable only for disposable validation. Restore approved protection and monitoring before serving traffic.

## Connect and validate

Use a separate terminal for each SSM session. Set the profile and region there too. Reuse an existing tunnel only after confirming its remote destination. Use 15432 for the source and 15433 for one restore at a time. Close stale sessions before switching.

```bash
open_tunnel() {
  aws ssm start-session --target "$(terraform -chdir=infrastructure output -raw runner_instance_id)" \
    --document-name AWS-StartPortForwardingSessionToRemoteHost \
    --parameters "$(jq -nc --arg h "$1" --arg p "$2" '{host:[$h],portNumber:["5432"],localPortNumber:[$p]}')"
}
open_tunnel "$(describe_db "$target" | jq -er .Endpoint.Address)" 15433
```

In the operator shell, bind both endpoint and secret from the same API record before every SQL session. Use a fresh private evidence directory. Keep the approved reference separate.

```bash
select_database() {
  local record
  record=$(describe_db "$1") || return 1
  jq -e --arg id "$1" '.DBInstanceIdentifier==$id and .DBInstanceStatus=="available" and
    .MasterUserSecret.SecretStatus=="active"' <<<"$record" >/dev/null || return 1
  DB_HOST=$(jq -er .Endpoint.Address <<<"$record") || return 1
  DB_SECRET_ARN=$(jq -er .MasterUserSecret.SecretArn <<<"$record") || return 1
  LOCAL_PORT=$2
  export DB_HOST DB_SECRET_ARN LOCAL_PORT
}
select_database "$target" 15433
bash scripts/run_sql.sh -c '\conninfo'
bash scripts/run_sql.sh -qAt -f sql/03_integrity_report.sql > "$run/restored.json"
python3 scripts/verify_integrity.py "$reference" "$run/restored.json" "$rows"
date -u
```

Use 300000 rows for the baseline or 300500 for the PITR checkpoint. Stop on any mismatch. Preserve both reports, review transaction boundaries, schema and TLS, then select another approved clean point if needed. Never run load or deletion SQL on the restore.

## Return to service and close

Have the business owner reconcile payments, orders and inventory against independent records. With authorization, change application endpoint and secret together, recycle pools, smoke-test reads and a controlled transaction, then resume workers gradually. Watch errors, latency and duplicate payments. On regression freeze writes, isolate the target and reconcile divergent writes before routing to an approved healthy backend. Never redirect to a known damaged database.

Record validation and service resumption separately. Subtract impact time from each, retaining operator delays. Compare impact time with the chosen data point for temporal RPO. Document exceptions and hand off to the incident lead for review. In this drill stop after validation, close the restore tunnel and delete only the verified disposable target. Follow the README approval process for final disposal.
