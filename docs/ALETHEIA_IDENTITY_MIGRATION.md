# Aletheia identity migration

[Issue #11](https://github.com/harvj/aletheia/issues/11) tracks the cutover.
The Rails candidate renames the application module, Auth classes and
associations, local databases, and visible labels. It retains the
authentication table names and the wire and infrastructure identifiers
described below pending synchronized activation. The release contains no
migration, so v0.3.2 can resume on the same database. Keep old release trees, signed records and audit evidence intact.

| Owner | Identifier and consumers | Cutover and verification |
| --- | --- | --- |
| Infrastructure | `harvj/continuum` in Contabo admission, repository checks, protected release authorization, publication and REL-01 | Qualify the renamed repository using its stable ID. Allow retained artifacts through the original verification policy and record new receipts under the canonical repository. |
| Application and Infrastructure | `continuum` account, group, service, activation lock, PostgreSQL database and role, `/var/www/continuum`, `/opt/continuum`, `/etc/continuum`, storage and `CONTINUUM_*` production settings | Rehearse with an isolated restored database. Preserve UID/GID, file modes, grants, ownership, extensions and backup access. Quiesce old writers before moving persistent paths and renaming the DB and role. Update the environment, backup scope, restore instructions, Caddy health checks and observability before activating. Keep the old release and configuration available for rollback. |
| Application | `continuum_*` authentication tables and the `continuum_session_id` column; local development/test database names | The Aletheia models map to the existing tables. Renaming them in this release would break sign-in after a fallback to v0.3.2, while `/up` and `/ready` still passed. Rename them only in a later release, once v0.3.2 is no longer a rollback target and the release being replaced can read both names. Point local development at a renamed or restored database when existing data is needed. |
| Application and Infrastructure | Ruby 3.4.13, `/opt/continuum/ruby` and the service unit | Install Ruby 3.4.13 beside 3.4.12 and install the version-selecting unit while v0.3.2 is serving, as described in the [deployment plan](CONTINUUM_DEPLOYMENT.md). Replacing Ruby in place would stop v0.3.2 from starting during a fallback. |
| Auth | Application catalogue, destination IDs, Intelligence content publisher and reader, Auth client display names | Stage publisher and consumer changes together. Preserve OIDC client IDs, callbacks and secrets. Check that principal policy and content publication still resolve after the rename. |
| Application and Auth | Host-only session, OIDC, receiver and CSRF cookies; browser broadcast and shell header; persisted grant key derivation context | Read old cookies through their maximum lifetime while issuing new names, and invalidate both during logout. Preserve in-flight callbacks. Re-encrypt existing grants with the existing Rails encryptor under the new context before removing the old context, or drain only after its maximum lifetime. Test cutover and rollback against active sessions on all three hosts. |
| Infrastructure and Application | Signed registry application ID, switcher catalogue, signed release identity and Shell policy | Publish a forward signed registry update and qualify the exact candidate. Resolve the requested v2.0.0 detached exception against the current production selection and the v4 logic on protected main. Historical approvals cannot be relabelled as proof for a new identity or footer crop. |
| Site Art and Application | Stable `continuum.*` keys, switcher icon key, appearance preference storage | Verify the producer and reader with synthetic fixtures before registration. Publish the new keys alongside old keys during the release and rollback window, then retire aliases after consumer verification. |
| Application and Infrastructure | Public endpoints and neighboring services | Keep the three current hosts and Music DNS. Verify anonymous access, sign-in, sibling access, logout, signed preflight, artwork, footer, backup/restore and repeated neighbor checks on the exact release from protected main. |

Continuum Engine is a separate application. Its identifiers, permissions,
service, domains and budget controls are outside this migration.
