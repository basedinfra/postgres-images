#!/usr/bin/env bash
# Smoke-tests built postgres-pgbackrest (PG 15-18) and postgres-patroni (PG 17-18)
# images on the host via `docker inspect` and `docker run`.
#
# Usage:
#   bash test/smoke.sh <image> <pgbackrest|patroni> <pg_major> [patroni_version] [psycopg2_version]
#
# Wired into both publish.yml and weekly-rebuild.yml before multi-arch push.
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Usage: $0 <image> <pgbackrest|patroni> <pg_major> [patroni_version] [psycopg2_version]" >&2
  exit 2
fi

IMAGE="$1"
VARIANT="$2"
PG_MAJOR="$3"

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_PATRONI_VERSION="4.1.5"
DEFAULT_PSYCOPG2_VERSION="2.9.13"
if command -v jq >/dev/null 2>&1 && [[ -f "${REPO_ROOT}/versions.json" ]]; then
  DEFAULT_PATRONI_VERSION="$(jq -r '.patroni_version' "${REPO_ROOT}/versions.json")"
  DEFAULT_PSYCOPG2_VERSION="$(jq -r '.psycopg2_binary_version' "${REPO_ROOT}/versions.json")"
fi

PATRONI_VERSION="${4:-$DEFAULT_PATRONI_VERSION}"
PSYCOPG2_VERSION="${5:-$DEFAULT_PSYCOPG2_VERSION}"

case "$VARIANT" in
  pgbackrest|patroni) ;;
  *) echo "FAIL: unsupported variant '${VARIANT}' (expected pgbackrest or patroni)" >&2; exit 2 ;;
esac

case "$PG_MAJOR" in
  15|16|17|18) ;;
  *) echo "FAIL: unsupported PG_MAJOR '${PG_MAJOR}' (expected 15, 16, 17, or 18)" >&2; exit 2 ;;
esac

if [[ "$VARIANT" == "patroni" && "$PG_MAJOR" != "17" && "$PG_MAJOR" != "18" ]]; then
  echo "FAIL: patroni variant is only supported for PG 17 and 18 (got ${PG_MAJOR})" >&2
  exit 2
fi

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_eq() {
  local label="$1" actual="$2" expected="$3"
  if [[ "$actual" != "$expected" ]]; then
    fail "${label}: expected '${expected}', got '${actual}'"
  fi
  echo "ok: ${label} == ${actual}"
}

run_sh() {
  docker run --rm --entrypoint sh "$IMAGE" -eu -c "$1"
}

echo "==> Smoke testing ${IMAGE} (variant=${VARIANT}, pg_major=${PG_MAJOR})"

# ---------------------------------------------------------------------------
# 1. Image metadata checks via `docker inspect`
# ---------------------------------------------------------------------------
echo "==> Checking image metadata (VOLUME, PGDATA, ENTRYPOINT, CMD)"

INSPECT_ENTRYPOINT="$(docker inspect --format '{{json .Config.Entrypoint}}' "$IMAGE")"
INSPECT_CMD="$(docker inspect --format '{{json .Config.Cmd}}' "$IMAGE")"
INSPECT_VOLUMES="$(docker inspect --format '{{json .Config.Volumes}}' "$IMAGE")"

if [[ "$PG_MAJOR" == "18" ]]; then
  EXPECTED_VOLUME='{"/var/lib/postgresql":{}}'
else
  EXPECTED_VOLUME='{"/var/lib/postgresql/data":{}}'
fi
assert_eq "VOLUME" "$INSPECT_VOLUMES" "$EXPECTED_VOLUME"

if [[ "$VARIANT" == "pgbackrest" ]]; then
  assert_eq "ENTRYPOINT" "$INSPECT_ENTRYPOINT" '["docker-entrypoint.sh"]'
  assert_eq "CMD" "$INSPECT_CMD" '["postgres"]'
  if [[ "$PG_MAJOR" == "18" ]]; then
    EXPECTED_PGDATA="/var/lib/postgresql/18/docker"
  else
    EXPECTED_PGDATA="/var/lib/postgresql/data"
  fi
else
  assert_eq "ENTRYPOINT" "$INSPECT_ENTRYPOINT" '["gosu","postgres","patroni","/etc/patroni/config.yml"]'
  assert_eq "CMD" "$INSPECT_CMD" 'null'
  if [[ "$PG_MAJOR" == "18" ]]; then
    EXPECTED_PGDATA="/var/lib/postgresql/18/docker"
  else
    EXPECTED_PGDATA="/var/lib/postgresql/data/pgdata"
  fi
