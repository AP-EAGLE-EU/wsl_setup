        @echo off
        color 0A
::
:: -------------------------------------------------------------------------------------
:: setup.cmd  --  Windows 11 workstation setup driven by commands.lst
::
:: License : MIT, see the file LICENSE
:: Authors : co-written with an AI assistant
::
:: Run it from an elevated command prompt (Run as administrator):
::     cd /d <folder of setup.cmd>
::     setup.cmd          shows what the run does and its components with [X]: a digit selects or
::                        clears a component (its needs follow), Y goes on, D changes a value of the
::                        vault, N cancels
::     setup.cmd /yes     goes on without asking, for an unattended run
::
:: D in the menu: the vault %USERPROFILE%\.vault\vault.yaml is decrypted in place, the user changes its
:: values with any editor and presses a key, and the vault is encrypted again at once, before the
:: menu shows again. Y then applies the new values. The vault is in clear only during the change.
::
:: commands.lst (same folder) holds blocks of three lines: label, install command, verify command.
:: The whole list is checked before the first command runs. For each entry the verify command
:: runs first and a present entry is skipped; otherwise the install runs, then the verify command
:: runs again to prove the result. The run stops at the first failure; running it again is safe.
:: The setup runs no PowerShell: cmd and the commands of Windows only.
::
:: A list line that starts with ":" calls a function of this file instead of a command: only the
:: waits that a one-line command cannot express, :wait_engine and :wait_integration <distribution>.
:: The commands of the list can read SETUP_LIB, SETUP_TEMPLATES, SETUP_VAULT, SETUP_VAULT_DIR, SETUP_ARCH,
:: SETUP_TOOLS, DOCKER_BIN, DOCKER_APP, SOPS_EXE, AGE_KEYGEN_EXE, SOPS_AGE_KEY_FILE and DD_SETTINGS_DIR, which WSLENV
:: also hands to WSL as a Linux path. The vault is data, never part of the repository: it is %USERPROFILE%\.vault\vault.yaml,
:: one per PC, in the folder that also holds the key that opens it.
::
:: Log  : %SystemDrive%\log\setup_<yyyyMMdd_HHmmss>.log, named after the start of the run, with every
::        command and its output; setup_<nnnn>.log when the date of the regional settings cannot be read
:: An install that needs the user prints lines that start with "ACTION:" and exits with code 3001:
:: setup.cmd shows those lines on the console, stops the run and asks to run it again.
:: An install that must ask the user something in the window (the path of the file of the recovery key)
:: exits with code 3002: setup.cmd runs it again at once with the window as its input and output, and
:: SETUP_CONSOLE set. With /yes nobody answers: the entry then waits for the user like an ACTION.
::
:: Exit : 0 every entry present, 1 failure, 2 action required, 1223 cancelled by the user before any
::        entry ran, 3010 restart Windows to finish
:: -------------------------------------------------------------------------------------
::
:parm
        set "STEP=:parm"

        setlocal EnableDelayedExpansion EnableExtensions

        :: A 32-bit command prompt (SysWOW64\cmd.exe, or one that a 32-bit program opens) reads ProgramFiles as
        :: "Program Files (x86)" and System32 as SysWOW64. Only a 32-bit program sees the Sysnative alias of the
        :: real System32: setup.cmd then runs again in the 64-bit cmd.exe there, in the same window, and ends
        :: with its exit code. The 64-bit cmd.exe does not see Sysnative, so it does not run again
        if exist "%SystemRoot%\Sysnative\cmd.exe" (
            echo  :: 32-bit command prompt: setup.cmd runs again in the 64-bit command prompt
            "%SystemRoot%\Sysnative\cmd.exe" /d /c ""%~f0" %*"
            exit /B !errorlevel!
        )

        set "_batchName=%~n0"
        set "_batchdate=28.10.2026"
        set "_batchFullName=%~dpnx0"
        set "_listfile=%~dp0commands.lst"
        set "_logpath=%SystemDrive%\log"

        :: eventcreate refuses a source name that an installed application already owns
        set "_eventSource=Win11Setup"

        set "FINDSTR=%SystemRoot%\System32\findstr.exe"
        set "REG=%SystemRoot%\System32\reg.exe"

        :: Exit codes that mean "restart Windows": 3010 and 1641 from MSI and DISM, then the
        :: winget codes 0x8A150109 (restart to finish), 0x8A15010A (restart then retry) and
        :: 0x8A15010B (restart initiated). The verify command decides whether the entry is present.
        set "_reboot_codes=3010 1641 -1978334967 -1978334966 -1978334965"

        :: Pause at the end of a run, in seconds, so that the messages can be read: longer after an error
        set "_pause_error=120"
        set "_pause_normal=60"

        :: The confirmation before the first entry: /yes skips it; without an answer, the run does not go on
        set "_assume_yes="
        if /I "%~1"=="/yes" set "_assume_yes=1"
        set "_confirm_timeout=300"

        :: The component of commands.lst that holds the entries of the vault: it stays selected while
        :: the vault is in clear, so that the run encrypts it
        set "_vault_component=vault"
        set "_vault_clear="

        :: The exit code of an install that waits for the user (a file to fill in, a key to paste)
        set "_action_code=3001"

        :: The exit code of an install that must ask the user in the window: it runs again there, SETUP_CONSOLE set
        set "_console_code=3002"
        set "SETUP_CONSOLE="

        :: The recovery key that vault.cmd decrypt hands over for the encryption after the key D: never from outside
        set "SETUP_VAULT_REC="

        :: The functions of this file that a list line may call
        set "_internal_steps=:wait_engine :wait_integration"

        :: Windows 11 runs on x64 or arm64; a 32-bit command prompt names the real processor in PROCESSOR_ARCHITEW6432
        set "SETUP_ARCH=%PROCESSOR_ARCHITECTURE%"
        if defined PROCESSOR_ARCHITEW6432 set "SETUP_ARCH=%PROCESSOR_ARCHITEW6432%"
        if /I "%SETUP_ARCH%"=="AMD64" set "SETUP_ARCH=x64"
        if /I "%SETUP_ARCH%"=="ARM64" set "SETUP_ARCH=arm64"

        :: The values the commands of the list read
        set "SETUP_LIB=%~dp0lib"
        set "SETUP_TEMPLATES=%~dp0templates"
        :: The vault lives in the profile of the user, in the folder of its key, never on the share and
        :: never in the repository
        set "SETUP_VAULT_DIR=%USERPROFILE%\.vault"
        set "SETUP_VAULT=%USERPROFILE%\.vault\vault.yaml"
        :: sops and age-keygen come from the release files of their projects, pinned by SHA256 in
        :: lib\tools\tools.txt, into a folder where only an administrator can write. They are called by their
        :: full path, so that another copy that comes first in PATH is never used
        set "SETUP_TOOLS=%ProgramFiles%\wsl_setup\bin"
        set "SOPS_EXE=%ProgramFiles%\wsl_setup\bin\sops.exe"
        set "AGE_KEYGEN_EXE=%ProgramFiles%\wsl_setup\bin\age-keygen.exe"
        set "DOCKER_BIN=%ProgramFiles%\Docker\Docker\resources\bin"
        set "DOCKER_APP=%ProgramFiles%\Docker\Docker\Docker Desktop.exe"
        set "DD_SETTINGS_DIR=%APPDATA%\Docker"

        :: sops reads the key of this PC from its file, which Windows encrypts for this account (EFS): no key
        :: in the environment and no key command
        set "SOPS_AGE_KEY="
        set "SOPS_AGE_KEY_CMD="
        set "SOPS_AGE_KEY_FILE=%USERPROFILE%\.vault\age-key.txt"
        if defined WSLENV (
            set "WSLENV=DD_SETTINGS_DIR/p:!WSLENV!"
        ) else (
            set "WSLENV=DD_SETTINGS_DIR/p"
        )

        :: wsl.exe writes UTF-16 by default, which the log would show as spaced-out text
        set "WSL_UTF8=1"

        :: The start of the run names the log, setup_<yyyyMMdd_HHmmss>.log, so that the names sort by date on every
        :: PC (:stamp). When the date of the regional settings cannot be read, the run takes the next number
        :: instead, setup_<nnnn>.log (:next_number)
        call :stamp
        set "_runid=!_stamp!"
        if not defined _runid call :next_number
        if not defined _runid exit /B 1
        set "_LOGFILE=%_logpath%\%_batchName%_!_runid!.log"

        set "_admin=undetected"
        set "_check_log_write=undetected"
        set "_failed_label="
        set "_parse_error="
        set "_stop="
        set "_reboot="
        set "_slot=0"
        set /a _entries=0, _index=0, _installed=0, _present=0, _pending=0, _failed=0, _actions=0, _unselected=0, _comp_count=0
        set "_action_label="
        set "_action_msg="

        :: The output of each command lands here first, then in the log: setup.cmd can show its ACTION lines
        set "_cmdout=%TEMP%\%_batchName%_!_runid!.out"

