# Aletheia v0.4.0 owner changes for review

This draft covers the Infrastructure and Auth changes for
[Aletheia #12](https://github.com/harvj/aletheia/pull/12). Both repositories
were accessible. The searches covered issues, pull requests, branch names,
and runbooks under Aletheia and Continuum.

## Existing work to reuse

- Infrastructure has the [Continuum detached Shell adoption record](https://github.com/harvj/infrastructure/pull/37)
  and the [release-integrity checker](https://github.com/harvj/infrastructure/blob/main/bin/release-integrity).
  [Infrastructure #134](https://github.com/harvj/infrastructure/issues/134) tracks
  the transition away from routine candidate signing. The installed Aletheia
  policy still needs confirmation. [Infrastructure #137](https://github.com/harvj/infrastructure/pull/137)
  is a repository-rename example for the separate Continuum Engine.
- Auth has [the protected Library catalogue draft](https://github.com/harvj/auth/pull/15)
  and the [three-client requester grouping](https://github.com/harvj/auth/pull/12).
  Main contains the legacy reconciliation and content paths. The older
  draft's candidate approval and verification apply to its own artifact.
- I found no owner issue, branch, or runbook implementing the Aletheia
  rename in either repository.

## Infrastructure draft

1. In the existing Contabo admission and publication configuration, bind
   the renamed repository `harvj/aletheia` to GitHub repository ID
   `1438826481` and retain the existing job and credential scope.
   Update only active repository-name selectors that still use
   `harvj/continuum`. Keep historical receipts and their original policy.
   The current REL-01 implementation already accepted the new name in a
   read-only diagnostic. It accepted the protected v0.3.2 SHA and rejected
   the draft SHA outside main. Check the installed verifier at staging
   and record the canonical repository in the new receipt.
2. Keep the immutable signed registry application ID `continuum` and use
   `application-shell-preflight --app continuum`. Confirm the installed
   Shell selection and the signed `continuum-presentation-r1` disposition
   for the exact v0.4.0 footer. The exception's application ID, manifest,
   link text, artwork, styling and reviewed surfaces all matter. Record
   exact candidate measurements and verify the link target, accessible name,
   keyboard reachability, wrapping and visible focus. Resolve any
   uncovered case before approval. Bind preflight to the final SHA and
   archive and repeat it if either changes.
3. Keep the `continuum` Unix account, service, directories, PostgreSQL
   database and role. Jim approved deferring that cutover. The activation
   command and v0.3.2 fallback use the existing host configuration.

## Auth scope for v0.4.0

Keep Auth code and configuration as deployed. Retain `continuum` in the
signed registry and in `application_shell_clients`,
`application_shell_catalogue_bindings` and `application_shell_requesters`.
Auth's membership lookup in `lib/continuum_access.rb` uses the hardcoded
`continuum` key. Changing that key would deny sign-in on all three hosts.
Keep existing registration names, which catalogue checks and the admin
filter use, and retain client IDs, callbacks and secrets.

Keep the Rails reader on `/internal/v1/content/pages/continuum/intelligence`.
Defer the alias. Preserve existing cookie names and grant encryption
context for active sessions and automatic fallback.

## Operator sequence for review

- Coordinate the signed registry/Auth changes and qualify the exact
  Aletheia archive. Get the deployable SHA onto protected main and repeat
  qualification if the SHA or archive changes. Get Jim's approval of the
  qualified SHA and archive before production preparation or activation.
- Record read-only neighboring service baselines. Install Ruby 3.4.13 at
  `/opt/continuum/ruby-3.4.13` and make the existing Ruby 3.4.12 reachable
  with `ln -s /opt/continuum/ruby /opt/continuum/ruby-3.4.12` before
  installing the new `ops/continuum.service`. Run `systemctl daemon-reload`,
  restart v0.3.2 and verify it serves. Install the migration-capable
  `continuum-activate` at `/usr/local/sbin/continuum-activate` and confirm
  that the `continuum` database role owns the authentication tables.
- Stage the approved archive and run `continuum-activate --check-only`.
  Immediately before activation, take a fresh PostgreSQL dump using
  the existing protected database access. Check that the dump completed
  and record its protected path, timestamp and checksum. Then run guarded
  activation. Jim waived the isolated-host rehearsal and restore test.
  The activation command still handles automatic fallback on activation
  failure. Roll forward if a post-activation defect calls for a fix.
- Sign in on Network, Library and Intelligence and check site-to-site
  navigation, logout, anonymous views, artwork and footer. Compare
  neighboring services with the baseline. Only then tag the deployed SHA,
  publish the GitHub release and update `docs/STATUS.md`.
