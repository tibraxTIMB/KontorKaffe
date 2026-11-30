#!/usr/bin/env bash
# Run interactively in a trusted private terminal, never in Actions or with xtrace.
set +x
set -euo pipefail
umask 077
repo=tibraxTIMB/KontorKaffe
for cmd in gh keytool openssl base64; do
  command -v "$cmd" >/dev/null || { echo "Missing command: $cmd"; exit 1; }
done
# Codespaces' default token may lack permission to manage Actions secrets.
existing="$(gh secret list --repo "$repo" --app actions)" || {
  echo "The current GitHub CLI credential cannot list repository secrets."
  echo "Use a GitHub credential authorized to manage secrets for this repository only."
  exit 1
}
if printf '%s\n' "$existing" | grep -q '^KK_KEYSTORE_B64[[:space:]]'; then
  echo "A signing key already exists. Refusing to replace it."
  exit 1
fi
echo "A new signing identity cannot update an APK signed with an unrelated debug key."
echo "Keep the old app installed and preserve the original private card-sheet PDF."
read -r -p "Type NEW to create a new signing identity (or press Enter to cancel): " answer
[[ "$answer" == NEW ]] || exit 1
dir="$HOME/kontorkaffe-signing-private"
mkdir -p "$dir"
chmod 700 "$dir"
ks="$dir/kontorkaffe.p12"
pwfile="$dir/password.txt"
if [[ -e "$ks" || -e "$pwfile" ]]; then
  echo "Local key material already exists; refusing to overwrite. Restore or reuse it manually."
  exit 1
fi
openssl rand -hex 32 > "$pwfile"
export KK_LOCAL_PASSWORD="$(cat "$pwfile")"
trap 'unset KK_LOCAL_PASSWORD' EXIT
keytool -genkeypair -alias kontorkaffe -keyalg RSA -keysize 3072 -validity 10000 \
  -dname "CN=KontorKaffe Barista" -storetype PKCS12 -keystore "$ks" \
  -storepass:env KK_LOCAL_PASSWORD -keypass:env KK_LOCAL_PASSWORD
echo "Key and password are saved outside the repository: $dir"
echo "Keep a secure independent backup of both before deleting the Codespace."
read -r -p "Type BACKEDUP after creating a secure backup: " answer
[[ "$answer" == BACKEDUP ]] || exit 1
printf '%s' "$KK_LOCAL_PASSWORD" | gh secret set KK_STORE_PASSWORD --repo "$repo"
printf '%s' "$KK_LOCAL_PASSWORD" | gh secret set KK_KEY_PASSWORD --repo "$repo"
printf '%s' kontorkaffe | gh secret set KK_KEY_ALIAS --repo "$repo"
base64 -w0 "$ks" | gh secret set KK_KEYSTORE_B64 --repo "$repo"
gh workflow run signed-apk.yml --repo "$repo" --ref main
echo "Release workflow requested. Check GitHub Actions; no installation has been performed."
