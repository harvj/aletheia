# Aletheia identity migration

[Issue #11](https://github.com/harvj/aletheia/issues/11) tracks the cutover.
The Rails candidate renames the application module, Auth classes, local
databases, authentication tables and associations, and visible labels. It
retains the wire and infrastructure identifiers described below for v0.4.0. The previous migrations are historical upgrade
inputs. Keep old release trees, signed records and audit evidence intact.

| Owner | Identifier and consumers | Cutover and verification |
| --- | --- | --- |
| Infrastructure | `harvj/continuum` in Contabo admission, repository checks, protected release authorization, publication and REL-01 | Qualify the renamed repository using its stable ID. Allow retained artifacts through the original verification policy and record new receipts under the canonical repository. |
| Application and Infrastructure | `continuum` account, group, service, activation lock, PostgreSQL database and role, `/var/www/continuum`, `/opt/continuum`, `/etc/continuum`, storage and `CONTINUUM_*` production settings | Jim approved deferring this cutover. Retain the existing host configuration so v0.4.0 activation and v0.3.2 fallback use the same account, paths, and database. |
| Application | Authentication tables, indexes, owned sequences and foreign keys; local development/test database names | Install the updated `continuum-activate` first. It stops the service, applies the reversible table migration, and reverses it if activation fails. Activate v0.3.2 with the same command to roll back later. Point local development at a renamed or restored database when existing data is needed. |
| Application and Infrastructure | Ruby 3.4.13, `/opt/continuum/ruby` and the service unit | Before installing the version-selecting unit, install Ruby 3.4.13 at `/opt/continuum/ruby-3.4.13` and symlink `/opt/continuum/ruby-3.4.12` to the existing `/opt/continuum/ruby`. Install the unit, run daemon-reload, restart and verify v0.3.2, then install the new `/usr/local/sbin/continuum-activate`. |
| Auth | Application catalogue, destination IDs, Intelligence content publisher and reader, Auth client display names | Keep Auth code, catalogue, bindings, requesters and client registrations unchanged, including display names, client IDs, callbacks and secrets. Keep `continuum` because the membership lookup and catalogue depend on it. Keep the Rails reader on `/internal/v1/content/pages/continuum/intelligence` and defer the alias. |
| Application and Auth | Host-only session, OIDC, receiver and CSRF cookies; browser broadcast and shell header; persisted grant key derivation context | Keep the current identifiers and encryption context for existing sessions and fallback. |
| Infrastructure and Application | Signed registry application ID, switcher catalogue, signed release identity and Shell policy | Keep the immutable application ID `continuum` in the signed registry and use `--app continuum`. Confirm the active signed Shell selection and whether `continuum-presentation-r1` covers the exact v0.4.0 footer. Require candidate-bound verification before approval. |
| Site Art and Application | Stable `continuum.*` keys, switcher icon key, appearance preference storage | Verify the producer and reader with synthetic fixtures before registration. Publish the new keys alongside old keys during the release and rollback window, then retire aliases after consumer verification. |
| Application and Infrastructure | Public endpoints and neighboring services | Keep the three current hosts and Music DNS. After activation, sign in on all three sites and verify sibling access, logout, anonymous pages, artwork and footer. Compare neighboring services with the read-only baseline. |

Obtain Jim's approval of the qualified exact SHA and archive before any
production change. Confirm authentication table ownership and installed
REL-01 verification under `harvj/aletheia`. Run `--check-only`, take a
fresh database dump immediately before guarded activation, and keep the
automatic failure fallback. Jim waived the isolated-host rehearsal and
restore test. See the [owner sequence](ALETHEIA_OWNER_CHANGES_DRAFT.md).

Continuum Engine is a separate application. Its identifiers, permissions,
service, domains and budget controls are outside this migration.
