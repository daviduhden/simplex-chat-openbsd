# Dependencies

The distribution uses OpenBSD base tools and official packages plus a
locked set of Haskell source archives and Hackage revisions. It does not
read Ports recipes at build time. This guide summarizes native packages,
Haskell resolution and test-only inputs; see
[source manifests](source-manifests.md) for the exact pins and
[offline builds](offline-builds.md) for cache preparation.

## OpenBSD packages

The package sets are separated by build stage. Use `-Dsnap -U` with
`pkg_add` on OpenBSD-current snapshots and the default repository on
8.0-stable.

| Stage | Packages |
| --- | --- |
| Toolchain bootstrap and build | `ghc` 9.10.3 (bootstrap only), `python%3`, `gmake`, `gtar--`, `autoconf%2.71`, `automake%1.16`, `metaauto`, `gmp`, `libffi`, `libiconv`, `dos2unix`, `xz`, `bash`. |
| Application build | `git`, `gmp`, `libffi`, `libiconv`, `sqlcipher`, `zstd`, `dos2unix`, `curl`, `gtar--`; add `postgresql-client` for PostgreSQL variants. The private toolchain provides `ghc` and `cabal`; base provides `pkg-config`. |
| Runtime dependencies | `gmp`, `libffi`, `libiconv`, `sqlcipher`, `zstd`; add `postgresql-client` for libpq. The server executables link SQLCipher in both variants; Chat links SQLCipher only in the SQLite variant. |
| Native tests | `node` (22 or later), `sqlite3`, `sqlcipher`, `zstd`, `dos2unix`, `curl`, `gtar--`; for PostgreSQL add `postgresql-client`, `postgresql-server` and `postgresql-contrib`. The OpenBSD suite needs base `cc`, static linking support, writable temporary storage and its fixture files. |
| Packaging | Base `pkg_create`, `pkg_info`, `ldd`, `sha256`, `install`, `tar`, `awk`, `find`, `sort`, `mktemp`, `tr` and `perl`. |

The toolchain build additionally uses base `cc`, `perl`, `tar`, `patch`,
`mktemp`, `ftp` and `pkg-config`. Only the bootstrap stage and toolchain
build need the OpenBSD `ghc` package; application builds reject compiler
paths outside the private prefix.

SQLite variants link system SQLCipher for Chat and for the server agent
modules. PostgreSQL variants link libpq through the official
`postgresql-client` pkg-config provider: `libpq.pc` must exist at
`/usr/local/lib/pkgconfig/libpq.pc`. The PostgreSQL server package still
links SQLCipher because upstream server modules include SQLCipher-backed
agent code. Tests use the SQLite CLI for schema comparison and PostgreSQL
server tools for disposable clusters; never point them at a production
cluster. See the [testing guide](../development/testing.md) for the
native fixture rules.

## Haskell dependency model

`sources/common.project` and `sources/<profile>[.postgresql].project`
generate `main/cabal.project.local` during source preparation.
`sources/<profile>[.postgresql].packages` lists local package paths
relative to the prepared tree. The generator rejects comments and blank
lines in package lists, requires every package file to exist, rejects an
existing upstream `cabal.project.local`, and rejects remote
`source-repository-package`, `repository` or `import` directives in the
upstream `cabal.project`. `allow-newer` is disabled everywhere.

`sources/common.project` supplies the shared settings:

- `tests: False` and `benchmarks: False` for production builds.
- `index-state: 2026-11-28T00:00:00Z` for the dated Hackage index.
- `package zstd` with `-standalone`, using the OpenBSD system zstd.
- `/usr/local/include` and `/usr/local/lib` include and library paths plus
  `-optP-Wno-expansion-to-defined`.
- `package openbsd` with `+openbsd80`.

Upstream Git and Hackage archives are extracted only after SHA-256
verification, and numbered `.cabal` metadata revisions listed in the
manifests are overlaid byte-exact. Other Hackage dependencies resolve
against the dated index state, are fetched by Cabal during online builds,
and are copied from the private Cabal store into the source archive.
Preparation scripts do not refresh upstream references or consult moving
branches. See [source manifests](source-manifests.md) and
[patches](patches.md).

## Backend variants and flags

Both profiles use separate package lists and project files for SQLite and
PostgreSQL. The backend name selects the project files and adds the
PostgreSQL overlay manifest to source preparation.

| Variant | Local packages and project flags |
| --- | --- |
| Chat `sqlite` | Uses `sources/chat.packages` and `sources/chat.project`: `direct-sqlcipher` with `+systemlib` and `base64-bytestring`; `simplex-chat` with `-swift -client_postgres -client_library`; vendored `simplexmq` with `-swift -client_postgres -server_postgres +client_library`. SQLCipher packages are included; PostgreSQL packages are absent. |
| Chat `postgresql` | Uses `sources/chat.postgresql.packages` and `sources/chat.postgresql.project`: adds `postgresql-libpq` (`+use-pkg-config`, `/usr/local/include/postgresql`), `postgresql-libpq-pkgconfig`, `postgresql-simple` and `raw-strings-qq`; removes `direct-sqlcipher` and `sqlcipher-simple` but retains `base64-bytestring`. `simplex-chat` uses `-swift +client_postgres -client_library`; vendored `simplexmq` uses `-swift +client_postgres -server_postgres +client_library`. |
| MQ `sqlite` | Uses `sources/mq.packages` and `sources/mq.project`: retains `direct-sqlcipher` with `+systemlib`, `sqlcipher-simple` and `base64-bytestring`; `simplexmq` uses `-swift -client_postgres -server_postgres -client_library` so `smp-server` and `xftp-server` are built. |
| MQ `postgresql` | Uses `sources/mq.postgresql.packages` and `sources/mq.postgresql.project`: retains SQLCipher packages and `base64-bytestring` and adds PostgreSQL packages with `postgresql-libpq` flags `+use-pkg-config`. `simplexmq` uses `-swift -client_postgres +server_postgres -client_library`; server PostgreSQL is enabled alongside memory and store-log modes, while agent modules keep system SQLCipher. |

