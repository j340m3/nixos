# Portal auth flows: openNDS and pfSense documentation

Fetched 2026-12-02. These are the two most common open-source portal
implementations and they expose the full flow taxonomy: click-through, terms,
forms, vouchers, RADIUS/LDAP, MAC auth, external auth (FAS/SSO), and quotas.

Sources:

- openNDS stable docs: <https://opennds.readthedocs.io/en/stable/>
  - how it works: <https://opennds.readthedocs.io/en/stable/howitworks.html>
  - FAQ: <https://opennds.readthedocs.io/en/stable/faq.html>
  - FAS: <https://opennds.readthedocs.io/en/stable/fas.html>
- pfSense docs (Netgate, pages updated 2025-12): captive portal index,
  zone configuration, vouchers —
  <https://docs.netgate.com/pfsense/en/latest/captiveportal/index.html>,
  <https://docs.netgate.com/pfsense/en/latest/captiveportal/configuration.html>,
  <https://docs.netgate.com/pfsense/en/latest/captiveportal/vouchers.html>

## openNDS: the default flow

- Default splash sequence: "Internet access is granted by a click to continue
  button, accepting Terms of Service. A simple option enables input forms for
  user login." (index)
- Packet classes (howitworks):
  1. **Trusted** — source MAC on `TrustedMACList`; unconditional access, no
     quotas/timeouts.
  2. **Authenticated** — IP+MAC passed validation; access until timeout.
  3. **Preauthenticated** — everything else; only walled-garden destinations
     and port 80, which is redirected to the router's port 2050 splash server.
- The splash page can be served by openNDS itself (ThemeSpec) or by an external
  **FAS** (Forwarding Authentication Service). FAS only *verifies credentials*;
  openNDS still grants access (FAS doc, "Overview").
- FAS security levels 0–4: level 0 sends the client token in cleartext and is
  "easy to bypass"; levels 2/3 encrypt the query string with AES-256-CBC and a
  pre-shared `faskey`; levels 3/4 enforce HTTPS and use an `authmon` daemon so a
  remote HTTPS FAS can traverse NAT back to the router (FAS doc).
- Post-auth hooks: **BinAuth** script (logging, quotas, re-auth after restart);
  v10 enables pre-emptive authentication by default to support roaming between
  portal instances (FAQ).
- Quotas: data-volume and data-rate quotas, global with per-client overrides;
  exceeding volume deauthenticates or rate-limits; exceeding rate applies
  packet-rate limiting (howitworks, FAQ).

## openNDS: what it refuses to do

- **No HTTPS capture.** FAQ: "Is https capture supported? **No**." Reason:
  every connection would show a critical certificate failure; CPD exists to
  make 443 capture unnecessary.
- HTTPS *splash pages* are supported (FAS level 3/4).
- CPD processes "will automatically close the landing page as soon as Internet
  access is detected" (FAS doc). So the browser window closing is not proof of
  success — verify independently.

## pfSense: flow taxonomy

Zone configuration (`configuration.html`):

- **Authentication Method**:
  - *None, don't authenticate users* — click-through; the form must still be
    submitted but may contain only a submit button.
  - *Use an Authentication backend* — local user DB, LDAP, or RADIUS, plus
    vouchers.
  - *Use RADIUS MAC Authentication* — MAC as username, shared secret as
    password; the client must still make an HTTP request first.
- **Terms and Conditions** text is displayed and must be agreed to before login.
- Form field contract (used by custom pages):
  `auth_user` / `auth_pass` (primary), `auth_user2` / `auth_pass2` (secondary),
  `auth_voucher`, `accept`, `redirurl`, `zone`, and `$PORTAL_ACTION$` as the
  form action. This is effectively a de-facto API for scripted login.
- **HTTPS login** is supported with a certificate and matching server name;
  *Disable HTTPS Forwards* stops 443 from being redirected, "to prevent users
  from receiving invalid certificate errors".
- Session controls: idle timeout, hard timeout, traffic quota, pass-through
  credits (N free connects per MAC), pass-through MAC auto-entry, concurrent
  login policy, per-user bandwidth, RADIUS reply attributes (WISPr/ChilliSpot
  bandwidth, `Session-Timeout`, `WISPr-Redirection-URL`).
- Limitation: **captive portal is not compatible with IPv6** (index page).
  This is per-implementation, not universal, but it means an IPv6 path may be
  unfiltered or absent while IPv4 is captured.
- MAC filtering caveat: behind a NAT router all clients appear with the
  router's MAC. That collapses per-device MAC auth/pass-through into one
  identity — directly relevant to a travel router.

## pfSense: vouchers

- Single-use codes, cryptographically generated (RSA-signed roll/ticket/
  checksum/magic bits), grouped into rolls with a **minutes-per-ticket** limit.
- "Voucher time does not stop counting down if a user logs out"; reuse by
  another device terminates the previous session.

> CONTRADICTION: the same pfSense page calls vouchers "single use codes" and
> then says a voucher "can be re-used by the same or a different computer",
> with the previous session stopped. Operationally, treat a voucher as
> *session-moving*: a second use is accepted but evicts the first session. The
> login engine must therefore not use a voucher as a probe — doing so can kick
> the user who is already online.
- Submitted as `auth_voucher`; rolls export as CSV for POS printing.
- Operationally: a voucher is a one-shot secret. Automation must not burn a
  voucher on a speculative login attempt.

## Flow classes implied by these docs

1. Click-through / terms-only (no credential).
2. Form with identity fields (name/email/phone) — marketing or regulatory.
3. Username/password against local DB, LDAP, or RADIUS.
4. Voucher / access code.
5. MAC-based (RADIUS MAC auth, pass-through MAC) — no user interaction.
6. External IdP / SSO via FAS (SAML/OIDC-like redirect; MFA possible).
7. Payment / plan selection (out of scope for automation).

The same portal can combine several (terms + voucher + email). A login engine
must classify by inspecting the actual form and scripts, not by SSID or vendor.
