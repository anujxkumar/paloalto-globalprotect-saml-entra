# GlobalProtect + Microsoft Entra ID SAML: step by step

Placeholders: portal FQDN `vpn.contoso.com`, tenant ID `<TENANT_ID>`.

## 0. Prerequisites
- A public certificate for `vpn.contoso.com` (with full chain) imported on the firewall, bound to an **SSL/TLS service profile** (min TLSv1.2).
- DNS A record for the portal pointing to the firewall's public IP.
- Entra roles: Cloud Application Administrator (or Application Administrator).
- A security group, e.g. `GRP-VPN-Users`.

## 1. Entra ID: enterprise application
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

## 2. Firewall: SAML IdP server profile
6. **Device → Server Profiles → SAML Identity Provider → Import** → upload the metadata XML; name `ENTRA-SAML`.
   - *Validate Identity Provider Certificate*: enable after importing the Entra signing cert into the certificate store (trusted).
   - Maximum clock skew: 60 s (make sure NTP is configured on the firewall).

## 3. Firewall: authentication profile
7. **Device → Authentication Profile → Add** `AP-GP-SAML`
   - Type **SAML**, IdP Server Profile `ENTRA-SAML`
   - Certificate for signing requests: optional (sign if your policy requires it)
   - Username attribute: `username` (or the claim you chose)
   - **Advanced → Allow List:** `all` (access is controlled in Entra by assignment)

## 4. Portal
8. **Network → GlobalProtect → Portals → Add**
   - *General*: interface + IP of the WAN, SSL/TLS service profile from step 0
   - *Authentication*: Client Authentication → Add → OS Any, Authentication Profile `AP-GP-SAML`
   - *Agent* → Add config: trusted root CA; External gateways = `vpn.contoso.com`; App: Connect Method **User-logon (Always On)** or **On-demand**; **Use Default Browser for SAML Authentication = Yes** (smoother MFA, SSO with the browser session)

## 5. Gateway
9. **Network → GlobalProtect → Gateways → Add**
   - *Authentication*: same profile `AP-GP-SAML`
   - *Agent → Tunnel Settings*: tunnel interface (in a dedicated zone, e.g. `GP-Zone`)
   - *Agent → Client Settings → Add*: IP pool `10.99.1.100-10.99.1.200`, **Split Tunnel → Access Route** = internal subnets only; DNS servers + suffix under *Network Services*
   - *Agent → Client Settings*: **Authentication Override → Generate cookie** (+ accept it on the gateway) so users aren't prompted twice (portal + gateway)

## 6. Policy, routing, commit
10. Security policy `GP-Zone → Trust` for the internal resources; `GP-Zone → VPN` for branches over S2S.
11. Make sure the pool is routed back to the firewall from internal networks (and is in the branches' selectors).
12. **Commit.**

## 7. MFA and access control (Entra)
13. **Conditional Access → New policy:** users = `GRP-VPN-Users`, target resources = the GlobalProtect enterprise app, grant = **Require MFA** (optionally a compliant device). Report-only first, then On.

## 8. Test
| Test | Expected |
|---|---|
| Assigned user connects | Browser opens → Entra sign-in → MFA → connected |
| Unassigned user | Entra error AADSTS50105 (not assigned) |
| `show global-protect-gateway current-user` | User listed with a pool IP |
| Split tunnel | Only internal routes in the client's route table |
