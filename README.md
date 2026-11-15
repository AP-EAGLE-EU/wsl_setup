# wsl_setup

Install and configure a Windows 11 workstation with one command.

`setup.cmd` reads a list of commands, `commands.lst`. Each entry of the list has an install command and a
verify command. The script runs the verify command first and skips an entry that is already present. So you can run
it again at any time: a second run changes nothing on a workstation that is already installed.

What it installs: WSL 2 with Ubuntu, Docker Desktop and its WSL integration, AWS CLI, VSCodium, Git for Windows, and
the tools of an encrypted vault (sops and age). The secrets (Ubuntu passwords, AWS access key) come from that vault,
`%USERPROFILE%\.vault\vault.yaml`, one per PC. You fill it in once. Then it stays encrypted on the disk, and the secrets
never appear on a command line or in the log.

> **Status**: in test. The known limitations are in [`blueprint.md`](blueprint.md), section 10.

## Contents

- [What it installs](#what-it-installs)
- [How a run works](#how-a-run-works)
- [Requirements](#requirements)
- [First use](#first-use)
- [The vault](#the-vault)
  - [The files of `%USERPROFILE%\.vault`](#the-files-of-userprofilevault)
  - [Change a secret](#change-a-secret)
  - [Security](#security)
  - [The keys of the vault](#the-keys-of-the-vault)
- [Exit codes and log](#exit-codes-and-log)
- [Change the list](#change-the-list)
- [Repository layout](#repository-layout)
- [Files that are not in the repository](#files-that-are-not-in-the-repository)
- [License](#license)

## What it installs

The list has 32 entries in 8 components. The first screen of a run shows the components. You can clear the ones you
do not want.

| # | Component | Needs | What it does |
| --- | --- | --- | --- |
| 1 | WSL 2 | | Enables Virtual Machine Platform and WSL, installs WSL 2 and Ubuntu, upgrades Ubuntu, makes the default user `sysadm00` |
| 2 | Docker Desktop | 1 | Installs Docker Desktop, adds the user to `docker-users`, starts the engine, runs `hello-world` from Windows and from Ubuntu, enables the WSL integration with Ubuntu |
| 3 | AWS CLI | 8 | Installs AWS CLI v2 and sets the default profile: region, and access key read from the vault at each call (`credential_process`) |
| 4 | Ubuntu tools | 1 | Network: `curl wget bind9-dnsutils nmap netcat-openbsd traceroute whois iputils-ping iproute2 net-tools tcpdump openssl ca-certificates`. Development: `git unzip zip jq make build-essential python3-pip python3-venv shellcheck`. System: `htop tmux vim tree rsync lsof gnupg bash-completion` |
| 5 | Ubuntu passwords | 1, 8 | Sets the passwords of `root` and `sysadm00` from the vault, and sets them again when the vault changes |
| 6 | VSCodium | | Installs VSCodium for all users |
| 7 | Git for Windows | | Installs Git for Windows for all users |
| 8 | Vault | | Installs sops and age, makes the random key of this PC (kept by Windows) and the recovery key, encrypts the vault in place |
| | winget | | Always runs. Installs winget (App Installer) from `lib\winget` when Windows does not have it |

An arrow goes from a component to a component that needs it:

```mermaid
flowchart LR
    wsl["1. WSL 2 and Ubuntu"]
    docker["2. Docker Desktop"]
    aws["3. AWS CLI"]
    tools["4. Ubuntu tools"]
    passwords["5. Ubuntu passwords"]
    vscodium["6. VSCodium"]
    git["7. Git for Windows"]
    vault["8. Vault: sops, age, key of the PC"]
    wsl --> docker
    wsl --> tools
    wsl --> passwords
    vault --> passwords
    vault --> aws
```

The script keeps the needs. When you clear a component, the components that need it are cleared too. When you select
a component, the components it needs are selected too.

## How a run works

```mermaid
flowchart TD
    start["setup.cmd in an administrator command prompt"] --> admin{"Administrator?"}
    admin -- no --> stop1["Stop, exit code 1"]
    admin -- yes --> list{"Is commands.lst valid?"}
    list -- no --> stop1
    list -- yes --> screen["Component screen"]
    screen -- "N, or no answer in 5 minutes" --> cancel["Cancelled, exit code 1223"]
    screen -- D --> change["Change a value of the vault: decrypt, edit, encrypt again"]
    change -- "encrypted again" --> screen
    change -- "still in clear" --> fail
    screen -- Y --> next["Next entry"]
    next --> selected{"Component selected?"}
    selected -- no --> next
    selected -- yes --> check{"Verify passes?"}
    check -- yes --> present["Already present, skipped"] --> next
    check -- no --> install["Install"]
    install -- "ACTION lines, code 3001" --> action["Stop: action required, exit code 2"]
    install -- "code 3002" --> ask["Install again in the window: it asks you, for example the path of the recovery key"]
    ask --> verify
    install --> verify{"Verify passes?"}
    verify -- yes --> next
    verify -- no --> fail["Stop: failure, exit code 1"]
    next -- "no entry left" --> summary["Summary, exit code 0, or 3010 when Windows must restart"]
```

Rules of a run:

- The script checks the whole list before the first command. A malformed entry stops the run, and the log gives its
  line number.
- The run stops at the first failure. Fix the cause, then run `setup.cmd` again: the entries that passed are skipped.
- An entry that must ask you something (the path of the recovery key) asks it in the window and the run goes on.
- The script never reads a translated text, so it works on Windows in any language.
- No PowerShell: cmd and the commands of Windows only. Waits use `timeout`. At the end, the window stays open 1
  minute, or 2 minutes after an error.

The first screen looks like this (`setup.cmd /yes` skips it and selects every component):

```text
 :: Components of this run, [X] selected:
 ::   [X] 1. WSL 2: Ubuntu and its user sysadm00
 ::   [X] 2. Docker Desktop and its WSL integration with Ubuntu, needs 1
 ::   [X] 3. AWS CLI and its IAM profile from the vault, needs 8
 ::   [X] 4. Ubuntu tools: network, development, system, needs 1
 ::   [X] 5. Ubuntu passwords of root and sysadm00, from the vault, needs 1 8
 ::   [X] 6. VSCodium
 ::   [X] 7. Git for Windows
 ::   [X] 8. Vault: sops, age, the key of this PC
 ::   [X]    winget (App Installer): always
 :: 1-8: select or clear a component, Y: go on, D: change a value of the vault, N: cancel [1,2,3,4,5,6,7,8,Y,N,D]?
```

When the vault is in clear at the start of a run (after its first fill-in), the screen says so, and component 8 stays
selected: the run encrypts the vault.

## Requirements

- Windows 11 Pro, Enterprise or Education, x64 or ARM64. Windows Home has no EFS, which keeps the key of the PC
  encrypted: the setup stops there.
- A command prompt opened with **Run as administrator**. A 32-bit command prompt works too: `setup.cmd` runs again
  by itself in the 64-bit command prompt, in the same window.
- Hardware virtualization enabled in the firmware, for WSL 2.
- Internet access, for winget, for the GitHub releases of sops and age, and for the Ubuntu packages.
- To run it on several PCs, a shared folder that every PC can read. The script writes nothing there.
- Nothing to do about sops and age: the setup downloads `sops.exe` and `age-keygen.exe` from the GitHub releases of
  their projects, checks them against the SHA256 of `lib\tools\tools.txt`, copies them into
  `%ProgramFiles%\wsl_setup\bin`, and always calls them by that full path. They are 64-bit programs: they go to
  `Program Files`, never to `Program Files (x86)`, which Windows keeps for 32-bit programs. winget does not install
  them. Another copy elsewhere in your PATH, even an older one, or a copy that winget installed earlier, is left alone
  and never used.
- `setup.cmd` runs in the window you start it from, in green from start to end. It changes neither the font nor the
  code page of the window. When a program it runs (`wsl.exe`, sops) switches the console to another code page, the
  run puts the first one back at once and the log names the entry. If the text looks bold, set the font of the
  window: right-click its title bar, Properties, Font, Consolas.

## First use

On each PC:

1. Copy the repository to a folder of the PC or to a shared folder, for example `\\server\share\wsl_setup`.
2. Open a command prompt with **Run as administrator**.
3. Go to the folder: `pushd \\server\share\wsl_setup`. For a network folder, use `pushd`: `cd` cannot use a network path.
4. Type `setup.cmd`. Read the screen, clear the components you do not want, then type `Y`.
5. The run stops with **ACTION REQUIRED**: it has copied the template of the vault to `%USERPROFILE%\.vault\vault.yaml`.
   Fill in its values, then type `setup.cmd` again.
6. The run encrypts the vault in place and stops with **ACTION REQUIRED**: it has made the recovery key,
   `%USERPROFILE%\.vault\recovery-key.txt`. Copy that file to a USB key or a password manager, delete it from the PC,
   then type `setup.cmd` again.
7. The run goes to the end.
8. After the entry that adds you to `docker-users`, sign out of Windows and sign in again.

The setup reads one file only, `%USERPROFILE%\.vault\vault.yaml`. While it is in clear with every value empty, the
run does not encrypt it and asks you to fill it in.

To change a secret later, see [Change a secret](#change-a-secret).

## The vault

The vault is `%USERPROFILE%\.vault\vault.yaml`, one per PC. It uses [sops](https://github.com/getsops/sops) with
[age](https://github.com/FiloSottile/age) keys. You never type a key: the script draws both keys at random with
`age-keygen`.

- **The key of the PC** opens the vault every day. It is `%USERPROFILE%\.vault\age-key.txt`, which Windows encrypts
  (EFS) for your account: only your Windows account, on this PC, can read it. sops reads that file.
- **The recovery key** opens the vault when the key of the PC is lost, for example after a new install of Windows.
  You keep `recovery-key.txt` off the PC: a USB key, a password manager. The menu key D reads it from its file when
  the key of the PC does not open the vault (see below): you type its path, never the key.
- **The vault** is in clear only between your fill-in and the next run. Then sops encrypts it in place: the key names
  stay readable, and each value becomes `ENC[...]`.
- **A secret** goes from `sops --decrypt` to its consumer through a pipe: `chpasswd` in Ubuntu, `credential_process`
  for the AWS CLI. An empty value is never applied.

```mermaid
sequenceDiagram
    participant U as User
    participant S as setup.cmd
    participant W as Windows EFS
    participant V as vault.yaml
    S->>W: Mark the folder of the vault: its new files are encrypted
    S->>W: age-keygen writes the random key of the PC there, encrypted for this Windows account
    S->>V: Copy the template
    S-->>U: ACTION REQUIRED, fill in vault.yaml
    U->>V: Types the passwords and the tokens
    U->>S: Runs setup.cmd again
    S->>S: age-keygen draws the random recovery key, in recovery-key.txt
    S->>V: sops encrypts in place, for the PC key and the recovery key
    S-->>U: ACTION REQUIRED, put recovery-key.txt away, off the PC
    U->>S: Runs setup.cmd again
    W->>S: Gives the private key of the PC back, to this account only
    S->>V: sops decrypts one value, through a pipe to its consumer
```

A copy of the encrypted vault does not open on another PC: it opens only with the keys it was encrypted for.

### The files of `%USERPROFILE%\.vault`

| File | What it is | What you do |
| --- | --- | --- |
| `vault.yaml` | The vault: your secrets, encrypted by sops for two keys only, the key of the PC and the recovery key | Nothing. To change a value, use the key D. Never edit it while it is encrypted |
| `age-key.txt` | The key of the PC. It opens the vault at each run, and Windows encrypts it for your account (EFS) | Nothing. Do not copy, move or delete it. A copy is useless on another PC or another account, and if it is lost, the recovery key replaces it |
| `recovery-key.txt` | The private recovery key, made at the first encryption of the vault, there only until your copy | Copy it to a USB key or a password manager, then delete it from the PC. The next run checks that it is gone |
| `age-key.lost-<n>.txt` | A former key of the PC, set aside while the recovery key opens the vault | Nothing. The encryption that follows deletes it, once the vault opens with the new key of the PC |

Your only backup is the recovery key, off the PC. It opens the vault and every former copy of it.

### Change a secret

Changing a password is the key **D** of the menu of `setup.cmd`, in a command prompt opened with **Run as
administrator**:

1. Type `setup.cmd`, then **D** on the component screen. The screen explains the four steps below.
2. The script decrypts `%USERPROFILE%\.vault\vault.yaml` in place and shows **VAULT IN CLEAR**.
3. Open that file with any editor, Notepad included. Change the values, save, and close the file and the editor.
4. Press a key in the window of `setup.cmd`. The script encrypts the vault again at once, checks it, and shows the
   menu again.
5. Type **Y**: the run applies the new values. An Ubuntu password that differs from the vault is set again. The AWS
   CLI reads the vault at each call, so a new access key works at once. **N** ends the run without applying them.

The vault is in clear only between steps 2 and 4. If the script cannot encrypt it again, it stops with
**the vault is STILL IN CLEAR**, and the next run of `setup.cmd` encrypts it: at its start, the screen shows that the
vault is in clear, and component 8 stays selected.

To decrypt, the key D takes the first key that opens the vault:

| Order | Key | When |
| --- | --- | --- |
| 1 | The key of the PC (`age-key.txt`) | Every day. Nothing to type |
| 2 | `%USERPROFILE%\.vault\recovery-key.txt` | The key of the PC is lost, and you put the recovery key back on the PC |
| 3 | The file of the recovery key on a USB key, for example `E:\recovery-key.txt` | The key of the PC is lost, and `recovery-key.txt` is not on the PC. You type the path of the file, never the key |

The file of the recovery key must give one of the two keys of the vault: another key file is refused, and the vault
stays encrypted. When the recovery key opens the vault, the key of the PC that did not open it is renamed
`age-key.lost-<n>.txt`, and the encryption of step 4 makes a new key of the PC, then deletes the renamed key once the
vault opens with the new one. If you put `recovery-key.txt` back on the PC for this, the next run asks you to put it
away again.

The encryption after the key D keeps the recovery key of the vault. If that encryption fails, the vault stays in clear,
and the next run encrypts it with a new recovery key: it asks you to put the new `recovery-key.txt` away, and the
former one no longer opens the vault.

When the key of the PC does not open the vault during a run (for example after you restored the vault on a new
install of Windows), entry 14 asks, in the window, for the path of `recovery-key.txt` (plug in the USB key that holds
it), opens the vault with it, encrypts it again for a new key of the PC, and goes on. With `/yes` the run cannot ask:
it ends on ACTION REQUIRED, run it again without `/yes`.

```mermaid
sequenceDiagram
    participant U as User
    participant S as setup.cmd
    participant V as vault.yaml
    U->>S: setup.cmd, then D in the menu
    S->>V: sops decrypts in place with the key of the PC
    Note over S,V: Key of the PC lost? the file of the recovery key, on the PC or on a USB key
    S-->>U: VAULT IN CLEAR, change the values, then press a key
    U->>V: Changes the passwords with any editor, saves, closes the editor
    U->>S: Presses a key
    S->>V: sops encrypts in place again, for the PC key and the recovery key
    S-->>U: The menu again
    U->>S: Y
    S->>S: Sets the new Ubuntu passwords with chpasswd
```

Never change a value of the encrypted file without the key D: sops then refuses the whole file, and no key opens it.
To start again from the template, delete `%USERPROFILE%\.vault\vault.yaml` and run `setup.cmd`: it asks for every value.

### Security

The vault holds the passwords and keys of the PC. The setup protects them this way:

| What | How |
| --- | --- |
| The values of the vault on the disk | Encrypted by sops (age), except between the first fill-in and the next run, and during a change with the key D |
| The key that opens the vault | Random, encrypted by Windows (EFS) for your Windows account: a copy of the file is useless on another account or another PC |
| The keys of the vault | Exactly two: the key of the PC and the recovery key. The vault names them itself: no file on the PC holds a public key that someone could replace. The setup never adds a key to the vault: a vault with a third key stops the run, and the vault is not changed |
| The former keys | A key that no longer opens the vault is deleted as soon as the vault opens with the key that replaces it: no unused private key stays on the disk |
| The files of the vault | `%USERPROFILE%\.vault\vault.yaml` and the folder `%USERPROFILE%\.vault` give access to your account and SYSTEM only, with inheritance cut. Each run checks it |
| The log and the console | No value of the vault: a secret goes to its consumer through a pipe, and the error messages of sops, which can quote a value, are never shown |
| The recovery key | Off the PC. sops reads it from its file: you type its path, never the key, so it is never on the screen |
| A vault left in clear | Shown at the start of the next run, which encrypts it. A run that fails or stops on an action says so in its last block |
| Each change | An event in the Windows Application log, source `Win11Setup`: 5 when the vault is decrypted, 6 when it is encrypted again |
| The programs that read the vault | `sops.exe` and `age-keygen.exe` come from the releases of their projects, pinned by SHA256 in `lib\tools\tools.txt`, in `%ProgramFiles%\wsl_setup\bin`, where only an administrator can write. Each run checks their SHA256 and installs a replaced program again. No sops of the PATH is used |

What the setup does not protect against:

- A program that runs in your Windows session: it can read what you can read, the key of the PC included.
- An administrator of the PC: an administrator can take the ownership of any file.
- The traces of the clear file: a deleted or rewritten file can stay on the disk. Turn BitLocker on.
- The copies that an editor keeps: some editors save the files they open, to restore them later. Close the file and
  the editor before you press the key.
- A command prompt opened with the account of another administrator: the vault and its key then go to the profile of
  that account. Open the prompt with your own account.

### The keys of the vault

The keys of the vault are in [`templates/vault.template.yaml`](templates/vault.template.yaml):

| Key | Content |
| --- | --- |
| `wsl.root_password` | Password of the Ubuntu `root` user |
| `wsl.sysadm00_password` | Password of `sysadm00` |
| `aws.default.Version` | `1`, the format that `credential_process` requires |
| `aws.default.IAMUser` | Name of the IAM user that owns the access key, checked with `aws sts get-caller-identity` |
| `aws.default.AccessKeyId` | Identifier of the IAM access key |
| `aws.default.SecretAccessKey` | Secret of the IAM access key |
| `aws.default.Region` | Default region of the AWS profile |

Never put a real value in the template.

## Exit codes and log

| Exit code | Meaning |
| --- | --- |
| 0 | Every selected entry is present |
| 1 | Failure. The console and the log name the entry |
| 2 | Action required. The console shows the `ACTION:` lines. Do the action, then run `setup.cmd` again |
| 1223 | Cancelled on the first screen, before any entry ran |
| 3010 | Restart Windows, then run `setup.cmd` again |

Each run writes `%SystemDrive%\log\setup_<yyyyMMdd_HHmmss>.log`, named after its start, usually in `C:\log`. When the
short date format of Windows cannot be read, the name is a run number instead, `setup_<nnnn>.log`. Its header gives
the date and time of the start. It holds every command, its output and
its exit code, never a value of the vault. It also writes events of source `Win11Setup` in the Windows Application
log: 1 success, 2 restart, 3 action required, 4 cancelled, 5 vault decrypted for a change, 6 vault encrypted again,
999 error.

## Change the list

An entry is three lines: the label, the install command, the verify command. The label starts with the key of its
component. For example, the Git entry:

```text
[git] Install Git for Windows (machine-wide, in %ProgramFiles%\Git)
winget install --id Git.Git --exact --source winget --scope machine --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
"%ProgramFiles%\Git\cmd\git.exe" --version
```

Rules for an entry:

- The verify command must only read the state of the system. It runs before and after the install, and exit code 0
  means "present".
- Each command runs through `cmd /c` with an empty standard input. `%VARIABLES%`, pipes and `&&` work. A command that
  waits for an answer fails instead of hanging.
- An install that needs the user prints lines that start with `ACTION:` and exits with code 3001.
- Do not use `!` or `^`: the script reads the list with delayed expansion, which removes them.
- Save `commands.lst`, `setup.cmd` and the `.cmd` files in UTF-8 without BOM, with CRLF line endings. With LF line
  endings, `cmd` skips lines.

To add a component, add a line `#@component <key> <needs, comma separated, or -> <label>` in the header of
`commands.lst`. The screen shows the components in the order of these lines, 9 at most.

To add an Ubuntu tool, add its package name to the install line and to the verify line of its group.

To add a secret, add a key to the template and, with the key D, to the vault of each PC. Then add an entry that reads
it with `"%SOPS_EXE%" --decrypt --extract "[\"<section>\"][\"<key>\"]" "%SETUP_VAULT%" 2>nul` and a pipe to its consumer. Keep
the `2>nul`: the error output of sops can quote a value of the vault, and the output of every entry goes to the log.

How every part works, in enough detail to build it again, and how to test a new build: [`blueprint.md`](blueprint.md).

## Repository layout

```text
wsl_setup/
├── setup.cmd                        the engine: log, checks, list reader, runner, waits, menu key D
├── commands.lst                     the 32 entries and the 8 components
├── blueprint.md                     how it works, tests, limitations
├── LICENSE                          MIT
├── .gitattributes                   CRLF for the files that cmd reads, LF for the others
├── .gitignore                       an old vault folder, the logs, the App Installer packages
├── tests/test_vault_pipeline.sh     replays the sops and age commands of the vault on Linux
├── lib/
│   ├── winget/                      SHA256 files of App Installer, for a PC without winget (see below)
│   ├── tools/                       tool.cmd and tools.txt: sops and age-keygen from their releases, pinned by SHA256
│   ├── wsl/default_user.sh          makes the default Ubuntu user
│   ├── docker/dd_wsl_integration.py adds Ubuntu to the WSL integration of Docker Desktop
│   ├── aws/                         credential_process and the checks of the AWS profile
│   └── vault/                       vault.cmd: the folder under EFS, the key of the PC, the recovery key, encryption, check, change
└── templates/
    └── vault.template.yaml          the keys of the vault, with empty values
```

## Files that are not in the repository

**The vault.** Each PC keeps its vault in its profile: `%USERPROFILE%\.vault\vault.yaml` (encrypted), and in
`%USERPROFILE%\.vault` the key of the PC (`age-key.txt`, encrypted by Windows with EFS). Only your account and SYSTEM
can open them. What each file is and what you do with it:
[The files of `%USERPROFILE%\.vault`](#the-files-of-userprofilevault).
Nothing of the vault goes to the repository or to the shared folder.

**App Installer.** Windows 11 has winget, so the first entry is skipped on most PCs. A PC without winget (Windows
Sandbox, for example) needs the App Installer packages in `lib\winget`. The bundle is 217 MB, more than the 100 MB that
GitHub accepts for a file. The repository holds only their SHA256 files (`.txt`) and the list of dependencies
(`.json`). Download the packages from the
[winget-cli release v1.29.380](https://github.com/microsoft/winget-cli/releases/tag/v1.29.380):

1. Put `Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle` in `lib\winget`.
2. Download `DesktopAppInstaller_Dependencies.zip`. Extract its folders `x64` and `arm64` into `lib\winget`.
3. Check the two downloads against the SHA256 files of `lib\winget`: `certutil -hashfile <file> SHA256` must give the
   value of `Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.txt` for the bundle, and the value of
   `DesktopAppInstaller_Dependencies.txt` for the zip file.

## License

MIT, see the file [`LICENSE`](LICENSE). Co-written with an AI assistant.
