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
2. In the registry publisher and validators, accept `aletheia` with the
   same Library label, public URL, and sort position as `continuum`.
   Produce a forward signed registry replacing the Library row's ID with
   `aletheia`. Keep retained historical bundles verifiable. The Rails
   reader requires unique canonical URLs within a registry, so a single
   publication must have one row for `https://library.harvj.com/`.
   Coordinate activation with Auth's requester bindings. Test both the
   retained registry and the forward publication.
3. Resolve Shell selection against the installed signed policy before
   generating review evidence. The earlier Continuum adoption records
   v2.0.0, and the Rails candidate has a v4 selection branch. Record the
   selected version and manifest digest, mandatory minimum, registry
   digest, and exact-candidate exception disposition. Keep the historical
   approval scoped to its recorded surfaces. Qualify the current footer
   text and credit crops, credit link, accessible name, keyboard access,
   wrapping and visible focus. Bind preflight to the final SHA and
   archive. Repeat it for a different merge SHA or archive.
4. Keep `continuum` as the Unix account, PostgreSQL role/database,
   service name and deployment path for this release. That is a proposed
   scope decision for review. The new unit and guarded activation both
   use those identifiers, and v0.3.2 needs them for automatic fallback.
   Treat the host-level rename in the migration inventory as a later
   cutover. That cutover needs its own coordinated update of UID/GID
   ownership, database grants, persistent media, backup scope, environment,
   health checks and retained-release compatibility.

## Auth draft

1. Update the current catalogue exporter, registry policy and Library
   reconciliation together. The three entries in
   `application_shell_requesters` should change their `registry_id` from
   `continuum` to `aletheia`. Move the Library entries in
   `application_shell_clients` and `application_shell_catalogue_bindings`
   to the new key. Verify against the signed publication. Extend the
   historical validator coverage for the legacy ID. Preserve the three
   existing client IDs, callbacks, secrets, memberships and assurance.
2. Set user-facing application names to Aletheia where they identify the
   application. Preserve the Network, Library and Intelligence section
   labels and the registration labels used for provisioning retries.
   Catalogue Music as planned, with no usable destination or DNS change.
3. In Auth's `lib/content_api.rb`, add the exact
   `/internal/v1/content/pages/aletheia/intelligence` route as an alias to
   the existing Intelligence placement. Use the existing client and
   callback authorization, document, revision and page title. Return the
   requested application ID and calculate the ETag from that response.
   Keep the legacy URL available for v0.3.2. Use one editable placement
   so changes and withdrawals reach both URLs. Switch the Rails reader
   and its response identity check together after the Auth publisher is
   available. Test authenticated retrieval and conditional GET on both
   paths, rejection for a different client, and publish/edit/withdrawal
   through one placement.
4. Leave session and callback cookies and the grant encryption context
   at their existing values for this cutover. Those identifiers are
   needed by existing sessions and the retained release. Verify all
   three existing clients against the signed registry and confirm
   site-to-site session transfer and logout before retiring any alias.

## Operator sequence for review

- Coordinate the signed registry/Auth changes and qualify the exact
  Aletheia archive. Get the deployable SHA onto protected main and repeat
  qualification if the SHA or archive changes. Get Jim's approval of the
  qualified SHA and archive before production preparation or activation.
- Prepare the side-by-side Ruby installations, version-selecting unit and
  migration-capable activation command. Run daemon-reload, restart v0.3.2
  and verify it still serves. Confirm authentication table ownership as
  `continuum`. Record read-only neighboring service baselines.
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
