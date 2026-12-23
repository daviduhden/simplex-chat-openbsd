# Native validation runbook

Native validation is intentionally separate from the static checks that run on
the Linux development host. A static check, patch replay, or successful
compilation is not evidence that runtime behavior, PostgreSQL migrations, or
the OpenBSD sandbox works.

## Current status

At commit `26c6690` on December 20, 2026, the manual hosted workflows completed
successfully on amd64: private toolchain build and fresh-guest validation for
stable and current (`50618685551`) and native compilation of all four SimpleX
variants (`50595755047`). That baseline demonstrates compilation, packaging,
and toolchain smoke tests on amd64 only. Changes after that commit, including
the sandbox hardening, publication checks, offline cache, SBOM, and
documentation/license updates, must pass the same manual workflows again.

Still pending native validation for the current tree:

- arm64 builds and toolchain validation on an operator-provided OpenBSD host;
- native replay and compilation of the pinned `haskell-openbsd` patches plus
  the typed pledge/unveil migration and experimental XFTP file worker on
  OpenBSD 8.0-stable/current, amd64 and arm64;
- service startup, certificate renewal, log rotation, signals, and shutdown;
- PostgreSQL schema creation, forward migrations, downgrade refusal, import,
  export, backups, restores, SCRAM/TLS connections, and sandbox path checks;
- pledge/unveil runtime observation with `ps` and `lastcomm`, including the
  parent/worker promise sets and descriptor lifecycle under `SIMPLEX_PRIVSEP=1`;
- client/server messaging and file-transfer functional tests;
- reproducible-build comparison of two independent builds.

## Hosted amd64 workflow

1. Dispatch `.github/workflows/toolchain.yml` on the reviewed tag and wait for
   stable/current builds and fresh-guest validation to pass.
2. Dispatch `.github/workflows/native-release.yml` with `publish=false`.
3. Download all four artifacts (`simplex-openbsd-stable-sqlite`,
   `simplex-openbsd-stable-postgresql`, `simplex-openbsd-current-sqlite`,
   `simplex-openbsd-current-postgresql`) and verify each `.sha256` manifest with
   OpenBSD `sha256 -C` before extracting.
4. Inspect `share/simplex/build-info.txt`, `licenses.txt`, `sbom.cdx.json`,
   `plans/*.json`, `.ldd`, `.version`, and the source archive before using the
   artifacts. Confirm the backend/linkage expectations in the audit.
5. Never treat an amd64 run as arm64 validation.

## Disposable OpenBSD guest checks

Run all commands as an unprivileged test account except `rcctl`, account
creation, and package installation. Use disposable configuration, state, and
database instances; do not point tests at live relays or databases.

### Toolchain and binaries

```ksh
sh scripts/restore-toolchain.sh /path/to/toolchain-artifact "$HOME/simplex-toolchain"
TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" sh scripts/validate-toolchain.sh
SIMPLEX_BIN_DIR=/path/to/extracted/bin \
    TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" sh scripts/run-native-tests.sh
```

Verify `ldd` output for all three binaries and both storage variants:
`simplex-chat` SQLite links SQLCipher and not libpq; PostgreSQL Chat links libpq
and not SQLCipher; SQLite servers do not link libpq; PostgreSQL servers link
libpq and retain the upstream SQLCipher agent dependency. Check the
`share/simplex/*.ldd` reports and `build-info.txt`.

### Server sandbox and services

For each server and variant, with configuration, state, web, and XFTP file
paths created by the service account and mode `0700`:

1. Initialize with base-system `/usr/bin/openssl` (`ED25519` default) as the
   service account; keep the CA key offline after initialization.
2. Start through `rcctl` or directly with `--confirm-migrations up` only after
   taking a database backup when PostgreSQL is used.
3. Exercise IPv4 and IPv6 listeners, TLS certificate reload with `cert` while
   serving, web static regeneration, SMP proxy forwarding, name resolution,
   XFTP upload/download/delete/expiry, control ports, log rotation, full disks,
   abrupt termination, signals, and shutdown.
