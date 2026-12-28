# Security policy

## Report a vulnerability privately

Use the [private vulnerability report form](https://github.com/daviduhden/simplex-chat-openbsd/security/advisories/new).
Keep suspected vulnerabilities out of public issues, discussions, pull
requests and workflow logs. If the form is unavailable, ask for a private
contact channel in a public issue without describing the vulnerability.

Include enough information to identify the affected build and reproduce
the behavior safely.

- Give the dated release tag or full repository commit. For a package,
  include its filename, SHA-256 digest and how you obtained it.
- Identify the OpenBSD release or snapshot, architecture and storage
  variant. State whether the experimental XFTP worker was enabled.
- Describe the expected behavior, observed impact and minimum steps to
  reproduce it with disposable data. Include a proposed fix if available.
- Remove credentials, tokens, private keys, contact links, user messages,
  database contents and identifying addresses from all examples and logs.

For a suspected package substitution or signing key incident, stop using
the affected download. Preserve its digest and verification output.
Never send a private key with the report.

## Scope and versions

This independent distribution maintains its OpenBSD patches, source
selection, build and test scripts, workflows, package contents, service
definitions and release process. Report defects in those components
here. Report issues in upstream SimpleX, OpenBSD, compiler or library
code to the responsible maintainers as well when the issue affects this
distribution.

Fixes target `main` and roll forward in new dated releases. The current
source manifests identify SimpleX Chat `7.2.0.1` and SimpleXMQ `7.2.2.0`.
Several snapshots can share these internal versions. An affected
distribution is identified by its own tag, commit and package revision.
Older snapshots remain available for investigation without a separate
maintenance branch. Third-party builds fall outside this release process.

See the [release history](https://github.com/daviduhden/simplex-chat-openbsd/releases)
and [package verification instructions](../docs/getting-started/installation.md).
The initial `2026-12-27` packages were unsigned. A checksum alone cannot
authenticate a new signing key.

## Disclosure

The maintainer reviews reports privately, coordinates remediation and
disclosure timing with the reporter, and credits accepted reports in
[security advisories](https://github.com/daviduhden/simplex-chat-openbsd/security/advisories).
Please allow time to verify a fix or mitigation before publishing details.
There is no guaranteed response deadline or bug bounty.

Maintainers should follow the [security overview](../docs/security/overview.md),
[threat model](../docs/security/threat-model.md) and
[supply-chain guide](../docs/security/supply-chain.md) when assessing
impact, reviewing build evidence and preparing a correction.
