# Certificate renewal without an outage

## A. Portal/gateway TLS certificate (yearly or sooner)
1. 30 days before expiry: generate a CSR on the firewall (**Device → Certificates → Generate**, *Certificate Signing Request*), or import a new cert + key from your CA. CN/SAN must include every portal and gateway FQDN.
2. Import the signed cert with its **full chain** (intermediate CAs too).
3. Edit the **SSL/TLS service profile** used by the portal/gateway → select the new certificate. **Commit** in a quiet window. Existing sessions stay up; new connections use the new cert.
4. Verify from a client: `Test-GPConnectivity.ps1` shows the new expiry date and no name mismatch.
5. Delete or label the old cert after a week (an expired cert left in the store is a renewal trap).

## B. Entra SAML signing certificate (default 3 years)
1. Entra → enterprise app → SAML → *SAML Certificates* → **Add new certificate** (inactive), with a notification email.
2. Download the new certificate (Base64). On the firewall, import it into the cert store and add it to the SAML IdP profile (or re-import fresh metadata after activation).
3. In a quiet window: **Make certificate active** in Entra → immediately commit the updated IdP profile on the firewall.
4. Test sign-in. If it fails, re-activate the old certificate in Entra (it's still there) and investigate.

## C. Calendar it
Add both expiry dates to the monitoring/ticketing system with 60/30/7-day reminders.