fi

ACTUAL_PGDATA="$(run_sh 'printf "%s" "${PGDATA:-}"')"
assert_eq "PGDATA env" "$ACTUAL_PGDATA" "$EXPECTED_PGDATA"

# ---------------------------------------------------------------------------
# 2. Common pgBackRest + PostgreSQL runtime invariants (both variants)
# ---------------------------------------------------------------------------
echo "==> Checking pgBackRest binary, CA bundle, UID/GID, PostgreSQL major, dirs, entrypoint"

PGBACKREST_VER="$(run_sh 'test -x /usr/bin/pgbackrest && /usr/bin/pgbackrest version')"
echo "ok: /usr/bin/pgbackrest -> ${PGBACKREST_VER}"

run_sh 'test -s /etc/ssl/certs/ca-certificates.crt'
echo "ok: /etc/ssl/certs/ca-certificates.crt is non-empty"

PG_UID="$(run_sh 'id -u postgres')"
PG_GID="$(run_sh 'id -g postgres')"
assert_eq "id -u postgres" "$PG_UID" "999"
assert_eq "id -g postgres" "$PG_GID" "999"

PG_VER="$(run_sh 'postgres --version')"
if ! printf '%s\n' "$PG_VER" | grep -Eq "^postgres \(PostgreSQL\) ${PG_MAJOR}\."; then
  fail "postgres --version '${PG_VER}' does not match PG_MAJOR=${PG_MAJOR}"
fi
echo "ok: postgres --version -> ${PG_VER}"

ETC_MODE="$(run_sh "stat -c '%a' /etc/pgbackrest")"
ETC_OWNER="$(run_sh "stat -c '%u:%g' /etc/pgbackrest")"
assert_eq "/etc/pgbackrest mode" "$ETC_MODE" "755"
assert_eq "/etc/pgbackrest owner" "$ETC_OWNER" "0:0"

LOG_MODE="$(run_sh "stat -c '%a' /var/log/pgbackrest")"
LOG_OWNER="$(run_sh "stat -c '%u:%g' /var/log/pgbackrest")"
assert_eq "/var/log/pgbackrest mode" "$LOG_MODE" "750"
assert_eq "/var/log/pgbackrest owner" "$LOG_OWNER" "999:999"

TMP_MODE="$(run_sh "stat -c '%a' /tmp/pgbackrest")"
TMP_OWNER="$(run_sh "stat -c '%u:%g' /tmp/pgbackrest")"
assert_eq "/tmp/pgbackrest mode" "$TMP_MODE" "1777"
assert_eq "/tmp/pgbackrest owner" "$TMP_OWNER" "999:999"

ENTRYPOINT_PATH="$(run_sh 'ep=$(command -v docker-entrypoint.sh); test -x "$ep"; printf "%s" "$ep"')"
echo "ok: docker-entrypoint.sh intact at ${ENTRYPOINT_PATH}"

echo "==> Checking pgAudit shared library, extension control, and live preload"

PGAUDIT_SO="$(run_sh 'so="$(pg_config --pkglibdir)/pgaudit.so"; test -f "$so"; printf "%s" "$so"')"
echo "ok: pgaudit shared library at ${PGAUDIT_SO}"

PGAUDIT_CTL="$(run_sh 'ctl="$(pg_config --sharedir)/extension/pgaudit.control"; test -f "$ctl"; printf "%s" "$ctl"')"
echo "ok: pgaudit extension control at ${PGAUDIT_CTL}"

PGAUDIT_CHECK="$(run_sh '
  set -eu
  PGDATA_TMP=$(mktemp -d /tmp/pgaudit-smoke.XXXXXX)
  PGSOCK_TMP=$(mktemp -d /tmp/pgaudit-sock.XXXXXX)
  chown 999:999 "$PGDATA_TMP" "$PGSOCK_TMP"
  chmod 0700 "$PGDATA_TMP"
  cleanup() {
    gosu postgres pg_ctl -D "$PGDATA_TMP" -m immediate stop >/dev/null 2>&1 || true
    rm -rf "$PGDATA_TMP" "$PGSOCK_TMP"
  }
  trap cleanup EXIT
  gosu postgres initdb -D "$PGDATA_TMP" --auth=trust --no-sync >/dev/null 2>&1
  cat >> "$PGDATA_TMP/postgresql.conf" <<PGCONF
