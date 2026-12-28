# Security operations

Use the [private reporting policy](https://github.com/daviduhden/simplex-chat-openbsd/security/policy)
for suspected vulnerabilities. This guide is for maintainers reviewing a
change or responding to an incident. Operators should start with
[package verification](packaging.md) and [service setup](services.md).

## Trust boundaries and threats

The distribution trusts the reviewed repository commit, upstream inputs
selected by the maintainers, build infrastructure, OpenBSD base system,
package repositories and signing environment. A compromised trusted input
can produce a harmful package with internally consistent metadata.

| Threat | Control to inspect | Remaining exposure |
| --- | --- | --- |
| A moving branch or substituted archive changes a build | Compare both full upstream commits, the separate vendored MQ pin, archive hashes and Cabal revisions. Require fresh extraction and exact patch replay. | A digest authenticates bytes against the chosen manifest. Review changes to the manifest and source together. |
| A dependency runs code during compilation | Build as `simplexbuild` with a private toolchain in a disposable guest. Separate compiler, product, suite and installation jobs from the signer. | Setup scripts, Template Haskell, native code and guest images are trusted inputs. The guest has network access during provisioning. |
| A malicious candidate reaches the signer | Review the dispatched commit and the candidate verification logic. Check package metadata and compare payload hashes against the runtime tree before signing. | A compromised builder could change binaries and matching reports together. Independent rebuild comparison remains valuable. |
| Someone substitutes a key, package or release asset | Authenticate the key independently, verify the embedded package signature and compare digests with trusted manifests. Check the tagged commit and release URL. | Installing the key grants system-wide package trust. A valid signature alone cannot establish release status, freshness or compatibility. |
| A network peer compromises a service | Separate SMP and XFTP accounts, lock path rules, reject writable overlap and reduce promises before serving. Keep offline CA keys outside the host. Use the optional XFTP split worker to withhold the file store from the network process, with no direct-access fallback. | Each process can still use its allowed files, descriptors and network operations. The split parent and worker share a UID; Chat and administrative commands run with caller privileges. |
| A transfer exhausts disk, descriptors or memory | Configure quotas and login class limits. Monitor capacity, open files, queues, logs and incomplete transfers. Exercise recovery in an isolated guest. | Process confinement does not reserve resources. Leave capacity for database recovery, migrations and log rotation. |

See the [privilege matrix](privilege-separation.md) for precise serving
permissions, worker capabilities and database paths. Back up identities,
configuration and state separately. The PostgreSQL variant requires its
own access, transport and at-rest protection policies.

## Executables and the Haskell runtime

Review the [toolchain patches](toolchain.md) for each target. Inspect the
installed executables and shared objects for position-independent code,
PIE executables, writable executable segments and W^X exceptions. Check
address space layout randomization (ASLR) on the running system separately.
An executable header alone cannot demonstrate runtime randomization.
Keep the system protections enabled during diagnosis.

The GHC runtime manages threads, signals and open descriptors. Inspect the
event manager and foreign calls when a change moves initialization across
a pledge boundary. The worker's temporary `prot_exec` promise is limited to
startup. The native spawn helper blocks and resets signals around fork,
normalizes the IPC descriptor, reports setup errors and never runs Haskell
in the child; see the [GHC runtime notes](ghc-runtime.md). Confirm the final
promises and descriptor ownership on a running guest. Review
[certificate generation](services.md#certificates) with base LibreSSL
separately from the TLS libraries linked into each executable.

## Reviewing the pipeline

### Source changes

Review the [snapshot procedure](release.md) and [architecture](architecture.md)
before accepting a source refresh. Compare each upstream change against
the local patches, native interfaces, test fixtures and migration history.
Review Haskell dependency revisions and npm fixtures separately from action
updates. The repository's Dependabot configuration covers GitHub Actions
in workflows and composite actions. Check the publisher and exact commit
of each external action, including changes suggested by Dependabot.

Check the Cabal index state and resolved plans for both profiles. The
CycloneDX inventory and Hackage checksums document selected inputs.
They cannot independently attest to binary provenance, license compliance
or byte-for-byte reproducibility. Follow the [rebuild guide](reproducibility.md)
to determine what an offline reconstruction needs.

### Permissions and sensitive data

| Context | Required boundary |
| --- | --- |
| Manual dispatch | Work from reviewed `main`. Keep repository workflows on `workflow_dispatch` only. External actions use immutable commits. Checkout credentials must not persist. |
| Guest provisioning | Root upgrades the disposable OS and installs prerequisites. Builds and packaging run under the builder account. Only the dedicated kernel probes use the root test harness. Package lifecycle administration also needs root. |
| Test fixtures | Keep production data and secrets out of the guest. The Hspec database harness can create and drop roles and databases. It uses trust authentication on isolated loopback. Package tests use a separate socket-only cluster with peer authentication. |
| Signing | The `sign` job, and `sign-arm64` when arm64 is selected, use the `package-signing` environment and read-only repository access. Restrict that environment to reviewed `main` runs. Supply `SIGNIFY_PACKAGE_KEY` only to the signing step. Hosted arm64 uses QEMU and cannot publish. |
| Publication | Only `publish` requests `contents: write`. It also needs `actions: read` to inspect the run. The job consumes signed packages and validation summaries without the private signing key. |

**A dispatch with `publish=false` can still sign packages.** The signing
step runs on a separate Ubuntu runner after candidate checks, before
the fresh-guest lifecycle tests. Review changes to signing scripts,
checkout inputs, artifact parsers and workflow actions before dispatch.
Treat signed candidates from unfinished or failed runs as unreleased.

`scripts/sign-package.sh` disables shell tracing, sets `umask 077`, stages
the secret in a private temporary directory and removes it on normal
exit or handled signals. It embeds a signify signature in the native
package, verifies it against the pinned public key and updates the package
digest. A forced runner termination can bypass cleanup. Never reuse this
runner as a build host or store its temporary directory in an artifact.

Only the native package carries this signature. Obtain the checksum
manifests, reports and other release assets through a trusted channel.
A signature failure, unexplained key change, missing report or package
digest mismatch blocks promotion. The [audit record](audit.md) describes
how to trace a candidate through the checks.

### Repository controls

Keep administrative settings separate from versioned workflow policy.
Use these read-only queries with appropriate repository access when
reviewing private reporting, repository protection and token defaults.

```sh
repo=repos/daviduhden/simplex-chat-openbsd
gh api "$repo" --jq '.security_and_analysis'
gh api "$repo/private-vulnerability-reporting"
gh api "$repo/actions/permissions"
gh api "$repo/actions/permissions/workflow"
gh api "$repo/rulesets"
gh api "$repo/environments/package-signing"
```

Verify branch and tag protection, allowed deployments, minimal token
permissions, dependency alerts, secret scanning and push protection.
Check separately for provider-managed scanning such as CodeQL. A denied
or incomplete API response leaves the setting unverified. Keep private
keys, database dumps, diagnostic logs and environment files outside Git,
support tickets and public workflow output.

## Incident response

1. **Contain.** Pause signing and publication if an input, credential or
   release may be compromised. Restrict access to affected environments.
   Revoke exposed tokens and rotate credentials. If the package signing
   key may have leaked, stop trusting it and alert operators through an
   independently authenticated channel.
2. **Preserve evidence.** Record the release URL, tag object and target,
   full workflow SHA and run ID, filenames, hashes and affected targets.
   Preserve redacted verification output privately. Avoid executing
   suspect binaries or importing a replacement key from the same source.
3. **Determine impact.** Compare the release against the reviewed checkout,
   candidate and signed package reports. Identify the first affected
   build and which artifacts or accounts were exposed. Coordinate upstream
   issues privately with the appropriate maintainers.
4. **Recover.** For key rotation, distribute and confirm the new public
   key fingerprint independently and update the verifier, documentation
   and signing environment together. Rebuild fixed inputs in fresh guests,
   run the complete matrix and publish a new dated revision. Preserve
   existing tags and do not replace files under an old release identity.
5. **Disclose.** Coordinate timing, credit and any CVE request with the
   maintainer and reporter. Publish the affected and corrected tags,
   commits and packages, operator actions and any remaining limitations
   in a [security advisory](https://github.com/daviduhden/simplex-chat-openbsd/security/advisories).
