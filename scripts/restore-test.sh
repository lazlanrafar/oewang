#!/usr/bin/env bash
# Rehearse a restore of a production database dump (OEW-122, audit finding 18).
#
# A backup nobody has restored is a hope, not a backup. This restores one
# dump into a throwaway PostgreSQL 18 + pgvector container on this machine,
# the version production runs, and reports what came back. It never connects
# to a server: fetch the dump first (from the backup storage, by hand), then
#
#   scripts/restore-test.sh path/to/oewang_v2.dmp      # pg_dump custom format
#   scripts/restore-test.sh path/to/oewang_v2.sql.gz   # or plain SQL, gzipped or not
#
# Passes when the restore succeeds, the schema is at the newest migration
# this checkout knows, and every migration recorded in the dump succeeded.
# The row counts are printed for the owner to compare with production. The
# container has no port and no volume and is removed on exit, so the
# dump's data does not outlive the run.

set -euo pipefail
cd "$(dirname "$0")/.."

DUMP="${1:?usage: scripts/restore-test.sh <dump file>}"
[[ -f "$DUMP" ]] || { echo "no such file: $DUMP" >&2; exit 2; }

IMAGE=pgvector/pgvector:pg18
NAME="oewang-restore-test-$$"
PSQL=(docker exec -i "$NAME" psql -v ON_ERROR_STOP=1 -U postgres -d oewang_v2 -qAt)

docker run -d --rm --name "$NAME" -e POSTGRES_PASSWORD=restore-test \
	-e POSTGRES_DB=oewang_v2 "$IMAGE" >/dev/null
trap 'docker stop "$NAME" >/dev/null 2>&1 || true' EXIT

for _ in $(seq 60); do
	docker exec "$NAME" pg_isready -U postgres -d oewang_v2 -q 2>/dev/null && break
	sleep 1
done
# The init script restarts the server once; ask again after it settles.
sleep 2
docker exec "$NAME" pg_isready -U postgres -d oewang_v2 -q

# A plain dump names the production roles as owners and grantees.
"${PSQL[@]}" -c "CREATE ROLE oewang_migrator NOLOGIN; CREATE ROLE oewang_app NOLOGIN;"

echo "restoring $DUMP"
case "$DUMP" in
*.sql.gz) gunzip -c "$DUMP" | "${PSQL[@]}" >/dev/null ;;
*.sql) "${PSQL[@]}" <"$DUMP" >/dev/null ;;
*.gz) gunzip -c "$DUMP" | docker exec -i "$NAME" pg_restore -U postgres -d oewang_v2 --no-owner --no-acl --exit-on-error ;;
*) docker exec -i "$NAME" pg_restore -U postgres -d oewang_v2 --no-owner --no-acl --exit-on-error <"$DUMP" ;;
esac

expected=$(find apps/api/migrations -name '*.sql' | sed -E 's#.*/0*([0-9]+)_.*#\1#' | sort -n | tail -1)
restored=$("${PSQL[@]}" -c "SELECT coalesce(max(version), 0) FROM _sqlx_migrations")
failed=$("${PSQL[@]}" -c "SELECT count(*) FROM _sqlx_migrations WHERE NOT success")

echo
echo "migrations: dump at $restored, this checkout at $expected, failed $failed"
echo "rows (compare with production):"
for table in workspaces users wallets categories transactions transaction_items \
	debts debt_payments budgets vault_files audit_logs; do
	if [[ -n $("${PSQL[@]}" -c "SELECT to_regclass('$table')") ]]; then
		count=$("${PSQL[@]}" -c "SELECT count(*) FROM $table")
	else
		count=missing
	fi
	printf '  %-18s %s\n' "$table" "$count"
done

status=0
if [[ "$failed" != 0 ]]; then
	echo "FAIL: the dump records a failed migration" >&2
	status=1
fi
if [[ "$restored" -lt "$expected" ]]; then
	echo "FAIL: the dump is older than this checkout's newest migration (deployed yet?)" >&2
	status=1
fi
[[ $status == 0 ]] && echo "restore test passed"
exit $status
