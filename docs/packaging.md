# OpenBSD package installation

A distribution contains one native package for each tested combination of
OpenBSD release, channel, architecture, and storage backend. For example,
`simplex-openbsd-20261227-obsd80-stable-amd64-sqlite.tgz` is the SQLite
package for 8.0-stable on amd64 from the first release. A second release
on that date would use `20261227p1`.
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

### Signed packages

Use a private directory with one package, the `SHA256` and `SHA512`
manifests, and the `simplex-openbsd-pkg.pub` public key from the same
[signed release](https://github.com/daviduhden/simplex-chat-openbsd/releases).
Confirm the key file's SHA-256 digest independently before trusting it.
A checksum downloaded alongside a replacement key cannot establish who
published that key. The expected SHA-256 is
`a1d13b203c61bbbaefcd1d3831a10c93a4f72b5cc9b80183807aa982e0355a37`.

On OpenBSD, [signify(1)](https://man.openbsd.org/signify.1) verifies the
embedded signature against the specified key. The verified archive stream
goes to `/dev/null`, leaving the downloaded package intact. The signature
covers the native package. Authenticate the manifests separately before
using them to verify other assets.

```ksh
set -- ./simplex-openbsd-*.tgz
pkg=${1#./}
key=simplex-openbsd-pkg.pub
(
    set -e
    test "$#" -eq 1 && test -f "$pkg" || exit 1
    test "$(sha256 -q "$key")" = a1d13b203c61bbbaefcd1d3831a10c93a4f72b5cc9b80183807aa982e0355a37
    sha256 -C SHA256 "$pkg"
    sha512 -C SHA512 "$pkg"
    signify -Vz -p "$key" < "$pkg" > /dev/null
)
```

Stop on any error. Never bypass a failed verification with `-D unsigned`
or `TRUSTED_PKG_PATH`. Installing the key under `/etc/signify` allows
[pkg_add(1)](https://man.openbsd.org/pkg_add.1) to trust **any package**
signed by this project, including packages with other names. Proceed only
if you accept this system-wide trust. Check an existing key for equality
before reuse. Investigate any change through an independent channel.

```ksh
(
    set -e
    if test -e "/etc/signify/$key"; then
        cmp "$key" "/etc/signify/$key"
    else
        doas install -o root -g wheel -m 644 "$key" /etc/signify/
    fi
    pkg_info -f "./$pkg"
    doas pkg_add "./$pkg"
    pkg_info -L simplex-openbsd
)
```

### Unsigned release of 2026-12-27

The original [2026-12-27 packages](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
have no package signatures. Use this procedure only for those historical
files. Obtain their checksums through a trusted channel and install
dependencies from the official signed repositories first. Use a private
directory with one historical package and its two checksum manifests.
The local `PKG_PATH` confines the unsigned exception to that directory.

```ksh
(
    set -e
    set -- ./simplex-openbsd-20261227-*.tgz
    pkg=${1#./}
    test "$#" -eq 1 && test -f "$pkg" || exit 1
    sha256 -C SHA256 "$pkg"
    sha512 -C SHA512 "$pkg"
    doas env PKG_PATH="$PWD" pkg_add -D unsigned "./$pkg"
    pkg_info -L simplex-openbsd
)
```

### Configure services

See [service configuration](services.md) for user and group creation, private
state directories, generated configuration examples, PostgreSQL setup,
certificate initialization, and `rcctl`. Skip manual binary and rc.d file
installation when using the package. Service accounts and persistent data
are managed separately to avoid hard-coded IDs or replacement of local
configuration.

## Replace or remove

Stop enabled services and back up your profiles, configuration, keys,
databases, message logs, and file store before any upgrade. Consult upstream
migration notes and verify the new signed package and key as above, even
when upgrading from the unsigned release. Replace the installation command
with `doas pkg_add -r "./$pkg"` for the same variant.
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
