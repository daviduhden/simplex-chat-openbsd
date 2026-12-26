# OpenBSD package installation

A distribution contains one native package for each tested combination of
OpenBSD release, channel, architecture, and storage backend. For example,
`simplex-openbsd-20261226-obsd80-stable-amd64-sqlite.tgz` names a possible
first build for that date. The first additional revision uses `20261226p1`.
Use the date and filenames in the actual release notes. The numeric version
belongs to this distribution. Chat and the standalone servers keep their
own upstream versions.

The package installs Chat, SMP, XFTP, their manuals, both rc.d scripts, and
the project documentation and provenance under `/usr/local/share/simplex`.
The storage variants conflict because they own the same paths. Install only
one variant and keep its original filename. Compare the release, architecture,
kernel, and library versions in the build metadata to the target, especially
on OpenBSD-current.

## Verify and install

Download the package and matching checksums from the same
[release](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest).
Use a new directory. The following example assumes exactly one package.
Checksums detect file changes. These packages have no signify signature.
Only install files from a source you trust. Inspect the package metadata
and resolve dependencies with the official packages for your system before
allowing the unsigned local package.

```ksh
set -- ./simplex-openbsd-*.tgz
pkg=${1#./}
sha256 -C "$pkg.sha256" "$pkg"
pkg_info -D unsigned -f "./$pkg"
doas env PKG_PATH="$PWD" pkg_add -D unsigned "./$pkg"
pkg_info -L simplex-openbsd
```

The local package path keeps the unsigned exception confined to local
files. If a library is missing, install its provider with the usual signed
`pkg_add` command, then retry the local install. See
[service configuration](services.md) for user and group creation, private
state directories, generated configuration examples, PostgreSQL setup,
certificate initialization, and `rcctl`. Skip manual binary and rc.d file
installation when using the package. Service accounts and persistent data
are managed separately to avoid hard-coded IDs or replacement of local
configuration.

## Replace or remove

Stop enabled services and back up your profiles, configuration, keys,
databases, message logs, and file store before any upgrade. Consult upstream
migration notes and check the new package as above. With the new filename
in `pkg`, replace the same variant using
`doas env PKG_PATH="$PWD" pkg_add -r -D unsigned "./$pkg"`.
Restart only the configured services. Changing the storage backend requires
a separate migration plan.

To uninstall, stop and disable each enabled service using `rcctl`, then run
`doas pkg_delete simplex-openbsd`. The package does not own profiles, service
accounts, `/etc/simplex`, or `/var/simplex`. Review retained data separately.

## Building and testing in a disposable guest

The manual workflow runs `scripts/package-openbsd.sh VARIANT_DIR OUTPUT_DIR`
as the builder. It checks both archive digests, rejects unsafe members, and
stages a packing list for base-system
[pkg_create(1)](https://man.openbsd.org/pkg_create.1). Shared library ABI
requirements come from `ldd`. The installed package database supplies the
provider paths and names. The build needs no Ports tree. Staged timestamps
use the recorded source epoch. Native package metadata and kernel identifiers
can vary between builds. Compare inventories and digests before claiming
byte-for-byte reproducibility.

The workflow then runs `scripts/test-packages.sh /absolute/path/to/package.tgz`
as root **only in a fresh disposable VM**. The checks use the native package
parser for version ordering, install and query the package, initialize two
unprivileged services, verify locked unveil and pledge state, and exercise
local clients across restarts. A separate routing domain has only a loopback
address. PostgreSQL tests use a fresh, Unix-socket-only cluster with peer
authentication. The experimental XFTP worker runs separately from the
normal rc.d profile. The final checks remove the package and compare retained
data. Discard the VM even on failure. Version comparison alone does not test
an upgrade from a previous installed release.

The runtime and source tarballs accompany the native package. The runtime
bundle includes versions, linkage reports, licenses, and the static SBOM.
The source bundle includes prepared trees, patches, download caches, and
Cabal plans. See [reproducibility](reproducibility.md) for replay details.