All four package lists include the pinned `base64-bytestring` fork, which
provides `encodeInto`. Every SQLCipher-using list includes the updated
`direct-sqlcipher` fork; its added `cbits/direct-sqlcipher.c` is not
compiled when `+systemlib` selects OpenBSD system SQLCipher.

The linker contract is enforced before packaging. SQLite Chat must link
SQLCipher and not libpq. PostgreSQL Chat must link libpq and not
SQLCipher. Both server executables must link SQLCipher; SQLite servers
must not link libpq, while PostgreSQL servers must link both. See
[storage administration](../administration/storage.md) for runtime
store selection.

## Hackage index state and revisions

The current index state is `2026-11-28T00:00:00Z`. It is set only in
`sources/common.project` and copied into every generated
`cabal.project.local`; `scripts/build.pl` records it in `build-info.txt`
and publication validates agreement. Numbered revisions pinned in
`sources/chat.tsv`, `sources/mq.tsv`, `sources/postgresql.tsv` and
`sources/bootstrap.tsv` replace upstream `.cabal` files before builds.
Do not edit the index state or revision hashes to work around a solver
failure; inspect the failing package bound and revise the manifests and
patches deliberately.

Online application builds use `https://hackage.haskell.org/` over HTTPS
with `http-transport: curl`. The private cabal-install is intentionally
built without a separate TLS transport, so `curl` is a native build-host
requirement even for offline preparation. Offline application builds
require a prepopulated Cabal directory and source cache as described in
[offline builds](offline-builds.md).

## Test dependencies and Node fixtures

Native test builds are separate from production package builds. They
enable `tests: True` only for the package under test, keep the profile
and backend flags, and require Hspec 2.11, QuickCheck 2.14 and
generic-random 1.5 for both Hspec suites; MQ also requires hspec-core
2.11, HUnit 1.6 and main-tester 0.2. The OpenBSD suite runs
`openbsd-tests` from the
pinned `haskell-openbsd` package. Acquire transitive test dependencies at
the same dated index state and retain their plan, metadata revisions and
hashes; an executable-only Cabal cache may lack them.

Chat's test project switches its vendored MQ from `+client_library` to
`-client_library` to expose in-process SMP and XFTP servers. Standalone
MQ tests add `+slow_servers` for delayed XFTP responses. The separate
upstream PostgreSQL agent configuration uses
`+client_postgres +server_postgres +slow_servers` and is tracked apart
from the two server packages. See the
[testing guide](../development/testing.md) for suite selection.

Both web fixtures require Node 22 or later. Only Chat's fixture has an
offline switch; MQ's fixture runs `npm ci` directly and requires network or
a prepared npm environment when built:

- Chat's store-service web fixture runs `scripts/test-chat-web.sh
  /absolute/path/to/tree/main`. It copies the web sources to a temporary
  sibling directory, requires a clean tree without `node_modules`,
  `dist` or `build`, checks `package.json` and `package-lock.json`, runs
  `npm ci --include=dev --ignore-scripts --no-audit --no-fund`, executes
  `npm --ignore-scripts test`, builds the site and moves only `dist`
  into the test tree. For offline use, prefill the npm cache and set
  `npm_config_cache` and `SIMPLEX_OFFLINE=1` for that step.
- MQ's `xftp-web` fixture copies `sources/xftp-web.lock.json` to
  `package-lock.json`, runs `npm ci --ignore-scripts --no-audit
  --no-fund`, links the `libsodium-sumo` ESM module expected by the
  upstream build into `node_modules`, and runs `npm run build`. Keep the
  lock file synchronized and review built assets; missing web builds
  leave upstream examples pending rather than passing.

## haskell-openbsd constraints

`openbsd` version `3.0.0` is pinned identically in `sources/chat.tsv` and
`sources/mq.tsv` by commit `d081b2444b95a6536bc894b39dd61083e94bf340`
and archive SHA-256
`853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`.
Both profiles carry byte-identical patch copies under
`patches/chat/haskell-openbsd` and `patches/mq/haskell-openbsd` that add
the local IPC module, fix the `initgroups(3)` header, re-export the IPC
module, declare GHC 9.14 compatibility, add regression tests and harden
native process spawning. The package declares `base >= 4.20 && < 5`,
`unix >= 2.7 && < 2.9`, `bytestring >= 0.10 && < 0.13`, GHC2024 and C23
with explicit warnings. Both `patch-simplexmq_cabal` copies constrain
`openbsd ==3.0.*`, and `sources/common.project` enables `+openbsd80`.
Keep these constraints, the pin and both patch groups synchronized; see
the [privilege matrix](../security/privilege-matrix.md) and
[patches](patches.md).