4. Check `ps -o pid,user,pledge,command` and `lastcomm` during each phase for
   unexpected promises or unlisted file accesses. Required final promises are
   `stdio rpath wpath cpath inet dns`, plus `unix` only for PostgreSQL database
   mode, plus `unix sendfd recvfd` for the experimental XFTP file-worker mode;
   `exec` and `error` must never appear. Confirm the worker command is
   `xftp-server: file-worker`, that only the worker holds the file-store
   unveil rule, and that the serving state of `xftp-server: file-worker` has
   dropped the transient `prot_exec` startup promise.
5. Confirm that changing a PostgreSQL port or Unix socket host to malformed or
   traversal input rejects startup, service files are rejected, and the
   configured XFTP storage path remains stable across restart.
6. Validate both XFTP modes: the default direct path and `SIMPLEX_PRIVSEP=1`
   with an absolute canonical `[FILES] path` outside every other unveiled
   directory. Exercise upload, download,
   delete, expiry, quota accounting, web static serving, SQLite and PostgreSQL
   storage, and restart with an existing file store. Verify that malformed
   `SIMPLEX_PRIVSEP` values, relative/root paths, symlinked targets, outside
   paths, and IPC errors fail closed; check for worker death without leaking
   descriptors or falling back to direct file access. Repeat the worker check
   with the server started with both `-N1` and `-N2` RTS options and verify
   the fresh process image starts under its inherited exec promises.
7. Run the `haskell-openbsd` package's native tests (`openbsd-tests`) with the
   private GHC 9.14.2 toolchain and flag `+openbsd80`, and review patch replay
   and compile warnings for the new `System.OpenBSD.Ipc` C/Haskell code.

### PostgreSQL

Install `postgresql-server`, `postgresql-client`, and `postgresql-contrib` from
the package repository matching the channel. Initialize a disposable cluster
with `scram-sha-256`; create least-privilege roles, databases, schemas, and the
`pgcrypto` extension where the pinned schemas require it. Test local Unix
socket, TCP, and remote TLS connections with explicit `sslrootcert`, `sslcert`,
`sslkey`, and `passfile` paths; do not use the `postgres` superuser for SimpleX
roles. Verify first-run schema creation, forward migration, downgrade refusal,
`db_store_log` behavior, `import`/`export`/`delete` commands, backup with
`pg_dump`, restore, and rollback. Test both SQLite-only and PostgreSQL variants
for accidental dependency or configuration leakage.

### Functional and resource checks

Use two disposable local identities, private loopback relays, and temporary
profiles. Verify invitation/connection, messages in both directions, file
upload/download, reconnect after relay restart, interrupted transfer recovery,
and shutdown without leaked threads, sockets, or SQLite handles. Repeat on a
1 vCPU/1 GB guest and a larger guest, monitor RSS, descriptors, heap/GC
behavior, and temporary files, and record RTS options and login-class limits in
the validation report. Do not use public relays, real accounts, or live data.

## arm64 operator procedure

On an operator-provided OpenBSD arm64 host with the selected channel already
patched/updated and `TOOLCHAIN_ARCH=arm64`, run the same unprivileged scripts:

```ksh
export TOOLCHAIN_ARCH=arm64
export TOOLCHAIN_CHANNEL=stable # or current
sh scripts/build-toolchain.sh
sh scripts/validate-toolchain.sh
sh scripts/package-toolchain.sh
SIMPLEX_CABAL_CACHE="$HOME/simplex-cabal-cache" \
    TOOLCHAIN_PREFIX="$HOME/simplex-toolchain" \
    perl scripts/build.pl stable out all
```

Validate the resulting archives on a fresh arm64 guest with
`scripts/restore-toolchain.sh`, `scripts/validate-toolchain.sh`, and
`scripts/run-native-tests.sh` with `SIMPLEX_BIN_DIR`. Record the host, kernel,
package versions, plans, and command output; report arm64 separately from
amd64.
