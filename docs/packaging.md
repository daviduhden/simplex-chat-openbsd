# Install SimpleX on OpenBSD

Start with the [latest release](https://github.com/daviduhden/simplex-chat-openbsd/releases/latest).
Read its platform table and signature status before downloading anything.
For a previous build, select the exact date and revision in the
[release archive](https://github.com/daviduhden/simplex-chat-openbsd/releases).
The [first release](#unsigned-release-of-2026-12-27) is unsigned.

## Select a package

Check the target host before choosing an asset.

```ksh
machine
uname -r
sysctl -n kern.version
```

Match the machine name and kernel to the package and its `.BUILDINFO`
file. Use `stable` for the corresponding release or stable branch and
`current` for a matching development snapshot. The same release number can
appear in both. Shared library versions can change between snapshots.
If the release omits your platform, there is no verified binary for it.

| Variant | Chat profile | SMP queues and messages | XFTP metadata |
| --- | --- | --- | --- |
| `sqlite` | Local SQLite files with optional SQLCipher encryption | Memory with optional persistence | Memory with an optional store log |
| `postgresql` | PostgreSQL only | Memory or PostgreSQL | Memory or PostgreSQL |

XFTP always stores uploaded file contents on disk. Choose `sqlite` for
a local Chat profile even if the remote relays use PostgreSQL. You can
run Chat without operating either server.

A distribution contains one native package for each tested combination of
OpenBSD release, channel, architecture, and storage backend. For example,
`simplex-openbsd-20261227-obsd80-stable-amd64-sqlite.tgz` is the SQLite
package for 8.0-stable on amd64 from the first release. A second release
on that date would use `20261227p1`.
Use the date and filenames in the actual release notes. The numeric version
belongs to this distribution. Chat and the standalone servers keep their
own upstream versions.

Use the original `.tgz` filename. Each package supplies all three programs
under `/usr/local/bin`, manual pages under `/usr/local/man/man1`, both
service scripts under `/etc/rc.d`, and documentation and build records
under `/usr/local/share/simplex`. The two variants own the same paths and
conflict. Install one. The companion runtime and source `.tar.gz` files
are separate archives for inspection and [rebuilding](reproducibility.md).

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
    signify -Vz -p "$key" -x "$pkg" > /dev/null
)
```

Stop on any error. Never bypass a failed verification with `-D unsigned`
or `TRUSTED_PKG_PATH`. Installing the key under `/etc/signify` allows
[pkg_add(1)](https://man.openbsd.org/pkg_add.1) to trust **any package**
signed by this project, including packages with other names. Proceed only
if you accept this system-wide trust. Check an existing key for equality
before reuse. Investigate any change through an independent channel.
Use the same shell for both blocks. Inspect the
[packing list](https://man.openbsd.org/pkg_info.1) for `@arch`,
`@depend` and `@wantlib`. The dry run checks the installation plan.

```ksh
(
    set -e
    if test -e "/etc/signify/$key"; then
        cmp "$key" "/etc/signify/$key"
    else
        doas install -o root -g wheel -m 644 "$key" /etc/signify/
    fi
    pkg_info -f "./$pkg"
    doas pkg_add -n "./$pkg"
    doas pkg_add "./$pkg"
    pkg_info -L simplex-openbsd
)
```

### Unsigned release of 2026-12-27

The original [2026-12-27 packages](https://github.com/daviduhden/simplex-chat-openbsd/releases/tag/2026-12-27)
have no package signatures. Use this procedure only for those historical
files. For example, download the **8.0-stable amd64 SQLite** release
with OpenBSD [ftp(1)](https://man.openbsd.org/ftp.1). Start in a private,
empty directory.

```ksh
(
    set -e
    umask 077
    base=https://github.com/daviduhden/simplex-chat-openbsd/releases/download/2026-12-27
    pkg=simplex-openbsd-20261227-obsd80-stable-amd64-sqlite.tgz
    info=simplex-20261227-openbsd-8.0-stable-amd64-sqlite.BUILDINFO
    for file in SHA256 SHA512 "$info" "$pkg"; do
        ftp -o "$file" "$base/$file"
    done
    sha256 -C SHA256 "$info" "$pkg"
    sha512 -C SHA512 "$info" "$pkg"
    cat "$info"
)
```

Authenticate the expected checksums independently. Comparing files
downloaded together cannot establish authenticity. The first release's
[stable build record](https://github.com/daviduhden/simplex-chat-openbsd/releases/download/2026-12-27/simplex-20261227-openbsd-8.0-stable-amd64-postgresql.BUILDINFO)
and [current build record](https://github.com/daviduhden/simplex-chat-openbsd/releases/download/2026-12-27/simplex-20261227-openbsd-8.0-current-amd64-postgresql.BUILDINFO)
show why selecting by `uname -r` alone is risky.

| Build | Kernel | libffi | SQLCipher | zstd |
| --- | --- | --- | --- | --- |
| 8.0-stable | GENERIC.MP #27 | 3.8.0 | 4.19.0 | 1.5.7p1 |
| 8.0-current | GENERIC.MP #214 | 3.8.3 | 4.21.0 | 1.6.0 |

Both used gmp 6.3.0p0 and libiconv 1.19. PostgreSQL builds also used
postgresql-client 18.7. Inspect actual library requirements in the
packing list. Package versions alone cannot prove ABI compatibility.

Install dependencies first from the official signed repositories.
For 8.0-stable use the first command for both variants and add the
second only for PostgreSQL.

```ksh
doas pkg_add gmp libffi libiconv sqlcipher zstd
doas pkg_add postgresql-client
```

For a matching current system, use the corresponding snapshot repository.
Review updates first. A moving mirror can outgrow a historical package.

```ksh
doas pkg_add -Dsnap -U gmp libffi libiconv sqlcipher zstd
doas pkg_add -Dsnap -U postgresql-client
```

Use a directory containing only one historical package and its verified
metadata. The local `PKG_PATH` confines the unsigned exception to that
directory. Stop if the dry run cannot resolve the package requirements.

```ksh
(
    set -e
    set -- ./simplex-openbsd-20261227-*.tgz
    pkg=${1#./}
    test "$#" -eq 1 && test -f "$pkg" || exit 1
    sha256 -C SHA256 "$pkg"
    sha512 -C SHA512 "$pkg"
    pkg_info -D unsigned -f "./$pkg"
    doas env PKG_PATH="$PWD" pkg_add -n -D unsigned "./$pkg"
    doas env PKG_PATH="$PWD" pkg_add -D unsigned "./$pkg"
    pkg_info -L simplex-openbsd
)
```

## Check the installation

Ignore the upstream installer suggestion printed by
`simplex-chat --version`. Use the OpenBSD package tools below for updates.
Running a separate installer can put another binary on your search path.

```ksh
pkg_info -L simplex-openbsd
simplex-chat --version
smp-server --version
xftp-server --version
man simplex-chat
```

Compare the program versions with the release notes. The numeric package
date appears in `pkg_info`. For a desktop or terminal installation,
continue with [Chat](simplex-chat.md). For a relay, create the
[service accounts](services.md#service-accounts), then follow the
[SMP](smp-server.md) or [XFTP](xftp-server.md) guide. The package leaves
account creation, keys, configuration and service activation to you.

## Replace or remove

Close Chat and stop each installed service you use. Follow the
[backup and recovery checklist](services.md#backups-and-recovery) before
upgrading. Keep the previous package and its matching backups. The service
scripts approve forward migrations at startup.

Download the new package into its own directory. Repeat the signature
and checksum checks above even when replacing the unsigned first release.
For a signed update of the same variant, substitute the following for both
`pkg_add` commands in the signed procedure.

```ksh
doas pkg_add -n -r "./$pkg" && doas pkg_add -r "./$pkg"
```

[`pkg_add -r`](https://man.openbsd.org/pkg_add.1) replaces the installed
version with the specified package. A replacement does not convert an
existing Chat profile or transfer server data between backends.
Verify versions again. Review new configuration defaults, start only
the services you had enabled and confirm their fingerprints and data.
If the package manager reports an absent library, check the channel,
snapshot and configured package mirror. Never force an incompatible ABI.

To uninstall, close Chat and stop and disable each configured daemon.
For example, on a host running both services, use the following commands.

```ksh
doas rcctl stop smp_server xftp_server
doas rcctl disable smp_server xftp_server
doas pkg_delete simplex-openbsd
```

[`pkg_delete`](https://man.openbsd.org/pkg_delete.1) leaves Chat profiles,
accounts, `/etc/simplex`, `/var/simplex`, separate file stores, PostgreSQL
databases and the manually installed package trust key in place. Review
each retained item before decommissioning the host. A server's `delete`
command destroys configuration and state. It is unnecessary for package
removal.

## Package validation

The [native checks](native-validation.md) run in disposable guests.
They include installation and removal. A version comparison alone cannot
verify a live upgrade. Consult the release's workflow and reports for
the checks that ran on that exact build.