::
:: -------------------------------------------------------------------------------------
:: Main sequence
:: -------------------------------------------------------------------------------------
::
        call :create_log
        if errorlevel 1 exit /B 1

        :: The code page of the window at the start: :keep_codepage puts it back when a program of an entry changes it
        call :read_codepage _cp_orig
        set "_msg=    [codepage] !_cp_orig! at the start"
        call :trace

        call :print_header

        call :check_privileges
        if errorlevel 1 goto :abend

        call :check_list
        if errorlevel 1 goto :abend

        call :vault_state
        if defined _vault_clear (
            call :say " :: Vault                                             : IN CLEAR, %SETUP_VAULT%"
            call :say " ::   this run encrypts it: its component stays selected"
        )

        :: :confirm returns 2 when the vault stayed in clear after a change (menu key D)
        call :confirm
        if errorlevel 2 goto :abend
        if errorlevel 1 goto :cancelled

        call :refresh_path
        if errorlevel 1 goto :abend

        set "STEP=:run_entries"
        call :scan_list run

        call :summary
        if !_failed! GTR 0 goto :abend
        if !_actions! GTR 0 goto :action_required
        if !_pending! GTR 0 goto :restart_needed
        if defined _reboot goto :restart_needed
        goto :END

::
:: -------------------------------------------------------------------------------------
:: Vault
:: -------------------------------------------------------------------------------------
::
:: _vault_clear is set when %USERPROFILE%\.vault\vault.yaml exists without the "sops:" block that sops
:: writes at the top level of every file it encrypts.
:vault_state
        set "_vault_clear="
        if not exist "%SETUP_VAULT%" exit /B 0
        findstr /B /L /C:"sops:" "%SETUP_VAULT%" >nul 2>&1
        if errorlevel 1 set "_vault_clear=1"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Menu key D: change a value of the vault. The output of vault.cmd stays on the console and out of
:: the log: it may ask for the path of the file of the recovery key. Each step writes its outcome to the
:: log, never a value.
:: Returns 2 when the vault could not be encrypted again: it is then in clear.
:change_vault
        set "STEP=:change_vault"
        call :say " ____________________________________________________________________________"
        call :say " :: CHANGE A VALUE OF THE VAULT"
        call :say " ::   1. the script decrypts %SETUP_VAULT%"
        call :say " ::      with the key of this PC, or else with the file of the recovery key"
        call :say " ::   2. you open that file with any editor, change the values, save and close it"
        call :say " ::   3. you press a key here: the script encrypts the vault again at once"
        call :say " ::   4. the menu shows again: Y applies the new values, N ends the run"
        call :say " ____________________________________________________________________________"
        if not exist "%SETUP_VAULT%" (
            call :say " :: Vault                                             : No vault yet, Y makes it first"
            exit /B 0
        )
        call :vault_state
        if defined _vault_clear (
            call :say " :: Vault                                             : Not encrypted yet, Y encrypts it first"
            exit /B 0
        )
        call :refresh_path
        if errorlevel 1 exit /B 2
        set "STEP=:change_vault"
        set "_exec_step=key D"
        call "%SETUP_LIB%\vault\vault.cmd" decrypt
        set "_rc=!errorlevel!"
        call :keep_codepage
        if !_rc! NEQ 0 (
            call :say " :: Vault                                             : Not decrypted, it stays encrypted"
            exit /B 0
        )
        call :event 5 WARNING "Vault decrypted for a change of its values, see %_LOGFILE%"
        call :say " ____________________________________________________________________________"
        call :say " ::"
        call :say " :: VAULT IN CLEAR                                    : %SETUP_VAULT%"
        call :say " ::"
        call :say " :: Open this file with any editor, change the values, save it and close it."
        call :say " :: Until you press a key here, the secrets of the vault are readable on this"
        call :say " :: disk. Close the window of the editor too: some editors keep a copy of the"
        call :say " :: files they open."
        call :say " ::"
        call :say " :: Press a key here once the file is saved and closed."
        call :say " ____________________________________________________________________________"
        pause >nul
        :: vault.cmd decrypt left the recovery key of the vault in SETUP_VAULT_REC: the encryption keeps it
        call "%SETUP_LIB%\vault\vault.cmd" encrypt
        set "_rc=!errorlevel!"
        set "SETUP_VAULT_REC="
        call :keep_codepage
        if !_rc! NEQ 0 goto :change_vault_failed
        call "%SETUP_LIB%\vault\vault.cmd" check
        set "_rc=!errorlevel!"
        call :keep_codepage
        if !_rc! NEQ 0 goto :change_vault_failed
        set "_vault_clear="
        call :event 6 INFORMATION "Vault encrypted again after a change of its values"
        call :say " :: Vault                                             : Encrypted again, access for this user and SYSTEM only"
        call :say " ::   Y applies the new values, N ends the run without applying them"
        exit /B 0

