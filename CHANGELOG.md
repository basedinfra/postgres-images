# Changelog

All notable changes to `basedinfra/postgres-images` are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and release tags adhere to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
Immutable date-stamped tags (`:<major>-YYYYMMDD`, `:<major>-<patroniVer>-YYYYMMDD`)
are produced on every release and weekly rebuild.

## [Unreleased]

## [v1.1.0] — 2026-12-25

### Added

- Preinstalled `postgresql-${PG_MAJOR}-pgaudit` in Stage 1 (`pgbackrest`), so both
  `ghcr.io/basedinfra/postgres-pgbackrest` (PG 15–18) and
  `ghcr.io/basedinfra/postgres-patroni` (PG 17–18) ship `pgaudit.so` and
  `pgaudit.control` out of the box.
- Added `pgaudit` smoke assertions in `test/smoke.sh` verifying `pgaudit.so`,
  `pgaudit.control`, live `shared_preload_libraries='pg_stat_statements,pgaudit'`,
  `pgaudit.log='ddl, role'`, `pgaudit.log_parameter='off'`,
  `pg_settings.vartype = 'bool'`, and `CREATE EXTENSION pgaudit`.

### Changed

- Bumped `patroni[etcd3]` from `4.0.4` to `4.1.5` and `psycopg2-binary` from
  `2.9.12` to `2.9.13` across `requirements-patroni.in`, hash-locked
  `requirements-patroni.txt`, `versions.json`, `Dockerfile`, and `test/smoke.sh`.
- Bumped GitHub Actions in `.github/workflows/publish.yml` and
  `.github/workflows/weekly-rebuild.yml` (`actions/checkout` v7,
  `docker/setup-qemu-action` v4, `docker/setup-buildx-action` v4,
  `docker/login-action` v4, `docker/build-push-action` v7).

## [v1.0.0] — 2026-12-06

Initial release.

### Added

- Multi-stage `Dockerfile` producing two layered public GHCR images from
  official digest-pinned PostgreSQL bases on Debian 13 (`trixie`):
  - `ghcr.io/basedinfra/postgres-pgbackrest` for PostgreSQL `15` (`15.20`),
    `16` (`16.16`), `17` (`17.12`), and `18` (`18.7`) with `pgbackrest`,
    `ca-certificates`, pre-created pgBackRest directories (`/etc/pgbackrest`
    `0755 root:root`, `/var/log/pgbackrest` `0750 999:999`, `/tmp/pgbackrest`
    `1777 999:999`), and preserved upstream `ENTRYPOINT`, `CMD`, UID/GID `999:999`,
    and `VOLUME` layout.
  - `ghcr.io/basedinfra/postgres-patroni` for PostgreSQL `17` and `18`, layered
    directly on `pgbackrest`, installing hash-verified (`--no-deps --require-hashes`)
    `patroni[etcd3]==4.0.4` and `psycopg2-binary==2.9.12` into `/opt/patroni`
    while retaining `python3` and `gosu`, preserving PG 17 vs PG 18 `VOLUME`
    and `PGDATA` contracts, and setting
    `ENTRYPOINT ["gosu", "postgres", "patroni", "/etc/patroni/config.yml"]`.
- `versions.json` single-source-of-truth matrix for base digests and Python pins.
- `requirements-patroni.in` and SHA-256 hash-locked `requirements-patroni.txt`
  verified for `linux/amd64` and `linux/arm64` on Python 3.13.
- `test/smoke.sh` verifying binaries, CA bundle, permissions, ownership,
  PostgreSQL major version, Python/Patroni/psycopg2/etcd3 runtime imports,
  `VOLUME`, `PGDATA`, `ENTRYPOINT`, and `CMD`.
- `.github/workflows/publish.yml` (PR amd64 smoke builds; `v*` multi-arch
  `linux/amd64,linux/arm64` push with provenance + SBOM + `imagetools inspect`).
- `.github/workflows/weekly-rebuild.yml` (Mondays 08:00 UTC + `workflow_dispatch`
  no-cache multi-arch rebuild for upstream PostgreSQL and Debian CVE updates).
- `.github/dependabot.yml` for Docker, pip, and GitHub Actions updates.
