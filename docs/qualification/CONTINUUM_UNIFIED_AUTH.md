# Continuum unified authentication

Aletheia is one application with three canonical hostnames. Each hostname
has its own confidential client, Auth access grant, session record and
opaque host-only cookie. Auth supplies the single sign-in: while a person
has an Auth session, opening any hostname's `/login` signs them in there
without a prompt. Auth registrations, callback URLs, credential profiles
and administrator MFA are unchanged.

Releases before this change shared one session record between the three
hostnames. The browser handoff that set it up added five script-driven
blank pages to almost every sign-in, because the session lasts at most
five minutes.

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

## Sign-in, navigation and logout

`/login` creates the state, nonce and PKCE attempt, binds it to the browser
with a host-only attempt cookie and redirects to Auth. The verified callback
consumes the attempt once, creates the session and redirects to `/`. With an
Auth session in place, the browser follows three redirects and draws only
the destination page. `/login` with a live session is a single redirect.

While signed in, the navigation links open the other hostnames' `/login`.
A direct visit to another hostname's public root does not sign in there, so
it stays anonymous until a deliberate sign-in on that hostname.

Logout is CSRF protected. It removes every Aletheia session of the same
person, on all three hostnames and in every browser, and revokes each grant
with the client that obtained it. During an issuer outage the sessions still
end immediately, and the grants remain bounded by their short expiry.

The `aletheia_session_handles` table and the handoff columns on
`aletheia_oidc_attempts` are unused. They remain so that an application
rollback needs no migration.

## Qualification boundary

The text below records the qualification of the earlier shared session. A
release with separate sessions needs its CT-01 and CT-02 evidence reviewed
again.

The signed CT-01 disposition for the earlier release requires separate
sessions. The unified candidate needs a forward Continuum-only signed
disposition and an exact CT-02 rebind. The global mandatory Shell
baseline remains unchanged. Disposable browser and database tests are
required before repeating the three owner-only White Sands journeys on
canonical TLS. Verify entry from every host, direct sibling landings,
fresh grant filtering, single logout and original-client revocation,
replay, CSRF, expiry and rollback. Application rollback can retain the
additive tables and columns.
