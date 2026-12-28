# Environment variable reference

This reference lists environment variables honored by the installed
services, build and toolchain scripts, and local or workflow verification
helpers. Values are read by the named script or server path; unset or
empty handling is noted where it differs. See the
[filesystem layout](filesystem-layout.md) and
[configuration files](configuration-files.md) for matching paths.

## Service runtime variables

These variables affect installed or manual server runs. The rc.d scripts
do not set them; manual invocations and service environments can.

| Variable | Default | Honored by | Behavior |
| --- | --- | --- | --- |
| `SMP_SERVER_CFG_PATH` | `/etc/simplex/smp-server` | `smp-server` | Configuration directory containing `smp-server.ini`; empty falls back to default. Manual invocations use it to select another configuration directory. |
| `SMP_SERVER_LOG_PATH` | `/var/simplex/smp-server` | `smp-server` | Log and local state directory; empty falls back to default. |
| `XFTP_SERVER_CFG_PATH` | `/etc/simplex/xftp-server` | `xftp-server` | Configuration directory containing `file-server.ini`; empty falls back to default. |
| `XFTP_SERVER_LOG_PATH` | `/var/simplex/xftp-server` | `xftp-server` | Log and local state directory; empty falls back to default. |
| `SIMPLEX_PRIVSEP` | unset (direct) | `xftp-server start` | Unset, empty or `0` selects direct file-store access. `1` enables the experimental split file-store worker. Any other value rejects startup. The supplied service does not set it. |
| `SSL_CERT_FILE` | unset | SMP NAMES resolver and report webhook client; PostgreSQL sandbox with `sslrootcert=system` | Nonempty file path overrides `SYSTEM_CERTIFICATE_PATH` and `/etc/ssl/cert.pem` for SMP trust-store selection. With PostgreSQL `sslrootcert=system`, included as a read-only trust path. |
| `SSL_CERT_DIR` | unset | SMP NAMES resolver and report webhook client; PostgreSQL sandbox with `sslrootcert=system` | Nonempty colon-separated directory list; when set, overrides `SYSTEM_CERTIFICATE_PATH` and `/etc/ssl/cert.pem` for SMP trust-store selection. Included as read-only paths with `sslrootcert=system`. |
| `SYSTEM_CERTIFICATE_PATH` | unset | SMP NAMES resolver and report webhook client | Fallback CA trust-store path when `SSL_CERT_FILE` and `SSL_CERT_DIR` are unset or empty and a resolver or report webhook is configured. Final fallback is `/etc/ssl/cert.pem`. |

The SMP trust-store selection applies when `[NAMES] enable = on` or
`[WEB] report_webhook` is configured. The selected trust path is added to
the server's read-only unveil rules; the configuration directory itself
is never unveiled. For `sslrootcert=system`, PostgreSQL sandbox rules
include `/etc/ssl/cert.pem` plus configured `SSL_CERT_FILE` and
`SSL_CERT_DIR` paths.

### PostgreSQL connection and passfile variables

The PostgreSQL server start paths parse `db_connection` (URI or keyword
form) and selected libpq environment variables to derive sandbox rules.
Explicit connection-string fields take precedence over environment
values for the same setting.

| Variable | Sandbox default | Notes |
| --- | --- | --- |
| `PGHOST` | `/tmp` when absent | Used as connection host if `db_connection` omits `host`. A Unix socket host must be an absolute path without control characters or `.` and `..` components. |
| `PGHOSTADDR` | unset | When set for a host, suppresses the Unix-socket path rule for that host (TCP connection). |
| `PGPORT` | `5432` when absent | Must be a decimal integer from 1 through 65535; invalid values reject startup. |
| `PGPASSFILE` | unset | Read-only path unveiled for the server; use an explicit passfile path owned by the service account with mode 0600. Implicit home-relative defaults are not unveiled. |
| `PGSSLROOTCERT` | unset | Read-only CA path. Value `system` adds `/etc/ssl/cert.pem` and configured `SSL_CERT_FILE` or `SSL_CERT_DIR` paths. |
| `PGSSLCERT` | unset | Read-only client certificate path. |
| `PGSSLKEY` | unset | Read-only client key path. |
| `PGSSLCRL` | unset | Read-only certificate revocation list path. |
| `PGSSLCRLDIR` | unset | Read-only revocation list directory path. |
| `PGSERVICE` | unset | Service files are rejected in the sandboxed start path. A nonempty `service` connection field is rejected similarly. |

