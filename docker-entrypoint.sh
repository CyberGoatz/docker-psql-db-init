#!/bin/bash
set -euo pipefail

if [ -z "${DBNAME:-}" ]; then
    echo "DBNAME not set, hook has nothing to do. Exiting."
    exit 0
fi

echo "Initializing database..."

required_vars=(
    "HOST"
    "PORT"
    "ADMIN_USER"
    "ADMIN_PASSWORD"
    "USER"
    "PASSWORD"
    "DBNAME"
)
for var in "${required_vars[@]}"; do
    if [ -z "${!var:-}" ]; then
        echo "Error: Environment variable '$var' is not set." >&2
        exit 1
    fi
done

WAIT_TIMEOUT=30
WAIT_INTERVAL=2
SECONDS=0

echo "Waiting for database at $HOST:$PORT to be available..."
export PGPASSWORD="$ADMIN_PASSWORD"

while ! pg_isready -h "$HOST" -p "$PORT" -U "$ADMIN_USER" -q; do
    if [ $SECONDS -ge $WAIT_TIMEOUT ]; then
        echo "Error: Database is not available after $WAIT_TIMEOUT seconds." >&2
        exit 1
    fi
    sleep $WAIT_INTERVAL
done

echo "Database is available. Starting initialization..."

psql -v ON_ERROR_STOP=1 -h "$HOST" -p "$PORT" -U "$ADMIN_USER" <<-EOSQL
DO \$\$
BEGIN
    IF NOT EXISTS (
        SELECT FROM pg_catalog.pg_roles
        WHERE rolname = '$USER'
    ) THEN
        CREATE ROLE "$USER" WITH LOGIN;
    END IF;
    ALTER ROLE "$USER" WITH PASSWORD '$PASSWORD';
END
\$\$;
EOSQL

echo "User '$USER' created or already exists."

db_exists=$(psql -h "$HOST" -p "$PORT" -U "$ADMIN_USER" -tAc "SELECT 1 FROM pg_database WHERE datname='$DBNAME'")

if [ "$db_exists" = "1" ]; then
    echo "Database '$DBNAME' already exists."
else
    echo "Creating database '$DBNAME'..."
    psql -h "$HOST" -p "$PORT" -U "$ADMIN_USER" -c "CREATE DATABASE \"$DBNAME\""
fi

psql -h "$HOST" -p "$PORT" -U "$ADMIN_USER" -c "ALTER DATABASE \"$DBNAME\" OWNER TO \"$USER\""
echo "Ownership of '$DBNAME' granted to '$USER'."

unset PGPASSWORD

echo "Database initialization complete."
