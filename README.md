# Amazon RDS PostgreSQL | Backup & Disaster Recovery

**An evidence-driven recovery engineering lab for a synthetic order management system.**

Both Frankfurt database restores matched their reference data; PITR exceeded both time objectives. Ireland received an encrypted snapshot copy, but no regional database was restored.

**Experiment date:** 30 December 2026 (UTC) · **Workload:** 300,000 initial synthetic rows · **Environment:** disposable, destroyed after the experiments.

## 1. Executive summary

OMDRS is a synthetic order management and disaster recovery system. An encrypted PostgreSQL 16.16 source with 300,000 initial rows was restored twice to independent databases; both passed full-table hash and business-invariant comparisons. The manual snapshot restore validated in 17m52s from request; PITR validated in approximately 49m51s from impact and missed both objectives. An encrypted copy reached Ireland in 73 s, but regional restoration was not tested. The disposable resources were removed after evidence collection.

[Recovery results](reports/recovery_results.md) · [Runbook](docs/runbook.md) · [Cleanup evidence](reports/cleanup.md)

## 2. Business problem and failure model

A running database with missing orders or inconsistent payments is not an acceptable recovery. OMDRS models three failure scenarios:

| Failure | Mechanism | Test coverage |
| --- | --- | --- |
| Instance loss | Restore a manual snapshot | New local instance validated; source not physically destroyed |
| Accidental deletion | Restore a known clean timestamp | Committed deletion and PITR tested |
| Regional loss | Encrypted cross-region copy and restore | Copy tested; no regional restore |

High availability addresses availability rather than historical recovery from unwanted committed changes. Single-AZ is intentional. No real customer data, payment processor or production traffic is involved.

## 3. Recovery objectives and acceptance criteria

**RPO target: 5 minutes (300 s). RTO target: 30 minutes (1,800 s).** These are exercise objectives, not AWS guarantees.

- Temporal RPO: incident time minus selected clean data point; separately count missing legitimate transactions.
- Infrastructure recovery: request to first observed available status.
- Validated database recovery: request to successful SQL integrity comparison.
- Incident-to-validation: impact to validation, distinct from actual service return.

Accept a recovered dataset only if eight table counts and SHA-256 fingerprints match their reference, all seven business metrics match and six violation counts are zero. Verify private encrypted configuration, target credentials and TLS before validation. Neither data match nor infrastructure availability alone demonstrates service RTO.

## 4. System architecture

```mermaid
flowchart LR
    Operator["Operator / GitHub Codespaces<br/>AWS CLI · Terraform · psql · Python"]
    SSM["AWS Systems Manager<br/>Session Manager"]
    Secrets["AWS Secrets Manager<br/>Source and restore credentials"]
    CW["CloudWatch Logs<br/>PostgreSQL export"]
    Operator -->|"Authenticated AWS API"| SSM
    Operator -->|"Retrieve selected credentials"| Secrets
    subgraph FRA["Frankfurt · eu-central-1"]
        subgraph VPC["Dedicated project VPC"]
            EC2["EC2 t4g.micro<br/>SSM Agent · public subnet"]
            Source["Private PostgreSQL source<br/>db.t4g.small · Single-AZ"]
            Restore["Private temporary restore<br/>Snapshot OR PITR"]
            EC2 -->|"TCP 5432 / TLS"| Source
            EC2 -->|"TCP 5432 / TLS"| Restore
        end
        Snapshot["Encrypted manual<br/>baseline snapshot"]
        Auto["Automated backups<br/>7-day retention + transaction logs"]
        Source --> Snapshot
        Source --> Auto
        Snapshot -->|"Restore baseline"| Restore
        Auto -->|"Recover selected time"| Restore
    end
    SSM <-->|"Managed HTTPS session"| EC2
    Source --> CW
    Source -.->|"RDS-managed secret"| Secrets
    Restore -.->|"Independent managed secret"| Secrets
    subgraph IRE["Ireland · eu-west-1"]
        Copy["Encrypted manual copy<br/>No database deployed"]
    end
    Snapshot -->|"Cross-region copy"| Copy
```

Frankfurt contains the source and one sequential temporary recovery instance. Ireland contains only a snapshot copy. The CLI-created targets and manual snapshots are outside Terraform state.

