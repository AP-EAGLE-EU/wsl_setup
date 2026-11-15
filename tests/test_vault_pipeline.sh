#!/bin/bash
# Replays the sops and age side of the vault pipeline with the Linux builds of the releases that
# lib/tools/tools.txt pins for the PCs (sops 3.13.3, age 1.3.2). On Windows, EFS encrypts the key file for the
# account; here the key file is a plain file: the test proves the sops and age commands, not the Windows side.
# Usage: test_vault_pipeline.sh <folder holding sops-v3.13.3.linux.amd64 and age/>
# Exit code: the number of failed checks.
set -u
bin="$1"
sops="$bin/sops-v3.13.3.linux.amd64"
keygen="$bin/age/age-keygen"
root="$(mktemp -d)"
# sops also reads the keys.txt of the configuration folder of the user: an empty one here, so that only the
# key files named by the test open the vaults
export XDG_CONFIG_HOME="$root/config"
unset SOPS_AGE_KEY SOPS_AGE_KEY_CMD SOPS_AGE_KEY_FILE
# A profile path with a space and a backslash, like "C:\Users\First Last"
profile="$root/First Last\\x"
vaultdir="$profile/.vault"
vault="$vaultdir/vault.yaml"
key="$vaultdir/age-key.txt"
# The recovery key on a USB key, like "E:\recovery-key.txt"
usb="$root/E\\"
mkdir -p "$vaultdir" "$usb"
fails=0
check() {
    if [ "$1" = "0" ]; then echo "PASS $2"; else echo "FAIL $2"; fails=$((fails + 1)); fi
}

# The key of the PC, written by age-keygen -o into the folder of the vault
"$keygen" -o "$key" 2>/dev/null
grep -q '^AGE-SECRET-KEY-' "$key"; check $? "age-keygen -o writes the key of the PC into its file"
pc_pub="$("$keygen" -y "$key" 2>/dev/null)"
case "$pc_pub" in age1*) check 0 "age-keygen -y reads the public key from the key file" ;; *) check 1 "age-keygen -y reads the public key from the key file" ;; esac

# The recovery key: made on the PC at the first encryption, then moved to the USB key. No public key file is kept:
# the vault names its keys itself
"$keygen" -o "$vaultdir/recovery-key.txt" 2>/dev/null
rec_pub="$("$keygen" -y "$vaultdir/recovery-key.txt" 2>/dev/null)"
case "$rec_pub" in age1*) check 0 "age-keygen -y gives the public recovery key from its file" ;; *) check 1 "age-keygen -y gives the public recovery key from its file" ;; esac
mv "$vaultdir/recovery-key.txt" "$usb/recovery-key.txt"

# The template, filled in by the user
printf 'wsl:\n    root_password: "root-test-value"\n    sysadm00_password: ""\naws:\n    default:\n        Version: 1\n        Region: "eu-west-3"\n' > "$vault"

# filestatus on the clear file, then encryption in place
status_clear="$("$sops" filestatus "$vault" 2>&1)"
echo "     filestatus before: $status_clear"
echo "$status_clear" | grep -Eq 'encrypted.:false'; check $? "filestatus says the filled file is not encrypted"
"$sops" --encrypt --in-place --age "$pc_pub,$rec_pub" "$vault"; check $? "sops --encrypt --in-place for the PC key and the recovery key"
status_enc="$("$sops" filestatus "$vault" 2>&1)"
echo "     filestatus after: $status_enc"
echo "$status_enc" | grep -Eq 'encrypted.:true'; check $? "filestatus says the file is encrypted"
grep -q 'root-test-value' "$vault"; [ $? -ne 0 ]; check $? "no clear value left in the file"
grep -q '^    root_password: ENC\[' "$vault"; check $? "the key names stay readable, the values are ENC[...]"
grep -qF "$rec_pub" "$vault"; check $? "the recovery public key is a recipient of the file"

