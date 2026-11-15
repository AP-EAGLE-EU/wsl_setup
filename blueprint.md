# Blueprint: wsl_setup, how it works

**License**: MIT, see the file `LICENSE`
**Authors**: co-written with an AI assistant

This document describes how the setup works, in enough detail to build it again: the files, the format of the list,
the algorithm of the engine, the contract of each script, the vault and its security, and the tests that prove a new
build.

---

## 1. OVERVIEW

### 1.1 What it does

`setup.cmd` installs and configures a Windows 11 workstation (x64 or ARM64) from an administrator command prompt:
winget, WSL 2, Ubuntu (upgrade, tools, the user sysadm00, the passwords of root and sysadm00), Docker Desktop and its
WSL integration with Ubuntu, VSCodium, Git for Windows, the AWS CLI v2 with an IAM profile, sops and age-keygen. The
secrets come from a vault, `%USERPROFILE%\.vault\vault.yaml`, encrypted in place by sops for a key that Windows
encrypts for the account of the user (EFS) and for a recovery key kept off the PC. The setup needs Windows Pro,
Enterprise or Education: Windows Home has no EFS.

### 1.2 Rules that every part follows

- **Verify first.** Each step has a check. The check runs first, and the step runs only when the check fails. After
  the step, the check runs again and must pass. A second run on a workstation that is ready changes nothing.
- **Stop at the first failure.** The run never goes on after a step that failed.
- **No secret in clear** on a command line, in the log, or on the disk after the first run. A secret goes from sops
  to its consumer through a pipe.
- **No translated text is read.** The scripts read exit codes, security identifiers, file contents and fixed
  outputs, never a message that Windows translates.
- **No PowerShell, no compiled code.** On Windows, the scripts are `.cmd` files that run cmd and the commands of
  Windows: `certutil`, `tar`, `curl`, `robocopy`, `dism`, `icacls`, `cipher`, `reg`, `whoami`, `net`, `timeout`,
  `findstr`, `find`, `fc`, `fltmc`, `choice`, `chcp`, `eventcreate`, `tasklist` and `taskkill`, then `winget`, `wsl`
  and the programs that the entries install. Inside Ubuntu, the helpers are a POSIX `sh` script and a Python 3 script
  (§4.5, §4.6).
- **Programs by full path.** sops and age-keygen are always called by their full path, never by name. `tool.cmd`
  calls `certutil`, `curl`, `tar` and `robocopy` by their full path, `vault.cmd` calls `cipher` and `icacls` by their
  full path, and `setup.cmd` calls `findstr` and `reg` by their full path in `:stamp`, `:next_number`, `:scan_list` and
  `:refresh_path`. The other calls use the name: `findstr` in `:vault_state`, `vault.cmd`, `aws-profile.cmd` and
  `commands.lst`, and `reg`, `find` and `whoami` in `vault.cmd`.
- **No timer through the network.** `setup.cmd` waits with `timeout` (`:sleep`). A command of the list waits with
  `sleep` inside Ubuntu (entry 27), and `tool.cmd` with the wait of `robocopy` between two tries. A wait is never a
  `ping` loop.

### 1.3 Architecture

```mermaid
flowchart LR
    U[Administrator prompt] --> S[setup.cmd]
    S -->|reads and validates| L[commands.lst]
    S -->|for each entry: cmd /d /s /c| E[verify, install, verify]
    E --> W[winget, dism, wsl, docker, aws]
    E --> H[lib helpers]
    H --> T[lib/tools/tool.cmd]
    H --> V[lib/vault/vault.cmd]
    H --> A[lib/aws/*.cmd]
    H --> X[lib/wsl, lib/docker]
    V --> K[(%USERPROFILE%\.vault)]
    S --> G[(%SystemDrive%\log\setup_*.log)]
    S --> N[(Application event log)]
```