:change_vault_failed
        set "_vault_clear=1"
        set "_failed_label=Vault: encryption after a change of its values"
        call :say " :: Vault                                             : ERROR, the vault is STILL IN CLEAR"
        call :say " ::   %SETUP_VAULT%"
        call :say " ::   run setup.cmd again: its run encrypts the vault"
        exit /B 2

::
:: -------------------------------------------------------------------------------------
:: Log name
:: -------------------------------------------------------------------------------------
::
:: The start of the run as yyyyMMdd_HHmmss in _stamp, empty when it cannot be read. cmd gives the date only as
:: the regional settings show it, in %DATE%: 28/10/2026, Wed 10/28/2026, 2026-10-28. Its three numbers are taken
:: in the order of the first d, M and y of the short date format of the user (sShortDate), which %DATE% follows.
:: The first three numbers of %TIME% are the hours, minutes and seconds. A word in the date (a month name) or in
:: the time (AM, PM), or a value out of range, leaves _stamp empty.
:stamp
        set "_stamp="
        set "_now_date=%DATE%"
        set "_now_time=%TIME%"
        set "_fmt="
        for /F "tokens=1,2,*" %%A in ('%REG% query "HKCU\Control Panel\International" /v sShortDate 2^>nul') do (
            if /I "%%A"=="sShortDate" set "_fmt=%%C"
        )
        if not defined _fmt exit /B 0
        :: The letters d, M and y in the order they first come in the format, after a dot that keeps _order defined
        set "_order=."
        for /L %%i in (0,1,31) do (
            set "_c=!_fmt:~%%i,1!"
            if "!_c!"=="d" if "!_order:d=!"=="!_order!" set "_order=!_order!d"
            if "!_c!"=="M" if "!_order:M=!"=="!_order!" set "_order=!_order!M"
            if "!_c!"=="y" if "!_order:y=!"=="!_order!" set "_order=!_order!y"
        )
        :: The words of the date that are numbers, in their order; a day name such as Wed is skipped
        set "_words=!_now_date:/= !"
        set "_words=!_words:.= !"
        set "_words=!_words:-= !"
        set "_words=!_words:,= !"
        set /a _dcount=0
        for %%w in (!_words!) do (
            set "_isnum=1"
            for /F "delims=0123456789" %%x in ("%%w") do set "_isnum="
            if defined _isnum (
                set /a _dcount+=1
                set "_dpart!_dcount!=%%w"
            )
        )
        if not "!_dcount!"=="3" exit /B 0
        set "_yy="
        set "_mo="
        set "_dd="
        for /L %%i in (1,1,3) do (
            set "_c=!_order:~%%i,1!"
            if "!_c!"=="d" set "_dd=!_dpart%%i!"
            if "!_c!"=="M" set "_mo=!_dpart%%i!"
            if "!_c!"=="y" set "_yy=!_dpart%%i!"
        )
        if not defined _dd exit /B 0
        if not defined _mo exit /B 0
        if not defined _yy exit /B 0
        set "_dd=0!_dd!"
        set "_dd=!_dd:~-2!"
        set "_mo=0!_mo!"
        set "_mo=!_mo:~-2!"
        if "!_yy:~2!"=="" set "_yy=20!_yy!"
        :: The time: every word must be a number, the hour has a leading space before 10
        set "_words=!_now_time::= !"
        set "_words=!_words:.= !"
        set "_words=!_words:,= !"
        set /a _tcount=0
        set "_bad="
        for %%w in (!_words!) do (
            for /F "delims=0123456789" %%x in ("%%w") do set "_bad=1"
            set /a _tcount+=1
            set "_tpart!_tcount!=%%w"
        )
        if defined _bad exit /B 0
        if !_tcount! LSS 3 exit /B 0
        set "_hh=0!_tpart1!"
        set "_hh=!_hh:~-2!"
        set "_stamp=!_yy!!_mo!!_dd!_!_hh!!_tpart2!!_tpart3!"
        :: Fifteen characters: eight digits, the underscore, six digits, and values in range
        for /F "delims=0123456789" %%x in ("!_stamp:_=!") do set "_bad=1"
        if not "!_stamp:~8,1!"=="_" set "_bad=1"
        if "!_stamp:~14,1!"=="" set "_bad=1"
        if not "!_stamp:~15!"=="" set "_bad=1"
        if "!_mo!"=="00" set "_bad=1"
        if "!_mo!" GTR "12" set "_bad=1"
        if "!_dd!"=="00" set "_bad=1"
        if "!_dd!" GTR "31" set "_bad=1"
        if "!_hh!" GTR "23" set "_bad=1"
        if defined _bad set "_stamp="
        exit /B 0