# No key named: sops cannot open the vault
"$sops" --decrypt "$vault" > /dev/null 2>&1; [ $? -ne 0 ]; check $? "without a key file sops cannot open the vault"

# A consumer reads one value with the key file of the PC, a path holding a space and a backslash
value="$(SOPS_AGE_KEY_FILE="$key" "$sops" --decrypt --extract '["wsl"]["root_password"]' "$vault" 2>&1)"
[ "$value" = "root-test-value" ]; check $? "SOPS_AGE_KEY_FILE with a path holding a space and a backslash opens the vault"

# The key D with the key of the PC: decrypt in place, the user changes a value, encrypt again
SOPS_AGE_KEY_FILE="$key" "$sops" --decrypt --in-place "$vault"; check $? "the key file of the PC decrypts the vault in place"
echo "$("$sops" filestatus "$vault" 2>&1)" | grep -Eq 'encrypted.:false'; check $? "the decrypted vault is seen as not encrypted"
sed -i 's/root-test-value/root-new-value/' "$vault"
"$sops" --encrypt --in-place --age "$pc_pub,$rec_pub" "$vault"; check $? "the changed vault is encrypted again in place"
value2="$(SOPS_AGE_KEY_FILE="$key" "$sops" --decrypt --extract '["wsl"]["root_password"]' "$vault" 2>&1)"
[ "$value2" = "root-new-value" ]; check $? "the new value is in the encrypted vault"
grep -q 'root-new-value' "$vault"; [ $? -ne 0 ]; check $? "no clear value after the new encryption"

# The key of the PC is lost: the key D reads the recovery key from its file on the USB key, the key is never typed.
# The key file of the PC is renamed age-key.lost-1.txt, and the encryption that follows makes a new one.
mv "$key" "$vaultdir/age-key.lost-1.txt"
SOPS_AGE_KEY_FILE="$key" "$sops" --decrypt --in-place "$vault" > /dev/null 2>&1; [ $? -ne 0 ]; check $? "without the key file of the PC the vault stays encrypted"
SOPS_AGE_KEY_FILE="$usb/recovery-key.txt" "$sops" --decrypt --in-place "$vault"; check $? "the file of the recovery key on the USB key decrypts the vault in place"
grep -q 'root-new-value' "$vault"; check $? "the vault decrypted by the recovery key holds the value in clear"
"$keygen" -o "$key" 2>/dev/null
pc2_pub="$("$keygen" -y "$key" 2>/dev/null)"
[ -n "$pc2_pub" ] && [ "$pc2_pub" != "$pc_pub" ]; check $? "a new key of the PC is made"
"$sops" --encrypt --in-place --age "$pc2_pub,$rec_pub" "$vault"; check $? "the vault is encrypted for the new key of the PC and the recovery key"
value3="$(SOPS_AGE_KEY_FILE="$key" "$sops" --decrypt --extract '["wsl"]["root_password"]' "$vault" 2>&1)"
[ "$value3" = "root-new-value" ]; check $? "the new key of the PC opens the vault"
SOPS_AGE_KEY_FILE="$vaultdir/age-key.lost-1.txt" "$sops" --decrypt "$vault" > /dev/null 2>&1; [ $? -ne 0 ]; check $? "the lost key of the PC no longer opens the vault"

