# GlobalProtect client troubleshooting

## Logs
| OS | Location |
|---|---|
| Windows | `C:\Program Files\Palo Alto Networks\GlobalProtect\PanGPS.log` (service), `%LOCALAPPDATA%\Palo Alto Networks\GlobalProtect\PanGPA.log` (app) |
| macOS | `/Library/Logs/PaloAltoNetworks/GlobalProtect/` |
| Any | GlobalProtect app → Settings → Troubleshooting → **Collect Logs** |

## Common messages
| Message | Usual cause | Fix |
|---|---|---|
| "No internet connectivity" / "Could not connect to the GlobalProtect portal" | DNS, TCP 443 blocked, proxy, host-only VM network | Run [`Test-GPConnectivity.ps1`](../scripts/Test-GPConnectivity.ps1) |
| "Valid client certificate is required" | Portal requires a client cert (HIP/cert auth) | Check the portal's client certificate profile |
| SAML window blank or loops | Embedded browser blocked, clock skew | Enable *Use default browser for SAML*; check NTP on firewall and client |
| AADSTS50105 | User not assigned to the enterprise app | Add the user/group in Entra |
| AADSTS50011 | Reply URL mismatch | Reply URL must match the FQDN and port the client uses |
| "Gateway not responding" after portal success | Gateway FQDN/cert mismatch or gateway auth failing | Check gateway cert SAN, gateway auth profile, auth override cookie |
| Connected but nothing works | Split-tunnel routes, security policy, or the pool missing from S2S selectors | `route print` on the client; policy match test on the firewall |