:: -------------------------------------------------------------------------------------
:: The next run number in _runid, four digits: one more than the highest setup_<nnnn>.log of the log folder.
:: Empty, with an error on the console, when setup_9999.log exists.
:next_number
        set "_runid="
        set "_lastlog="
        for /F "delims=" %%f in ('dir /b /o:n "%_logpath%\%_batchName%_*.log" 2^>nul ^| %FINDSTR% /r /i /x /c:"%_batchName%_[0-9][0-9][0-9][0-9]\.log"') do set "_lastlog=%%~nf"
        set /a "_runno=1"
        if defined _lastlog set /a "_runno=1!_lastlog:~-4! - 10000 + 1"
        if !_runno! GTR 9999 (
            echo  :: ERROR: %_logpath% holds %_batchName%_9999.log: move the old logs away
            exit /B 1
        )
        set "_runid=000!_runno!"
        set "_runid=!_runid:~-4!"
        exit /B 0

::
:: -------------------------------------------------------------------------------------
:: Checks
:: -------------------------------------------------------------------------------------
::
:create_log
        set "STEP=:create_log"

        if not exist "%_logpath%\" md "%_logpath%" 2>nul
        if not exist "%_logpath%\" (
            echo  :: ERROR: cannot create the log folder !_logpath!
            exit /B 1
        )
        (echo  ____________________________________________________________________________) >"%_LOGFILE%" 2>nul || (
            echo  :: ERROR: cannot write the log file !_LOGFILE!
            exit /B 1
        )
        set "_check_log_write=Yes"
        exit /B 0

:: -------------------------------------------------------------------------------------
:print_header
        set "STEP=:print_header"

        set "_os=undetected"
        for /F "tokens=*" %%v in ('ver') do set "_os=%%v"

        call :say " :: Batch name                                        : %_batchName%"
        call :say " :: Batch date                                        : %_batchdate%"
        call :say " :: Batch full name                                   : %_batchFullName%"
        call :say " :: Command list                                      : %_listfile%"
        call :say " :: Log file                                          : %_LOGFILE%"
        call :say " :: Run                                               : %_runid%"
        call :say " :: Started                                           : %DATE% %TIME%"
        call :say " :: Computer name                                     : %COMPUTERNAME%"
        call :say " :: User                                              : %USERNAME%"
        call :say " :: Processor architecture                            : %PROCESSOR_ARCHITECTURE%"
        call :say " :: OS                                                : %_os%"
        call :say " ____________________________________________________________________________"
        exit /B 0

:: -------------------------------------------------------------------------------------
:check_privileges
        set "STEP=:check_privileges"

        :: fltmc needs administrator rights and, unlike "net session", no Server service
        fltmc >nul 2>&1
        if errorlevel 1 (
            set "_admin=Error: no administrator rights, open the command prompt with Run as administrator"
            call :say " :: Administrator rights                              : ERROR"
            exit /B 1
        )
        set "_admin=Yes"
        call :say " :: Administrator rights                              : Passed"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Validate the whole list before anything runs: a block with a missing or an extra line
:: would otherwise shift every following line into the wrong role.
:check_list
        set "STEP=:check_list"

        if not exist "%_listfile%" (
            call :say " :: Command list                                      : ERROR not found"
            exit /B 1
        )
        call :scan_list check
        if not defined _parse_error call :check_components
        if defined _parse_error (
            call :say " :: Command list                                      : ERROR malformed"
            set "_msg= :: !_parse_error!"
            call :log
            exit /B 1
        )
        if !_entries! EQU 0 (
            call :say " :: Command list                                      : ERROR no entry"
            exit /B 1
        )
        call :say " :: Command list                                      : Passed, %_entries% entries, %_comp_count% components"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Every need of a component names a declared component, and the screen of :confirm has
:: one digit per component, so 9 components at most.
:check_components
        if !_comp_count! GTR 9 (
            set "_parse_error=%_comp_count% components are declared, 9 at most"
            exit /B 0
        )
        for /L %%i in (1,1,!_comp_count!) do (
            if defined _comp_needs_%%i (
                for %%n in (!_comp_needs_%%i!) do (
                    call :component_index %%n
                    if !_found_index! EQU 0 set "_parse_error=the component !_comp_key_%%i! needs %%n, which no #@component line declares"
                )
            )
        )
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Show what the run does and its components with [X], then ask the user to go on. A digit
:: selects or clears a component and keeps the needs (:toggle_component). choice reads the
:: given keys in every Windows language; without an answer within _confirm_timeout seconds
:: it answers N, so an unattended run without /yes changes nothing. Returns 0 to go on, 1 to cancel.
:confirm
        set "STEP=:confirm"

        call :say " ____________________________________________________________________________"
        call :say " :: What this run does:"
        call :say " ::   - it installs or configures the selected components below, on this PC and in its"
        call :say " ::     Ubuntu distribution of WSL"
        call :say " ::   - each entry is checked first, and an entry already present is skipped"
        call :say " ::   - some entries restart Docker Desktop and Ubuntu, one may ask for a Windows restart"
        call :say " ::   - each entry must pass before the next one starts"
        call :say " ::   - the %_entries% entries and their components are listed in the log"
        call :say " ::   - D in the menu changes a value of the vault %SETUP_VAULT%"
        call :scan_list plan
:confirm_screen
        call :say " ____________________________________________________________________________"
        call :show_components
        call :say " ____________________________________________________________________________"
        if defined _assume_yes (
            call :say " :: Confirmation                                      : /yes given, the run goes on"
            exit /B 0
        )
        set "_choice_keys="
        for /L %%i in (1,1,!_comp_count!) do set "_choice_keys=!_choice_keys!%%i"
        choice /C !_choice_keys!YND /T %_confirm_timeout% /D N /M " :: 1-%_comp_count%: select or clear a component, Y: go on, D: change a value of the vault, N: cancel"
        set "_answer=!errorlevel!"
        set /a _answer_yes=_comp_count+1, _answer_no=_comp_count+2, _answer_vault=_comp_count+3
        if !_answer! GEQ 1 if !_answer! LEQ !_comp_count! (
            call :toggle_component !_answer!
            goto :confirm_screen
        )
        if !_answer! EQU !_answer_vault! (
            call :say " :: Confirmation                                      : D, change of the vault asked by %USERNAME%"
            call :change_vault
            if errorlevel 2 exit /B 2
            goto :confirm_screen
        )
        if !_answer! EQU !_answer_yes! (
            call :say " :: Confirmation                                      : Accepted by %USERNAME%"
            exit /B 0
        )
        if !_answer! EQU !_answer_no! (
            call :say " :: Confirmation                                      : Refused, or no answer within %_confirm_timeout% seconds"
            exit /B 1
        )
        call :say " :: Confirmation                                      : No answer could be read"
        exit /B 1

