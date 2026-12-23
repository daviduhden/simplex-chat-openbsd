# Packaging artifacts for OpenBSD

The canonical distribution format is the verified variant directory built by
`scripts/build.pl`: a runtime tarball, a source tarball, and a `sha256(1)`
manifest. This format works for amd64 and arm64, keeps source and binary
provenance together, and does not require a Ports tree.

## Runtime and source layout

The runtime tarball installs under a chosen prefix (for example `/usr/local`)
and contains:

- `bin/simplex-chat`, `bin/smp-server`, `bin/xftp-server`;
- `man/man1/*.1` and `rc.d/smp_server`, `rc.d/xftp_server`;
- `share/simplex/build-info.txt`, `licenses.txt`, `README.md`, `LICENSE`,
  `sbom.cdx.json`, per-profile plans, manifests, version reports, and `.ldd`
  reports;
- `share/simplex/docs/` containing the guides from this repository.

The source tarball contains both prepared source trees, the static repository
inputs, original digest-addressed downloads, Hackage tarballs with
`SHA256SUMS`, plans, metadata, and licenses. It is intended for verification
and offline source preparation, not as a replacement for reviewing upstream
license obligations.

## Native `pkg_create` evaluation

OpenBSD package creation uses `pkg_create(1)` with a packing list, a staging
tree supplied through `-B`, and metadata such as `COMMENT`, `FULLPKGNAME`, and
`FULLPKGPATH`. A production package must also declare the correct dependency
libraries, architecture, conflict rules, and ownership of files under
`/usr/local` and `/etc/rc.d`. The repository does not yet generate native
packages by default because:

- SQLite and PostgreSQL variants install the same binary and manual paths and
  therefore conflict unless each is a distinct package with an explicit
  `@conflict`/dependency layout and separate service selection model;
- `/etc/rc.d` service scripts and `/usr/local` binaries have different
  installation prefixes, so a single prefix-based packing list is not enough
  without a reviewed staging tree and `@cwd` layout;
- package upgrade behavior must preserve `/etc/simplex` and `/var/simplex`
  state and must never overwrite live configuration or databases;
- generating packages requires native OpenBSD validation of `pkg_add`,
  `pkg_delete`, PLIST ownership, dependency metadata, and conflict handling.

`scripts/package-openbsd.sh` is an optional experimental helper for a
disposable guest. It validates the runtime archive member paths and modes,
verifies the variant checksum, stages a runtime tree, creates a packing list
with `@conflict` metadata, and invokes `pkg_create -B` with a package name
shaped as `simplex-openbsd-VERSION-obsdRELEASE-CHANNEL-ARCH-BACKEND`.
It is not used by release publication or promoted as production-ready until
the native tests in [native-validation.md](native-validation.md) cover
install, upgrade, conflict rejection, uninstall, and state preservation.

## Installation without a package

Extract the runtime tarball into a staging directory, review `licenses.txt` and
the main license files, verify the `sha256` manifest, and install files as
described in [services.md](services.md). Do not install both storage variants
over the same `/usr/local/bin` and `/etc/rc.d` paths simultaneously; use one
variant per host or separate prefixes and service definitions.
