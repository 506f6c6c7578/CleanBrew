#!/bin/zsh
set -euo pipefail

name="Nucleus"
workspace="$(mktemp -d)"
trap 'rm -rf "$workspace"' EXIT

if security find-certificate -c "$name" >/dev/null 2>&1; then
    echo "The certificate $name already exists."
    exit 0
fi

password="$(/usr/bin/openssl rand -hex 24)"
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -days 7300 -nodes \
    -keyout "$workspace/key.pem" -out "$workspace/certificate.pem" -config /dev/stdin 2>/dev/null <<EOF
[req]
distinguished_name = subject
x509_extensions = extensions
prompt = no
[subject]
CN = $name
[extensions]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
/usr/bin/openssl pkcs12 -export -name "$name" -passout "pass:$password" \
    -inkey "$workspace/key.pem" -in "$workspace/certificate.pem" -out "$workspace/identity.p12"
security import "$workspace/identity.p12" -P "$password" -T /usr/bin/codesign >/dev/null

echo "Certificate created. Use it with CODESIGN_IDENTITY=\"$name\"."