:: -------------------------------------------------------------------------------------
:: The components with [X] when selected, and the numbers of the components each one needs.
:show_components
        call :say " :: Components of this run, [X] selected:"
        for /L %%i in (1,1,!_comp_count!) do (
            if "!_comp_on_%%i!"=="1" (set "_box=[X]") else (set "_box=[ ]")
            set "_needs_text="
            if defined _comp_needs_%%i (
                for %%n in (!_comp_needs_%%i!) do (
                    call :component_index %%n
                    set "_needs_text=!_needs_text! !_found_index!"
                )
                set "_needs_text=, needs!_needs_text!"
            )
            set "_msg= ::   !_box! %%i. !_comp_label_%%i!!_needs_text!"
            call :log
        )
        call :say " ::   [X]    winget (App Installer): always"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Select or clear the component of the given number.
:toggle_component
        if "!_comp_on_%~1!"=="1" (
            if defined _vault_clear if /I "!_comp_key_%~1!"=="!_vault_component!" (
                call :say " :: Vault                                             : In clear, its component stays selected"
                exit /B 0
            )
            call :clear_component %~1
        ) else (
            call :select_component %~1
        )
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Select a component and, first, every component it needs.
:select_component
        if "!_comp_on_%~1!"=="1" exit /B 0
        set "_comp_on_%~1=1"
        if not defined _comp_needs_%~1 exit /B 0
        for %%n in (!_comp_needs_%~1!) do (
            call :component_index %%n
            call :select_component !_found_index!
        )
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Clear a component and every component that needs it.
:clear_component
        if not "!_comp_on_%~1!"=="1" exit /B 0
        set "_comp_on_%~1=0"
        for /L %%j in (1,1,!_comp_count!) do (
            if defined _comp_needs_%%j (
                for %%n in (!_comp_needs_%%j!) do (
                    if /I "%%n"=="!_comp_key_%~1!" call :clear_component %%j
                )
            )
        )
        exit /B 0

:: -------------------------------------------------------------------------------------
:: The number of the component whose key is given, in _found_index; 0 when no component has it.
:component_index
        set "_found_index=0"
        for /L %%i in (1,1,!_comp_count!) do if /I "!_comp_key_%%i!"=="%~1" set "_found_index=%%i"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: The component of the current entry, from the [key] that starts its label: _entry_key, and
:: _entry_index (0 for [base]). Returns 1 when the label has no [key] of a declared component.
:entry_component
        set "_entry_key="
        set "_entry_index=0"
        if not "!_label:~0,1!"=="[" exit /B 1
        for /F "tokens=1 delims=]" %%k in ("!_label:~1!") do set "_entry_key=%%k"
        if not defined _entry_key exit /B 1
        if /I "!_entry_key!"=="base" exit /B 0
        call :component_index !_entry_key!
        if !_found_index! EQU 0 exit /B 1
        set "_entry_index=!_found_index!"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: A "#@component <key> <needs or -> <label>" line of the list declares a component.
:read_component
        set "_rc_key="
        set "_rc_needs="
        set "_rc_label="
        for /F "tokens=2,3,*" %%a in ("!_line!") do (
            set "_rc_key=%%a"
            set "_rc_needs=%%b"
            set "_rc_label=%%c"
        )
        if not defined _rc_label (
            set "_parse_error=Line !_lineno!: a #@component line needs a key, its needs or -, and a label"
            exit /B 0
        )
        call :component_index !_rc_key!
        if !_found_index! GTR 0 (
            set "_parse_error=Line !_lineno!: the component !_rc_key! is declared twice"
            exit /B 0
        )
        set /a _comp_count+=1
        set "_comp_key_!_comp_count!=!_rc_key!"
        set "_comp_needs_!_comp_count!="
        if not "!_rc_needs!"=="-" set "_comp_needs_!_comp_count!=!_rc_needs!"
        set "_comp_label_!_comp_count!=!_rc_label!"
        set "_comp_on_!_comp_count!=1"
        exit /B 0

::
:: -------------------------------------------------------------------------------------
:: List reader
:: -------------------------------------------------------------------------------------
::
:: Read the list with its line numbers, so that an error names the line.
:: Mode "check" only validates the blocks and counts them; mode "run" runs each entry.
:: findstr /n prints every line, blank ones included, as "<number>:<content>": a counter gives the number,
:: and !_line:*:=! removes the text up to the FIRST ":" only. A "tokens=1,* delims=:" split would also
:: remove the ":" that starts an internal step such as ":wait_engine".
:scan_list
        set "_mode=%~1"
        set "_slot=0"
        set "_entries_seen=0"
        set "_lineno=0"
        for /F "delims=" %%a in ('%FINDSTR% /n "^" "%_listfile%"') do (
            set /a _lineno+=1
            set "_line=%%a"
            set "_line=!_line:*:=!"
            call :on_line
        )
        :: The end of the file closes the last block
        set "_line="
        call :end_block
        if "%_mode%"=="check" set "_entries=%_entries_seen%"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: One line of the list: a blank line or a comment closes the current block,
:: any other line is the next of its three lines.
:on_line
        if defined _parse_error exit /B 0
        if defined _stop exit /B 0
        call :trim_line
        if not defined _line goto :end_block
        if "!_line:~0,12!"=="#@component " (
            if "!_mode!"=="check" call :read_component
            goto :end_block
        )
        if "!_line:~0,1!"=="#" goto :end_block
        set /a _slot+=1
        if !_slot! EQU 1 (
            set "_label=!_line!"
            set "_label_lineno=!_lineno!"
            exit /B 0
        )
        if !_slot! EQU 2 (
            set "_cmd=!_line!"
            exit /B 0
        )
        if !_slot! EQU 3 (
            set "_verify=!_line!"
            exit /B 0
        )
        set "_parse_error=Line !_lineno!: the entry that starts at line !_label_lineno! has more than three lines"
        exit /B 0