The server also rejects invalid or out-of-range ports, Unix socket hosts
containing control characters or dot components, and service files. A
Unix socket rule targets `.s.PGSQL.PORT` under the selected directory,
not the whole directory or cluster. Specify explicit database user,
TLS and passfile paths; avoid implicit libpq defaults and `sslkeylogfile`
in production. Chat runs outside the server sandbox, so libpq environment
handling follows the client's normal library behavior; keep passwords in
a private passfile and out of command arguments. See the
[service administration guide](../administration/services.md) and
[PostgreSQL storage](../administration/storage.md).

## Toolchain and build variables

Toolchain scripts source `scripts/toolchain-common.sh` and validate
these variables before use. `scripts/build.pl` reads the application
build variables; it clears host compiler, package, loader, Cabal and XDG
overrides before building. It does not clear HTTP proxy variables.

| Variable | Default | Honored by | Behavior |
| --- | --- | --- | --- |
| `TOOLCHAIN_PREFIX` | `$HOME/simplex-toolchain` | Toolchain scripts, `scripts/build.pl` | Absolute private installation prefix for GHC and cabal-install; must not be `/` or contain `TOOLCHAIN_WORKDIR` or `TOOLCHAIN_CACHE`. |
| `TOOLCHAIN_WORKDIR` | `/var/tmp/simplex-toolchain-<user>` | Toolchain scripts; build smoke validation | Scratch directory for prepared sources, validation and temporary files; must not overlap prefix or cache. |
| `TOOLCHAIN_CACHE` | `$HOME/simplex-toolchain-cache` | Toolchain scripts | Digest-addressed cache of verified archives and Cabal revisions; must not overlap prefix or workdir. |
| `TOOLCHAIN_OUTPUT` | `$TOOLCHAIN_WORKDIR/output` | `scripts/package-toolchain.sh` | Output directory for the packaged toolchain archive and checksum; cannot be inside `TOOLCHAIN_PREFIX`. |
| `TOOLCHAIN_CHANNEL` | detected from kernel | Toolchain scripts | Must be `stable` or `current` and match the running kernel. |
| `TOOLCHAIN_ARCH` | detected with `machine` | Toolchain scripts | Must be `amd64` or `arm64` and match the host. `TOOLCHAIN_RELEASE` is derived from `uname -r` and recorded, not normally set as input. |
| `TOOLCHAIN_OFFLINE` | `0` | Toolchain bootstrap and preparation | `0` or `1`. `1` requires every toolchain and bootstrap input in `TOOLCHAIN_CACHE`; exported as `SOURCE_OFFLINE` to toolchain preparation. |
| `GHC_BUILD_JOBS` | `2` | `scripts/build-ghc.sh` | Hadrian parallelism, integer 1 through 99. |
| `CABAL_BUILD_JOBS` | `2` | `scripts/build-cabal.sh` | cabal-install bootstrap parallelism, integer 1 through 99. |
| `KEEP_BUILD_DIR` | `0` | Toolchain build and packaging scripts | `0` or `1`. `1` keeps prepared source trees after a successful build for diagnosis. |
| `SOURCE_OFFLINE` | `0` | `scripts/prepare-sources.pl`, `scripts/prepare-toolchain.pl` | `0` or `1`. `1` requires every pinned archive to exist in the cache argument; `build.pl` sets it from `SIMPLEX_OFFLINE`. |
| `SIMPLEX_OFFLINE` | `0` | `scripts/build.pl`, `scripts/test-chat-web.sh` | `0` or `1`. In `build.pl`, `1` requires the Cabal and source caches and passes `--offline` to Cabal. In `test-chat-web.sh`, `1` sets `npm_config_offline=true`; invalid values fail. |
| `SIMPLEX_CABAL_CACHE` | unset | `scripts/build.pl` | Required when `SIMPLEX_OFFLINE=1`. Must be a non-symlink existing directory prepopulated with Hackage metadata and archives for both profiles and requested backends; copied per profile/backend. |
| `SIMPLEX_SOURCE_CACHE` | unset, or root `downloads/` if present | `scripts/build.pl` | Required when `SIMPLEX_OFFLINE=1`. Digest-addressed source archive directory; must be a non-symlink existing directory. |
| `BUILD_JOBS` | `2` | `scripts/build.pl`; `scripts/build-vm.ksh` sets `1` | Integer 1 through 99 passed as Cabal `-j`. The workflow guest uses `1` to fit large modules in guest RAM. |
| `SOURCE_DATE_EPOCH` | `source-date-epoch` in `sources/versions.tsv` | `scripts/build.pl`, `scripts/build-sbom.pl`, `scripts/package-openbsd.sh` | Non-negative decimal integer up to 2147483647. Normalizes archive and package timestamps; source time, not publication date. `package-openbsd.sh` reads the value recorded in build metadata. |
| `DIST_COMMIT` | `unrecorded` | `scripts/build.pl` | Distribution commit recorded in build metadata. Workflow sets the dispatched full commit; release validation requires it to match the dispatched SHA. |
| `DIST_RUN` | `manual` | `scripts/build.pl` | Workflow run URL recorded in build metadata. When set, `build.pl` also runs native binary smoke validation with `SIMPLEX_BIN_DIR` set to the staged runtime `bin`. |
| `SIMPLEX_BIN_DIR` | unset | `scripts/run-native-tests.sh` | When set, validates the three binaries' versions, help output, dynamic linkage and invalid XFTP worker descriptor rejection after toolchain validation. |
| `PKG_CONFIG_PATH` | unset | `scripts/build.pl`, `scripts/build-tests.sh` | `build.pl` clears caller values and sets `/usr/local/lib/pkgconfig` for the PostgreSQL backend. `build-tests.sh` sets `/usr/local/lib/pkgconfig` for PostgreSQL suite builds and leaves an inherited value otherwise. |

