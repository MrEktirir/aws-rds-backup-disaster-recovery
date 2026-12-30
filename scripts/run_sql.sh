#!/usr/bin/env bash

set -euo pipefail
set +x

cd "$(dirname "${BASH_SOURCE[0]}")/.."

export AWS_PROFILE="${AWS_PROFILE:-rds-backup-dr}"
export AWS_REGION="${AWS_REGION:-eu-central-1}"
export AWS_DEFAULT_REGION="$AWS_REGION"
export AWS_PAGER=""

export PGHOST="${DB_HOST:-$(terraform -chdir=infrastructure output -raw database_endpoint)}"
export PGHOSTADDR=127.0.0.1
export PGPORT="${LOCAL_PORT:-15432}"
export PGDATABASE=omdrs
export PGSSLMODE=verify-full
export PGSSLROOTCERT="$HOME/.postgresql/global-bundle.pem"
export PGCONNECT_TIMEOUT=10

SECRET_ARN="${DB_SECRET_ARN:-$(terraform -chdir=infrastructure output -raw database_master_secret_arn)}"

SECRET_JSON=$(aws secretsmanager get-secret-value \
    --secret-id "$SECRET_ARN" \
    --query SecretString \
    --output text)

export PGUSER=$(printf '%s' "$SECRET_JSON" |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["username"])')

export PGPASSWORD=$(printf '%s' "$SECRET_JSON" |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])')

unset SECRET_JSON SECRET_ARN

trap 'unset PGPASSWORD' EXIT

psql -X -v ON_ERROR_STOP=1 "$@"
