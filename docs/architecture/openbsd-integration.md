# OpenBSD integration

This repository reuses [daviduhden/haskell-openbsd](https://github.com/daviduhden/haskell-openbsd)
as the typed source of OpenBSD security facilities. It is pinned as a
source archive rather than followed through a branch:

- Package: `openbsd` version `3.0.0`.
- Commit: `d081b2444b95a6536bc894b39dd61083e94bf340`.
- Archive SHA-256: `853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`.
- License: BSD-3-Clause (David Uhden Collado and James Hobson); the
  runtime archive carries `share/simplex/LICENSE.haskell-openbsd`.

Both `sources/chat.tsv` and `sources/mq.tsv` carry the same destination,
digest and URL. `scripts/check-manifests.pl`, `scripts/build.pl` and
`scripts/publish.pl` reject drift between source records, build metadata
and packaged provenance, and `scripts/check-manifests.pl` enforces the
`openbsd ==3.0.*` Cabal constraint in the mirrored MQ Cabal patch. See the
[source manifests](../building/source-manifests.md) and
[patch maintenance guide](../building/patches.md).

## Reused interfaces

| Module | Use in the packaged services |
| --- | --- |
| `System.OpenBSD.Pledge` | Typed promises; the `+openbsd80` flag removes legacy `exec` and `error` promises from the inventory. |
| `System.OpenBSD.Unveil` | Typed `r`/`w`/`c` permissions and irreversible `lockUnveil` or `unveilAndLock`. |
| `System.OpenBSD.Credentials` | `isSetugid` rejection for service startup; `getPeerCredentials` is available for local checks. |
| `System.OpenBSD.Process` | Process titles, `getExecPath` (8.0 flag), validated exec helpers and descriptor-count utilities. |
| `System.OpenBSD.Random` | Runtime random helpers where needed; native code otherwise uses its own OpenBSD interfaces. |
| `System.OpenBSD.Ipc` | Local project extension for bounded framing, descriptor passing, relative removal and per-child spawn. |

The upstream package does not bind `imsg(3)` or `ibuf(3)`. The local IPC
module uses `socketpair(2)`, `sendmsg(2)`/`recvmsg(2)` and `SCM_RIGHTS`
with a small, versioned private frame format. This keeps the protocol
auditable and independent of opaque libutil structures while retaining
the system `util` link needed by `bcrypt_pbkdf(3)`.

## Local patches and compatibility

The profile-local patch groups under `patches/chat/haskell-openbsd` and
`patches/mq/haskell-openbsd` are byte-identical. They add the IPC module,
the `initgroups(3)` header correction, the umbrella IPC re-export, the
GHC 9.14 `tested-with` declaration, native IPC tests and the hardened
native spawn implementation. `System.OpenBSD.Internal` remains hidden
and keeps raw FFI declarations in one place. `cbits/openbsd.c` only
wraps the variadic `setproctitle(3)` call, and `cbits/ipc.c` contains the
bounded IPC and spawn helpers.

The private toolchain supplies GHC 9.14.2 with `base-4.22.1.0`,
`unix-2.8.8.0`, `bytestring-0.12.2.0`, `Cabal-3.16.1.0` and
`Cabal-syntax-3.16.1.0`. The package declares `base >= 4.20 && < 5`,
`unix >= 2.7 && < 2.9`, `bytestring >= 0.10 && < 0.13`,
`default-language: GHC2024`, ISO C23 (`-std=c23`), `-Wall`/`-Wextra` for
C and explicit GHC warnings for the library.

No global `allow-newer` is used: `scripts/check-manifests.pl` rejects it
in `sources/common.project` and in both profile projects. The shared
Cabal project does apply one global CPP warning suppression,
`-optP-Wno-expansion-to-defined`, to silence upstream preprocessor
expansion diagnostics under GHC's C preprocessor; upstream packages
otherwise retain their own warning flags and per-package suppressions.
The package is OpenBSD-only, and the local IPC C source fails to compile
on other platforms. The upstream `+openbsd80` flag is enabled for both
profiles in `sources/common.project`, along with the dated Hackage
`index-state`.

## Compatibility and validation status

- `implemented`: the pinned package, local module and service wiring are
  present in the reviewed checkout and guarded for OpenBSD 8.0 or later.
- `static-only`: manifest checks, exact patch replay and source diff
  review prove repository consistency, not native runtime behavior.
- `native-test-present`: the pinned `openbsd-tests` suite includes local
  IPC, descriptor, malformed-frame and spawn cases; the package lifecycle
  probe checks installed services. Both run only in disposable workflow
  guests.
- `current-commit-required`: the 2026-12-27 release evidence
  predates the current IPC, spawn, promise and directory changes. No
  accepted native result exists yet for the current commit; publication
  requires the complete amd64 matrix on the same commit.
- `experimental`: the XFTP split worker uses the new spawn and IPC code
  and remains opt-in. Hosted arm64 QEMU results are diagnostic only; the
  workflow rejects `publish=true` with `architectures=both`, and native
  arm64 publication awaits non-emulated validation and a reviewed runner
  and provenance path.

See the [testing guide](../development/testing.md),
[privilege matrix](../security/privilege-matrix.md) and
[threat model](../security/threat-model.md) for the required evidence and
its limits.

## Updating the component

1. Select an immutable commit and independently verify its archive
   digest. Update the identical `haskell-openbsd` record in
   `sources/chat.tsv` and `sources/mq.tsv`; update `sources/versions.tsv`
   when the package version changes. Do not use moving branches or tags.
2. Apply the local patch series to a fresh extracted tree with
   `scripts/prepare-sources.pl`, inspect the effective `openbsd.cabal`
   and module diffs, and regenerate every changed patch with zero offset
   and fuzz. Keep both profile copies identical.
3. Run the static checks and all four source replays (Chat and MQ with
   SQLite and PostgreSQL). Native OpenBSD validation on amd64, including
   the `openbsd-tests` suite and package lifecycle probe, remains
   mandatory before publication. Arm64 publication additionally requires
   non-emulated native validation on an authorized host plus a reviewed
   runner and provenance path that the current workflow does not
   implement; QEMU results are diagnostic only.
4. Synchronize provenance references in this guide,
   [privilege separation](privilege-separation.md),
   [privilege matrix](../security/privilege-matrix.md),
   [testing guide](../development/testing.md) and
   [patch maintenance](../building/patches.md).
   `scripts/snapshot.pl --refresh` refreshes Chat and MQ only and does
   not update this pin.
