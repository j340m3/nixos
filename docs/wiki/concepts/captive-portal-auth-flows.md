# Captive-portal auth flows and what can be automated

Compiled 2026-12-02 from [openNDS/pfSense documentation](../sources/portal-auth-flows.md)
and [RFC 8908](../sources/rfc8908-8910-capport.md). The goal is a classifier and
a handler registry for the login engine, not a universal portal bypass.

## Flow taxonomy

| Class | What the user sees | Wire behaviour | Automatable? |
|---|---|---|---|
| `click-through` | "Continue" button, maybe AUP text | POST/GET with `accept`, `zone`, `redirurl`; no credential | yes, trivially |
| `terms` | AUP checkbox + Continue | same as above plus a checkbox field | yes |
| `identity-form` | Name/email/phone/room number | POST with free-text fields; may email a code | partially — stop at email/SMS verification |
| `credentials` | Username + password | POST `auth_user`/`auth_pass` (pfSense), or vendor fields | yes, with stored secret |
| `voucher` | "Enter code" | POST `auth_voucher`; one-shot, time-limited | yes, but one attempt only |
| `mac-auth` | nothing (or a brief redirect) | RADIUS MAC auth or pass-through MAC entry | no user action; may already work |
| `sso` | Redirect to Google/Microsoft/hotel IdP | SAML/OIDC redirect chain, MFA, device cert | no — hand off to a real browser |
| `js/captcha` | Page renders after JS, "I'm human" | DOM/JS challenge, third-party captcha | no — hand off |
| `payment` | Plan/room charge | Card/PMS integration | never automate |
| `unknown` | anything else | — | hand off, do not guess |

A portal can combine classes (terms + voucher + email). Classify on the final
portal page, after redirects.

## Classification recipe

1. Fetch the portal URL with a normal browser User-Agent, keep cookies, follow
   redirects, record the final URL and status.
2. Inspect, in order:
   - HTTP 511 → RFC 6585 "Network Authentication Required" (openNDS status page).
   - `<form action=...>` and input names: `auth_voucher` → voucher;
     `auth_user`/`auth_pass` → credentials; only `accept`/`continue` →
     click-through; `email`/`name`/`phone` → identity form.
   - `<script src=...>` for captcha/hCaptcha/Turnstile → captcha.
   - meta refresh / `window.location` → JS redirect; follow once, then
     re-classify.
   - iframe or link to an external IdP domain → SSO.
   - card number / plan / price fields → payment.
3. If the form action is relative, resolve against the portal URL. If it points
   at a different host, treat that host as part of the walled garden.
4. Persist a per-portal fingerprint: `{ssid, portal_host, form_action, field
   names, flow_class, last_success}`. Re-classify when the fingerprint changes.

## Replaying a login (the travelmate pattern)

travelmate's `.login` scripts are the proven model: record the flow in browser
devtools with "preserve log", replay it with curl, fetch CSRF/session tokens at
runtime, pass credentials via `script_args`, never hardcode them
([travelmate](../sources/travelmate.md)). Rules that follow from the portal
docs:

- Preserve the cookie jar across the whole chain; the portal token is often set
  on the first redirect, not the login POST.
- Send `Referer`, `Origin`, and the same User-Agent as the captured flow; some
  portals validate them.
- Scrape hidden inputs (CSRF, `zone`, `redirurl`, `tok`) from the live page
  before posting; do not reuse values from a previous session.
- One POST per attempt. On 401/403/429 or a returned login page, back off and
  re-classify; do not loop credentials (lockout risk, and it looks like
  credential stuffing).
- After POST, follow the redirect and verify with an independent probe
  ([detection](captive-portal-detection.md)); the portal's "success" page is not
  proof.
- Log the flow class and outcome, never the password or voucher.

## Special cases

### MAC-based authorisation and the travel router

Behind NAT, the portal sees the **router's** MAC/IP for every client. pfSense
warns that with a router in front, "all users behind a router will show up to
the portal with the MAC address of the intermediate router"
([pfSense](../sources/portal-auth-flows.md)). Consequences:

- One login usually authorises the whole Mango LAN — good for UX.
- Pass-through-MAC credits and MAC-based bans apply to the router, not to the
  user's phone.
- Portals that bind a session to a device fingerprint or require per-device
  login will not behave this way; a voucher reused by another device terminates
  the previous session.

### Vouchers

One-shot in the advertised sense, but pfSense also documents session-moving
reuse: a second use evicts the previous session, and time keeps running after
logout (see the CONTRADICTION block in
[the source page](../sources/portal-auth-flows.md)). The engine must not "test"
a voucher speculatively, and must surface remaining time to the user.

### Email/SMS verification

The portal posts a code to an address the user controls. Automating this means
handling the user's mail — out of scope. Stop after submitting the address and
ask the user for the code (or hand off entirely).

### SSO / external IdP (FAS)

openNDS's FAS is the generic shape: the portal redirects to an external service
that verifies credentials and then calls back to authorise the client
([FAS](../sources/portal-auth-flows.md)). Real SSO adds MFA and sometimes device
certificates. There is no safe headless path on a 16 MB router; the correct
behaviour is a handoff.

### HTTPS portals and certificates

Portals increasingly serve the splash page over HTTPS with a private/self-signed
certificate, or offer HTTPS login with a real cert (pfSense). Never disable
global certificate verification, and never install a portal-supplied CA. If the
certificate does not validate, hand off to the user's browser and let them
decide; do not proxy credentials through a verification-disabled client.

### Session expiry and extension

If CAPPORT reports `can-extend-session` / `seconds-remaining`, re-auth before
expiry. Otherwise, session expiry looks like a sudden captive state; the
detector should re-run on probe failure rather than assume a dead uplink.

## Handoff design (the only correct fallback for JS/captcha/SSO)

The engine must fail loudly, not silently:

1. Keep the uplink associated (travelmate already keeps a portal-detected
   uplink up so a login can happen — [travelmate](../sources/travelmate.md)).
2. Raise the setup AP or a local status page on the Mango LAN with:
   the portal URL, a QR code, and "open this on your phone/laptop".
3. Let the client device complete the flow. Because of NAT, that login normally
   authorises the router's IP/MAC and therefore the whole LAN.
4. Re-run detection after a short delay; if still captive, keep the page up and
   explain why (payment, voucher, SSO).
5. Never claim "connected" until the independent probe passes.

## What is never automated

Payment, captcha solving, MFA, account creation, credential stuffing, MAC
spoofing to evade a ban or quota, and anything that bypasses a paid tier. See
the policy section in [tunnel transports](tunnel-transports.md).
