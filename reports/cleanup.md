# Cleanup record

The operator approved final disposal on 30 December 2026. Private API responses, plans and execution logs are stored locally under ignored paths.

## Before teardown

* Frankfurt PITR deletion was verified by a subsequent RDS listing containing only the source. The earlier snapshot restore was also absent. One RDS-managed secret remained after PITR deletion.
* Frankfurt inventory included the damaged source, one automated backup record, two automated snapshots, one manual baseline, a DB subnet group, a custom parameter group and one project PostgreSQL log group.
* The runner used one encrypted root volume. The project VPC contained three subnets, three route tables including the main table, three security groups including the default group, and an internet gateway. Three network interfaces were present during PITR deletion. No EBS snapshots, Elastic IPs, NAT gateways or VPC endpoints were found.
* Ireland held the encrypted manual copy. Inventory showed no project deployment, RDS instance, automated backup, managed secret, project RDS log group, EC2 instance, volume or project VPC.
* Global IAM scope includes the runner role, instance profile, inline secret access policy and attachment of AmazonSSMManagedInstanceCore. Preserve the AWS-managed policy, AWS-managed keys, service-linked roles and unrelated networks.
* The Terraform preview identified 24 project resources. Account-wide tag search and IAM policy and instance profile listings were denied. Service inventories, Terraform state, role policy lists and a direct instance profile lookup supplied project scope. This is a pre-destroy inventory.

## Approved teardown

The refreshed Terraform plan matched the original 24 resource addresses, IDs and deletion actions. Applying that destroy plan removed all 24 resources with zero additions or changes. Terraform state listed no remaining resources. Both manually managed snapshots returned deleted after checks of region, identifier, ownership and original snapshot time.

## Verification

Service inventory completed at 13:49:00 UTC. Both regions showed zero RDS instances, automated backup records, managed secrets, project database log groups, network interfaces and EBS volumes. The runner was terminated. No project VPC, subnet, gateway, route table, security group, DB subnet group or custom DB parameter group remained. Direct IAM lookups for the runner role and instance profile returned NoSuchEntity. Unrelated infrastructure was left intact.

Ireland listed zero snapshots. Frankfurt initially listed two automated source snapshots after the backup record disappeared. A follow-up source query returned zero snapshots at the UTC time below.
2026-12-30T13:49:43Z
