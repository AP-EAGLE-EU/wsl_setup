@echo off
:: credential_process of the AWS CLI default profile, copied to %USERPROFILE%\.aws by setup.cmd.
:: Prints the IAM access key of the vault %USERPROFILE%\.vault\vault.yaml as the JSON the AWS CLI expects.
:: The key goes from sops to the AWS CLI through standard output: it is never written in clear on a
:: disk. The AWS CLI runs this file outside setup.cmd, so it names the key file of this PC itself: Windows
:: decrypts it (EFS) for this account only. No key in the environment and no key command: sops reads that file.
:: The error output of sops is dropped: sops can quote a value of the vault in it. sops is called by the
:: full path where setup.cmd installs it, as in setup.cmd: another, older sops of the PATH is never used.
set "SOPS_AGE_KEY="
set "SOPS_AGE_KEY_CMD="
set "SOPS_AGE_KEY_FILE=%USERPROFILE%\.vault\age-key.txt"
"%ProgramFiles%\wsl_setup\bin\sops.exe" --decrypt --extract "[\"aws\"][\"default\"]" --output-type json "%USERPROFILE%\.vault\vault.yaml" 2>nul