`setup.cmd` holds the engine only: it reads the list, runs each entry and reports. What is installed and how it is
checked lives in `commands.lst`. A logic that one command line cannot express lives in a helper of `lib\`.

### 1.4 Files of the repository

| File | Role | Line endings |
| --- | --- | --- |
| `setup.cmd` | The engine (§3) | CRLF |
| `commands.lst` | The 32 entries and the 8 components (§2) | CRLF |
| `lib\tools\tool.cmd`, `lib\tools\tools.txt` | Install and check a program from the release file of its project, pinned by SHA256 (§4.1) | CRLF |
| `lib\vault\vault.cmd` | The vault in nine modes, the key of the PC under EFS (§4.2, §4.3) | CRLF |
| `lib\aws\aws-credentials.cmd`, `lib\aws\aws-profile.cmd` | The `credential_process` and the profile checks of the AWS CLI (§4.4) | CRLF |
| `lib\wsl\default_user.sh` | The default user of Ubuntu (§4.5) | LF |
| `lib\docker\dd_wsl_integration.py` | The WSL integration in the Docker Desktop settings (§4.6) | LF |
| `lib\winget\` | App Installer v1.29.380 (`.msixbundle` and its dependencies in `x64\` and `arm64\`) for a PC without winget, with the published SHA256 files | binary |
| `templates\vault.template.yaml` | The template of the vault: the keys, with empty values | LF |
| `tests\test_vault_pipeline.sh` | Replays the sops and age commands of the vault on Linux (§8.1) | LF |
| `.gitattributes` | CRLF for the files that cmd reads (`*.cmd`, `commands.lst`, `lib/tools/tools.txt`): with LF, cmd skips lines. LF for `*.sh`, `*.py`, `*.yaml`, `*.md`. The `.txt` and `.json` files of `lib/winget` stay byte for byte | LF |
| `.gitignore` | Keeps out the folder `vault/` at the root of the repository, the logs `setup_*.log`, the `*.out` files, the App Installer packages (`lib/winget/*.msixbundle`, `lib/winget/*.zip`, `lib/winget/x64/`, `arm64/`, `x86/`) and `__pycache__/` | LF |
| `README.md`, `LICENSE`, `blueprint.md` | The user guide, the MIT license, this specification | LF |

### 1.5 Files on the PC

| Location | Content |
| --- | --- |
| `%USERPROFILE%\.vault\` | The folder of the vault: this user and SYSTEM only, and Windows encrypts every file created in it (EFS) |
| `%USERPROFILE%\.vault\vault.yaml` | The vault (§5). sops encrypts its values |
| `%USERPROFILE%\.vault\age-key.txt` | The private key of the PC, an age key file encrypted by EFS for this account |
| `%USERPROFILE%\.vault\recovery-key.txt` | The private recovery key, made by the first encryption of the vault (§4.2), only until the user moves it off the PC |
| `%USERPROFILE%\.vault\age-key.lost-<n>.txt` | A key of the PC that no longer opened the vault, renamed during a recovery. The next encryption that succeeds deletes it, once the vault opens with the new key of the PC (§4.2) |
| `%USERPROFILE%\.vault\age-key.dpapi.unread` | The key of a former version that PowerShell kept with DPAPI, renamed: cmd cannot read it. Deleted like `age-key.lost-<n>.txt` |
| `%USERPROFILE%\.vault\recovery.pub` | Only on a PC of a former version: its public recovery key. The vault now names its two keys itself, and the next encryption that succeeds deletes this file, like `age-key.lost-<n>.txt` |
| `%USERPROFILE%\.vault\keys.txt` | The key file of an older version: the mode `key` converts it to `age-key.txt`, then deletes it (§4.2) |
| `%USERPROFILE%\.vault\efs-check.tmp` | The probe file of `:efs_probe`, deleted at once (§4.3) |
| `%ProgramFiles%\wsl_setup\bin\sops.exe`, `age-keygen.exe` | The pinned programs. Only an administrator can write there. They are 64-bit programs (x64 or arm64), so they go to `Program Files`, never to `Program Files (x86)`, which Windows keeps for 32-bit programs |
| `%USERPROFILE%\.aws\aws-credentials.cmd` | The `credential_process` of the default AWS profile |
| `%USERPROFILE%\.aws\setup-vault.yaml` | A copy of the vault of a former version: entry 32 deletes it |
| `%SystemDrive%\log\setup_<yyyyMMdd_HHmmss>.log` | The log of each run, named after its start; `setup_<nnnn>.log` when the date of the regional settings cannot be read (§3.1). `setup` is the name of the script (`%~n0`) |
| `%TEMP%\setup_<run id>.out` | The output of the current command, deleted after it is copied to the log. `<run id>` is the one of the log: the stamp or the run number |
| `%TEMP%\wsl_setup_<tool>\` | The work folder of `tool.cmd install`, deleted after the install (§4.1) |

---

## 2. THE LIST `commands.lst`

### 2.1 Format

- The file is UTF-8 without BOM, with CRLF line endings. A line is read whole, then trimmed of its leading and
  trailing spaces.
- A line that starts with `#` is a comment. A blank line or a comment ends the current entry.
- An **entry** is 3 consecutive lines: the label, the install command, the verify command. An entry with fewer or
  more lines is an error of the whole list, reported with its line number before anything runs.
- A **component** line declares a component: `#@component <key> <needs> <label>`. `<needs>` is a comma-separated list
  of other keys, or `-`. The components are numbered 1, 2, 3... in the order of their lines, 9 at most, because the
  menu has one digit per component. Every key of `<needs>` must be declared. A key is declared once. Keys are compared
  without case. A `#@component` line must come before the first entry whose label uses its key; a key of `<needs>` can
  name a component that is declared further down.
- Each label starts with `[<key>]` of a declared component, or with `[base]` for an entry that always runs.
- Each command runs through `cmd /d /s /c "<command>"`, with an empty standard input. `%VARIABLES%`, pipes, `&&` and
  `||` work. A command that waits for an answer fails instead of hanging.
- A command that starts with `:` calls an internal step of the engine: `:wait_engine` or
  `:wait_integration <distribution>` (§3.7).
- `!` and `^` are forbidden: the engine reads the file with delayed expansion, which removes them.

**The messages protocol.** A command prints lines that start with `ERROR:` for a failure, and lines that start with
`ACTION:` when the user must act. An install that waits for the user prints its `ACTION:` lines and exits with code
`3001`. An install that must ask the user something in the window (the path of the file of the recovery key) exits
with code `3002`: the engine runs it again at once with the window as its input and output and `SETUP_CONSOLE=1`
(§3.6). The engine shows the `ERROR:` and `ACTION:` lines of a failed install or verify on the console. Every other
line goes to the log only.

### 2.2 Components

| # | Key | Component | Needs | Entries |
| --- | --- | --- | --- | --- |
| 1 | `wsl` | WSL 2: Ubuntu and its user sysadm00 | none | 2, 3, 4, 15, 16, 20 |
| 2 | `docker` | Docker Desktop and its WSL integration with Ubuntu | 1 | 5, 23 to 30 |
| 3 | `aws` | AWS CLI and its IAM profile from the vault | 8 | 8, 31, 32 |
| 4 | `tools` | Ubuntu tools: network, development, system | 1 | 17, 18, 19 |
| 5 | `passwords` | Ubuntu passwords of root and sysadm00, from the vault | 1, 8 | 21, 22 |
| 6 | `vscodium` | VSCodium | none | 6 |
| 7 | `git` | Git for Windows | none | 7 |
| 8 | `vault` | Vault: sops, age, the key of this PC | none | 9 to 14 |
| | `base` | winget (App Installer), always | | 1 |

### 2.3 The 32 entries

| # | Line | Install | Verify |
| --- | --- | --- | --- |
| 1 | 45 | `dism.exe /online /add-provisionedappxpackage` of `lib\winget\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle`, with the three `.appx` of `lib\winget\<SETUP_ARCH>` as `/dependencypackagepath`, `/skiplicense /region:all /norestart`. Windows registers a provisioned app for the user at the next sign-in only: `ACTION:` to sign out and in, exit 3001 | `winget --version` |
| 2 | 53 | `dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart` | `dism.exe /online /english /get-featureinfo` prints a line that starts with `State : Enable` (`Enabled` or `Enable Pending`) |
| 3 | 57 | Same for `Microsoft-Windows-Subsystem-Linux` | Same |
| 4 | 61 | `winget install --id Microsoft.WSL --exact --source winget --silent` (and the agreements switches) | `wsl --version` |
| 5 | 69 | `winget install --id Docker.DockerDesktop ...` | `docker --version` |
| 6 | 73 | `winget install --id VSCodium.VSCodium ... --scope machine` | `codium --version` |
| 7 | 77 | `winget install --id Git.Git ... --scope machine` | `"%ProgramFiles%\Git\cmd\git.exe" --version` |
| 8 | 81 | `winget install --id Amazon.AWSCLI ... --scope machine` | `aws --version` |
| 9 | 91 | `tool.cmd install sops` | `tool.cmd check sops`, then `"%SOPS_EXE%" --version` |
| 10 | 95 | `tool.cmd install age` | `tool.cmd check age`, then `"%AGE_KEYGEN_EXE%" -version` |
| 11 | 104 | `vault.cmd folder` | `vault.cmd folder-check` |
| 12 | 108 | `vault.cmd key` | `vault.cmd key-check` |
| 13 | 112 | `vault.cmd recovery`: while `recovery-key.txt` (made by the first encryption, entry 14) is in the folder, `ACTION:` to put it off the PC, exit 3001 | `vault.cmd recovery-check`: `recovery-key.txt` is not in the folder |
| 14 | 116 | `vault.cmd encrypt` | `vault.cmd check` |
| 15 | 124 | `wsl --install --distribution Ubuntu --no-launch` | `wsl -d Ubuntu -u root -e true` |
| 16 | 128 | As root in Ubuntu: `apt-get update`, `apt-get upgrade` (non-interactive, keep the existing configuration files), `apt-get install python3` | python3 present (else exit 3), `apt-get update -qq` passes (else 2), `apt-get -s upgrade` passes (else 2) and its output holds no `Inst ` (else 1) |
| 17 | 138 | As root in Ubuntu: `apt-get update -qq`, then `apt-get -y install curl wget bind9-dnsutils nmap netcat-openbsd traceroute whois iputils-ping iproute2 net-tools tcpdump openssl ca-certificates` (non-interactive) | `dpkg -s` of each name. The first one absent prints `ERROR: missing package <name>` and exits 1 |
| 18 | 142 | Same, with `git unzip zip jq make build-essential python3-pip python3-venv shellcheck` | Same |
| 19 | 146 | Same, with `htop tmux vim tree rsync lsof gnupg bash-completion` | Same |
| 20 | 150 | `default_user.sh apply sysadm00`, then `wsl --terminate Ubuntu` | `default_user.sh check sysadm00` |
| 21 | 158 | `sops --extract ["wsl"]["root_password"]` piped into a perl program in Ubuntu that runs `chpasswd` (§4.7) | The same value piped into a perl program that compares it with `/etc/shadow` (§4.7) |
| 22 | 162 | Same for `sysadm00_password` and the user sysadm00 | Same |
| 23 | 170 | `net localgroup docker-users "%USERNAME%" /add` | `net localgroup docker-users` lists a line that is exactly `%USERNAME%` or `%USERDOMAIN%\%USERNAME%` (`findstr /x /i /l`): the member names are not translated |
| 24 | 174 | `docker desktop start --detach` | The process `Docker Desktop.exe` runs (`tasklist`) |
| 25 | 178 | `:wait_engine` | `docker info --format "Server ..."` |
| 26 | 182 | `docker pull hello-world` | `docker run --rm hello-world` prints "Hello from Docker" |
| 27 | 186 | `docker desktop stop` (or `taskkill` of `Docker Desktop.exe`), `wsl -d Ubuntu -e sleep 5` (the command has no console input for `timeout`), `dd_wsl_integration.py apply`, `wsl --terminate Ubuntu`, `docker desktop start --detach` | `dd_wsl_integration.py check` |
| 28 | 190 | `:wait_engine` | `docker info --format "Server ..."` |
| 29 | 194 | `:wait_integration Ubuntu` | `docker --version` and `docker info` inside Ubuntu |
| 30 | 198 | `docker pull hello-world` inside Ubuntu, as sysadm00 | `docker run --rm hello-world` inside Ubuntu prints "Hello from Docker" |
| 31 | 206 | `aws-profile.cmd region-apply` | `aws-profile.cmd region-check` |
| 32 | 210 | `md "%USERPROFILE%\.aws"`, `del "%USERPROFILE%\.aws\setup-vault.yaml"` (a copy of the vault of a former version), `copy /y` of `aws-credentials.cmd` into `%USERPROFILE%\.aws`, then `aws configure set credential_process "<that path>"` | The copy equals the file of the repository (`fc /b`), `aws configure get credential_process` answers, and `aws-profile.cmd identity-check` passes |

To add an Ubuntu tool, add its package name to the install line AND to the verify line of its group. The name must
be a real package: `apt-get install` accepts a virtual name and installs the package that provides it, but `dpkg -s`
does not know that name. In Ubuntu 26.04, `dnsutils` is a virtual name, provided by `bind9-dnsutils`.

---

## 3. THE ENGINE `setup.cmd`

### 3.1 Start (`:parm`)

The script runs with `setlocal EnableDelayedExpansion EnableExtensions`. Before anything else, it makes sure that it
runs in the 64-bit `cmd.exe`. A 32-bit `cmd.exe` (`%SystemRoot%\SysWOW64\cmd.exe`, or one that a 32-bit program opens)
reads `%ProgramFiles%` as `Program Files (x86)` and `%SystemRoot%\System32` as `SysWOW64`: the programs would go to
the wrong folder, and the checks of Git and Docker Desktop would fail. Only a 32-bit program sees the alias
`%SystemRoot%\Sysnative` of the real `System32`. When `%SystemRoot%\Sysnative\cmd.exe` exists, the script prints
`32-bit command prompt: setup.cmd runs again in the 64-bit command prompt`, runs
`"%SystemRoot%\Sysnative\cmd.exe" /d /c ""<full path of setup.cmd>" <arguments>"` in the same window, and exits with
the exit code of that run. The 64-bit `cmd.exe` does not see `Sysnative`, so it does not run again.

Then it sets:

- the variables of §7.1 for the commands of the list.
- `_assume_yes` when the first argument is `/yes`.
- the run id, which names the log: the start of the run as `yyyyMMdd_HHmmss` (`:stamp`), so that the names sort by
  date on every PC. cmd gives the date only as the regional settings show it, in `%DATE%` (`28/10/2026`,
  `Wed 10/28/2026`, `2026-10-28`). `:stamp` reads the short date format of the user, `sShortDate` of
  `HKCU\Control Panel\International` (`reg query`), keeps the order of its first `d`, `M` and `y`, splits `%DATE%` on
  `/`, `.`, `-`, `,` and spaces, keeps the words that are numbers (a day name such as `Wed` is skipped), and takes the
  three numbers in that order. It pads the day and the month to two digits and writes `20` before a two-digit year.
  The first three numbers of `%TIME%` (split on `:`, `.`, `,`) are the hours, minutes and seconds; the hour, which has
  a leading space before 10, is padded. A word in the time (`AM`, `PM`), not exactly three numbers in the date, a
  stamp that is not eight digits, `_` and six digits, or a month, day or hour out of range leaves the stamp empty. So
  does a `sShortDate` that `reg query` cannot read, or a format with no `d`, `M` or `y` in its first 32 characters (the
  letters are compared with their case: `m` is the minute).
- with no stamp, the run number `<nnnn>` instead (`:next_number`), four digits: one more than the highest
  `<name>_<nnnn>.log` of `%SystemDrive%\log`, where `<name>` is the name of the script (`%~n0`, `setup`):
  `dir /b /o:n "%SystemDrive%\log\<name>_*.log"` filtered by `findstr /r /i /x /c:"<name>_[0-9][0-9][0-9][0-9]\.log"`,
  `0001` when there is none. The `1` written before the four digits keeps `set /a` from reading `0008` as octal. Above
  `9999` it prints `ERROR: <log folder> holds setup_9999.log: move the old logs away` on the console, and the run stops
  with exit code 1, before the log exists.
- the log file `%SystemDrive%\log\<name>_<run id>.log` and the output file `%TEMP%\<name>_<run id>.out`.
- `SETUP_CONSOLE` cleared: only `:run_console` sets it (§3.6).
- `SETUP_VAULT_REC` cleared: only `vault.cmd decrypt` sets it, for the key D (§5.4). No value comes from outside.
- `findstr.exe` and `reg.exe` by their full path in `%SystemRoot%\System32`.
- `_batchdate`, a fixed text in the script: the date of its version, `dd.MM.yyyy`, changed by hand with each new
  version. The header shows it as `Batch date`. It is not the date of the run.
- the constants: confirmation timeout 300 seconds, pause 120 seconds after a failure and 60 seconds otherwise, the
  action code 3001, the console code 3002, the restart codes (§7.3), the allow list of internal steps, the event
  source `Win11Setup`, and the key `vault` of the component that stays selected while the vault is in clear (§3.4).

The window gets `color 0A` once, at the start. The script changes neither the color nor the font after that, and sets
no code page of its own. Right after `:create_log`, it reads the code page of the window (`:read_codepage`: the last
word of `chcp`, its dots removed, digits only, because Windows translates the rest; empty when it cannot be read) and
writes `[codepage] <n> at the start` to the log. A program that an entry runs (`wsl.exe`, sops) can switch the console
to another code page, and the console then draws its text in another way: after each command, `:keep_codepage` reads
the code page again and, when it changed, writes
`[codepage] <step> of entry <n> changed the code page from <a> to <b>: set back to <a>` to the log, then runs
`chcp <a>`. It does nothing when a code page cannot be read. The step of the key D is named `key D`.

### 3.2 Main sequence

1. `:create_log`: makes `%SystemDrive%\log` and writes the first line of the log with `>`. A failure prints an
   `ERROR:` line and exits with code 1, without the abend block, because the log does not exist. Success sets the
   `Check log write` value of the abend block to `Yes`. Then `:read_codepage` (§3.1).
2. `:print_header`: one line per value, with these labels: `Batch name`, `Batch date` (`_batchdate`, §3.1),
   `Batch full name`, `Command list`, `Log file`, `Run` (the run id), `Started` (`%DATE% %TIME%`), `Computer name`,
   `User`, `Processor architecture` (`%PROCESSOR_ARCHITECTURE%` as Windows gives it) and `OS` (the output of `ver`).
3. `:check_privileges`: `fltmc` succeeds only with administrator rights, and needs no service. A failure goes to
   `:abend`.
4. `:check_list` (§3.3, §3.4): the list exists, every entry has 3 lines, every label names a declared component, every
   need names a declared component, and there is at least one entry. A failure goes to `:abend`, with the error and
   its line number on the console and in the log. Success shows `Passed, <n> entries, <m> components`.
5. `:vault_state`: the vault exists without a line that starts with `sops:` (`findstr /B /L /C:"sops:"`): it is in
   clear. sops writes that top-level block in every file it encrypts. The screen says so.
6. `:confirm` (§3.5): returns 0 to go on, 1 to cancel (`:cancelled`), 2 when the key D could not finish: the vault
   stayed in clear after a change, or the PATH could not be read before it (`:abend`, §5.4).
7. `:refresh_path` (§3.6). A failure goes to `:abend`.
8. `:scan_list run`: runs the entries in order (§3.6). An entry that fails or waits for the user stops the reading.
9. `:summary`, then the ending, in this order: a failed entry goes to `:abend`, an action to `:action_required`, a
   pending restart or a restart code to `:restart_needed`, else `:END` (§3.8).

### 3.3 The list reader (`:scan_list <mode>`)

The modes are `check` (validate and count), `plan` (write the numbered labels to the log) and `run`.

- `findstr /n "^" commands.lst` prints every line, blank ones included, as `<number>:<content>`. The reader removes
  the text up to the FIRST `:` only (`!_line:*:=!`). A split with `tokens=1,* delims=:` would also remove the `:` that
  starts an internal step.
- A counter gives the line number, used in every error.
- `:on_line` handles one line. `:trim_line` removes its leading and trailing spaces. A blank line or a `#` line closes
  the current entry. In mode `check`, a line that starts with `#@component ` is read as a component (§3.4), then closes
  the entry.
- Any other line fills the next slot of the entry: 1 the label (and its line number), 2 the install command, 3 the
  verify command. A fourth line is an error.
- Closing an entry (`:end_block`): 0 slot filled does nothing. 1 or 2 slots is an error ("the entry is incomplete").
  3 slots counts the entry. In mode `check`, the label must start with `[base]` or with the `[<key>]` of a component
  declared ABOVE it (`:entry_component`). In mode `plan`, the label goes to the log. In mode `run`, the entry runs.
- In mode `check`, `:check_list` then runs `:check_components` (§3.4) on the whole list.
- The end of the file closes the last entry.
- After the first error, or after a stop in mode `run`, every following line is ignored.

### 3.4 Components

- `:component_index <key>`: the number of the component that has this key, compared without case, 0 when there is
  none. The other functions of this list use it.
- `:read_component` takes the key, the needs and the label of a `#@component` line. A missing field, or a key already
  declared, is an error. Each component starts selected.
- `:check_components`: 9 components at most, and every need names a declared component.
- `:select_component <n>` selects n, then every component that n needs, recursively.
- `:clear_component <n>` clears n, then every component that needs n, recursively.
- `:toggle_component <n>` clears a selected component and selects a cleared one. It refuses to clear the component
  `vault` while the vault is in clear, so that the run encrypts it.
- `:entry_component` takes the key between `[` and `]` at the start of the label. `base` has the index 0, and always
  runs.

### 3.5 The menu (`:confirm`)

1. Show what the run does, then write the numbered labels to the log (`:scan_list plan`).
2. Show the components (`:show_components`): `[X]` or `[ ]`, the number, the label, and the numbers of the
   components it needs. Then `[X] winget (App Installer): always`.
3. With `/yes`, go on at once with every component selected.
4. Else `choice /C <digits>YND /T 300 /D N`. The keys are the digits 1 to the number of components, then Y, N and D.
   `choice` returns the position of the key, in every Windows language: a digit position toggles that component and
   shows the screen again. Y returns 0. N, or no answer within 300 seconds, returns 1. D writes
   `D, change of the vault asked by <user>`, runs `:change_vault` (§5.4), then shows the screen again, or returns 2
   when `:change_vault` returns 2. Any other exit code of `choice` (an error) writes `No answer could be read` and
   returns 1.

### 3.6 Running an entry (`:run_entry`)

1. Write ` :: [<index>/<entries>] <label>` and the line number of the entry.
2. An entry of a cleared component is skipped ("Not selected").
3. **Pre-check**: run the verify command. Exit code 0: the entry is present, skip it.
4. **Install**: run the install command.
   - Exit code 3002: `:run_console`. With `/yes` nobody can answer: the code becomes 3001, and the `ACTION:` line of
     the first run stays the last one. Else the console shows `Runs again in this window, it asks you`, the last
     `ACTION:` line is cleared, and the install runs again at once, `cmd /d /s /c "<command>"` with no redirection, so
     that it asks the user in the window, with `SETUP_CONSOLE=1` for this call only. Its output stays out of the log,
     which gets its exit code: the output holds what the user types. Its exit code then goes through the cases below
     (a second 3002 is a failure).
   - Exit code 3001: the entry waits for the user. Keep the label and the last `ACTION:` line that `:show_messages`
     found (none after a run in the window, whose output is not read), stop the reading.
   - A restart code (§7.3, `:is_reboot_code`): note that Windows must restart, and go on to the verify.
   - Any other non-zero code: the entry failed, stop the reading.
5. `:refresh_path`: an installer adds its folder to the PATH of the registry, not to the PATH of this prompt. Read
   `Path` of `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment` and of `HKCU\Environment` with
   `reg query`, join them, and expand them again with `call set`, because the registry values hold `%SystemRoot%` and
   the like. An unreadable machine PATH is a failure.
6. **Verify**: run the verify command. 0: installed. Not 0 after a restart code: pending until the restart, the reading
   goes on. Not 0 otherwise: the entry failed, stop the reading.

**`:run_command`** runs one command:

1. Write `[<step>] <command>` to the log. `<step>` is `pre-check`, `install` or `verify`.
2. A command that starts with `:` goes to `:run_internal`: the first word must be in the allow list of internal steps,
   the rest of the line is its arguments. An unknown name writes `ERROR unknown <name>` and gives the exit code 1.
3. Else `cmd /d /s /c "<command>" > %TEMP%\setup_<run id>.out 2>&1 < nul`. `/d` skips the AutoRun commands of cmd,
   `/s` keeps the quotes of the command, `< nul` makes a command that waits for an answer fail.
4. Append the output file to the log. When the step is not the pre-check and the exit code is not 0,
   `:show_messages` shows its lines that start with `ACTION:` or `ERROR:` on the console, and keeps the last `ACTION:`
   line. Delete the output file. No output file: write `no output file <path>, the command may not have run` to the
   log.
5. Write `[<step>] exit code <n>` to the log, then run `:keep_codepage` (§3.1). The key D runs it after each call of
   `vault.cmd`.

### 3.7 Internal steps

- `:wait_engine`: `docker info` until it answers. 36 tries, 5 seconds apart (3 minutes). Timeout, or a wait of
  `:sleep` that failed: exit 1.
- `:wait_integration <distribution>`: no distribution given: `ERROR`, exit 1. Else
  `wsl -d <distribution> -e docker info` until it answers, which means that Docker Desktop injected its CLI into the
  distribution and started its socket proxy. Round 1: 24 tries, 5 seconds apart. Then `wsl --terminate <distribution>`,
  a wait of 5 seconds, `wsl -d <distribution> -e true` (the output of both `wsl` commands goes to the log), and
  round 2 with 24 more tries. Timeout of both rounds, or a wait of `:sleep` that failed: exit 1.
- `:sleep <seconds>`: `timeout /t <n> /nobreak >nul 2>>"<log>"`, with the input of `setup.cmd`, the window. The error
  output of `timeout` goes to the log. `timeout` needs the window as its input: it refuses an input redirected from a
  file or from `nul`, and fails with `Access is denied` on an input redirected from `con`. A failure writes
  `WARNING the wait of <n> seconds failed, see the log` and returns 1, so that a loop of tries stops instead of trying
  again at once. The pause at the end of a run (`:pause_end`) goes on after it.

### 3.8 Output and endings

- `:log` writes `_msg` to the console and to the log, with delayed expansion, so that quotes, pipes and ampersands
  print as they are. `:say "<text>"` sets `_msg` and calls `:log`. `:trace` writes to the log only: command lines,
  exit codes, PATH.
- `:event <id> <type> "<text>"`: `eventcreate /ID <id> /L APPLICATION /T <type> /SO Win11Setup /D "<text>"`. A failure
  to write the event is a warning, never fatal.
- `:summary`: entries, installed, already present, pending restart, failed, action required, not selected, not run.
- The endings: each writes its block, its event, waits (`:pause_end`) so that the user can read, then exits.

| Ending | Block | Event | Pause | Exit code |
| --- | --- | --- | --- | --- |
| `:END` | `job ended : That's all, folks` | 1 INFORMATION | 60 s | 0 |
| `:abend` | `JOB ABENDED IN STEP <step>`, the failed entry, `Check admin rights`, `Check log write`, a warning when the vault is in clear (`:vault_state`), the log | 999 ERROR | 120 s | 1 |
| `:action_required` | `ACTION REQUIRED`, the entry and its last `ACTION:` line, "run setup.cmd again", a warning when the vault is in clear (`:vault_state`, as in `:abend`), the log | 3 WARNING | 60 s | 2 |
| `:cancelled` | `Run cancelled: no entry was run` | 4 INFORMATION | 60 s | 1223 |
| `:restart_needed` | `Restart Windows: required to finish` | 2 WARNING | 60 s | 3010 |

---

## 4. THE HELPERS

Each helper checks its call first. A wrong mode or a missing argument prints a usage line and exits 2. `tool.cmd`,
`vault.cmd` and `aws-profile.cmd` print `ERROR: <variable> is not set, run this file through setup.cmd` and exit 1
when a variable that they need is not set.

### 4.1 `lib\tools\tool.cmd` and `lib\tools\tools.txt`

**`tools.txt`** has one line per program and processor, 7 fields separated by spaces, `#` for a comment:

```text
<tool> <processor> <URL> <SHA256 of the URL file> <member of the zip, or -> <program> <SHA256 of the program>
```

`<processor>` is `x64` or `arm64` (`SETUP_ARCH`). `-` means that the URL file is the program itself. In this version: `sops`
(the `.exe` of `getsops/sops` v3.13.3) and `age` (the member `age/age-keygen.exe` of the zip of `FiloSottile/age`
v1.3.2), for x64 and arm64. The SHA256 of a URL file is the one the project publishes. The SHA256 of a program taken
from a zip is computed from the checked zip.

`tool.cmd` needs `SETUP_TOOLS` and `SETUP_ARCH`. Both modes first read the line of `<tool>` for `SETUP_ARCH`. No line
for this tool and processor: `ERROR:`, exit 1.

**`tool.cmd check <tool>`**: exit 0 when `%SETUP_TOOLS%\<program>` exists and its SHA256 equals the pinned one. A
missing program: `ERROR: <file> is missing`, exit 1. Another SHA256: `ERROR:` with the SHA256 found, exit 1.

**`:sha256 <file> <variable>`**: `%SystemRoot%\System32\certutil.exe -hashfile <file> SHA256`. certutil prints a
translated line, the hash, then another translated line: the hash is the second line. The comparison ignores the
case.

**`tool.cmd install <tool>`**:

1. Read the line (see above).
2. Make an empty work folder `%TEMP%\wsl_setup_<tool>`.
3. Download the URL with `%SystemRoot%\System32\curl.exe --fail --silent --show-error --location --retry 3` into
   `download.zip`, or, when the member is `-`, into a file with the name of the program. A failed download: `ERROR:`,
   the work folder is deleted, exit 1.
4. Compare the SHA256 of the download with the pinned one. Different: `ERROR:`, nothing installed.
5. For a zip: `%SystemRoot%\System32\tar.exe -xf <zip> -C <work>\zip <member>`, the tar of Windows, which reads a zip.
   A member that is not in the zip: `ERROR:`. Then, for a zip member and for a download that is the program itself,
   compare the SHA256 of the program with the pinned SHA256 of the program. Different: `ERROR:`, nothing installed.
6. Make `%SETUP_TOOLS%` and copy the program there with
   `%SystemRoot%\System32\robocopy.exe <folder of the program>\. %SETUP_TOOLS% <program> /IS /IT /R:2 /W:5`: three
   tries, 5 seconds apart, because an antivirus can keep a new program open while it scans it. The commands of the list
   run with an empty input, which `timeout` refuses: the wait is the one of `robocopy`. `/IS` and `/IT` copy even over a
   program of the same size and date. Exit code 8 or more: `ERROR:`. The `\.` after the folder keeps its last
   backslash from escaping the closing quote.
7. Delete the work folder, then run the check.

### 4.2 `lib\vault\vault.cmd`

It needs `SETUP_VAULT`, `SETUP_VAULT_DIR`, `SETUP_TEMPLATES`, `SOPS_EXE` and `AGE_KEYGEN_EXE`. It clears `SOPS_AGE_KEY`
and `SOPS_AGE_KEY_CMD` and sets `SOPS_AGE_KEY_FILE=<SETUP_VAULT_DIR>\age-key.txt` itself, so that no value of the
environment of the user is used. It clears its own `_recovered` and `_newrec` too: only a mode of this file sets them.
Every call of sops sends its error output to `nul` (§6, H1).

**A recovery file is any key of the vault.** The vault does not mark which of its two keys is the recovery key: in
the recovery path, the file must give one of them, and the encryption that follows keeps that key. A copy of a former
key of the PC typed as the recovery file would therefore become the recovery key, and the real recovery key would no
longer open the vault. The setup deletes the former keys of the PC (`:purge_keys`), so no such copy stays on the PC.

**The keys of the vault are fixed.** An encrypted vault holds exactly two age keys: the key of the PC and the recovery
key. The vault names its two public keys itself, in its `sops:` block: no other file on the PC holds a public key. The
setup never adds a key to an encrypted vault. It encrypts a vault in clear for the key of the PC and the recovery key
that the vault held before it was decrypted, or, at the first encryption only, for a new recovery key (`:rec_make`).

| Mode | What it does |
| --- | --- |
| `folder` | `:edition`, make `%USERPROFILE%\.vault`, set its access (`:acl_set dir`), `cipher /e` on the folder, `:efs_probe`, delete the `age-key.cmd` and `age-key-store.cmd` of a former version |
| `folder-check` | The access of the folder (`:acl_check`), `:efs_probe`, and no `age-key.cmd` or `age-key-store.cmd` left |
| `key` | Refuse when `age-key.txt` exists (`ERROR:` that D in the menu opens the vault with the recovery key, exit 1). Rename an `age-key.dpapi` of a former version `age-key.dpapi.unread`. `%USERPROFILE%\.vault\keys.txt`, the key file of an older version, is deleted when it has no line `AGE-SECRET-KEY-`. A `keys.txt` with a key is copied to `age-key.txt`, which `:key_secure` encrypts (a failure deletes `age-key.txt`), then both public keys are compared: equal, `keys.txt` is deleted; different, both files are kept and the mode exits 1. With no `keys.txt`: `:key_make` |
| `key-check` | `age-key.txt` exists, `:pc_public` gives a public key, `:efs_check` of `age-key.txt`, and no `keys.txt` is left |
| `recovery` | `recovery-key.txt` is in the folder: `ACTION: copy <folder>\recovery-key.txt to a USB key or a password manager, then delete it from this PC and run setup.cmd again. It opens the vault when the key of this PC is lost`, exit 3001. Else exit 0 |
| `recovery-check` | Exit 0 when `recovery-key.txt` is not in the folder. Else `recovery-key.txt is still on this PC`, exit 1 |
| `encrypt` | See below |
| `check` | See below |
| `decrypt` | See §5.4 |

**`encrypt`**:

1. The vault exists and `age-key.txt` does not (a recovery renamed it as lost): `:key_make`.
2. No vault: copy the template, print `ACTION: fill in <vault>, then run setup.cmd again`, then step 7 with the exit
   code 3001.
3. The public key of the PC (`:pc_public`) must exist, else `ERROR:`, exit 1.
4. When `:is_encrypted` passes, `sops --decrypt` runs with the key of the PC:
   - It passes: `:recipients <PC key>` must pass, else exit 1 and the vault is not changed. Then step 7.
   - It fails (a key of the PC made again, the key of a former version, §4.3): `:recipients ""` must pass, else exit 1
     and the vault is not changed. Then, when `SETUP_CONSOLE` is not set: `ACTION:` that the file of the recovery key
     opens it, exit 3002, so that the engine runs this mode again in its window (§3.6). With `SETUP_CONSOLE`: three
     lines that say what happens and that a value changed by hand opens with no key, then `:decrypt_recovery` (§5.4:
     the file of the recovery key, the key of the PC renamed as lost, `_recovered` set), then the mode starts again
     from step 1, which makes a new key of the PC and encrypts the vault in clear for it and for the key of that file
     (step 6). A failure of `:decrypt_recovery`: exit 1, the vault stays encrypted.
5. In clear, `:vault_filled` fails: the file is the template not filled in. `ACTION: fill in ...`, then step 7 with
   the exit code 3001. Nothing is encrypted.
6. Else the recovery key, in this order: `_recovered` (the key of the file that opened the vault in this same call,
   step 4), else `SETUP_VAULT_REC` (the recovery key that `decrypt` handed to `setup.cmd` for the key D, §5.4), else
   `:rec_make` (a first encryption). It must start with `age1` and differ from the key of the PC, else `ERROR:`,
   nothing is encrypted, exit 1. Then `sops --encrypt --in-place --age <PC key>,<recovery key>`. A failure:
   `ERROR: ... check its YAML`, exit 1. When `:rec_make` gave the key: `ACTION: a new recovery key is in
   <folder>\recovery-key.txt: copy it to a USB key or a password manager, then delete it from this PC and run setup.cmd
   again. It opens the vault when the key of this PC is lost`, then step 7 with the exit code 3001.
7. `:encrypt_end`, for every outcome that comes to it, 3001 included: set the access of the vault file
   (`:acl_set file`). sops alone protects the values of the vault. Then, when the exit code is 0, `:purge_keys`, whose
   exit code is the exit code of the mode.

**`:rec_make`**: when `recovery-key.txt` is not in the folder, `age-keygen -o recovery-key.txt`. The folder is marked,
so Windows encrypts the new file for this account (EFS). A `recovery-key.txt` that is already there is taken as it is,
never replaced. The recovery key is `age-keygen -y recovery-key.txt`; none: `ERROR:`, exit 1. It notes that the key is
new, so that `encrypt` asks the user to put the file off the PC.

**`check`**: the vault exists, `:is_encrypted`, `:pc_public` gives the key of the PC, `:recipients <PC key>`,
`sops --decrypt` passes with the key of the PC, no former file in the folder (`:old_keys` fails), then `:acl_check` of
the vault file. Each failure prints the reason and exits 1.

**`:recipients <PC key or "">`**: sops writes a line for each age key in the `sops:` block of the vault, and never a
value there: `recipient: age1...` with sops 3.13, `- recipient: age1...` with an older sops. The key is the last
word of the line (`for /f "tokens=2,3"`: the third word when there is one, else the second). `find /c "recipient: age1" < <vault>` must count exactly 2 lines. With an empty
argument, that is all. With the key of the PC, `findstr /c:"recipient: <PC key>"` must find it, and the recovery key
(`_rec`) is the public key of the other recipient line: `for /f` over the lines of `findstr /c:"recipient: age1"`,
the `age1...` key that differs from the key of the PC. Else an `ERROR:` line and exit 1, the vault not changed: a
count other than two (`the vault holds <n> age keys, not two`), `the key of this PC is not a key of the vault`, or
`the vault holds the key of this PC twice and no recovery key`. The callers: `check`, `encrypt` on a vault that the
key of the PC opens, and `decrypt` once the key of the PC is a recipient, with the key of the PC; `encrypt` on a vault
that it does not open (before the exit 3002) and `decrypt` (before any key is tried), with `""`.

**`:purge_keys`**: when `:old_keys` finds a former file in the folder, `sops --decrypt` must pass with `age-key.txt`
(else `ERROR:`, exit 1, the former files are kept). Then `del /q` of `age-key.lost-*.txt`, `age-key.dpapi.unread` and
`recovery.pub` (the public recovery key of a former version), then `:old_keys` again: a file left is an `ERROR:`,
exit 1. So a private key that opens nothing is never left on the disk, and none is deleted before the vault opens with
the key that replaces it. The recovery key opens every former copy of the vault. **`:old_keys`**: exit 0 when
`age-key.lost-*.txt`, `age-key.dpapi.unread` or `recovery.pub` exists in the folder.

**`:is_encrypted`**: `sops filestatus <vault>` prints `{"encrypted":true}` (`findstr /r "encrypted.:true"`).

**`:vault_filled`**: exit 0 when a line holds a value. `findstr /r /c:"^ *[A-Za-z_][A-Za-z0-9_]*: *[^ ]"` keeps the
`key: value` lines, then `findstr /v /r` drops a line that matches one of three patterns: a value `""` (`: *""`),
`Version: 1` (`^ *Version: *1`), and a `key:` line with nothing after the colon (`^ *[A-Za-z_][A-Za-z0-9_]*: *$`). The
first two patterns have no end anchor: findstr matches `$` only before a CR, and the template has LF line endings. The
third one is for a file with CRLF line endings, where the CR after the colon passes the first `findstr`.

**`:pc_public <variable>`**: `age-keygen -y age-key.txt` inside `for /f`, empty when `age-key.txt` is absent or gives
no key.

**`:user_sid`**: `whoami /user /fo csv /nh` prints `"<domain>\<user>","S-1-5-21-..."`: the second field is the
security identifier of the user.

**`:acl_set <path> <dir|file>`**, with `%SystemRoot%\System32\icacls.exe`: `/reset`, then `/inheritance:r` (cut the
inheritance, copy nothing) with `/grant:r *<user SID>:F` and `*S-1-5-18:F` (SYSTEM), with `(OI)(CI)` for a folder, then
`/setowner *<user SID>`, then `:acl_check`. A star before an identifier names the account by its SID.

**`:acl_check <path>`**: the output of `icacls <path>` holds no `(I)` (an inherited entry) and exactly two lines that
hold `:(` (one per entry). `icacls <path> /findsid *<user SID>` and `/findsid *S-1-5-18` each print the path. The flags of
icacls and the identifiers are the same in every language; the account names are not, so they are never read.

### 4.3 The key of the PC under EFS (`vault.cmd`)

EFS (Encrypting File System) encrypts a file for the Windows account that creates it: Windows decrypts it when that
account, on this PC, opens it, and for no other account. The key of EFS is protected by the password of the account,
as DPAPI protects its data. Windows Home has no EFS.

- **`:edition`**: `reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v EditionID`. An identifier that
  starts with `Core` is a Home edition: `ERROR:`, the setup needs Windows Pro, Enterprise or Education.
- **The folder**: `cipher /e <folder>` marks it, and every file created in it afterwards is encrypted.
- **`:efs_probe`**: write `efs-check.tmp` in the folder, `:efs_check` it, delete it. A new file that is not encrypted
  fails the check: the mark or EFS is missing.
- **`:efs_check <file>`**: `cipher <file>` lists the name after the letter `E` (encrypted) or `U` (not encrypted).
- **`:key_make`**: `age-keygen -o age-key.txt`, then `:key_secure`. A key that cannot be encrypted is deleted: no
  vault is encrypted for it yet.
- **`:key_secure`**: `cipher /e age-key.txt` (a file of the marked folder already is), then `:efs_check`.
- **`:key_lost`**: rename `age-key.txt` to `age-key.lost-<n>.txt`, `<n>` the first free number from 1. `:purge_keys`
  deletes it after the next encryption that succeeds, once the vault opens with the new key of the PC (§4.2).
- **A former version** kept the key in `age-key.dpapi` with DPAPI, which only PowerShell reads. The mode `key` renames
  it `age-key.dpapi.unread` and makes a new key. The vault does not open with it: the mode `encrypt` of entry 14 exits
  3002, the engine runs it again in its window, which asks for the path of the file of the recovery key, then
  encrypts the vault for a new key of the PC (§4.2). Once, in the same run. That encryption then deletes
  `age-key.dpapi.unread` and the `age-key.lost-<n>.txt` of the key that entry 12 made.
- **A `recovery.pub` of a former version** held the public recovery key. The vault now names its two keys itself:
  the next encryption that succeeds deletes `recovery.pub` (`:purge_keys`), and `check` fails while it is there.

### 4.4 `aws-credentials.cmd` and `aws-profile.cmd`

- `aws-credentials.cmd` is the `credential_process` of the AWS CLI, which runs it outside `setup.cmd`. So it names its
  paths itself: it clears `SOPS_AGE_KEY` and `SOPS_AGE_KEY_CMD`, sets `SOPS_AGE_KEY_FILE=%USERPROFILE%\.vault\age-key.txt`,
  then runs
  `"%ProgramFiles%\wsl_setup\bin\sops.exe" --decrypt --extract ["aws"]["default"] --output-type json <vault> 2>nul`.
  The AWS CLI reads `Version`, `AccessKeyId`, `SecretAccessKey` from that JSON and ignores the other keys.
- `aws-profile.cmd <mode>` reads one value with
  `sops --decrypt --extract ["aws"]["default"]["<key>"] <vault> 2>nul` (an empty value is an `ERROR:`):
  - `region-apply`: `aws configure set region <Region>`.
  - `region-check`: `aws configure get region` equals `Region`.
  - `identity-check`: the ARN of `aws sts get-caller-identity` ends with `/<IAMUser>`.

### 4.5 `lib\wsl\default_user.sh`

Run as root, read from the standard input: `wsl -d Ubuntu -u root -e sh -s -- <mode> <user> < default_user.sh`.

- `apply`: `groupadd -f docker`. When the user is missing, `useradd --create-home --shell /bin/bash`. Then
  `usermod -aG adm,cdrom,sudo,dip,plugdev,docker` (the groups that Ubuntu gives to its first user, plus `docker`).
  When `default=` of the `[user]` section of `/etc/wsl.conf` is not the user, write it: replace the `default=` line of
  that section, or add the section. The file is rewritten with `cat > file`, which keeps its owner and mode. Then run
  `check`.
- `check`: the user exists, is in every group, and is the `default=` of `[user]`. Exit 0, else 1 with the reason.
- `WSL_CONF` replaces `/etc/wsl.conf` for a test.

### 4.6 `lib\docker\dd_wsl_integration.py`

Run with `python3 -` inside Ubuntu, read from the standard input: `apply|check <settings folder> <distribution>`.
The settings folder is `%APPDATA%\Docker`, which `WSLENV` (`DD_SETTINGS_DIR/p`) gives to WSL as its `/mnt/c` path.

- The settings file is `settings-store.json` (PascalCase keys) or, on an older Docker Desktop, `settings.json`
  (camelCase keys). A key is matched whatever its case. A new key takes the case of the file.
- The integration holds when the distribution is in `integratedWslDistros`, and `enableIntegrationWithDefaultWslDistro`
  and `wslEngineEnabled` are `true`.
- `check`: exit 0 when it holds, else 1 with the missing settings.
- `apply`: add what is missing, write a temporary file, rename it over the settings file, then run the check. Nothing
  missing: nothing written. Docker Desktop must be stopped first, because it rewrites the file when it exits.

### 4.7 The passwords of Ubuntu (entries 21 and 22)

The value goes from sops to perl through a pipe, never on a command line.

- Install: perl reads one line on its standard input. An empty value dies with
  `ERROR: no vault password for <user>`. Else it opens a pipe to `chpasswd` and writes `<user>:<value>` and a newline.
  A refusal of `chpasswd` dies with `ERROR:`.
- Verify: the arguments are the user and, as an option, the shadow file (`/etc/shadow` when it is not given; a test
  gives a fake one). perl reads the value, then the hash of the user in the shadow file. Exit 0 when
  `crypt(value, hash)` gives the hash back. Exit 1 when it differs (the vault changed: the install sets the new
  password), when the hash field has 2 characters or fewer (a locked account, `!` or `*`), or when the user is unknown.
  Exit 3 for an empty value, 4 for an unreadable shadow file.

---

## 5. THE VAULT

### 5.1 The keys

- `age-keygen` draws a random X25519 private key and computes its public key. A public key can only encrypt. A
  private key decrypts.
- sops encrypts every value of a YAML file for one or more public keys. The key names stay readable, each value
  becomes `ENC[...]`, and sops adds a top-level `sops:` block that lists the recipients. Any one of the matching
  private keys decrypts the file.
- **The key of the PC** opens the vault every day. It is the file `age-key.txt`, which Windows encrypts with EFS for
  this account (§4.3): only this Windows account, on this PC, can read it. sops reads it through `SOPS_AGE_KEY_FILE`.
- **The recovery key** opens the vault when the key of the PC is lost (Windows reinstalled, a new PC). The first
  encryption of the vault makes its file, `recovery-key.txt`, in the folder of the vault, and the user then keeps it
  off the PC: a USB key, a password manager. It has no passphrase: `age -p` would ask for it on the console, and the
  entries run with an empty standard input. sops reads it from its file: the key is never typed and never shown. The
  public key of the file must be one of the two keys of the vault.
- The two keys are fixed (§4.2): the vault names them itself, in its `sops:` block, and no other file on the PC holds a
  public key. The vault never gets a third key, and the key of the PC is never the recovery key.

### 5.2 The content

| Key | Content | Used by |
| --- | --- | --- |
| `wsl.root_password` | Password of the Ubuntu root user | entry 21 |
| `wsl.sysadm00_password` | Password of sysadm00 | entry 22 |
| `aws.default.Version` | `1`, the format that `credential_process` requires | `aws-credentials.cmd` |
| `aws.default.AccessKeyId` | Identifier of the IAM access key | `aws-credentials.cmd` |
| `aws.default.SecretAccessKey` | Secret of the IAM access key | `aws-credentials.cmd` |
| `aws.default.IAMUser` | Name of the IAM user that owns the key | `aws-profile.cmd identity-check` |
| `aws.default.Region` | Default region of the profile | `aws-profile.cmd region-apply`, `region-check` |

To add a secret: add its key to the template and, with the key D, to the vault of each PC. Then add an entry that
reads it with `"%SOPS_EXE%" --decrypt --extract "[\"<section>\"][\"<key>\"]" "%SETUP_VAULT%" 2>nul` and a pipe to its
consumer.

### 5.3 First use

The setup never makes a file again when it exists: entry 14 copies the template only when the vault is absent, entry
12 never replaces `age-key.txt`, and the first encryption takes a `recovery-key.txt` that is already there. A run stops
at the first entry that waits for the user. So:

1. Run 1: entry 13 passes, because no `recovery-key.txt` exists yet. Entry 14 copies the template and stops: fill in
   the vault (3001).
2. Run 2: entry 14 encrypts the vault for the key of the PC and a new recovery key, made in `recovery-key.txt`, and
   stops: put that file away off the PC (3001). The vault is already encrypted.
3. Run 3: entry 13 passes once the file is gone, the check of entry 14 passes, and the run goes to the end.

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
    S->>W: age-keygen writes the random recovery key in recovery-key.txt
    S->>V: sops encrypts in place, for the PC key and the recovery key
    S-->>U: ACTION REQUIRED, put recovery-key.txt away, off the PC
    U->>S: Runs setup.cmd again
    W->>S: Gives the private key of the PC back, to this account only
    S->>V: sops decrypts one value, through a pipe to its consumer
```

### 5.4 Change a value: the key D (`:change_vault` and `vault.cmd decrypt`)

1. `:change_vault` shows the four steps. No vault yet: `No vault yet, Y makes it first`. A vault in clear
   (`:vault_state`): `Not encrypted yet, Y encrypts it first`. Both return to the menu. Then `:refresh_path`: when the
   PATH cannot be read, `:change_vault` returns 2 and the run ends with `:abend`, the vault still encrypted.
2. `vault.cmd decrypt` (`setup.cmd` calls it with `call`, in its own command prompt; its output stays on the console
   and out of the log):
   - no vault: `ERROR:`, exit 1. A vault already in clear: nothing to do.
   - `:recipients ""` (§4.2) must pass before any key is tried, else exit 1 and the vault is not changed.
   - `:pc_public`. When it gives a key and that key is a recipient of the vault (`findstr /c:"recipient: <PC key>"`):
     `:recipients <PC key>` gives the recovery key, then `sops --decrypt --in-place` with the key of the PC. It
     rewrites the same file, so the file keeps its access. Success: `endlocal & set "SETUP_VAULT_REC=<recovery key>"`
     and exit 0, so that the variable reaches `setup.cmd`.
   - no key of the PC, a key that is not a recipient, or a decryption that fails: `:decrypt_recovery`, then
     `endlocal & set "SETUP_VAULT_REC=<key of the file>"` and exit 0.
   - a failure: `:change_vault` says `Not decrypted, it stays encrypted` and returns to the menu.
3. `:decrypt_recovery`: the file of the recovery key. `recovery-key.txt` when it is still in the folder, else the path
   that the user types (`set /p`, with delayed expansion, quotes removed); a typed path must exist and hold a line
   `AGE-SECRET-KEY-`. The user types a path, never the key. In both cases (`:decrypt_with_file`), the public key of the
   file (`age-keygen -y <file>`) must be on a recipient line of the vault (`findstr /c:"recipient: <key>"`), else
   `ERROR: <file> is not a key of the vault, the vault stays encrypted`. `SOPS_AGE_KEY_FILE` names that file for one
   call of `sops --decrypt --in-place`, then the key of the PC again. When `age-key.txt` exists: `:key_lost` (§4.3).
   Then `endlocal & set "_recovered=<key of the file>"`: the encryption that follows keeps that key.
4. Event 5. The block `VAULT IN CLEAR` asks the user to change the values with any editor, save, close the file and
   the editor, then press a key (`pause`). The script opens no editor.
5. After the key: `vault.cmd encrypt`, which reads `SETUP_VAULT_REC`: the vault is encrypted for the key of the PC (a
   new one when the old one was renamed) and the same recovery key, then `:purge_keys` deletes the former files
   (§4.2). `setup.cmd` then clears `SETUP_VAULT_REC`, and runs `vault.cmd check`. Event 6. The menu shows again: Y
   applies the new values, because the verify of entries 21 and 22 finds the difference.
6. When the encryption or the check fails: the block "the vault is STILL IN CLEAR", and `:change_vault` returns 2: the
   run ends with `:abend`. The next run sees the vault in clear (§3.2, step 5), keeps its component selected, and
   encrypts it. `SETUP_VAULT_REC` is then empty: that encryption is a first encryption, which makes a NEW recovery key
   in `recovery-key.txt` and asks to put it away. The former recovery key no longer opens the vault.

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

A value must never be changed in the encrypted file without the key D: sops then refuses the whole file ("does not
match sops' data format"), and neither key opens it. Deleting `vault.yaml` starts again from the template.

Each PC has its own vault, filled once on that PC. A copy of the encrypted file does not open with the key of another
PC. On that PC, entry 14 exits 3002, asks in the window for the file of the recovery key of the copy, and encrypts the
vault for the key of that PC and the same recovery key.

---

## 6. SECURITY MECHANISMS

| # | Mechanism | What it stops | Where |
| --- | --- | --- | --- |
| H1 | The error output of sops is never shown and never logged: `2>nul` on every call that reads the vault. The errors are fixed texts with the exit code of sops | sops quotes a value in its error when the value was changed by hand in the encrypted file. The output of every entry goes to the log | `commands.lst` (entries 21, 22), `lib\aws`, `vault.cmd` |
| H2 | The vault is in clear only during a change (the key D) or a recovery (the run of entry 14 in the window): it is encrypted again right after, then checked | A vault left in clear between two commands | `:change_vault`, `vault.cmd encrypt` |
| H3 | A vault in clear is seen at the start of each run (no `sops:` line): the screen says so, its component cannot be cleared, the run encrypts it. A run that ends on `:abend` or `:action_required` says so in its last block | A forgotten clear vault | `:vault_state`, `:toggle_component`, `:abend`, `:action_required` |
| H4 | The folder `%USERPROFILE%\.vault` and `vault.yaml`: inheritance cut, access for this user and SYSTEM only, this user as owner, checked at each run by security identifiers | Another account of the PC, an access inherited from a parent folder | `vault.cmd` `:acl_set`, `:acl_check`, `:encrypt_end`, `check` |
| H5 | The script opens no editor and asks the user to close the file and the editor before the key press | An editor that keeps a copy of the files it opens | `:change_vault` |
| H6 | sops reads the recovery key from its file, named for one call only: the user types its path, never the key | The recovery key on the screen, in the history of the console, or in the environment | `vault.cmd` `:decrypt_recovery` (`decrypt`, and `encrypt` in the window) |
| H7 | An Application event at each change: 5 when the vault is decrypted, 6 when it is encrypted again. The log names the user who chose D | A change of the vault that leaves no trace | `:change_vault` |
| H8 | The key of the PC is a file that EFS encrypts for this account, and sops reads only that file: `SOPS_AGE_KEY` and `SOPS_AGE_KEY_CMD` are cleared. The commands run through `cmd /d`: the AutoRun commands of cmd do not run | Another account, or a copy of the disk, that reads the key file. A key or a key command planted in the environment, a command planted in the AutoRun of cmd | `setup.cmd`, `vault.cmd`, `aws-credentials.cmd` |
| H9 | sops and age-keygen are called by their full path in `%ProgramFiles%\wsl_setup\bin`, never by name | Another program of the same name that comes first in the PATH, older or planted | everywhere |
| H10 | sops and age-keygen come from the release files of their projects, pinned by SHA256: the download and the program are checked before the copy, and the program at each run | A changed release file, a download altered on the way, a program replaced on the PC | `tool.cmd`, entries 9 and 10 |
| H11 | The keys of the vault are fixed. The vault names its own two keys (two lines `recipient: age1...`): no file on the PC holds a public key that an intruder could replace. The setup never adds a key to an encrypted vault: it encrypts the vault again only for the key of the PC and the recovery key that the vault held, and makes a recovery key only at the first encryption. Each mode that encrypts or decrypts the vault counts its keys first, and the file of a recovery key must give a key of the vault. Else the vault is not changed | A key of an intruder added to the vault. A vault encrypted for one key only, or for three. A file of another key taken as the recovery key | `vault.cmd` `:recipients`, `encrypt`, `decrypt`, `:decrypt_with_file`, `check` |
| H12 | A former file (`age-key.lost-<n>.txt`, `age-key.dpapi.unread`, the `recovery.pub` of a former version) is deleted by the next encryption that succeeds, and only after the vault opens with the key that replaces it. `check` fails while one is left | A private key that opens nothing left on the disk. The loss of the only key that opens the vault | `vault.cmd` `:purge_keys`, `:old_keys`, `check` |

What the setup does not protect against:

| # | Risk | Why it stays |
| --- | --- | --- |
| R1 | A program that runs in the session of the user | EFS decrypts the key file for every program of that user, by design, and sops then opens the vault. Such a program can also decrypt the vault and encrypt it again for other keys |
| R2 | An administrator of the PC | An administrator can take the ownership of any file and run code as the user |
| R3 | The traces of a clear file on the disk | A file that was in clear before Windows encrypted it, or a copy outside the folder of the vault, can stay in free blocks: `cipher /e` does not wipe them. BitLocker covers a stolen disk |
| R4 | The copies that an editor keeps | Some editors save their open files to restore a session |
| R5 | A run from a prompt opened with another administrator account | `%USERPROFILE%` and EFS are then those of that account |
| R6 | A Windows password reset by an administrator | EFS, like DPAPI, loses the keys of the account: Windows no longer decrypts `age-key.txt`, and the recovery key opens the vault (§5.4) |

---

## 7. REFERENCE

### 7.1 Variables for the commands of the list

| Variable | Value |
| --- | --- |
| `SETUP_LIB`, `SETUP_TEMPLATES` | `<folder of setup.cmd>\lib`, `<folder of setup.cmd>\templates` |
| `SETUP_VAULT`, `SETUP_VAULT_DIR` | `%USERPROFILE%\.vault\vault.yaml`, `%USERPROFILE%\.vault` |
| `SETUP_TOOLS` | `%ProgramFiles%\wsl_setup\bin` |
| `SOPS_EXE`, `AGE_KEYGEN_EXE` | `%ProgramFiles%\wsl_setup\bin\sops.exe`, `%ProgramFiles%\wsl_setup\bin\age-keygen.exe` |
| `SETUP_ARCH` | `x64` or `arm64`, from `PROCESSOR_ARCHITEW6432` when set (a 32-bit prompt), else `PROCESSOR_ARCHITECTURE`. `AMD64` becomes `x64` and `ARM64` becomes `arm64`; another value is kept as it is |
| `DOCKER_BIN`, `DOCKER_APP` | `%ProgramFiles%\Docker\Docker\resources\bin`, `...\Docker Desktop.exe` |
| `DD_SETTINGS_DIR` | `%APPDATA%\Docker`. `WSLENV` gets `DD_SETTINGS_DIR/p`, in front of its current value when it has one (`DD_SETTINGS_DIR/p:<value>`), so WSL sees it as a Linux path |
| `SOPS_AGE_KEY_FILE` | `%USERPROFILE%\.vault\age-key.txt`. `SOPS_AGE_KEY` and `SOPS_AGE_KEY_CMD` are cleared |
| `SETUP_CONSOLE` | Empty, except `1` during the run of an install in the window (`:run_console`, §3.6). `vault.cmd encrypt` reads it |
| `SETUP_VAULT_REC` | Cleared at the start. Only `vault.cmd decrypt` sets it, to the recovery key of the vault, for the key D. `vault.cmd encrypt` reads it on a vault in clear, and `setup.cmd` clears it after that encryption (§5.4) |
| `WSL_UTF8` | `1`, so that `wsl.exe` writes UTF-8 instead of UTF-16 |

### 7.2 Exit codes of `setup.cmd`

| Code | Meaning |
| --- | --- |
| 0 | Every selected entry is present |
| 1 | Failure (`JOB ABENDED`), or a vault that stayed in clear after a change. Also, with no abend block because there is no log: the log folder or the log file cannot be written, or `setup_9999.log` exists (§3.1, §3.2) |
| 2 | Action required: do what the `ACTION:` line says, then run again |
| 1223 | Cancelled before any entry |
| 3010 | Restart Windows, then run again |

### 7.3 Install codes that mean "restart"

`3010` and `1641` (MSI, DISM), and the winget codes `0x8A150109` (restart to finish), `0x8A15010A` (restart then
retry) and `0x8A15010B` (restart started). The verify after them decides whether the entry is present.

### 7.4 Application events, source `Win11Setup`

| ID | Type | When |
| --- | --- | --- |
| 1 | INFORMATION | Run ended, every entry present |
| 2 | WARNING | Restart needed |
| 3 | WARNING | Action required |
| 4 | INFORMATION | Cancelled |
| 5 | WARNING | Vault decrypted for a change |
| 6 | INFORMATION | Vault encrypted again after a change |
| 999 | ERROR | Run ended in error |

---

## 8. TESTING A NEW BUILD

### 8.1 On Linux

| Object | Method | Expected result |
| --- | --- | --- |
| The sops and age commands of the vault | `bash tests/test_vault_pipeline.sh <folder>`. The folder holds the Linux builds `sops-v3.13.3.linux.amd64` (sops 3.13.3) and `age/age-keygen` (age 1.3.2) | 0 failures: the exit code is the number of failed checks. The checks: the key file of `age-keygen -o`, `-y` from that file, the public recovery key from its file, `filestatus`, encryption in place for two keys, no clear value left, the key names readable, no key named: no decryption, `SOPS_AGE_KEY_FILE` with a path that holds a space and a backslash, decryption in place by each key, the recovery key read from its file on a USB key, a lost key renamed and a new one made, the recipient lines (two lines; the key of the PC and the recovery key are recipient lines; the recipient line that is not the key of the PC gives the recovery key; the file of the recovery key gives a key of the vault; the key of an intruder names no recipient; a key added makes a third line; a vault for the key of the PC only has one line), the `sops:` line, a value changed by hand refused, the error of sops that quotes that value, a vault written again in clear seen as not encrypted |
| `default_user.sh` | `dash` with stand-ins of `id`, `useradd`, `usermod`, `groupadd`, and `WSL_CONF` on a temporary file, for 4 cases of `wsl.conf` | Correct in every case, and a second `apply` changes nothing |
| `dd_wsl_integration.py` | `python3` on settings in PascalCase, in camelCase, and on an empty folder | Correct, and a second `apply` writes nothing |
| The perl of entries 21 and 22 | A fake `/etc/shadow`, given as the second argument of the verify program, with a real yescrypt hash, and a fake `chpasswd` | Exit codes 0, 1 and 3 as in §4.7 |
| The verify of entries 16 to 19 | `dash` with a fake `apt-get` and a fake `dpkg` | The exit codes of §2.3 |
| `tools.txt` | Each pinned SHA256 compared with the release files, each zip opened to hash its member | No difference |
| `setup.cmd`, `commands.lst`, the `.cmd` helpers | Every `goto` and `call` target has its label, parentheses balance, no `::` comment inside a block, ASCII only, CRLF, 3-line entries, every component declared, no call of `powershell` | 0 problems, 32 entries |

Only the first row has a script in the repository, `tests\test_vault_pipeline.sh`. The other rows are procedures to
run by hand.

### 8.2 On Windows

1. **New PC**: three runs. The first stops at entry 14 (fill in the vault). The second stops at entry 14 after the
   first encryption (put the new `recovery-key.txt` away). The third goes to the end: `job ended`, exit code 0, the
   vault encrypted for two keys, no `recovery-key.txt` in the folder.
2. **Idempotence**: a fourth run shows `Present, skipped` on the 32 entries.
3. **Empty vault**: `vault.yaml` is the template. Entry 14 stops with `ACTION: fill in ...` and encrypts nothing.
4. **Change**: D, a password changed in an editor, a key press: the vault is encrypted again before the menu shows
   again, with events 5 and 6. Then Y: Ubuntu has the new password.
5. **Recovery**: with `age-key.txt` moved away, D asks for the path of `recovery-key.txt` on a USB key, decrypts the
   vault, and the encryption after the key press makes a new key of the PC and keeps the same recovery key: the file
   on the USB key still opens the vault. The path of a file of another age key is refused, and the vault stays
   encrypted.
6. **Hardening**: `icacls` of the vault and of its folder shows this user and SYSTEM only, no inherited line. A value
   changed by hand in the encrypted file: the install of entry 14 exits 3002, runs again in the window and asks for
   the path of `recovery-key.txt`; the recovery key does not open the vault either, and the entry fails. With `/yes`,
   the run ends on `ACTION REQUIRED` instead. The log does not hold the value.
7. **Replaced program**: another `.exe` copied over `%ProgramFiles%\wsl_setup\bin\age-keygen.exe`: the pre-check of
   entry 10 fails, the install puts the pinned program back, the verify passes.
8. **Language**: one run on a French Windows and one on an English Windows: every entry passes, entries 11, 12 and 14
   included, whose checks read the letter `E` that `cipher` writes before an encrypted file.
9. **winget absent**: a run in Windows Sandbox: entry 1 provisions App Installer and asks to sign out and in. The next
   run passes entry 1.
10. **32-bit prompt**: `%SystemRoot%\SysWOW64\cmd.exe` opened with "Run as administrator", then `setup.cmd`. The first
    line says that the setup runs again in the 64-bit command prompt, the header shows the processor `AMD64` or
    `ARM64`, and `sops.exe` is in `C:\Program Files\wsl_setup\bin`. Nothing is written under `Program Files (x86)`.
11. **The window does not change**: a run from a `cmd.exe` window opened with "Run as administrator", once in the
    legacy console and once in Windows Terminal. The font, its size and the green stay the same from the first line to
    the last, entries 15 to 22 included. A change of code page appears in the log as a `[codepage]` line.
12. **EFS**: `cipher` in `%USERPROFILE%\.vault` lists `age-key.txt` with `E`. Another Windows account of the PC
    cannot open it. On Windows Home, entry 11 stops with `ERROR: Windows Core... is a Home edition`.
13. **A former version**: a PC with `age-key.dpapi`. Entry 11 deletes `age-key.cmd` and `age-key-store.cmd`, entry 12
    renames `age-key.dpapi` and makes `age-key.txt`. In the same run, entry 14 shows its `ACTION:` line, runs again in
    the window and asks for the path of `recovery-key.txt`: the vault opens, `age-key.txt` becomes
    `age-key.lost-1.txt`, a new key is made, the vault is encrypted for it and the same recovery key,
    `age-key.lost-1.txt`, `age-key.dpapi.unread` and `recovery.pub` are deleted, the verify of entry 14 passes, and the
    run goes on to entry 15. With `/yes`, the run ends on `ACTION REQUIRED` instead.
14. **No PowerShell**: no `powershell.exe` process starts during a whole run (Process Monitor, or the audit of process
    creation).
15. **Waits**: entries 25 and 28 wait 5 seconds between two tries of `docker info` (the log shows the attempts at 5
    seconds apart), and the pause at the end lasts 1 or 2 minutes with no `WARNING` line.
16. **Log name**: `C:\log\setup_<yyyyMMdd_HHmmss>.log` with the date and time of the start, on a French and on an
    English Windows, and on a short date format `yyyy-MM-dd`.
17. **Another key as the recovery key**: D, or the run of entry 14 in the window, with the path of a file of an age key
    that is not a key of the vault. It is refused with `ERROR: <file> is not a key of the vault, the vault stays
    encrypted`, and the vault stays encrypted.
18. **Former files**: after a recovery that renamed a key (item 13, or the key D when `age-key.txt` does not open the
    vault), or on a PC of a former version, the next encryption that succeeds deletes `age-key.lost-<n>.txt`,
    `age-key.dpapi.unread` and `recovery.pub`. A former file copied back into the folder makes `vault.cmd check` fail
    (the pre-check of entry 14), and the install of entry 14 deletes it.

---

## 9. FIRST USE

1. Copy the repository to a folder of the PC or to a shared folder `\\<server>\<share>\wsl_setup`, with the packages
   of `lib\winget` (README.md says where to download them). The script writes nothing in that folder.
2. Open a command prompt with "Run as administrator", type `pushd <folder>`, then `setup.cmd`. Clear or select the
   components with their digit, then type Y. For an unattended run with every component, type `setup.cmd /yes`.
3. At the first use, the setup stops twice, once per run: fill in `%USERPROFILE%\.vault\vault.yaml`, then put
   `%USERPROFILE%\.vault\recovery-key.txt`, which the first encryption makes, away off the PC. Run `setup.cmd` again
   after each stop (§5.3).
4. After entry 23 (`docker-users`), sign out of Windows and sign in again, so that the group applies.
5. To change a secret, run `setup.cmd` and type D (§5.4).
6. Remove an old `%APPDATA%\sops\age\keys.txt` by hand when one exists: sops reads it too. The setup never deletes it,
   because it can hold the only copy of the key of another vault.

---

## 10. KNOWN LIMITATIONS

| Limitation | Effect | What to do |
| --- | --- | --- |
| A `%USERPROFILE%` with a space | The AWS `credential_process` breaks: its path has no quotes | Use an account whose profile path has no space |
| A BOM on the first line of `commands.lst` | The list fails its validation, with an error on line 1 | Save the file as UTF-8 without BOM |
| Docker does not document the keys of the WSL integration | A new Docker Desktop can change them, and entry 27 then fails | Check entry 27 after an upgrade of Docker Desktop |
| Git for Windows installed in another folder than `%ProgramFiles%\Git` | The check of entry 7 fails after each install | Uninstall that Git for Windows, then run again |
| The text of the window looks bold | The font comes from the settings of the window, which the setup does not change | Right-click the title bar, Properties, Font, Consolas |
| One vault per PC | A vault does not open with the key of another PC. A copy opens there once with the file of its recovery key (§5.4) | Fill in the vault on each PC, or copy it and give the file of its recovery key once |
| A key D whose encryption fails | The vault stays in clear, and `SETUP_VAULT_REC` is cleared. The next run encrypts the vault as a first encryption: it makes a NEW recovery key in `recovery-key.txt` and asks to put it away. The former recovery key no longer opens the vault | Put the new `recovery-key.txt` away off the PC, in place of the former one |
| Windows Home | No EFS: entry 11 stops, and the key of the PC is never made | Use Windows Pro, Enterprise or Education |
| `recovery-key.txt` copied to a USB key in FAT32 or exFAT | The file is encrypted by EFS in the folder of the vault: Windows asks to copy it without its encryption | Accept: the copy must open on any PC. Keep the USB key in a safe place |
| A key of a former version kept by DPAPI (`age-key.dpapi`) | cmd cannot read it: entry 12 makes a new key, and the vault opens again with the recovery key only | Run `setup.cmd` without `/yes`: entry 14 asks for the path of the file of the recovery key in the window, once (§4.3) |