:: -------------------------------------------------------------------------------------
:end_block
        if defined _parse_error exit /B 0
        if defined _stop exit /B 0
        if !_slot! EQU 0 exit /B 0
        if !_slot! LSS 3 (
            set "_parse_error=Line !_label_lineno!: the entry is incomplete, it needs a label, an install command and a verify command"
            exit /B 0
        )
        set "_slot=0"
        set /a _entries_seen+=1
        if "!_mode!"=="check" (
            call :entry_component
            if errorlevel 1 set "_parse_error=Line !_label_lineno!: the label must start with [base] or with the [key] of a #@component line"
        )
        if "!_mode!"=="plan" (
            set "_msg=    [plan] !_entries_seen!. !_label!"
            call :trace
        )
        if "!_mode!"=="run" call :run_entry
        exit /B 0

:: -------------------------------------------------------------------------------------
:trim_line
        if not defined _line exit /B 0
        if "!_line:~0,1!"==" " (
            set "_line=!_line:~1!"
            goto :trim_line
        )
        if "!_line:~-1!"==" " (
            set "_line=!_line:~0,-1!"
            goto :trim_line
        )
        exit /B 0

::
:: -------------------------------------------------------------------------------------
:: Entry runner
:: -------------------------------------------------------------------------------------
::
:run_entry
        set "STEP=:run_entry"

        set /a _index+=1
        call :say " :: ........................................................................."
        set "_msg= :: [!_index!/!_entries!] !_label!"
        call :log
        set "_msg=    [entry] line !_label_lineno! of !_listfile!"
        call :trace

        :: An entry of a component the user cleared does not run
        call :entry_component
        set "_entry_on=1"
        if !_entry_index! GTR 0 for %%c in (!_entry_index!) do set "_entry_on=!_comp_on_%%c!"
        if not "!_entry_on!"=="1" (
            call :say " :: Component                                         : Not selected, skipped"
            set /a _unselected+=1
            exit /B 0
        )

        set "_exec_step=pre-check"
        set "_exec_cmd=!_verify!"
        call :run_command
        if !_rc! EQU 0 (
            call :say " :: Pre-check                                         : Present, skipped"
            set /a _present+=1
            exit /B 0
        )
        call :say " :: Pre-check                                         : Not present"

        call :say " :: Install                                           : Running, output in the log"
        set "_exec_step=install"
        set "_exec_cmd=!_cmd!"
        call :run_command
        set "_install_rc=!_rc!"
        if "!_install_rc!"=="%_console_code%" call :run_console
        if "!_install_rc!"=="%_action_code%" (
            call :say " :: Install                                           : ACTION REQUIRED, see the ACTION lines above"
            goto :entry_action
        )
        call :is_reboot_code
        if defined _is_reboot (
            set "_reboot=1"
            set "_msg= :: Install                                           : Restart required, exit code !_install_rc!"
            call :log
        ) else if !_install_rc! NEQ 0 (
            set "_msg= :: Install                                           : ERROR exit code !_install_rc!"
            call :log
            goto :entry_failed
        ) else (
            call :say " :: Install                                           : Passed"
        )

        :: An installer adds its folder to PATH in the registry, not in this command prompt.
        :: The test comes first: in a .cmd file a successful "set" resets errorlevel to 0.
        call :refresh_path
        if errorlevel 1 goto :entry_failed
        set "STEP=:run_entry"

        set "_exec_step=verify"
        set "_exec_cmd=!_verify!"
        call :run_command
        if !_rc! EQU 0 (
            call :say " :: Verify                                            : Passed"
            set /a _installed+=1
            exit /B 0
        )
        if defined _is_reboot (
            call :say " :: Verify                                            : Pending, restart Windows then run setup.cmd again"
            set /a _pending+=1
            exit /B 0
        )
        set "_msg= :: Verify                                            : ERROR exit code !_rc!"
        call :log

:entry_failed
        set "_failed_label=!_label!"
        set /a _failed+=1
        set "_stop=1"
        exit /B 0

:: The install waits for the user: not a failure, the run stops so that the user can act.
:entry_action
        set "_action_label=!_label!"
        set /a _actions+=1
        set "_stop=1"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Run _exec_cmd through cmd /c, its output appended to the log; the exit code goes to _rc.
:: Standard input is empty, so a command that waits for an answer fails instead of hanging.
:: A line that starts with ":" goes to :run_internal instead.
:run_command
        set "_msg=    [!_exec_step!] !_exec_cmd!"
        call :trace
        if "!_exec_cmd:~0,1!"==":" goto :run_internal
        cmd /d /s /c "!_exec_cmd!" >"%_cmdout%" 2>&1 <nul
        set "_rc=!errorlevel!"
        :: An install, or the verify after it, that does not pass shows its ACTION and ERROR lines
        if not exist "%_cmdout%" (
            set "_msg=    [!_exec_step!] no output file !_cmdout!, the command may not have run"
            call :trace
        ) else (
            type "%_cmdout%" >>"%_LOGFILE%"
            if not "!_exec_step!"=="pre-check" if not "!_rc!"=="0" call :show_messages
            del "%_cmdout%" >nul 2>&1
        )
        set "_msg=    [!_exec_step!] exit code !_rc!"
        call :trace
        call :keep_codepage
        exit /B 0

:: -------------------------------------------------------------------------------------
:: The install exited with _console_code: it must ask the user in the window. It runs again at once with
:: the window as its input and output and SETUP_CONSOLE set; the log gets its exit code, not its output,
:: which holds what the user types. With /yes nobody answers: the entry waits for the user like an ACTION.
:: The new exit code goes to _rc and _install_rc.
:run_console
        if defined _assume_yes (
            set "_install_rc=%_action_code%"
            set "_rc=%_action_code%"
            exit /B 0
        )
        set "_action_msg="
        call :say " :: Install                                           : Runs again in this window, it asks you"
        set "_msg=    [install] in this window: !_cmd!"
        call :trace
        set "SETUP_CONSOLE=1"
        cmd /d /s /c "!_cmd!"
        set "_rc=!errorlevel!"
        set "SETUP_CONSOLE="
        set "_install_rc=!_rc!"
        set "_msg=    [install] in this window, exit code !_rc!"
        call :trace
        call :keep_codepage
        exit /B 0

