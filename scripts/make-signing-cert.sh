#!/bin/sh
# One time, for the maintainer: makes a local "dispeek" code signing certificate so rebuilds keep the
# Accessibility permission. Add --upload to also save it as the repository's signing secrets (needs gh).
# Usage: scripts/make-signing-cert.sh [--upload]
set -e
repo=tangheng05/dispeek
dir="$HOME/.dispeek-signing"

[ ! -e "$dir/dispeek.p12" ] || { echo "$dir/dispeek.p12 already exists; a new certificate would drop the Accessibility permission." >&2; exit 1; }
if [ "$1" = "--upload" ]; then
    command -v gh >/dev/null || { echo "Install the GitHub CLI first: brew install gh, then gh auth login" >&2; exit 1; }
fi
mkdir -p "$dir"
chmod 700 "$dir"
cd "$dir"

cat > cert.cnf <<'EOF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = dispeek
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config cert.cnf -keyout key.pem -out cert.pem 2>/dev/null
pass=$(openssl rand -hex 16)
# The older encryption is the one macOS's security tool reads.
openssl pkcs12 -export -inkey key.pem -in cert.pem -name dispeek -out dispeek.p12 -passout "pass:$pass" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1
printf '%s' "$pass" > password.txt
rm key.pem cert.cnf

security import dispeek.p12 -P "$pass" -T /usr/bin/codesign >/dev/null
echo "Imported the dispeek identity. Build with: make app SIGN_IDENTITY=dispeek"

if [ "$1" = "--upload" ]; then
    base64 < dispeek.p12 | gh secret set SIGNING_CERTIFICATE --repo "$repo"
    gh secret set SIGNING_CERTIFICATE_PASSWORD --repo "$repo" < password.txt
    echo "Uploaded the signing secrets."
fi
echo "Back up $dir: losing it means allowing Accessibility again."