## 5. Network and connectivity design

| Component | CIDR / rule | Purpose |
| --- | --- | --- |
| VPC | 10.0.0.0/16 | Dedicated lab boundary |
| Public subnet | 10.0.1.0/24 | Runner with public IP, outbound HTTPS for SSM and AWS APIs |
| Private A | 10.0.2.0/24 | RDS subnet group in first selected AZ |
| Private B | 10.0.3.0/24 | RDS subnet group in second selected AZ |
| Public route table | 0.0.0.0/0 via internet gateway | Internet egress for runner |
| Private route table | No external default route configured | Private database subnet routing |
| Runner security group egress | TCP 443 to 0.0.0.0/0; TCP 5432 to database SG | Management path and SQL connectivity |
| Database security group ingress | TCP 5432 from runner SG only | Source and recovery access |

The first selected AZ contains the runner subnet and private A; the second contains private B. The subnet group spans two AZs but the database is Single-AZ. DNS is enabled. No inbound SSH, NAT gateway or VPC endpoints are configured. Broad HTTPS egress and public IPv4 are cost-driven lab choices.

Implementation: [network.tf](infrastructure/network.tf), [security.tf](infrastructure/security.tf), [compute.tf](infrastructure/compute.tf).

## 6. Identity, encryption and security

| Identity | Responsibility |
| --- | --- |
| Authenticated operator profile | Deployment, RDS operations, Session Manager sessions, reading the selected RDS-managed secret and cleanup |
| EC2 instance role | SSM agent connectivity and narrowly scoped GetSecretValue / DescribeSecret on the original source secret |

The EC2 instance role trusts EC2 and attaches AmazonSSMManagedInstanceCore; its inline policy references only the source secret. RDS manages the source master password; restored instances receive independent managed credentials. IMDSv2 is required with one-hop response limit. RDS storage and the runner root volume are encrypted.

The SQL wrapper uses the PostgreSQL client with `sslmode=verify-full`, the RDS global CA bundle, the actual RDS hostname in PGHOST, and loopback as PGHOSTADDR. This combination connects through the local SSM tunnel while retaining hostname verification for the remote server.

The observed sessions negotiated TLSv1.3. The configured rds.force_ssl value is 1 (pending-reboot); verify parameter-group status as well as TLS. The wrapper disables tracing, extracts credentials into PGPASSWORD for psql and clears it at exit. Environment variables still need a trusted host. The lab uses a master account, not a least-privilege application role.

Implementation: [iam.tf](infrastructure/iam.tf), [database.tf](infrastructure/database.tf), [run_sql.sh](scripts/run_sql.sh). Do not expose credentials, private state, connection details or raw infrastructure logs in published reports.

## 7. Infrastructure as code

Terraform describes the repeatable source environment. The provider is pinned to the 6.75 patch series and the checked-in lock file selects AWS provider 6.75.0. The version constraint requires Terraform at least 1.17.0 and below 2.0.0. The original execution used Terraform 1.17.3.

| Managed resources | Count |
| --- | ---: |
| VPC, subnets, internet gateway | 5 |
| Route tables and associations | 5 |
| Security groups | 2 |
| Explicit security-group rules | 3 |
| RDS instance, subnet group, parameter group | 3 |
| EC2 runner | 1 |
| IAM role, instance profile, inline policy, managed policy attachment | 4 |
| CloudWatch Logs group | 1 |
| **Total** | **24** |

Two data sources discover available AZs and the current AL2023 ARM64 AMI. Default tags: Project=aws-rds-backup-disaster-recovery, Environment=learning, ManagedBy=Terraform. Resource prefix: rds-backup-dr.

The AL2023 t4g.micro runner uses an encrypted 8 GiB gp3 root volume, delete-on-termination and standard CPU credits. Bootstrap starts SSM, installs PostgreSQL 16 client and Python pip, downloads the RDS CA and writes a completion marker. The AMI is resolved dynamically; review a fresh plan.

See [infrastructure](infrastructure/) for the twelve Terraform files and provider lock.

## 8. Database configuration and backup policy