:: -------------------------------------------------------------------------------------
:: The active code page of the console, in the variable named by the argument, empty when it cannot be read.
:: chcp prints a translated text ("Active code page: 850", "Page de codes active : 850"): its number is the last word.
:read_codepage
        set "%~1="
        set "_cp_line="
        set "_cp_word="
        for /F "tokens=*" %%c in ('chcp') do set "_cp_line=%%c"
        if not defined _cp_line exit /B 0
        for %%w in (!_cp_line!) do set "_cp_word=%%w"
        if defined _cp_word set "_cp_word=!_cp_word:.=!"
        :: Any character other than a digit leaves a token, which clears the value
        if defined _cp_word for /F "delims=0123456789" %%x in ("!_cp_word!") do set "_cp_word="
        set "%~1=!_cp_word!"
        exit /B 0

:: -------------------------------------------------------------------------------------
:: A program run by an entry (wsl.exe, sops) can switch the console to another code page, and the console then draws
:: its text in another way. setup.cmd changes no code page itself: after each command, it puts back the code page the
:: window had at the start, and the log names the step that changed it.
:keep_codepage
        if not defined _cp_orig exit /B 0
        call :read_codepage _cp_now
        if not defined _cp_now exit /B 0
        if "!_cp_now!"=="!_cp_orig!" exit /B 0
        set "_msg=    [codepage] !_exec_step! of entry !_index! changed the code page from !_cp_orig! to !_cp_now!: set back to !_cp_orig!"
        call :trace
        chcp !_cp_orig! >nul 2>&1
        exit /B 0