Paths passed to toolchain scripts are canonicalized; `..`, repeated or
trailing separators and symlink components on existing paths are
rejected. Toolchain and application workers use `umask 077` or private
modes for build files; application archives normalize modes and
timestamps. `SIMPLEX_BIN_DIR` is a validation input, not a runtime path
for installed services.

## Local and workflow verification variables

These variables support static checks, local native diagnostic scripts
and workflow reporting. They are not service configuration.

| Variable | Default | Honored by | Behavior |
| --- | --- | --- | --- |
| `STRICT_TOOLS` | `0` | `scripts/check-static.sh` | `1` requires missing optional linters and checks (`ksh`, `shellcheck`, `actionlint`, `mandoc`, Ruby YAML and `git` where applicable) to be installed instead of skipping them. |
| `CI` | unset | `scripts/test-upstream.ksh`, Hspec suites | Runner sets `CI=true` for upstream suites so selected cases, including the MQ 500-by-20 proxy case, are included. |
| `PGHOST` | unset locally | Upstream PostgreSQL Hspec runs | `scripts/test-upstream.ksh` sets `PGHOST=127.0.0.1` for isolated hostless fixture URIs. Never point tests at an existing cluster. |
| `NAMES_PAGE_RUN_DIR` | unset | Chat Names web fixture | Together with `NAMES_PAGE_CONTROL_PORT`, runs the server fixture and control listener; without both the example reports pending. The standard runner explicitly skips this fixture. |
| `NAMES_PAGE_CONTROL_PORT` | unset | Chat Names web fixture | Control port paired with `NAMES_PAGE_RUN_DIR` for the names browser fixture. |
| `npm_config_cache` | unset | `scripts/test-chat-web.sh` | Prepopulate for offline Node dependency installation; `SIMPLEX_OFFLINE=1` also sets `npm_config_offline=true`. |
| `SIMPLEX_BIN_DIR` | unset | `scripts/run-native-tests.sh` | As above, validates a staged binary directory when set. |
| `ARCH`, `CHANNEL`, `BACKEND`, `SUITE` | unset | `.github/ci/report.py` | Required suite identity for recording a workflow report; validated against allowed values and used in output metadata. |
| `GITHUB_SHA`, `GITHUB_RUN_ID`, `RUNNER_TEMP`, `GITHUB_STEP_SUMMARY` | workflow-provided | `.github/ci/report.py`, guest adapters | Bind reports and artifacts to the exact workflow commit, run and temp directory. Local reuse requires explicit values and is for diagnostics only. |
| `GITHUB_REF_TYPE`, `GITHUB_REF_NAME`, `GITHUB_REPOSITORY`, `GITHUB_SHA`, `GITHUB_RUN_ID`, `GITHUB_ACTIONS` | workflow-provided | `scripts/publish.pl`, guest adapters | `publish.pl` requires branch `main` and validates repository, dispatch SHA, run and UTC date; `--check-tag` checks the date when `GITHUB_ACTIONS` is set. Do not use a fake environment for publication. |
| `DIST_ARCH`, `DIST_CHANNEL`, `DIST_BACKEND`, `DIST_REBUILD` | workflow-provided | `scripts/publish.pl`, `scripts/build-vm.ksh` | Select artifact directories and publication validation; `DIST_REBUILD=true` permits a new revision with unchanged build inputs. |
| `SIGNIFY_PACKAGE_KEY` | unset | `scripts/sign-package.sh` | Secret signing step only. Never set in local shells, build guests, patches or logs; the signing script requires it, stages it privately and removes it on normal exit or handled signals. |

Static checks and local smoke commands do not prove native behavior.
Follow the [testing guide](../development/testing.md) for authoritative
native evidence and the
[continuous integration reference](../development/continuous-integration.md)
for workflow-provided values.
