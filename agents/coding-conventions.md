# Coding conventions

## Language and formatting

- Use US English for prose, comments, diagnostics and commit messages.
- Write portable Perl and sh. Use OpenBSD ksh only where the script needs
  ksh features and the repository already targets it. Do not add bashisms.
- Keep scripts self-contained and dependency-light, matching surrounding
  helpers. Prefer standard library modules and existing patterns.
- Write manuals in mdoc for section 1 and match the existing macro style.
- Wrap prose near 72-80 characters. Keep Markdown headings unique and use
  one H1 per file. Give every code fence a language.
- Use relative links. Verify paths, anchors and options against the
  implementation. Never put agent-only file references in human guides.

## Patches and Cabal inputs

- Keep patches minimal against pristine verified inputs. Explain each
  change with a concise technical preamble and an `Index:` header. Use
  unified `diff -up` output with relative paths.
- Replay in a fresh directory from the exact frozen commit. Apply numbered
  Cabal revisions first, then earlier patches, then overlays. Reject
  reversals, offsets, fuzz, backup files and rejects.
- Keep `patches/chat/simplexmq/` identical to shared `patches/mq/main/`
  hunks and keep both `haskell-openbsd` copies aligned. Update both
  manifests together when the pin changes.
- Keep Chat and MQ Cabal projects isolated. Preserve dated `index-state`,
  independent upstream pins, numbered revisions and strict archive hashes.
  Do not weaken constraints or fall back to tags to make a build pass.
- Update `sources/*.tsv` and `sources/versions.tsv` together with project,
  package list and license changes. Never hand-edit a digest to match a
  different archive.

## Service and security code

- Preserve pledge, unveil, privilege separation and integrity checks.
  Never add `exec` or `error` promises. Avoid extra promises or paths
  without a documented phase-specific need.
- Keep XFTP privilege separation experimental, opt-in through
  `SIMPLEX_PRIVSEP=1` and fail-closed with no direct fallback.
- Never disable a protection, weaken a check or drop coverage to fix a
  failure. Fix the root cause.
- Keep secrets and key material out of code, tests, logs, documentation
  and commits. Use placeholder values in examples.

## Workflows and scripts

- Keep GitHub workflows manual with `workflow_dispatch` only. Pin external
  actions to immutable full commit IDs. Use read-only permissions except
  in the explicitly authorized publication job.
- Keep scripts testable without OpenBSD or compilation. Add preprocessing
  helpers and script regression tests in `tests/run-tests.pl` when logic
  changes.
- Keep shell portable and quote expansions. Check ksh and sh syntax and
  run ShellCheck when available. Do not add nonportable GNU flags.

## Git conventions

- Work on `main` only. Never create release branches, force push, rewrite
  history or retarget tags.
- Use the configured Git identity unchanged. Never add agent authorship,
  coauthorship, trailers or attribution to commits, patches, docs or
  release notes.
- Make small, coherent US English commits only with current explicit
  authorization. Never infer permission to commit, push, dispatch, sign,
  tag or publish from earlier tasks.
- Keep unrelated edits separate. Review `git diff` and `git diff --cached`
  before committing. Do not commit generated outputs, logs, caches or
  secrets.
- Use immutable annotated UTC date tags on validated `main` commits only
  when authorized. See [release-policy.md](release-policy.md).