:: -------------------------------------------------------------------------------------
:: An install that did not pass: show on the console the lines of its output that start with
:: "ACTION:" or "ERROR:", which are already in the log; keep the last ACTION line for the closing block.
:show_messages
        for /F "usebackq delims=" %%l in ("%_cmdout%") do (
            set "_out_line=%%l"
            if "!_out_line:~0,7!"=="ACTION:" (
                echo( :: !_out_line!
                set "_action_msg=!_out_line!"
            )
            if "!_out_line:~0,6!"=="ERROR:" echo( :: !_out_line!
        )
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Call the function of this file that the line names, with the rest of the line as its
:: arguments. Only the functions of _internal_steps can be called this way.
:run_internal
        set "_int_name="
        set "_int_args="
        for /F "tokens=1,*" %%a in ("!_exec_cmd!") do (
            set "_int_name=%%a"
            set "_int_args=%%b"
        )
        set "_int_known="
        for %%n in (%_internal_steps%) do if /I "!_int_name!"=="%%n" set "_int_known=1"
        if not defined _int_known (
            set "_msg= :: Internal step                                     : ERROR unknown !_int_name!, known: %_internal_steps%"
            call :log
            set "_rc=1"
            exit /B 0
        )
        call !_int_name! !_int_args!
        set "_rc=!errorlevel!"
        set "_msg=    [!_exec_step!] exit code !_rc!"
        call :trace
        call :keep_codepage
        exit /B 0

:: -------------------------------------------------------------------------------------
:is_reboot_code
        set "_is_reboot="
        for %%c in (%_reboot_codes%) do (
            if "!_rc!"=="%%c" set "_is_reboot=1"
        )
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Rebuild PATH from the machine and user values in the registry, so that a tool
:: installed by an earlier entry is found by the verify commands that follow.
:refresh_path
        set "STEP=:refresh_path"

        set "_syspath="
        set "_usrpath="
        for /F "tokens=1,2,*" %%A in ('%REG% query "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" /v Path 2^>nul') do (
            if /I "%%A"=="Path" set "_syspath=%%C"
        )
        for /F "tokens=1,2,*" %%A in ('%REG% query "HKCU\Environment" /v Path 2^>nul') do (
            if /I "%%A"=="Path" set "_usrpath=%%C"
        )
        if not defined _syspath (
            call :say " :: Refresh PATH                                      : ERROR cannot read the machine PATH"
            exit /B 1
        )
        :: The registry values hold %SystemRoot% and the like: call expands them a second time
        call set "PATH=%_syspath%;%_usrpath%"
        set "_msg=    [path] !PATH!"
        call :trace
        exit /B 0

::
:: -------------------------------------------------------------------------------------
:: Internal steps: the waits a one-line command of the list cannot express
:: -------------------------------------------------------------------------------------
::
:: Wait up to 3 minutes for "docker info" to answer: 36 tries, 5 seconds apart. Returns 1 on timeout.
:wait_engine
        set "STEP=:wait_engine"
        set /a _tries=0
:wait_engine_loop
        "%DOCKER_BIN%\docker.exe" info >nul 2>&1
        if not errorlevel 1 (
            call :say " :: Docker engine                                     : Answers"
            exit /B 0
        )
        set /a _tries+=1
        if !_tries! GEQ 36 (
            call :say " :: Docker engine                                     : ERROR no answer after 3 minutes"
            exit /B 1
        )
        set "_msg= :: Docker engine                                     : Waiting, attempt !_tries!/36"
        call :log
        call :sleep 5
        if errorlevel 1 exit /B 1
        goto :wait_engine_loop

:: -------------------------------------------------------------------------------------
:: Wait until "docker info" works inside the distribution given as argument: Docker Desktop has
:: injected its CLI there AND started its socket proxy. Round 1 waits up to 2 minutes (24 tries,
:: 5 seconds apart). When it times out, the distribution restarts, so that Docker Desktop provisions
:: it again, and round 2 waits 2 more minutes. Returns 1 when both rounds time out.
:wait_integration
        set "STEP=:wait_integration"
        set "_distro=%~1"
        if not defined _distro (
            call :say " :: WSL integration                                   : ERROR no distribution given"
            exit /B 1
        )
        set /a _round=1
        set /a _tries=0
:wait_integration_loop
        wsl -d %_distro% -e docker info >nul 2>&1
        if not errorlevel 1 (
            call :say " :: WSL integration                                   : Docker answers inside %_distro%"
            exit /B 0
        )
        set /a _tries+=1
        if !_tries! LSS 24 (
            set "_msg= :: WSL integration                                   : Waiting, round !_round!, attempt !_tries!/24"
            call :log
            call :sleep 5
            if errorlevel 1 exit /B 1
            goto :wait_integration_loop
        )
        if !_round! GEQ 2 (
            call :say " :: WSL integration                                   : ERROR Docker does not answer inside %_distro% after 2 rounds of 2 minutes"
            exit /B 1
        )
        call :say " :: WSL integration                                   : Restarting %_distro% for round 2"
        wsl --terminate %_distro% >>"%_LOGFILE%" 2>&1
        call :sleep 5
        if errorlevel 1 exit /B 1
        wsl -d %_distro% -e true >>"%_LOGFILE%" 2>&1
        set /a _round=2
        set /a _tries=0
        goto :wait_integration_loop

:: -------------------------------------------------------------------------------------
:: Wait the number of seconds given as argument with timeout, the wait of Windows: it sends nothing on
:: the network, unlike a ping loop, which security tools flag. timeout needs the window as its input: it
:: refuses an input redirected from a file or from nul, and fails with "Access is denied" on an input
:: redirected from con. It runs here with the input of setup.cmd, the window. Returns 1 when the wait
:: failed, so that a loop of tries stops instead of trying again at once.
:sleep
        timeout /t %~1 /nobreak >nul 2>>"%_LOGFILE%"
        if not errorlevel 1 exit /B 0
        call :say " :: Pause                                             : WARNING the wait of %~1 seconds failed, see the log"
        exit /B 1

:: -------------------------------------------------------------------------------------
:: The pause at the end of a run, in seconds: shown on the console, then waited.
:pause_end
        set /a "_pause_minutes=%~1 / 60"
        call :say " :: Pause                                             : %_pause_minutes% minute(s), to read the messages above"
        call :sleep %~1
        exit /B 0

::
:: -------------------------------------------------------------------------------------
:: Output
:: -------------------------------------------------------------------------------------
::
:: Write the text of _msg to the console and to the log.
:: Delayed expansion prints quotes, pipes and ampersands as they are.
:log
        echo(!_msg!
        >>"%_LOGFILE%" echo(!_msg!
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Write a fixed text to the console and to the log.
:say
        set "_msg=%~1"
        call :log
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Write the text of _msg to the log only: command lines, exit codes, PATH.
:trace
        >>"%_LOGFILE%" echo(!_msg!
        exit /B 0

:: -------------------------------------------------------------------------------------
:: Write an Application event: a failure to write it is reported, never fatal.
:event
        eventcreate /ID %~1 /L APPLICATION /T %~2 /SO "%_eventSource%" /D "%~3" >>"%_LOGFILE%" 2>&1
        if errorlevel 1 call :say " :: Event log entry                                   : WARNING not written, see the log"
        exit /B 0

:: -------------------------------------------------------------------------------------
:summary
        set /a _notrun=_entries-_index
        call :say " ____________________________________________________________________________"
        call :say " :: Entries                                           : %_entries%"
        call :say " :: Installed                                         : %_installed%"
        call :say " :: Already present                                   : %_present%"
        call :say " :: Pending restart                                   : %_pending%"
        call :say " :: Failed                                            : %_failed%"
        call :say " :: Action required                                   : %_actions%"
        call :say " :: Not selected                                      : %_unselected%"
        call :say " :: Not run                                           : %_notrun%"
        exit /B 0

::
:: -------------------------------------------------------------------------------------
:: Endings
:: -------------------------------------------------------------------------------------
::
:abend
        call :say " ____________________________________________________________________________"
        call :say " ::"
        call :say " :: JOB ABENDED IN STEP %STEP%"
        call :say " ::"
        call :say " ____________________________________________________________________________"
        call :say " ::"
        call :say " :: ---> For debug:"
        if defined _failed_label (
            set "_msg= :: Failed entry                                      : !_failed_label!"
            call :log
        )
        call :say " :: Check admin rights                                : %_admin%"
        call :say " :: Check log write                                   : %_check_log_write%"
        call :vault_state
        if defined _vault_clear (
            call :say " :: WARNING                                           : the vault is IN CLEAR"
            call :say " ::   %SETUP_VAULT%: run setup.cmd again to encrypt it"
        )
        call :say " :: Log file                                          : %_LOGFILE%"
        call :say " ____________________________________________________________________________"
        call :event 999 ERROR "Ended in error, see %_LOGFILE%"
        call :pause_end %_pause_error%
        exit /B 1

:: -------------------------------------------------------------------------------------
:: An entry waits for the user: show what to do, then stop without an error.
:action_required
        call :say " ____________________________________________________________________________"
        call :say " ::"
        call :say " :: ACTION REQUIRED"
        call :say " ::"
        set "_msg= :: Entry                                             : !_action_label!"
        call :log
        if defined _action_msg (
            set "_msg= :: !_action_msg!"
            call :log
        )
        call :vault_state
        if defined _vault_clear (
            call :say " :: WARNING                                           : the vault is IN CLEAR"
            call :say " ::   %SETUP_VAULT%: run setup.cmd again to encrypt it"
        )
        call :say " :: Then run setup.cmd again: the entries already done are skipped"
        call :say " :: Log file                                          : %_LOGFILE%"
        call :say " ____________________________________________________________________________"
        call :event 3 WARNING "Action required, see %_LOGFILE%"
        call :pause_end %_pause_normal%
        exit /B 2

:: -------------------------------------------------------------------------------------
:: The user did not confirm the run: no entry ran.
:cancelled
        call :say " ____________________________________________________________________________"
        call :say " :: Run cancelled                                     : no entry was run"
        call :say " :: Log file                                          : %_LOGFILE%"
        call :say " ____________________________________________________________________________"
        call :event 4 INFORMATION "Cancelled by the user before any entry ran"
        call :pause_end %_pause_normal%
        exit /B 1223

:: -------------------------------------------------------------------------------------
:restart_needed
        call :say " ____________________________________________________________________________"
        call :say " ::"
        call :say " :: Restart Windows                                   : Required to finish"
        call :say " :: Then run setup.cmd again to verify every entry"
        call :say " :: Log file                                          : %_LOGFILE%"
        call :say " ____________________________________________________________________________"
        call :event 2 WARNING "Restart Windows to finish, see %_LOGFILE%"
        call :pause_end %_pause_normal%
        exit /B 3010

:: -------------------------------------------------------------------------------------
:END
        set "STEP=:END"

        call :say " ____________________________________________________________________________"
        call :say " ::"
        call :say " :: job ended                                         : That's all, folks"
        call :say " :: Log file                                          : %_LOGFILE%"
        call :say " ____________________________________________________________________________"
        call :event 1 INFORMATION "Ended successfully"
        call :pause_end %_pause_normal%
        exit /B 0
