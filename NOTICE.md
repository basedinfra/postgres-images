# Notices

Copyright 2026 BaseInfra

This repository's packaging code (`Dockerfile`, workflows, scripts, lockfiles)
is licensed under the Apache License, Version 2.0. See `LICENSE`.

The published images bundle the following upstream software, each distributed
under its own license:

## PostgreSQL & Official Docker `postgres` Image

- Project: PostgreSQL (`postgres:15`, `postgres:16`, `postgres:17`, `postgres:18`)
- Upstream: <https://www.postgresql.org> / <https://github.com/docker-library/postgres>
- License: PostgreSQL License (database server) / MIT License (official image packaging)

## Debian GNU/Linux

- Project: Debian GNU/Linux 13 (`trixie`) base packages including `ca-certificates`
- Upstream: <https://www.debian.org>
- License: Debian Free Software Guidelines (DFSG) open-source licenses; see `/usr/share/doc/*/copyright` inside the image

## pgBackRest

- Project: `pgbackrest` (installed from the PGDG Debian apt repository)
- Upstream: <https://github.com/pgbackrest/pgbackrest>
- License: MIT License

## gosu

- Project: `gosu` (inherited from the official `postgres` base image)
- Upstream: <https://github.com/tianon/gosu>
- License: Apache License 2.0

## Patroni (`postgres-patroni` image only)

- Project: `patroni` (with `[etcd3]` extra, pinned in `versions.json` and hash-locked in `requirements-patroni.txt`)
- Upstream: <https://github.com/patroni/patroni>
- License: MIT License

## psycopg2-binary (`postgres-patroni` image only)

- Project: `psycopg2-binary` (pinned in `versions.json` and hash-locked in `requirements-patroni.txt`)
- Upstream: <https://github.com/psycopg/psycopg2>
- License: GNU Lesser General Public License v3.0 or later (LGPL-3.0-or-later) with OpenSSL linking exception

## Python 3 & Transitive Python Dependencies (`postgres-patroni` image only)

- Project: Python 3 (`python3`, `python3-venv`, `python3-pip`)
- Upstream: <https://www.python.org>
- License: Python Software Foundation License 2.0 (PSF-2.0)
- Transitive Python dependencies (`click`, `dnspython`, `prettytable`, `psutil`, `python-dateutil`, `python-etcd`, `pyyaml`, `tzdata`, `urllib3`, `wcwidth`, `ydiff`) are exact-pinned and SHA-256 hash-verified in `requirements-patroni.txt`.

The full Apache License 2.0 text is available in `LICENSE` and at
<https://www.apache.org/licenses/LICENSE-2.0>.
