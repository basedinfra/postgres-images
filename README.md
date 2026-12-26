# postgres-images (BaseInfra)

Pre-built, multi-arch (`linux/amd64`, `linux/arm64`), digest-pinned PostgreSQL
images published to GHCR for [BaseInfra](https://github.com/basedinfra):

1. **`ghcr.io/basedinfra/postgres-pgbackrest`** (PostgreSQL `15`, `16`, `17`, `18`):
   official digest-pinned `postgres:<major>` with `pgbackrest`, `pgaudit`, and
   `ca-certificates` baked in. Eliminates runtime `apt-get` inside containers
   for PITR archiving, compliance auditing, backup, restore, and database clones.
2. **`ghcr.io/basedinfra/postgres-patroni`** (PostgreSQL `17`, `18`):
   layered directly on the `pgbackrest` stage (`--target patroni`), adding a
   SHA-256 hash-locked (`/opt/patroni`) Patroni + etcd3 + `psycopg2-binary`
   virtual environment while retaining `python3` and `gosu`. Eliminates on-host
   `docker build` during HA provisioning and guarantees every HA member ships
   `/usr/bin/pgbackrest` out of the box.

## Images

- **Registries**:
  - [`ghcr.io/basedinfra/postgres-pgbackrest`](https://github.com/basedinfra/postgres-images/pkgs/container/postgres-pgbackrest)
  - [`ghcr.io/basedinfra/postgres-patroni`](https://github.com/basedinfra/postgres-images/pkgs/container/postgres-patroni)
- **Architectures**: `linux/amd64`, `linux/arm64`
- **License**: Apache-2.0 (packaging); see `NOTICE.md` for upstream licenses
- **Attestations**: provenance + SBOM published to GHCR

## What's inside

### `postgres-pgbackrest` (`--target pgbackrest`, PG 15–18)

| Contract | Value |
| --- | --- |
| Base image | Official `postgres:<major>@sha256:...` (Debian 13 `trixie`, pinned in `versions.json`) |
| Added packages | `ca-certificates`, `pgbackrest`, `postgresql-<major>-pgaudit` (`--no-install-recommends`) |
| Binaries / CA / Ext | `/usr/bin/pgbackrest`, `/etc/ssl/certs/ca-certificates.crt`, `$(pg_config --pkglibdir)/pgaudit.so` |
| Directories | `/etc/pgbackrest` (`0755 root:root`), `/var/log/pgbackrest` (`0750 999:999`), `/tmp/pgbackrest` (`1777 999:999`) |
| User | `postgres` UID `999` / GID `999` |
| Entrypoint / Cmd | Inherited upstream `ENTRYPOINT ["docker-entrypoint.sh"]`, `CMD ["postgres"]` |
| Volume / `PGDATA` | PG 15–17: `VOLUME /var/lib/postgresql/data`, `PGDATA=/var/lib/postgresql/data`<br>PG 18: `VOLUME /var/lib/postgresql`, `PGDATA=/var/lib/postgresql/18/docker` |

### `postgres-patroni` (`--target patroni`, PG 17–18)

Inherits everything from `postgres-pgbackrest`, plus:

| Contract | Value |
| --- | --- |
| Python venv | `/opt/patroni` (`PATH="/opt/patroni/bin:$PATH"`) |
| Pinned packages | `patroni[etcd3]==4.1.5`, `psycopg2-binary==2.9.13` (+ full transitive closure installed with `pip install --no-deps --require-hashes -r requirements-patroni.txt`) |
| Retained tools | `python3` (for Patroni REST probes), `gosu` (`/usr/local/bin/gosu`), `/opt/patroni/bin/patroni` |
| Entrypoint / Cmd | `ENTRYPOINT ["gosu", "postgres", "patroni", "/etc/patroni/config.yml"]` (`CMD` cleared) |
| Volume / `PGDATA` | PG 17: inherited `VOLUME /var/lib/postgresql/data`, `PGDATA=/var/lib/postgresql/data/pgdata`<br>PG 18: inherited `VOLUME /var/lib/postgresql`, `PGDATA=/var/lib/postgresql/18/docker` |

## Tag scheme

BaseInfra **always consumes immutable `@sha256:<64-hex>` multi-arch index digests**
rather than moving tags.

### `ghcr.io/basedinfra/postgres-pgbackrest`

| Tag | Stability | Description |
| --- | --- | --- |
| `:<major>` (`:15`, `:16`, `:17`, `:18`) | Moving | Refreshed on tag release and weekly security rebuild |
| `:<major>-vX.Y.Z` (e.g. `:18-v1.0.0`) | Immutable | Matches git release tag |
| `:<major>-YYYYMMDD` | Immutable | Date-stamped at publish / weekly rebuild time |
| `:<major>@sha256:...` | Immutable digest | Recommended production pin |

### `ghcr.io/basedinfra/postgres-patroni`

| Tag | Stability | Description |
| --- | --- | --- |
| `:<major>-<patroniVer>` (e.g. `:17-4.1.5`, `:18-4.1.5`) | Moving | Tracks the pinned Patroni version for a PG major; refreshed weekly |
| `:<major>` (`:17`, `:18`) | Moving | Convenience alias for the current Patroni version on that PG major |
| `:<major>-<patroniVer>-vX.Y.Z` | Immutable | Matches git release tag |
| `:<major>-<patroniVer>-YYYYMMDD` | Immutable | Date-stamped at publish / weekly rebuild time |
| `:<major>-<patroniVer>@sha256:...` | Immutable digest | Recommended production pin |

## Unauthenticated pull & digest inspection

Both packages are public on GHCR. If a host has stale GHCR credentials in
`~/.docker/config.json`, run pulls with an isolated `DOCKER_CONFIG` so Docker
does not send an expired token and receive `401 Unauthorized`:

```bash
DOCKER_CONFIG=$(mktemp -d)
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
DOCKER_CONFIG="$DOCKER_CONFIG" docker buildx imagetools inspect ghcr.io/basedinfra/postgres-pgbackrest:18
DOCKER_CONFIG="$DOCKER_CONFIG" docker buildx imagetools inspect ghcr.io/basedinfra/postgres-patroni:18-4.1.5
```

## Versioning & weekly rebuild policy

- **Release workflow (`publish.yml`):**
  - Pull requests build `linux/amd64` and run `test/smoke.sh` for all 6 matrix targets (no push).
  - Tag pushes (`v*`) smoke-test `linux/amd64`, then build and push `linux/amd64,linux/arm64` manifests with `provenance: true` and `sbom: true`, verifying both platforms via `docker buildx imagetools inspect`.
- **Weekly rebuild (`weekly-rebuild.yml`):**
  - Runs Mondays at `08:00 UTC` (and on `workflow_dispatch`) with `no-cache: true` and `pull: true`, resolving current upstream `postgres:<major>` multi-arch digests to pick up PostgreSQL minor releases and Debian CVE fixes, running `test/smoke.sh` before pushing.

## Bumping versions

### PostgreSQL base digests

1. Resolve current multi-arch index digests:
   ```bash
   for v in 15 16 17 18; do
     printf 'postgres:%s@%s\n' "$v" "$(docker buildx imagetools inspect "postgres:${v}" | awk '/^Digest:/ {print $2; exit}')"
   done
   ```
2. Update `versions.json` (and the default `ARG PG_BASE_DIGEST` in `Dockerfile` when PG 18 changes).
3. Update `CHANGELOG.md`, commit, tag `vX.Y.Z`, and push.

### Patroni or `psycopg2-binary`

1. Update `patroni_version` / `psycopg2_binary_version` in `versions.json`, `Dockerfile` default `ARG`s, and `requirements-patroni.in`.
2. Regenerate the SHA-256 hash-locked transitive closure for Python 3.13 (Debian 13 `trixie`) and verify `x86_64` / `aarch64` parity:
   ```bash
   uv pip compile --generate-hashes \
     --python-version 3.13 \
     --python-platform x86_64-unknown-linux-gnu \
     requirements-patroni.in -o requirements-patroni.txt
   ```
3. Build and smoke-test locally for both PG 17 and PG 18, update `CHANGELOG.md`, commit, tag, and push.

## Local validation

```bash
# Example: postgres-pgbackrest (PG 18)
PG18_DIGEST=$(jq -r '.postgres["18"].base_digest' versions.json)
docker buildx build --target pgbackrest --load \
  --build-arg PG_MAJOR=18 \
  --build-arg PG_BASE_DIGEST="$PG18_DIGEST" \
  -t postgres-pgbackrest:18-dev .
bash test/smoke.sh postgres-pgbackrest:18-dev pgbackrest 18

# Example: postgres-patroni (PG 17)
PG17_DIGEST=$(jq -r '.postgres["17"].base_digest' versions.json)
docker buildx build --target patroni --load \
  --build-arg PG_MAJOR=17 \
  --build-arg PG_BASE_DIGEST="$PG17_DIGEST" \
  --build-arg PATRONI_PGDATA=/var/lib/postgresql/data/pgdata \
  -t postgres-patroni:17-dev .
bash test/smoke.sh postgres-patroni:17-dev patroni 17
```

## Reporting issues

File issues at <https://github.com/basedinfra/postgres-images/issues>.