listen_addresses = '\'''\''
unix_socket_directories = '\''${PGSOCK_TMP}'\''
shared_preload_libraries = '\''pg_stat_statements, pgaudit'\''
pgaudit.log = '\''ddl, role'\''
pgaudit.log_parameter = '\''off'\''
PGCONF
  gosu postgres pg_ctl -D "$PGDATA_TMP" -w start >/dev/null 2>&1
  SPL=$(gosu postgres psql -h "$PGSOCK_TMP" -d postgres -tAc "SHOW shared_preload_libraries")
  LOG=$(gosu postgres psql -h "$PGSOCK_TMP" -d postgres -tAc "SHOW pgaudit.log")
  PARAM=$(gosu postgres psql -h "$PGSOCK_TMP" -d postgres -tAc "SHOW pgaudit.log_parameter")
  VARTYPE=$(gosu postgres psql -h "$PGSOCK_TMP" -d postgres -tAc "SELECT vartype FROM pg_settings WHERE name = '\''pgaudit.log_parameter'\''")
  gosu postgres psql -h "$PGSOCK_TMP" -d postgres -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pgaudit;" >/dev/null
  printf "%s|%s|%s|%s" "$SPL" "$LOG" "$PARAM" "$VARTYPE"
')"

IFS='|' read -r ACTUAL_SPL ACTUAL_LOG ACTUAL_PARAM ACTUAL_VARTYPE <<< "$PGAUDIT_CHECK"
if ! printf '%s' "$ACTUAL_SPL" | grep -Eq '(^|,[[:space:]]*)pgaudit($|,[[:space:]]*)'; then
  fail "shared_preload_libraries '${ACTUAL_SPL}' does not include pgaudit"
fi
echo "ok: shared_preload_libraries == ${ACTUAL_SPL}"
if ! printf '%s' "$ACTUAL_LOG" | grep -Eq '(^|,[[:space:]]*)ddl($|,[[:space:]]*)'; then
  fail "pgaudit.log '${ACTUAL_LOG}' does not include ddl"
fi
if ! printf '%s' "$ACTUAL_LOG" | grep -Eq '(^|,[[:space:]]*)role($|,[[:space:]]*)'; then
  fail "pgaudit.log '${ACTUAL_LOG}' does not include role"
fi
echo "ok: pgaudit.log == ${ACTUAL_LOG}"
assert_eq "pgaudit.log_parameter" "$ACTUAL_PARAM" "off"
assert_eq "pg_settings.vartype(pgaudit.log_parameter)" "$ACTUAL_VARTYPE" "bool"

# ---------------------------------------------------------------------------
# 3. Patroni-specific invariants (PG 17 & 18)
# ---------------------------------------------------------------------------
if [[ "$VARIANT" == "patroni" ]]; then
  echo "==> Checking Patroni runtime invariants (python3, gosu, patroni, psycopg2, etcd3)"

  PY_VER="$(run_sh 'python3 --version')"
  echo "ok: python3 --version -> ${PY_VER}"

  GOSU_PATH="$(run_sh 'command -v gosu')"
  echo "ok: gosu at ${GOSU_PATH}"

  GOSU_UID="$(run_sh 'gosu postgres id -u')"
  assert_eq "gosu postgres id -u" "$GOSU_UID" "999"

  PATRONI_PATH="$(run_sh 'command -v patroni')"
  assert_eq "which patroni" "$PATRONI_PATH" "/opt/patroni/bin/patroni"

  PATRONI_VER_OUT="$(run_sh '/opt/patroni/bin/patroni --version')"
  assert_eq "/opt/patroni/bin/patroni --version" "$PATRONI_VER_OUT" "patroni ${PATRONI_VERSION}"

  PSYCOPG2_VER_OUT="$(run_sh 'python3 -c "import psycopg2; print(psycopg2.__version__.split()[0])"')"
  assert_eq "psycopg2 version" "$PSYCOPG2_VER_OUT" "$PSYCOPG2_VERSION"

  run_sh 'python3 -c "import patroni, etcd, urllib.request, json, yaml, psutil"'
  echo "ok: patroni, etcd, urllib.request, json, yaml, psutil imports succeeded"
fi

echo
echo "all smoke checks passed for ${IMAGE}"