| Configuration | Source value |
| --- | --- |
| Database identifier / name | rds-backup-dr-source / omdrs |
| Engine / parameter family | PostgreSQL 16.16 / postgres16 |
| Instance type | db.t4g.small |
| Storage | 20 GiB gp3, encrypted, no storage autoscaling |
| Availability / reachability | Single-AZ, publicly accessible false |
| Master credential | RDS-managed master password |
| Automated backup retention | 7 days |
| Preferred backup window | 02:00–02:30 UTC |
| Preferred maintenance window | Sunday 03:00–03:30 UTC |
| Automated minor upgrades | Disabled for repeatable lab version |
| Apply changes | Immediately (static parameter behavior still applies) |
| PostgreSQL log export | CloudWatch Logs, configured source log retention 1 day |
| Deletion protection | Disabled (disposable lab only) |
| Final snapshot on deletion | Skipped |
| Delete automated backups on deletion | Enabled |

Manual snapshots preserve named recovery points; automated backups and transaction logs provide a timestamp range. Verify the published earliest and latest restorable times before attempting PITR. The source uses RDS-managed encryption; the destination copy uses a regional key. The temporary targets retain the source's sizing and network but are disposable; PITR evidence confirms retention 0 and deletion protection disabled. These settings are unsuitable for an unapproved production system.

## 9. Relational data model

```mermaid
erDiagram
    CUSTOMERS ||--o{ ORDERS : places
    CATEGORIES ||--o{ PRODUCTS : classifies
    PRODUCTS ||--o| INVENTORY : has
    ORDERS ||--o{ ORDER_ITEMS : contains
    PRODUCTS ||--o{ ORDER_ITEMS : referenced_by
    ORDERS ||--o| PAYMENTS : has
    INVENTORY ||--o{ INVENTORY_MOVEMENTS : records

    CUSTOMERS {
        bigint customer_id PK
        varchar first_name
        varchar last_name
        varchar email UK
        varchar country
        timestamptz created_at
    }
    CATEGORIES {
        bigint category_id PK
        varchar category_name UK
    }
    PRODUCTS {
        bigint product_id PK
        bigint category_id FK
        varchar sku UK
        varchar product_name
        numeric unit_price
        timestamptz created_at
    }
    INVENTORY {
        bigint inventory_id PK
        bigint product_id FK, UK
        int quantity
        timestamptz updated_at
    }
    ORDERS {
        bigint order_id PK
        bigint customer_id FK
        timestamptz order_date
        varchar status
        numeric total_amount
    }
    ORDER_ITEMS {
        bigint order_item_id PK
        bigint order_id FK
        bigint product_id FK
        int quantity
        numeric unit_price
        numeric line_total "Stored generated column"
    }
    PAYMENTS {
        bigint payment_id PK
        bigint order_id FK, UK
        varchar payment_method
        varchar payment_status
        numeric amount
        timestamptz payment_date
    }
    INVENTORY_MOVEMENTS {
        bigint movement_id PK
        bigint inventory_id FK
        varchar movement_type
        int quantity_change
        timestamptz movement_date
    }
```

| Table | Initial count | Role |
| --- | ---: | --- |
| customers | 10,000 | Synthetic customer identities |
| categories | 50 | Product classification |
| products | 5,000 | SKUs and unit prices |
| inventory | 5,000 | Current product stock |
| orders | 50,000 | Order headers |
| order_items | 150,000 | Three line items per generated order |
| payments | 50,000 | One modeled payment per order |
| inventory_movements | 29,950 | Stock change history |
| **Total** | **300,000** | |

The ER cardinalities describe SQL constraints: at most one payment per order and inventory record per product; generated data additionally requires one of each and exactly three items per order. Monetary values use NUMERIC(12,2), timestamps use TIMESTAMPTZ, and line_total is a stored generated value. CHECK constraints limit quantities, amounts, statuses and movement signs. Seven explicit secondary indexes cover category, customer, order/date, product and inventory/date access.

Implementation: [01_create_schema.sql](sql/01_create_schema.sql).

## 10. Synthetic data generation and ingestion

[generate_data.py](scripts/generate_data.py) uses seed 42, Python standard-library CSV and Decimal, synthetic example.com addresses and UTC-relative timestamps. It derives inventory from movement history, generates three distinct products per order and matching payments, and produces data/manifest.json with file hashes and counts. It checks the expected counts, three item rows per order, matching totals and non-negative stock.

