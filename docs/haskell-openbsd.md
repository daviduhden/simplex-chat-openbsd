# haskell-openbsd component

This repository reuses [daviduhden/haskell-openbsd](https://github.com/daviduhden/haskell-openbsd)
as the typed source of OpenBSD security facilities. It is pinned as a
source archive, not followed through a branch:

- Package: `openbsd` version `3.0.0`.
- Commit: `d081b2444b95a6536bc894b39dd61083e94bf340`.
- Archive SHA-256: `853ca94211f9b16c01ebebbcffc5d0415ef6440782a215fbc3ffd99190a34cfb`.
- License: BSD-3-Clause (David Uhden Collado and James Hobson); the
  runtime archive carries `share/simplex/LICENSE.haskell-openbsd`.

Both `sources/chat.tsv` and `sources/mq.tsv` carry the same destination,
digest and URL. `scripts/check-manifests.pl`, `scripts/build.pl` and
`scripts/publish.pl` reject drift between those records, between the
source digest and build metadata, and between the package version and
the `openbsd ==3.0.*` Cabal constraint in both profiles.

## Reused interfaces

| Module | Use in the packaged services |
| --- | --- |
| `System.OpenBSD.Pledge` | Typed promises; the `+openbsd80` flag removes legacy `exec` and `error` promises from the inventory. |
| `System.OpenBSD.Unveil` | Typed `r`/`w`/`c` permissions and irreversible `lockUnveil`. |
| `System.OpenBSD.Credentials` | `isSetugid` rejection for service startup; `getPeerCredentials` is available for local checks. |
| `System.OpenBSD.Process` | Process titles, `getExecPath` (8.0 flag), validated exec helpers and descriptor-count utilities. |
| `System.OpenBSD.Random` | Runtime random helpers where needed; native code otherwise uses its own OpenBSD interfaces. |
| `System.OpenBSD.Ipc` | Local project extension for bounded framing, descriptor passing, relative removal and per-child spawn. |

The upstream package does not bind `imsg(3)`/`ibuf(3)`; the local IPC
module uses `socketpair(2)`, `sendmsg(2)`/`recvmsg(2)` and `SCM_RIGHTS`
with a small, versioned private frame format. This keeps the protocol
auditable and independent of opaque libutil structures while retaining
the system `util` link needed by `bcrypt_pbkdf(3)`.

## Local patches and compatibility

The profile-local patch groups under `patches/chat/haskell-openbsd` and
`patches/mq/haskell-openbsd` are byte-identical. They add the IPC module,
the `initgroups(3)` header correction, the umbrella IPC re-export, the
GHC 9.14 `tested-with` declaration, native IPC tests and the hardened
native spawn implementation. `System.OpenBSD.Internal` remains hidden and keeps raw
FFI declarations in one place; `cbits/openbsd.c` only wraps the variadic
`setproctitle(3)` call, and `cbits/ipc.c` contains the bounded IPC and
spawn helpers.

The private toolchain supplies GHC 9.14.2 with `base-4.22.1.0`,
`unix-2.8.8.0`, `bytestring-0.12.2.0`, `Cabal-3.16.1.0` and
`Cabal-syntax-3.16.1.0`. The package declares `base >= 4.20 && < 5`,
`unix >= 2.7 && < 2.9`, `bytestring >= 0.10 && < 0.13`,
`default-language: GHC2024`, ISO C23 (`-std=c23`) and explicit warning
flags. No global `allow-newer` or warning suppression is used. The
upstream `+openbsd80` flag is enabled for both profiles in
`sources/common.project`.

## Updating the component

1. Select an immutable commit and independently verify its archive
   digest. Update the identical `haskell-openbsd` record in
   `sources/chat.tsv` and `sources/mq.tsv`; update `versions.tsv` when the
   package version changes. Do not use moving branches or tags.
2. Apply the local patch series to a fresh extracted tree with
   `scripts/prepare-sources.pl`, inspect the effective `openbsd.cabal` and
   module diffs, and regenerate every changed patch with zero offset and
   fuzz. Keep both profile copies identical.
3. Run the static checks and all four source replays. Native OpenBSD
   validation on amd64, including the `openbsd-tests` suite and the
   package lifecycle probe, remains mandatory before publication. Arm64
   publication additionally requires non-emulated native validation on an
   authorized host and a reviewed native runner and provenance path that
   the current workflow does not yet implement; QEMU results are
   diagnostic only.
4. Synchronize the provenance references in this guide,
   `docs/privilege-separation.md`, `docs/test-inventory.md`, and
   `docs/openbsd-patches.md`. `scripts/snapshot.pl --refresh` refreshes
   Chat/MQ only and does not update this pin.
