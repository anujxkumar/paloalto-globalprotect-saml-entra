# GlobalProtect (SAML / Entra ID): config review & client troubleshooting

> **Use this when:** you inherit a Palo Alto with GlobalProtect and need to find out how it works, or a user can't connect.
> **Platforms:** PAN-OS 10.x/11.x, GlobalProtect 6.x, Microsoft Entra ID  ·  **Effort:** 1–2 h  ·  **Risk:** Low (read-only)

> [!NOTE]
> **In plain words:** Inherited a Palo Alto firewall and nobody knows how its remote-access VPN works? This guide reads the configuration file and tells you everything: the address users connect to, how they sign in (through Microsoft Entra), who is allowed in and what they can reach. It also has a step-by-step checklist for "I can't connect" tickets.
>
> **Who it helps:** Engineers taking over or supporting GlobalProtect.  
> **What you end up with:** A clear picture of the VPN setup, and quicker fixes for user tickets.  
> **Real-world size:** 1–2 hours, read-only.

**At a glance**

```mermaid
flowchart LR
  U["Remote user<br/>GlobalProtect"] --> P["Portal and<br/>gateway"]
  P -- "SAML redirect" --> E["Entra ID<br/>+ MFA"]
  E -- "assertion" --> P
  P --> LAN["Internal network"]
```