[02_load_data.sql](sql/02_load_data.sql) uses client-side COPY in dependency order, verifies counts before COMMIT and runs ANALYZE afterwards. The original operator console recorded about 13 MB of CSV data and 25.797 s wall time for loading (about 11,629 rows/s, derived). This is one observation, not a benchmark or measured physical database size. Do not rerun the load against a populated source. Generated files are ignored by Git.

## 11. Integrity verification methodology

[03_integrity_report.sql](sql/03_integrity_report.sql) uses a read-only REPEATABLE READ transaction, UTC and ISO date style. Each full row is serialized with row_to_json, ordered by primary key, joined with newlines, encoded as UTF-8 and hashed with SHA-256. JSON also records counts, metrics and violations.

[verify_integrity.py](scripts/verify_integrity.py) parses monetary values with Decimal, checks report shape, hash format, counts and zero violations, then compares the full objects ignoring only capture time.

| Business metric | Baseline / snapshot | Pre-disaster / PITR |
| --- | ---: | ---: |
| Total order amount | 221,422,653.52 | 221,719,607.62 |
| Total order item amount | 221,422,653.52 | 221,719,607.62 |
| Total payment amount | 221,422,653.52 | 221,719,607.62 |
| Completed payment amount | 133,130,471.59 | 133,427,425.69 |
| Refunded payment amount | 44,270,464.14 | 44,270,464.14 |
| Inventory quantity | 6,396,248 | 6,396,248 |
| Inventory movement quantity | 6,396,248 | 6,396,248 |

Amounts are synthetic monetary units. The increase of 296,954.10 is calculated from the two references; stock stays unchanged because the new-order SQL does not update inventory.

| Invariant | Baseline | Snapshot | Pre-disaster | PITR |
| --- | ---: | ---: | ---: | ---: |
| Incorrect order item count | 0 | 0 | 0 | 0 |
| Order amount mismatch | 0 | 0 | 0 | 0 |
| Missing/mismatched payment amount | 0 | 0 | 0 | 0 |
| Inventory quantity mismatch | 0 | 0 | 0 | 0 |
| Negative inventory | 0 | 0 | 0 | 0 |
| Products without inventory | 0 | 0 | 0 | 0 |

Hash equivalence is stronger than counts or aggregates alone but does not verify grants, sequences, database objects or external systems. Ordered full-table aggregation may not scale indefinitely. Offline verification checks the recorded evidence without a new connection.

## 12. Experiment A: manual snapshot creation

**Question:** Can the original business state be preserved in an encrypted manual snapshot?

The baseline reference was captured at 11:42:13.809314 UTC. The source remained unchanged during the snapshot drill. The operator requested rds-backup-dr-baseline-snapshot from rds-backup-dr-source at 11:52:00 UTC; AWS recorded its creation at 11:52:03.841. It was first observed available at 11:57:03, **303 s (5m03s)** after request.

Source identity, encryption and availability were checked. The reported 20 GiB is allocated storage, not measured backup bytes. Availability alone does not prove recoverability; Experiment B restores and verifies this artifact.

Evidence: [creation timing](reports/snapshot_creation_timing.txt), [baseline](reports/baseline_integrity.json).

## 13. Experiment B: snapshot restoration

**Question:** Can the snapshot reproduce the original 300,000-row state?

Restore rds-backup-dr-baseline-snapshot to rds-backup-dr-snapshot-restore with the source's subnet/security/parameter groups, db.t4g.small, gp3, private access and Single-AZ. The source is not replaced.

| Milestone (UTC) | Time | Elapsed |
| --- | --- | ---: |
| Restore requested | 12:01:22 | 0 s |
| First observed available | 12:09:57 | 515 s |
| Secret active, retention 0, no pending changes | 12:14:47 | 805 s |
| SQL validation | 12:19:14 | **1,072 s** |

The initial restore had no RDS-managed secret. Enable independent managed credentials and zero backup retention only on the disposable target. Availability alone was insufficient: it returned while configuration was still pending. Check secret, retention and pending changes. The configuration timestamp is from the operator console; other milestones are tracked.

The validated target matched 8/8 hashes and 7/7 metrics, with all six violation counts zero. The 557 s after availability includes credential and operator work. The snapshot's age at request was ~558 s; no incident start was measured. Request-to-validation was within the exercise threshold, not proof of incident RPO or production RTO. Delete the temporary target after approval, retaining the source and snapshot.

