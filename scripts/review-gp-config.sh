#!/usr/bin/env bash
# Read-only GlobalProtect review of a PAN-OS XML config export.
# Usage: ./review-gp-config.sh running-config.xml
# Treat the export as a secret: it contains keys and hashes. Delete working copies afterwards.
set -eo pipefail
f="$1"
if [ ! -f "$f" ]; then echo "Usage: $0 running-config.xml"; exit 1; fi
s() { printf '\n===== %s =====\n' "$1"; }

s "Portal / gateway objects";        grep -n -i "global-protect-portal\|global-protect-gateway" "$f" | head -40 || true
s "Auth profiles and SAML IdP";       grep -n -i "authentication-profile\|saml-idp\|allow-list\|sso-url\|entity-id" "$f" | head -40 || true
s "Client IP pools";                  grep -n -i "ip-pool" -A3 "$f" | head -40 || true
s "Split tunnel access routes";       grep -n -i "access-route" -A6 "$f" | head -60 || true
s "DNS for clients";                  grep -n -i "dns-server\|dns-suffix" "$f" | head -20 || true
s "SSL/TLS service profiles";         grep -n -i "ssl-tls-service-profile" -A4 "$f" | head -40 || true
s "Certificate names and expiry";     grep -n -i "common-name\|not-valid-after" "$f" || true
s "Geo / EDL restrictions";           grep -n -i "source-region\|external-list\|geoip" "$f" || echo "none found"
s "Interface management profiles (admin access only, not GP)"; grep -n -i "permitted-ip" -A3 "$f" | head -20 || true