## Contents
- [Repository contents](#repository-contents)
- [1. Overview & scope](#1-overview--scope)
- [2. Review / discovery](#2-review--discovery)
- [3. Planning (when changing GlobalProtect)](#3-planning-when-changing-globalprotect)
- [4. Configuration step by step (SAML to Entra ID)](#4-configuration-step-by-step-saml-to-entra-id)
- [5. Validation & troubleshooting](#5-validation--troubleshooting)
- [6. Rollback](#6-rollback)
- [7. Findings & exceptions](#7-findings--exceptions)
- [8. Lessons learned](#8-lessons-learned)
- [References](#references)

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

Export the running config (`Device → Setup → Operations → Export named configuration snapshot`), then run the read-only review script [`review-gp-config.sh`](scripts/review-gp-config.sh), which extracts portal, gateway, auth, pool, split tunnel and certificates:

```bash
bash scripts/review-gp-config.sh running-config.xml
```

Or search by hand:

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

## 4. Configuration step by step (SAML to Entra ID)
The same steps with screenshots-level detail are in [`docs/saml-setup-step-by-step.md`](docs/saml-setup-step-by-step.md). Certificate renewal without an outage: [`docs/certificate-renewal.md`](docs/certificate-renewal.md).

Placeholders: portal FQDN `vpn.contoso.com`, tenant ID `<TENANT_ID>`.

### 0. Prerequisites
- A public certificate for `vpn.contoso.com` (with full chain) imported on the firewall, bound to an **SSL/TLS service profile** (min TLSv1.2).
- DNS A record for the portal pointing to the firewall's public IP.
- Entra roles: Cloud Application Administrator (or Application Administrator).
- A security group, e.g. `GRP-VPN-Users`.

### 1. Entra ID: enterprise application
1. **Entra admin center → Enterprise applications → New application** → search **Palo Alto Networks - GlobalProtect** → Create.
2. **Single sign-on → SAML** → *Basic SAML Configuration*:
   | Field | Value |
   |---|---|
   | Identifier (Entity ID) | `https://vpn.contoso.com:443/SAML20/SP` |
   | Reply URL (ACS) | `https://vpn.contoso.com:443/SAML20/SP/ACS` |
   | Sign on URL | `https://vpn.contoso.com` |
   If the gateway uses a different FQDN than the portal, add its Identifier/Reply URL too.
3. *Attributes & Claims*: keep the **Unique User Identifier = user.userprincipalname**. Add a `username` claim = user.userprincipalname if the firewall auth profile expects that attribute name.
4. *SAML Certificates* → download **Federation Metadata XML**.
5. **Properties → Assignment required? = Yes**, then **Users and groups → Add** `GRP-VPN-Users`.

### 2. Firewall: SAML IdP server profile
6. **Device → Server Profiles → SAML Identity Provider → Import** → upload the metadata XML; name `ENTRA-SAML`.
   - *Validate Identity Provider Certificate*: enable after importing the Entra signing cert into the certificate store (trusted).
   - Maximum clock skew: 60 s (make sure NTP is configured on the firewall).

### 3. Firewall: authentication profile
7. **Device → Authentication Profile → Add** `AP-GP-SAML`
   - Type **SAML**, IdP Server Profile `ENTRA-SAML`
   - Certificate for signing requests: optional (sign if your policy requires it)
   - Username attribute: `username` (or the claim you chose)
   - **Advanced → Allow List:** `all` (access is controlled in Entra by assignment)

### 4. Portal
8. **Network → GlobalProtect → Portals → Add**
   - *General*: interface + IP of the WAN, SSL/TLS service profile from step 0
   - *Authentication*: Client Authentication → Add → OS Any, Authentication Profile `AP-GP-SAML`
   - *Agent* → Add config: trusted root CA; External gateways = `vpn.contoso.com`; App: Connect Method **User-logon (Always On)** or **On-demand**; **Use Default Browser for SAML Authentication = Yes** (smoother MFA, SSO with the browser session)

### 5. Gateway
9. **Network → GlobalProtect → Gateways → Add**
   - *Authentication*: same profile `AP-GP-SAML`
   - *Agent → Tunnel Settings*: tunnel interface (in a dedicated zone, e.g. `GP-Zone`)
   - *Agent → Client Settings → Add*: IP pool `10.99.1.100-10.99.1.200`, **Split Tunnel → Access Route** = internal subnets only; DNS servers + suffix under *Network Services*
   - *Agent → Client Settings*: **Authentication Override → Generate cookie** (+ accept it on the gateway) so users aren't prompted twice (portal + gateway)

### 6. Policy, routing, commit
10. Security policy `GP-Zone → Trust` for the internal resources; `GP-Zone → VPN` for branches over S2S.
11. Make sure the pool is routed back to the firewall from internal networks (and is in the branches' selectors).
12. **Commit.**

### 7. MFA and access control (Entra)
13. **Conditional Access → New policy:** users = `GRP-VPN-Users`, target resources = the GlobalProtect enterprise app, grant = **Require MFA** (optionally a compliant device). Report-only first, then On.

### 8. Test
| Test | Expected |
|---|---|
| Assigned user connects | Browser opens → Entra sign-in → MFA → connected |
| Unassigned user | Entra error AADSTS50105 (not assigned) |
| `show global-protect-gateway current-user` | User listed with a pool IP |
| Split tunnel | Only internal routes in the client's route table |

---


## 5. Validation & troubleshooting

### Decision tree: "No internet connectivity" / can't reach portal
Run [`Test-GPConnectivity.ps1`](scripts/Test-GPConnectivity.ps1) on the user's machine (DNS, TCP 443, TLS handshake, certificate expiry and name):
```powershell
.\scripts\Test-GPConnectivity.ps1 -Portal vpn.contoso.com
```
Or step by step:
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

### Firewall side
Use the commands in [`scripts/pan-gp-commands.txt`](scripts/pan-gp-commands.txt) for live sessions, authentication failures and SAML debugging, for example `show global-protect-gateway current-user`. Client log locations and error messages: [`docs/client-troubleshooting.md`](docs/client-troubleshooting.md).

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
3. The **branch firewall's phase 2 remote selectors include the GP pool.** See [01 / F2](https://github.com/anujxkumar/paloalto-fortigate-aws-s2s-vpn#7-findings--exceptions).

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


---

## Symptoms and error messages this guide helps with

If you searched for one of these, you're in the right place:

- **GlobalProtect SAML authentication with Microsoft Entra ID fails**: Entity ID, reply URL or certificate mismatch.
- **`AADSTS50011`: reply URL does not match (GlobalProtect)**: ACS URL in the Entra app must match the portal/gateway.
- **GlobalProtect SAML certificate expired / renewal**: Certificate renewal steps.
- **GlobalProtect client troubleshooting after SAML change**: Client-side checks.

## References
**Microsoft Learn**
- [Tutorial: Microsoft Entra SSO integration with Palo Alto Networks – GlobalProtect](https://learn.microsoft.com/entra/identity/saas-apps/palo-alto-networks-globalprotect-tutorial)
- [Conditional Access: require MFA for all users](https://learn.microsoft.com/entra/identity/conditional-access/policy-all-users-mfa-strength)
- [Require user assignment for an application](https://learn.microsoft.com/entra/identity/enterprise-apps/assign-user-or-group-access-portal)

**Palo Alto Networks**
- [GlobalProtect Administration](https://docs.paloaltonetworks.com/globalprotect/administration)
- [Set up SAML authentication for GlobalProtect](https://docs.paloaltonetworks.com/globalprotect/administration/globalprotect-user-authentication/set-up-external-authentication/set-up-saml-authentication)
- [GlobalProtect portals](https://docs.paloaltonetworks.com/globalprotect/administration/globalprotect-portals)
- [GlobalProtect gateways](https://docs.paloaltonetworks.com/globalprotect/administration/globalprotect-gateways)
- [Split tunnel traffic on GlobalProtect gateways](https://docs.paloaltonetworks.com/globalprotect/administration/globalprotect-gateways/split-tunnel-traffic-on-globalprotect-gateways)