Evidence: [timing](reports/snapshot_restore_timing.txt), [restored integrity](reports/snapshot_restore_integrity.json).

## 14. Experiment C: point-in-time recovery

**Question:** Can the database recover the latest known clean business state, including transactions absent from the manual snapshot?

[SQL 04](sql/04_generate_new_transactions.sql) validates initial counts, inserts 100 confirmed orders, 300 items and 100 completed payments, and calculates totals in one transaction. Stock tables are unchanged.

The clean point 12:40:16 UTC is inside the active restore window [verified at 12:46:52](reports/pitr_recovery_window.txt): earliest 09:16:32.800, latest 12:43:34. The operator waited after earlier polls showed the latest time was too old.

[SQL 05](sql/05_simulate_accidental_deletion.sql) deletes 200 orders (100 old, 100 new), 600 items and 200 payments in dependency order, with count checks before commit. Run only on an authorized disposable source.

| Table | Baseline | Before deletion | Damaged source | PITR restored |
| --- | ---: | ---: | ---: | ---: |
| Orders | 50,000 | 50,100 | 49,900 | 50,100 |
| Order items | 150,000 | 150,300 | 149,700 | 150,300 |
| Payments | 50,000 | 50,100 | 49,900 | 50,100 |
| Other five tables | 50,000 | 50,000 | 50,000 | 50,000 |
| **Total** | **300,000** | **300,500** | **299,500** | **300,500** |

```mermaid
flowchart TD
    B["300,000 baseline rows<br/>Manual snapshot"]
    B --> N["Commit 500 additional rows"]
    N --> P["300,500 rows<br/>Pre-disaster integrity reference"]
    P --> T["Selected point: 12:40:16 UTC"]
    T --> D["12:50:12 UTC<br/>Delete 1,000 rows"]
    D --> S["Damaged source<br/>299,500 rows"]
    T -->|"PITR from automated history"| R["New private database"]
    R --> V["300,500 rows<br/>8/8 hashes match reference"]
    P -->|"Compare"| V
    S -.->|"Preserved until final teardown"| X["No application cutover"]
```

The new PITR target is requested at 12:53:03 UTC, available at 13:07:10 and validated at 13:40:03. Its [configuration](reports/pitr_configuration.json) confirms private encrypted Single-AZ PostgreSQL 16.16, db.t4g.small, 20 GiB gp3, retention 0, in-sync parameters and no pending modifications.

PITR matches the newer reference: all 1,000 deleted rows are present again, with newer hashes for the three changed tables. No good writes occurred between point and impact, but temporal RPO was 596.45 s, above target. See Section 16 for the time budget.

Evidence: [checkpoint](reports/pitr_recovery_point.txt), [pre-disaster report](reports/pitr_pre_disaster_integrity.json), [deletion record](reports/pitr_disaster_execution.txt), [restore timing](reports/pitr_restore_timing.txt), [restored report](reports/pitr_restore_integrity.json), [validation timing](reports/pitr_validation.txt).

## 15. Experiment D: cross-region snapshot copy

**Question:** Can an encrypted copy of the original backup be made available outside the primary AWS region?

```mermaid
flowchart LR
    subgraph FRA["Frankfurt · eu-central-1"]
        DB["Source database"]
        B["Original encrypted<br/>baseline snapshot"]
        DB --> B
    end
    subgraph IRE["Ireland · eu-west-1"]
        C["Encrypted copied snapshot<br/>Available"]
        R["Regional RDS + networking<br/>Not deployed"]
        C -.->|"Future restore only"| R
    end
    B -->|"Cross-region copy"| C
```

| Copy evidence | Observed value |
| --- | --- |
| Destination | eu-west-1 |
| Identifier | rds-backup-dr-baseline-ireland |
| Source | rds-backup-dr-source, eu-central-1 |
| Requested (UTC) | 13:40:46 |
| Available (UTC) | 13:41:59 |
| Request-to-availability | **73 s (1m13s)** |
| Encryption / engine | true / PostgreSQL 16.16 |

