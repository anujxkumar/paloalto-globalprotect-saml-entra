# GlobalProtect (SAML / Entra ID): config review & client troubleshooting

> **Use this when:** you inherit a Palo Alto with GlobalProtect and need to find out how it works, or a user can't connect.
> **Platforms:** PAN-OS 10.x/11.x, GlobalProtect 6.x, Microsoft Entra ID  ·  **Effort:** 1–2 h  ·  **Risk:** Low (read-only)

## Repository contents
| Path | What it is |
|---|---|
| [`docs/saml-setup-step-by-step.md`](docs/saml-setup-step-by-step.md) | Full Entra ID ↔ GlobalProtect SAML build, click by click, incl. group-based access and MFA via Conditional Access |
| [`docs/certificate-renewal.md`](docs/certificate-renewal.md) | Renewing the portal/gateway certificate and the SAML signing certificate without an outage |
| [`docs/client-troubleshooting.md`](docs/client-troubleshooting.md) | GlobalProtect client logs, common error messages and what they mean |
| [`scripts/review-gp-config.sh`](scripts/review-gp-config.sh) | Read-only extraction of portal, gateway, auth, pool, split tunnel, certs from an XML export |
| [`scripts/Test-GPConnectivity.ps1`](scripts/Test-GPConnectivity.ps1) | Client-side checks: DNS, TCP 443, TLS handshake, certificate expiry and name |
| [`scripts/pan-gp-commands.txt`](scripts/pan-gp-commands.txt) | Firewall CLI for live sessions, auth failures and SAML debugging |


---

## 1. Overview & scope
You'll get the portal address, the authentication flow, who is allowed in, the client IP pool, split-tunnel routes and DNS, all from a config export without logging in to the GUI. There's also a decision tree for "can't connect" tickets.

---

## 2. Review / discovery

Export the running config (`Device → Setup → Operations → Export named configuration snapshot`), then:

```bash
# Portal & gateway objects
grep -n "global-protect\|globalprotect" running-config.xml | head -100

# Which auth profile they use, and where it points
grep -n "authentication-profile\|saml-idp\|allow-list\|sso-url" running-config.xml

# Pool, split tunnel, DNS
grep -n "ip-pool\|access-route\|dns-server\|dns-suffix" running-config.xml

# Certificates and expiry
grep -n "common-name\|not-valid-after\|ssl-tls-service-profile" running-config.xml
```

Record the results:

| Item | Where it lives | Example |
|---|---|---|
| Portal address | Portal → interface IP **+** CN of the cert on the SSL/TLS service profile | `vpn.contoso.com` |
| Authentication | Portal/Gateway → Client Auth → Auth profile → SAML IdP | Entra ID Enterprise App |
| Authorization | Auth profile `allow-list` | `all` means access is decided in Entra (app assignment / Conditional Access) |
| Client pool | Gateway → Agent → Client Settings → IP Pools | `10.99.1.100–10.99.1.125` |
| Split tunnel | Gateway → Client Settings → Split Tunnel → Access Route | internal /24s, /21s |
| DNS | Gateway → Network Services | `10.20.1.10`, `contoso.local` |

---

## 3. Planning (when changing GlobalProtect)
- Changes to the portal or gateway disconnect active users. Schedule a window.
- Before renewing the portal certificate, confirm the **SAN/CN matches the portal FQDN** and that the full chain is imported.
- For new access, prefer adding users to the **Entra Enterprise App assignment** over adding firewall groups, because it keeps a single place of control.

---

## 4. Configuration reference (SAML to Entra ID)
1. Entra: Enterprise Apps → *Palo Alto Networks – GlobalProtect* → SAML. Set the Identifier / Reply URL to `https://vpn.contoso.com:443/SAML20/SP` (portal) and `/SAML20/SP/ACS`.
2. Download the Federation Metadata XML.
3. PAN: Device → Server Profiles → SAML Identity Provider → Import the metadata.
4. PAN: Authentication Profile → type SAML → IdP profile → username attribute `username` (or the UPN claim) → allow-list.
5. Attach the auth profile to the **portal** and the **gateway** client authentication.
6. Commit, then test with an assigned user and an unassigned user.

---

## 5. Validation & troubleshooting

### Decision tree: "No internet connectivity" / can't reach portal
```powershell
nslookup vpn.contoso.com                       # 1. resolves to the portal IP?
Test-NetConnection vpn.contoso.com -Port 443   # 2. TCP path open?
curl.exe -v https://vpn.contoso.com            # 3. TLS completes? cert valid?
```
| Result | Likely cause |
|---|---|
| DNS fails / wrong IP | Local DNS, stale record, split-horizon |
| TCP 443 times out | ISP or corporate proxy block, or a VM host-only network |
| TLS fails | Proxy intercept, expired or wrong cert |
| All pass, client still errors | Old GP client build, or proxy not inherited by GP |

### "Is something geo-blocking us?"
```bash
grep -n -i "region\|geoip\|source-region\|external-list" running-config.xml
```
- `<region>` under device telemetry only sets where telemetry goes. **It is not a block.**
- `permitted-ip` on an interface management profile restricts **admin** access only, not GlobalProtect.
- If there is no region-based rule or EDL, check **Entra Conditional Access → named locations**.

### VPN users can't reach a branch over S2S
All three must be true:
1. The branch subnet is in the split-tunnel access routes.
2. A PAN route and security policy exist from the GP zone to the VPN zone.
3. The **branch firewall's phase 2 remote selectors include the GP pool.** See [01 / F2](https://github.com/kumarxanuj/paloalto-fortigate-aws-s2s-vpn#7-findings--exceptions).

---

## 6. Rollback
Configuration review is read-only. For changes, use `Revert to running config` before commit, or load the pre-change snapshot.

---

## 7. Findings & exceptions
| # | Finding | Impact | Action |
|---|---|---|---|
| F1 | Unused LDAP auth profile tied to an AD group, not attached to the portal or gateway | Confuses troubleshooting ("which group do I add the user to?") | Documented; flagged for removal |
| F2 | Older SSL cert in the store expired; the active portal cert is valid | None today; risk of binding the wrong cert during renewal | Recommend removing or labelling the expired cert |
| F3 | Config export contained private keys and a service-account password hash | Credential exposure if the file is shared | Treat exports as secrets; delete working copies |
| F4 | No geo restriction anywhere on the firewall | Any country can attempt a login | Enforce geo/risk in Entra Conditional Access |

---

## 8. Lessons learned
1. The **certificate CN** is the fastest way to confirm the real portal FQDN.
2. With SAML and `allow-list: all`, troubleshooting access is an **Entra** task, not a firewall task.
3. Treat every config export as a credential and scrub it before sharing.

## 9. References
Palo Alto *GlobalProtect Administrator's Guide*; Microsoft *Tutorial: Entra SSO integration with Palo Alto Networks – GlobalProtect*.
