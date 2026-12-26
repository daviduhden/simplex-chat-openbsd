# Snapshot maintenance

Use [the release runbook](docs/release.md) with AGENTS.md. Keep all work
on main. Delegate independent reviews to multiple subagents, reconcile
shared patches, inspect their changes, and wait for all subagents before
moving to another prompt.

1. Resolve Chat and SimpleXMQ master using Git and gh. Pin full SHAs and
   archive hashes. Compare Chat's own MQ pin and every submodule. Preserve
   Cabal versions independently of package dates.
2. Run static checks and clean replay locally. Reserve compilation for
   manually dispatched GitHub Actions or authorized OpenBSD machines.
3. Require native evidence for every platform and backend. Match each
   workflow head SHA, source and binary metadata, and the validated main
   checkout. Investigate failed logs before dispatching a corrected commit.
4. Calculate UTC package dates and revisions. Create a fresh annotated
   tag on the tested main commit only. Never create version branches.
   Verify all draft assets before publishing. Report pending tests and
   unavailable platforms separately.