# The keys of the vault are fixed: exactly the key of the PC and the recovery key. sops writes one line
# "recipient: age1..." per key; vault.cmd counts them with find /c, looks for a key with findstr, and takes the
# recovery key as the last word of the recipient line that is not the key of the PC.
[ "$(grep -c 'recipient: age1' "$vault")" = "2" ]; check $? "the vault has two recipient lines"
grep -qF "recipient: $pc2_pub" "$vault"; check $? "the key of the PC is a recipient line"
grep -qF "recipient: $rec_pub" "$vault"; check $? "the recovery key is a recipient line"
other="$(grep 'recipient: age1' "$vault" | awk '{print $NF}' | grep -vxF "$pc2_pub")"
[ "$other" = "$rec_pub" ]; check $? "the recipient line that is not the key of the PC gives the recovery key"
# sops 3.13 writes the line without a dash; an older sops wrote "- recipient: age1...": the last word is the key
[ "$(printf '        - recipient: %s\n' "$rec_pub" | awk '{print $NF}')" = "$rec_pub" ]; check $? "the last word of a recipient line of an older sops is the key"
[ "$("$keygen" -y "$usb/recovery-key.txt" 2>/dev/null)" = "$rec_pub" ]; check $? "the file of the recovery key gives a key of the vault"
# The key file of an intruder names no recipient of the vault: vault.cmd refuses it as a recovery key
intruder="$root/intruder.txt"
"$keygen" -o "$intruder" 2>/dev/null
intruder_pub="$("$keygen" -y "$intruder" 2>/dev/null)"
grep -qF "recipient: $intruder_pub" "$vault"; [ $? -ne 0 ]; check $? "the key of an intruder names no recipient of the vault"
# A key added to a vault makes a third recipient line, and a vault for the key of the PC only has one line:
# vault.cmd refuses both
vault2="$profile/.vault2.yaml"
printf 'wsl:\n    root_password: "second-value"\n' > "$vault2"
"$sops" --encrypt --in-place --age "$pc2_pub,$rec_pub" "$vault2"
SOPS_AGE_KEY_FILE="$key" "$sops" --rotate --in-place --add-age "$intruder_pub" "$vault2" > /dev/null 2>&1
[ "$(grep -c 'recipient: age1' "$vault2")" = "3" ]; check $? "a key added to the vault makes a third recipient line"
vault3="$profile/.vault3.yaml"
printf 'wsl:\n    root_password: "third-value"\n' > "$vault3"
"$sops" --encrypt --in-place --age "$pc2_pub" "$vault3"
[ "$(grep -c 'recipient: age1' "$vault3")" = "1" ]; check $? "a vault for the key of the PC only has one recipient line"
value4="$(SOPS_AGE_KEY_FILE="$usb/recovery-key.txt" "$sops" --decrypt --extract '["wsl"]["root_password"]' "$vault2" 2>&1)"
[ "$value4" = "second-value" ]; check $? "the recovery key still opens a vault with a key added"

# setup.cmd sees an encrypted vault by the "sops:" line at the top level, which a clear vault has not
grep -q '^sops:' "$vault2"; check $? "an encrypted vault has a top-level sops: line"
SOPS_AGE_KEY_FILE="$key" "$sops" --decrypt --in-place "$vault"
grep -q '^sops:' "$vault"; [ $? -ne 0 ]; check $? "a decrypted vault has no top-level sops: line"

# A value changed by hand in the encrypted file breaks it: sops refuses the whole file, and its error quotes the
# value. This is why the scripts never show the error output of sops: it would put a secret in the log.
sed -i 's/^    root_password: ENC\[.*\]$/    root_password: "typed-by-hand"/' "$vault2"
error_text="$(SOPS_AGE_KEY_FILE="$usb/recovery-key.txt" "$sops" --decrypt "$vault2" 2>&1 > /dev/null)"; rc=$?
[ $rc -ne 0 ]; check $? "sops refuses a vault with a value changed by hand"
echo "$error_text" | grep -q 'typed-by-hand'; check $? "the error of sops quotes the value changed by hand"

# A vault written again in clear, the sops block gone, is encrypted again like a new one
printf 'wsl:\n    root_password: "rewritten-value"\n' > "$vault2"
echo "$("$sops" filestatus "$vault2" 2>&1)" | grep -Eq 'encrypted.:false'; check $? "a vault written again in clear is seen as not encrypted"

rm -rf "$root"
echo "failures: $fails"
exit $fails