The destination must use an accessible regional KMS key. During preflight, the destination alias list contained alias/aws/rds without a target key. A placeholder alias must not be assumed usable: check destination key metadata and access before copying. The tracked [regional copy evidence](reports/regional_copy.txt) records encryption and source region, but does not publish a KMS key identifier or an independent key-policy audit.

The Irish copy derives from the original baseline snapshot, not the newer PITR checkpoint. No Ireland VPC, EC2 runner or RDS database was deployed. No SQL integrity check, restored endpoint, regional RPO, regional RTO, traffic failover or failback was measured. The 73-second interval represents snapshot copy availability only, not regional recovery time.

## 16. Recovery measurements and interpretation

All measurements are single observations on 30 December 2026, UTC. Availability means the first observed available state, not its exact server-side transition. SQL validation includes all intervening manual and configuration work.

| Operation | Requested | Available | Validated | Request to available | Request to validation |
| --- | --- | --- | --- | ---: | ---: |
| Snapshot creation | 11:52:00 | 11:57:03 | — | 303 s | — |
| Snapshot restore | 12:01:22 | 12:09:57 | 12:19:14 | 515 s | 1,072 s |
| PITR restore | 12:53:03 | 13:07:10 | 13:40:03 | 847 s | 2,820 s |
| Ireland copy | 13:40:46 | 13:41:59 | No SQL | 73 s | — |

| Objective / milestone | Target | Recorded outcome | Assessment |
| --- | ---: | ---: | --- |
| Snapshot request-to-validation | 1,800 s exercise threshold | 1,072 s | Within request-based threshold |
| Snapshot incident RPO / service RTO | 300 s / 1,800 s | No incident start or service return measured | Not demonstrated |
| PITR temporal RPO | 300 s | 596.45 s | Missed by ~296 s |
| PITR request-to-validation | 1,800 s | 2,820 s | Missed by 1,020 s |
| PITR incident-to-validation | 1,800 s | ~2,991 s | Missed by ~1,191 s |
| Regional RPO / RTO | Not evaluated | No regional restore | Untested |

The incident interval is calculated from deletion start (12:50:12.446585 UTC) to accepted validation (13:40:03 UTC), approximately 49m51s. Breakdown: approximately 171 s before issuing the restore, 847 s to infrastructure availability, and 1,973 s after availability to validation. The latter includes more than ten minutes of manual waiting after tunnel setup, as well as configuration, connection and evidence work. It is not attributable entirely to AWS or to SQL.

PITR took 332 s longer to availability and 1,748 s longer to validation. Single observations with different data states and operator activity cannot establish causality.

| Comparison | Rows matched | SHA-256 | Business metrics | Violations |
| --- | ---: | ---: | ---: | --- |
| Baseline vs snapshot restore | 300,000 | 8/8 | 7/7 | 0 across 6 checks |
| Pre-disaster vs PITR restore | 300,500 | 8/8 | 7/7 | 0 across 6 checks |
| Ireland copy | Not measured | Not measured | Not measured | Not measured |

Matching reference data and failing time targets can coexist. The PITR drill recovered all known clean records despite choosing an older point, because the exercise generated no intervening good writes in that interval. It is not evidence of zero data loss under continuous production workload. Source: [recovery results](reports/recovery_results.md).

## 17. Operational failures and engineering lessons

The operator transcript records deployment and access problems, while the tracked runbook captures recovery-specific lessons.

| Observation | Response |
| --- | --- |
| CreateRole / CreateLogGroup denied | Correct scoped IAM permissions, inspect partial state, regenerate plan |
| Session Manager plugin missing; session termination denied | Install local plugin; authorize scoped session lifecycle |
| NoRegion in new terminal | Set profile and region in every shell |
| Secret listing denied; malformed ARN | Use exact API-returned secret ARN and quoted variable substitution |
| Available before secret/configuration ready | Require active secret, desired retention, in-sync parameters and no pending changes |
| Tunnel displays Waiting for connections | Listener is ready; initiate SQL in a second terminal |
| LatestRestorableTime older than chosen point | Wait for recovery window to advance |

The largest PITR interval occurred after infrastructure availability. Automate credential, endpoint and validation handoffs before attributing that delay to AWS or instance sizing.

## 18. Incident response and service restoration

See the [incident runbook](docs/runbook.md) for detailed commands. Recommended service recovery procedure:

