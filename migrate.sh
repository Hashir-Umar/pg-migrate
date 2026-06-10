#!/usr/bin/env bash
set -euo pipefail

TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
DUMP_FILE="/backups/${SOURCE_DB_NAME}_${TIMESTAMP}.dump"

read -ra DUMP_EXTRA    <<< "${PG_DUMP_EXTRA_ARGS:-}"
read -ra RESTORE_EXTRA <<< "${PG_RESTORE_EXTRA_ARGS:-}"

echo "1/4  Waiting for destination DB '${DEST_DB_NAME}'..."
until PGPASSWORD="${DEST_DB_PASSWORD}" \
      pg_isready -h "${DEST_DB_HOST}" -p "${DEST_DB_PORT:-5432}" \
                 -U "${DEST_DB_USER}" -d "${DEST_DB_NAME}" >/dev/null 2>&1; do
  echo "   ...not ready, retrying in 2s"; sleep 2
done

echo "2/4  Backing up source '${SOURCE_DB_NAME}'..."
PGPASSWORD="${SOURCE_DB_PASSWORD}" PGSSLMODE="${SOURCE_SSLMODE:-prefer}" \
  pg_dump -h "${SOURCE_DB_HOST}" -p "${SOURCE_DB_PORT:-5432}" \
          -U "${SOURCE_DB_USER}" -d "${SOURCE_DB_NAME}" \
          --format=custom --no-owner --no-privileges --verbose \
          "${DUMP_EXTRA[@]}" -f "${DUMP_FILE}"
echo "   dump written to ${DUMP_FILE}"

if [ "${RESET_DEST_PUBLIC_SCHEMA:-false}" = "true" ]; then
  echo "3/4  RESETTING destination public schema (DESTRUCTIVE - wipes all public tables)..."
  PGPASSWORD="${DEST_DB_PASSWORD}" PGSSLMODE="${DEST_SSLMODE:-prefer}" \
    psql -h "${DEST_DB_HOST}" -p "${DEST_DB_PORT:-5432}" \
         -U "${DEST_DB_USER}" -d "${DEST_DB_NAME}" -v ON_ERROR_STOP=1 \
         -c "DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public;"
else
  echo "3/4  Skipping schema reset (set RESET_DEST_PUBLIC_SCHEMA=true to enable)"
fi

echo "4/4  Restoring into '${DEST_DB_NAME}'..."
PGPASSWORD="${DEST_DB_PASSWORD}" PGSSLMODE="${DEST_SSLMODE:-prefer}" \
  pg_restore -h "${DEST_DB_HOST}" -p "${DEST_DB_PORT:-5432}" \
             -U "${DEST_DB_USER}" -d "${DEST_DB_NAME}" \
             --no-owner --no-privileges --verbose \
             "${RESTORE_EXTRA[@]}" "${DUMP_FILE}"

echo "DONE. '${SOURCE_DB_NAME}' (public schema) imported into '${DEST_DB_NAME}'."
