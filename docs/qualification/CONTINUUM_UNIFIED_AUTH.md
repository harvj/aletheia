# Continuum unified authentication

Aletheia is one application with one sign-in on three canonical hostnames.
One PostgreSQL session record owns the verified identity, expiry and Auth
access grant. Each hostname gets its own opaque host-only cookie for that
record. Only the client of the hostname that signed in exchanges, introspects
and revokes the grant. Auth registrations, callback URLs, credential profiles
and administrator MFA are unchanged.

Earlier releases handed the session to all three hostnames during sign-in,
through six script-driven blank pages. A hostname now picks the session up
when it is first opened.

## Cookie and application boundary

A Domain=harvj.com cookie would go to unrelated sibling servers as well
as Continuum. Secure protects transport and HttpOnly protects against
browser script reads. Neither prevents a sibling server from receiving or
attempting to replace a parent-domain cookie. SameSite treats sibling
origins on this domain as the same site. A wider cookie would therefore
expand exposure and fixation risk without supplying cross-origin CSRF
protection.

Continuum uses distinct Secure, HttpOnly, SameSite=Lax, Path=/ cookies
with the __Host- prefix and no Domain attribute. The server looks up
each session handle with its exact canonical host. An unrelated sibling
server receives no Continuum cookie and cannot set the required host-only
cookie on a Continuum host.

## Sign-in

`/login` creates the state, nonce and PKCE attempt, binds it to the browser
with a host-only attempt cookie and redirects to Auth. The verified callback
consumes the attempt once, creates the session and redirects to `/`. With an
Auth session in place, the browser follows three redirects and draws only
the destination page. `/login` with a live session is a single redirect.

## Picking up the session on another hostname

Sign-in also sets `aletheia_signed_in_at` on `harvj.com` for seven days. It
holds only the hostname that signed in. Other
harvj.com applications can read, change or remove it, so it is a hint and
never evidence: a forged value causes at most one round of redirects.

When a hostname has the hint and no live session, opening `/` or `/login`
follows three redirects:

1. The hostname sets a short-lived host-only receiver cookie and sends its
   SHA-256 challenge to `/auth/share` on the hinted hostname.
2. That hostname checks its own session cookie, then returns a random ticket
   to `/auth/join`. Only canonical Aletheia hostnames are accepted.
3. `/auth/join` redeems the ticket, sets a new session cookie and opens `/`.

A ticket works once, for 30 seconds, on one hostname, and only in the browser
whose receiver cookie matches the challenge. It appears in a URL, like an
OIDC code, and is useless without that cookie. Only its digest is stored.
`/` verifies the session with Auth before showing it. If there is no session
to share, the hint is removed and the browser continues to Auth, as below. Visitors without the hint are never redirected.

## Renewal

A session still lasts at most five minutes, and every page load checks it
with Auth. When it has expired, opening `/` with the hint signs in again
through Auth. With an Auth session, that takes four redirects, or six on a
hostname other than the one that signed in, and no password. Without one, the
person sees Auth's login page once. The hint is removed first, so opening
Aletheia again shows the public page.

This uses the existing Auth clients and settings. It stores no refresh token.
Renewal happens only when a person opens a page: an open page whose session
expires stops listing applications and does not reload, so it cannot keep an
unattended Auth session in use. If Auth reports the grant as ended, the
session and the hint are removed and automatic sign-in stops.

Session cookies and expired records are kept for seven days, Auth's longest
session, so that logout can still end the Auth session. An expired record
grants nothing else.

## Logout

Logout is CSRF protected and covers this browser only. It deletes the shared
record first, which ends the session on all three hostnames at once whatever
Auth answers. It then sends Auth's
[application logout](https://github.com/harvj/auth/blob/main/docs/integrations/application-logout.md)
request, which ends the Auth session in this browser, so signing in again
needs the password. Other browsers stay signed in.

Auth accepts the request only from clients listed in its protected
`application_logout_clients` setting. List all three Aletheia clients before
release. If one is missing, or Auth does not confirm for another reason,
Aletheia is still signed out on all three hostnames and the grant is revoked.
A plain page says that the Auth sign-out is unconfirmed, and for one day the
next Aletheia sign-in in this browser asks for the password (`prompt=login`).
Other applications can still sign in through the remaining Auth session.

The handoff columns on `aletheia_oidc_attempts` are unused. They remain so
that an application rollback needs no migration.

## Qualification boundary

The text below records the qualification of the earlier browser handoff. A
release with this one needs its CT-01 and CT-02 evidence reviewed again.

The signed CT-01 disposition for the earlier release requires separate
sessions. The unified candidate needs a forward Continuum-only signed
disposition and an exact CT-02 rebind. The global mandatory Shell
baseline remains unchanged. Disposable browser and database tests are
required before repeating the three owner-only White Sands journeys on
canonical TLS. Verify entry from every host, direct sibling landings,
fresh grant filtering, single logout and original-client revocation,
replay, CSRF, expiry and rollback. Application rollback can retain the
additive tables and columns.