1. Declare impact in UTC, freeze writes and suspend workers. Assign operator and reviewer.
2. Identify the first corrupting commit; choose an approved clean point and assess data loss.
3. Restore to a new isolated database. Preserve the damaged source and evidence.
4. Verify configuration, TLS, credentials, integrity and independent business reconciliation.
5. After approval, switch application endpoint and secret together, recycle connection pools and smoke-test a controlled transaction; resume workers gradually.
6. If regression occurs, freeze writes and reconcile divergent data before another approved routing change. Do not redirect traffic to known damaged data.
7. Record impact, availability, validation and service resumption separately; communicate breaches and close the incident.

Application cutover, payment reconciliation, incident communication and failback are recommendations, not measured results.

## 19. Reproduction guide

### Offline evidence check

```bash
python3 scripts/verify_integrity.py reports/baseline_integrity.json reports/snapshot_restore_integrity.json 300000
python3 scripts/verify_integrity.py reports/pitr_pre_disaster_integrity.json reports/pitr_restore_integrity.json 300500
```

Expected: each command reports the supplied row total, 8 matching hashes, 7 matching metrics and 6 clear checks. No AWS connection is required.

### Fresh lab (incurs charges)

Install AWS CLI v2, authenticated profile, Terraform 1.17–1.x, Session Manager plugin, Bash, jq, Python 3 and psql. Use an isolated account, approved spend and empty Terraform state.

```bash
export AWS_PROFILE=rds-backup-dr AWS_REGION=eu-central-1
export AWS_DEFAULT_REGION="$AWS_REGION" AWS_PAGER=""
aws sts get-caller-identity
mkdir -p "$HOME/.postgresql"
curl --fail --silent --show-error --retry 3 \
  https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem \
  -o "$HOME/.postgresql/global-bundle.pem"
terraform -chdir=infrastructure init
terraform -chdir=infrastructure fmt -check -recursive
terraform -chdir=infrastructure validate
terraform -chdir=infrastructure plan -out=deployment.tfplan
```

Review the plan (24 creates expected) and pricing before approval. Apply the reviewed plan, generate data and prepare a private evidence directory.

```bash
terraform -chdir=infrastructure apply deployment.tfplan
python3 scripts/generate_data.py
run=$(mktemp -d)
source_id=$(terraform -chdir=infrastructure output -raw database_identifier)
```

Load describe_db, open_tunnel and select_database from the [runbook](docs/runbook.md). Confirm SSM runner Online. In a **separate terminal** with the same profile and region and helper functions, open the source tunnel and keep it running:

```bash
open_tunnel "$(terraform -chdir=infrastructure output -raw database_endpoint)" 15432
```

In the operator shell select the source and populate it once, only while empty:

```bash
select_database "$source_id" 15432
bash scripts/run_sql.sh -c '\conninfo'
bash scripts/run_sql.sh -f sql/01_create_schema.sql
bash scripts/run_sql.sh -f sql/02_load_data.sql
bash scripts/run_sql.sh -qAt -f sql/03_integrity_report.sql > "$run/baseline.json"
snapshot=rds-backup-dr-baseline-snapshot
aws rds create-db-snapshot --db-instance-identifier "$source_id" \
  --db-snapshot-identifier "$snapshot" --query DBSnapshot.Status
aws rds wait db-snapshot-available --db-snapshot-identifier "$snapshot"
```

Follow the runbook snapshot restore path with reference="$run/baseline.json" and rows=300000. Record UTC request/availability, verify independent secret and configuration, open the 15433 tunnel, select the new target and validate. Preserve that report and delete the approved disposable instance before proceeding.

Reselect the source, run SQL 04, capture "$run/pre.json" with SQL 03, and record safe_utc after commit. Confirm the reference and wait until the active restore window includes safe_utc. **Only after explicit approval on the verified disposable source**, run SQL 05 to simulate deletion, preserving the timestamps. Follow the PITR runbook path with reference="$run/pre.json" and rows=300500. Never run load or deletion scripts on recovery instances.

### Regional copy

Confirm source snapshot provenance, destination name availability and an accessible, enabled destination key with describe-key --region eu-west-1 --key-id alias/aws/rds. Stop if the key is unresolved. Use the verified snapshot ARN:

```bash
arn=$(aws rds describe-db-snapshots --db-snapshot-identifier "$snapshot" \
  --query 'DBSnapshots[0].DBSnapshotArn' --output text)
copy=rds-backup-dr-baseline-ireland
aws rds copy-db-snapshot --region eu-west-1 --source-region eu-central-1 \
  --source-db-snapshot-identifier "$arn" --target-db-snapshot-identifier "$copy" \
  --kms-key-id alias/aws/rds --query DBSnapshot.Status
aws rds wait db-snapshot-available --region eu-west-1 --db-snapshot-identifier "$copy"
```

Verify destination source, encryption, status and key. Regional database restoration needs separate approval, network infrastructure and validation. Proceed to teardown.

## 20. Cost management and teardown

The budget goal was USD 3 with an upper target of USD 5; neither is a measured charge. RDS/EC2 runtime, storage, snapshots, cross-region transfer, public IPv4, secrets and logging may incur charges. The lab uses Single-AZ, small instances, sequential restores, no NAT gateway and short log retention to limit scope.

**Destructive cleanup:** preserve sanitized evidence, close tunnels and inventory both regions. Confirm exact ownership and obtain disposal approval before deleting CLI-created restores and manual snapshots. The source skips a final snapshot and deletes automated backups.

```bash
terraform -chdir=infrastructure plan -destroy -out=destroy.tfplan
# Review and approve before applying.
terraform -chdir=infrastructure apply destroy.tfplan
terraform -chdir=infrastructure state list
```

| Recorded cleanup | Result |
| --- | --- |
| Terraform | All 24 resources destroyed, zero state entries |
| CLI restores and manual snapshots | Two restores absent; two manual snapshots deleted |
| Both regions | Zero RDS instances, automated backup records, managed secrets, project logs, interfaces and EBS volumes |
| Networking and DB groups | Project resources absent |
| Global IAM | Runner role and profile absent |
| Delayed snapshot check | Frankfurt zero snapshots at 13:49:43 UTC |

[Cleanup evidence](reports/cleanup.md) records inventory at 13:49:00 UTC with delayed automated snapshot follow-up. Account-wide tag and IAM listings were partly denied; service inventories, state and direct lookups supplied scope. Preserve unrelated infrastructure and shared AWS-managed resources. This is historical scoped evidence, not a live audit or billing statement.

## 21. Repository layout and evidence index

| Path | Purpose |
| --- | --- |
| [infrastructure/](infrastructure/) | Terraform modules and provider lock |
| [sql/](sql/) | Schema, load, integrity, new transactions and simulated deletion |
| [scripts/](scripts/) | Generator, authenticated SQL wrapper, report comparison |
| [docs/runbook.md](docs/runbook.md) | Incident and restore procedure |
| [reports/](reports/) | Sanitized evidence |
| [.gitignore](.gitignore) / [LICENSE](LICENSE) | Artifact exclusions / MIT license |

Primary references: [baseline](reports/baseline_integrity.json), [snapshot restore](reports/snapshot_restore_integrity.json), [pre-disaster](reports/pitr_pre_disaster_integrity.json), [PITR restore](reports/pitr_restore_integrity.json), [timing and findings](reports/recovery_results.md), [regional copy](reports/regional_copy.txt), [cleanup](reports/cleanup.md).

Keep Terraform state, plans, private variables, credentials, generated CSVs, operator notes and raw logs outside Git. Review files for sensitive values before staging.

## 22. Limitations, recommendations and conclusion

| Untested or unmet | Recommended next experiment |
| --- | --- |
| Production RTO | Automate target configuration and validation, measure actual authorized application resumption |
| Five-minute PITR RPO | Continuous identifiable commits, latest verified clean point and missing-good-write count |
| Regional service recovery | Deploy approved regional access/network and validate a restored copy |
| Workload / dataset growth | Repeated trials with larger data and concurrent writes; report distributions |
| Complete readiness | Validate roles, extensions, dependencies, business sign-off and failback |
| Actual cost | Collect tagged billing evidence including storage and transfers |

Eight-table data integrity passed in both Frankfurt tests, but PITR missed its time budgets. The regional copy is an available backup artifact only. The next engineering priority is reducing operational handoff time and validating regional and application recovery under realistic workloads.
