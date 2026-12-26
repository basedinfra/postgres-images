# syntax=docker/dockerfile:1

# Multi-stage immutable PostgreSQL images for BaseInfra:
#   - target `pgbackrest`: official digest-pinned PostgreSQL (15–18) +
#     pgBackRest + ca-certificates, preserving upstream ENTRYPOINT, CMD,
#     UID/GID 999:999, and VOLUME layout.
#   - target `patroni`: layered directly on `pgbackrest` for PostgreSQL 17–18,
#     adding a hash-locked (`/opt/patroni`) Patroni + etcd3 + psycopg2-binary
#     venv while retaining `python3` and `gosu`.
#
# Base digests and pinned versions are declared in `versions.json`.

ARG PG_MAJOR=18
ARG PG_BASE_DIGEST=sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328
ARG PATRONI_VERSION=4.1.5
ARG PSYCOPG2_BINARY_VERSION=2.9.13

# ---------------------------------------------------------------------------
# Stage 1: postgres-pgbackrest (PG 15, 16, 17, 18)
# ---------------------------------------------------------------------------
FROM postgres:${PG_MAJOR}@${PG_BASE_DIGEST} AS pgbackrest

RUN set -eux; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates \
      pgbackrest \
      "postgresql-${PG_MAJOR}-pgaudit"; \
    apt-get clean; \
    rm -rf /var/lib/apt/lists/*; \
    mkdir -p /etc/pgbackrest /var/log/pgbackrest /tmp/pgbackrest; \
    chown root:root /etc/pgbackrest; \
    chmod 0755 /etc/pgbackrest; \
    chown 999:999 /var/log/pgbackrest /tmp/pgbackrest; \
    chmod 0750 /var/log/pgbackrest; \
    chmod 1777 /tmp/pgbackrest; \
    test -x /usr/bin/pgbackrest; \
    test -s /etc/ssl/certs/ca-certificates.crt; \
    test -f "$(pg_config --pkglibdir)/pgaudit.so"; \
    test -f "$(pg_config --sharedir)/extension/pgaudit.control"

LABEL org.opencontainers.image.source="https://github.com/basedinfra/postgres-images"
LABEL org.opencontainers.image.description="Official PostgreSQL with pgBackRest, pgAudit, and ca-certificates baked in (BaseInfra)"
LABEL org.opencontainers.image.licenses="Apache-2.0"

# Upstream ENTRYPOINT ["docker-entrypoint.sh"], CMD ["postgres"], UID/GID 999:999,
# PGDATA, and VOLUME (/var/lib/postgresql/data on 15-17; /var/lib/postgresql on 18)
# are intentionally inherited unchanged.

# ---------------------------------------------------------------------------
# Stage 2: postgres-patroni (PG 17, 18) — layered directly on `pgbackrest`
# ---------------------------------------------------------------------------
FROM pgbackrest AS patroni

ARG PG_MAJOR
ARG PATRONI_VERSION=4.1.5
ARG PSYCOPG2_BINARY_VERSION=2.9.13
ARG PATRONI_PGDATA=/var/lib/postgresql/18/docker

RUN --mount=type=bind,source=requirements-patroni.txt,target=/tmp/requirements-patroni.txt \
    set -eux; \
    case "${PG_MAJOR}" in \
      17) expected_pgdata="/var/lib/postgresql/data/pgdata" ;; \
      18) expected_pgdata="/var/lib/postgresql/18/docker" ;; \
      *) echo "ERROR: patroni stage only supports PG_MAJOR 17 or 18 (got '${PG_MAJOR}')" >&2; exit 1 ;; \
    esac; \
    if [ "${PATRONI_PGDATA}" != "${expected_pgdata}" ]; then \
      echo "ERROR: PATRONI_PGDATA='${PATRONI_PGDATA}' must equal '${expected_pgdata}' for PG_MAJOR=${PG_MAJOR}" >&2; \
      exit 1; \
    fi; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      python3-pip \
      python3-venv; \
    python3 -m venv /opt/patroni; \
    /opt/patroni/bin/pip install --no-cache-dir --no-deps --require-hashes -r /tmp/requirements-patroni.txt; \
    apt-get clean; \
    rm -rf /var/lib/apt/lists/*; \
    /opt/patroni/bin/patroni --version | grep -Fq "patroni ${PATRONI_VERSION}"; \
    /opt/patroni/bin/python3 -c "import psycopg2; v = psycopg2.__version__.split()[0]; assert v == '${PSYCOPG2_BINARY_VERSION}', f'{v} != ${PSYCOPG2_BINARY_VERSION}'"; \
    command -v python3; \
    command -v gosu

ENV PATH="/opt/patroni/bin:$PATH"
# PG 17: /var/lib/postgresql/data/pgdata (under inherited VOLUME /var/lib/postgresql/data)
# PG 18: /var/lib/postgresql/18/docker   (under inherited VOLUME /var/lib/postgresql)
ENV PGDATA="${PATRONI_PGDATA}"

LABEL org.opencontainers.image.source="https://github.com/basedinfra/postgres-images"
LABEL org.opencontainers.image.description="Official PostgreSQL with pgBackRest, pgAudit, ca-certificates, and hash-pinned Patroni HA agent (BaseInfra)"
LABEL org.opencontainers.image.licenses="Apache-2.0"

ENTRYPOINT ["gosu", "postgres", "patroni", "/etc/patroni/config.yml"]
