# Recovery measurements · 30 December 2026

All times UTC. Each row represents one observation. Availability is the first recorded observation. Elapsed times include polling and human delays.

| Operation | Requested | Available | Validated | Request to available | Request to validation |
|---|---|---|---|---:|---:|
| Original snapshot creation | 11:52:00 | 11:57:03 | — | 303 s | — |
| Frankfurt snapshot restore | 12:01:22 | 12:09:57 | 12:19:14 | 515 s | 1,072 s |
| Frankfurt PITR | 12:53:03 | 13:07:10 | 13:40:03 | 847 s | 2,820 s |
| Ireland snapshot copy | 13:40:46 | 13:41:59 | No SQL | 73 s | — |

The snapshot was created at 11:52:03.841, about 558 seconds before the restore request. No separate incident start was measured. The 17m52s validation interval met the 30-minute request-based exercise target. The five-minute recovery point objective was unproven.

The PITR checkpoint at 12:40:16 preceded deletion start at 12:50:12.446585 by 596.45 seconds. The five-minute temporal target **failed**. The pre-disaster report was captured at 12:40:12.863253. There were no intervening business writes after the checkpoint. The 1,000-row deletion left 299,500 rows on the source.

From impact to validation, about 171 seconds elapsed before the request, 847 seconds until availability and 1,973 seconds until validation. This totals **49m51s** including more than ten minutes of manual waiting after tunnel setup. The post-availability interval also includes connection and validation work. Both this interval from impact and the 47m request-to-validation interval exceeded 30 minutes. No application cutover or production RTO was measured.

| Reference and restored reports | Rows | SHA-256 matches | Equal business metrics | Violations |
|---|---:|---:|---:|---:|
| [Baseline](baseline_integrity.json) → [snapshot](snapshot_restore_integrity.json) | 300,000 | 8/8 | 7/7 | 0 across six checks |
| [Before deletion](pitr_pre_disaster_integrity.json) → [PITR](pitr_restore_integrity.json) | 300,500 | 8/8 | 7/7 | 0 across six checks |

The [PITR configuration](pitr_configuration.json) matched the intended private encrypted Single-AZ PostgreSQL 16.16 target with 20 GiB gp3, db.t4g.small, parameters in sync, zero backup days and no pending changes. The [Ireland copy](regional_copy.txt) used the original baseline. Only snapshot availability and encryption were verified there. Regional integrity, RPO and RTO remain untested.

Timing evidence includes [creation](snapshot_creation_timing.txt), [restore](snapshot_restore_timing.txt), [restore window](pitr_recovery_window.txt), [checkpoint](pitr_recovery_point.txt), [deletion](pitr_disaster_execution.txt), [PITR](pitr_restore_timing.txt) and [validation](pitr_validation.txt).
