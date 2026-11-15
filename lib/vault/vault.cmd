@echo off
:: The vault of this PC: the file %USERPROFILE%\.vault\vault.yaml, in the folder %USERPROFILE%\.vault that also holds
:: the age key of this PC (age-key.txt). Windows encrypts the files created in that folder with EFS: they open for
:: this Windows account on this PC only. sops reads the key of this PC from its file, named by SOPS_AGE_KEY_FILE.
:: Windows Home has no EFS and is refused. The vault is encrypted for two keys: the key of this PC, and the recovery
:: key, whose file the user keeps off the PC. The vault itself names its two public keys: no other file does.
:: Run by commands.lst and by setup.cmd, which set SETUP_VAULT, SETUP_VAULT_DIR, SETUP_TEMPLATES, SOPS_EXE and
:: AGE_KEYGEN_EXE:
::     vault.cmd folder        makes the folder, gives it access for this user and SYSTEM only, and has Windows
::                             encrypt the files created in it (EFS)
::     vault.cmd folder-check  exit 0 when the folder has that access and a file created in it comes out encrypted
::     vault.cmd key           makes the random key of this PC in age-key.txt, or takes the keys.txt of an older
::                             version and deletes it once both give the same public key
::     vault.cmd key-check     exit 0 when age-key.txt gives a key and is encrypted, and no keys.txt is left
::     vault.cmd recovery      recovery-key.txt still in the folder: asks to put it off the PC (exit code 3001)
::     vault.cmd recovery-check  exit 0 when recovery-key.txt is not in the folder
::     vault.cmd encrypt       no vault, or a vault in clear with every value empty: copies the template when
::                             there is none and asks for the values (exit code 3001). A vault in clear with
::                             values: encrypts it in place for the key of the PC and the recovery key, the one
::                             the vault had before it was decrypted, else a new one in recovery-key.txt, which
::                             the user then puts off the PC (exit code 3001). An encrypted vault that the key of
::                             the PC does not open: exit code 3002, and with SETUP_CONSOLE set, opens it with the
::                             file of the recovery key and encrypts it again for a new key of the PC. Then gives
::                             the vault file access for this user and SYSTEM only, and deletes the former files
::                             once the vault opens with the key of the PC
::     vault.cmd check         exit 0 when the vault is encrypted for exactly two keys, the key of the PC one of
::                             them, opens with the key of the PC, has access for this user and SYSTEM only, and
::                             no former file is left in the folder
::     vault.cmd decrypt       decrypts the vault in place for a change of its values (menu key D of setup.cmd):
::                             with the key of the PC, else with the file of the recovery key: recovery-key.txt
::                             when it is still on the PC, else the file whose path the user types. It hands the
::                             recovery key of the vault to setup.cmd in SETUP_VAULT_REC, for the encryption that
::                             follows the change
:: The keys of the vault are fixed: the setup never adds a key to an encrypted vault, and encrypts the vault again
:: only for the key of the PC and the recovery key that the vault held.
:: No secret is ever printed or typed. The error output of sops is never shown: sops quotes the value in its error
:: when a value was changed by hand in the encrypted file, and the output of the entries goes to the log.
:: Accounts are named by their security identifiers and states are read from flags, never from a translated text.
setlocal EnableExtensions DisableDelayedExpansion
for %%v in (SETUP_VAULT SETUP_VAULT_DIR SETUP_TEMPLATES SOPS_EXE AGE_KEYGEN_EXE) do if not defined %%v (
    echo ERROR: %%v is not set, run this file through setup.cmd
    exit /b 1
)
set "_key=%SETUP_VAULT_DIR%\age-key.txt"
set "_reckey=%SETUP_VAULT_DIR%\recovery-key.txt"
:: Set only by this file during one mode: never taken from the environment
set "_recovered="
set "_newrec="
set "_cipher=%SystemRoot%\System32\cipher.exe"
set "_icacls=%SystemRoot%\System32\icacls.exe"
:: sops reads the key of this PC from its file only: no key in the environment, no key command
set "SOPS_AGE_KEY="
set "SOPS_AGE_KEY_CMD="
set "SOPS_AGE_KEY_FILE=%_key%"
if /I "%~1"=="folder" goto :folder
if /I "%~1"=="folder-check" goto :folder_check
if /I "%~1"=="key" goto :key
if /I "%~1"=="key-check" goto :key_check
if /I "%~1"=="recovery" goto :recovery
if /I "%~1"=="recovery-check" goto :recovery_check
if /I "%~1"=="encrypt" goto :encrypt
if /I "%~1"=="check" goto :check
if /I "%~1"=="decrypt" goto :decrypt
echo ERROR: usage: vault.cmd folder, folder-check, key, key-check, recovery, recovery-check, encrypt, check or decrypt
exit /b 2

:: -------------------------------------------------------------------------------------
:: The folder of the vault: access for this user and SYSTEM only, and EFS for the files created in it. The reader
:: and the keeper of the key of a former version (age-key.cmd, age-key-store.cmd) are deleted: nothing runs them.
:folder
call :edition || exit /b 1
if not exist "%SETUP_VAULT_DIR%\" md "%SETUP_VAULT_DIR%"
if not exist "%SETUP_VAULT_DIR%\" (
    echo ERROR: cannot make %SETUP_VAULT_DIR%
    exit /b 1
)
call :acl_set "%SETUP_VAULT_DIR%" dir || exit /b 1
"%_cipher%" /e "%SETUP_VAULT_DIR%" >nul 2>&1
call :efs_probe || exit /b 1
del "%SETUP_VAULT_DIR%\age-key.cmd" "%SETUP_VAULT_DIR%\age-key-store.cmd" >nul 2>&1
echo %SETUP_VAULT_DIR%: access for this user and SYSTEM only, new files encrypted by Windows
exit /b 0

:folder_check
call :acl_check "%SETUP_VAULT_DIR%" || exit /b 1
call :efs_probe || exit /b 1
if exist "%SETUP_VAULT_DIR%\age-key.cmd" (
    echo age-key.cmd of a former version is still in %SETUP_VAULT_DIR%
    exit /b 1
)
if exist "%SETUP_VAULT_DIR%\age-key-store.cmd" (
    echo age-key-store.cmd of a former version is still in %SETUP_VAULT_DIR%
    exit /b 1
)
echo %SETUP_VAULT_DIR%: new files encrypted by Windows
exit /b 0

:: Windows Home has no EFS: say so before anything is made. Its edition identifiers start with Core.
:edition
set "_edition="
for /f "tokens=3" %%e in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v EditionID 2^>nul ^| findstr /i "EditionID"') do set "_edition=%%e"
if not defined _edition (
    echo ERROR: cannot read the edition of Windows
    exit /b 1
)
if /I "%_edition:~0,4%"=="Core" (
    echo ERROR: Windows %_edition% is a Home edition, which has no EFS to keep the key of this PC. The setup needs Windows Pro, Enterprise or Education
    exit /b 1
)
exit /b 0

:: A file created in the folder must come out encrypted: that proves both the mark of the folder and EFS.
:efs_probe
set "_probe=%SETUP_VAULT_DIR%\efs-check.tmp"
(echo efs check) >"%_probe%" 2>nul
if not exist "%_probe%" (
    echo ERROR: cannot write in %SETUP_VAULT_DIR%
    exit /b 1
)
call :efs_check "%_probe%"
set "_rc=%errorlevel%"
del "%_probe%" >nul 2>&1
if not "%_rc%"=="0" (
    echo %SETUP_VAULT_DIR%: a new file there is not encrypted by Windows
    exit /b 1
)
exit /b 0

:: Exit 0 when cipher lists the file %1 as encrypted: it marks each name with E, encrypted, or U, not encrypted.
:: The command of for /f starts with call, because cmd strips the quotes of a command that starts with one.
:efs_check
set "_efs="
for /f "tokens=1,*" %%a in ('call "%_cipher%" "%~1" 2^>nul') do if /I "%%b"=="%~nx1" set "_efs=%%a"
if "%_efs%"=="E" exit /b 0
exit /b 1

:: -------------------------------------------------------------------------------------
:: The key of this PC, made in the encrypted folder. age-key.txt is never replaced. The keys.txt of an older version
:: becomes age-key.txt, and is deleted only when both give the same public key. The age-key.dpapi of a former
:: version is kept by DPAPI, which only PowerShell reads: it is renamed, the mode encrypt of the next entry opens
:: the vault with the file of the recovery key, then deletes it once the vault opens with the new key.
:key
if exist "%_key%" (
    echo ERROR: %_key% exists and is never replaced. If the key of this PC is lost, choose D in the menu of setup.cmd: it opens the vault with the recovery key
    exit /b 1
)
if exist "%SETUP_VAULT_DIR%\age-key.dpapi" (
    ren "%SETUP_VAULT_DIR%\age-key.dpapi" age-key.dpapi.unread || exit /b 1
    echo age-key.dpapi of a former version is renamed age-key.dpapi.unread: a new key is made, and the entry of the vault asks for the file of the recovery key to open the vault once
)
findstr /B /C:"AGE-SECRET-KEY-" "%SETUP_VAULT_DIR%\keys.txt" >nul 2>&1 || del "%SETUP_VAULT_DIR%\keys.txt" 2>nul
if exist "%SETUP_VAULT_DIR%\keys.txt" goto :key_convert
call :key_make
exit /b %errorlevel%

:: A new random key in age-key.txt, encrypted by Windows. A key that cannot be encrypted is deleted: no vault is
:: encrypted for it yet.
:key_make
"%AGE_KEYGEN_EXE%" -o "%_key%" >nul 2>&1
if not exist "%_key%" (
    echo ERROR: age-keygen made no key in %_key%
    exit /b 1
)
call :key_secure && exit /b 0
del "%_key%" >nul 2>&1
exit /b 1

:: The key file encrypted by Windows: a new file of the encrypted folder already is, cipher /e makes sure of it.
:key_secure
"%_cipher%" /e "%_key%" >nul 2>&1
call :efs_check "%_key%" && exit /b 0
echo ERROR: %_key% is not encrypted by Windows
exit /b 1

:key_convert
copy /y "%SETUP_VAULT_DIR%\keys.txt" "%_key%" >nul
if not exist "%_key%" (
    echo ERROR: keys.txt could not be copied to %_key%
    exit /b 1
)
call :key_secure || (
    del "%_key%" >nul 2>&1
    exit /b 1
)
call :pc_public _new_pub
set "_old_pub="
for /f "usebackq delims=" %%p in (`call "%AGE_KEYGEN_EXE%" -y "%SETUP_VAULT_DIR%\keys.txt" 2^>nul`) do set "_old_pub=%%p"
if not defined _new_pub (
    echo ERROR: age-key.txt gives no key, keys.txt is kept
    exit /b 1
)
if not "%_new_pub%"=="%_old_pub%" (
    echo ERROR: age-key.txt does not give the key of keys.txt, keys.txt is kept
    exit /b 1
)
del "%SETUP_VAULT_DIR%\keys.txt"
if exist "%SETUP_VAULT_DIR%\keys.txt" (
    echo ERROR: keys.txt could not be deleted
    exit /b 1
)
echo keys.txt converted to age-key.txt, encrypted by Windows, then deleted
exit /b 0

:key_check
if not exist "%_key%" (
    echo no key of this PC in %_key%
    exit /b 1
)
call :pc_public _pub
if not defined _pub (
    echo the key of this PC cannot be read
    exit /b 1
)
call :efs_check "%_key%" || (
    echo %_key% is not encrypted by Windows
    exit /b 1
)
echo key of this PC: %_pub%, encrypted by Windows
if exist "%SETUP_VAULT_DIR%\keys.txt" (
    echo keys.txt is still on this PC
    exit /b 1
)
exit /b 0

:: The public key of this PC in the variable named by %1, empty when age-key.txt gives no key.
:pc_public
set "%~1="
if not exist "%_key%" exit /b 0
for /f "usebackq delims=" %%p in (`call "%AGE_KEYGEN_EXE%" -y "%_key%" 2^>nul`) do set "%~1=%%p"
exit /b 0

:: A first encryption: the recovery key in recovery-key.txt, made in the folder of the vault, which Windows encrypts,
:: and its public key in _rec. A recovery-key.txt already there is taken as it is, never replaced. _newrec tells the
:: encryption to ask the user to put the file off the PC.
:rec_make
if not exist "%_reckey%" "%AGE_KEYGEN_EXE%" -o "%_reckey%" >nul 2>&1
set "_rec="
if exist "%_reckey%" for /f "usebackq delims=" %%p in (`call "%AGE_KEYGEN_EXE%" -y "%_reckey%" 2^>nul`) do set "_rec=%%p"
if not defined _rec (
    echo ERROR: no recovery key could be made in %_reckey%
    exit /b 1
)
set "_newrec=1"
exit /b 0

:: -------------------------------------------------------------------------------------
:: The recovery key off the PC. The encryption that makes it asks the user to copy recovery-key.txt to a USB key or a
:: password manager and to delete it from the PC; these modes ask again while the file is still there.
:recovery
if not exist "%_reckey%" exit /b 0
echo ACTION: copy %_reckey% to a USB key or a password manager, then delete it from this PC and run setup.cmd again. It opens the vault when the key of this PC is lost
exit /b 3001

:recovery_check
if not exist "%_reckey%" exit /b 0
echo recovery-key.txt is still on this PC
exit /b 1

:: Exit 0 when sops sees the vault as encrypted: filestatus prints {"encrypted":true}.
:is_encrypted
"%SOPS_EXE%" filestatus "%SETUP_VAULT%" 2>nul | findstr /r /c:"encrypted.:true" >nul
exit /b %errorlevel%

:: Exit 0 when the vault in clear holds a value: a "key: value" line whose value is not "" and is not "Version: 1".
:: The patterns need no end anchor: findstr matches $ only before a CR, and the template has LF line endings. The
:: last pattern drops a "key:" line with nothing after it when a CR follows the colon in a file with CRLF endings.
:vault_filled
findstr /r /c:"^ *[A-Za-z_][A-Za-z0-9_]*: *[^ ]" "%SETUP_VAULT%" 2>nul | findstr /v /r /c:": *\"\"" /c:"^ *Version: *1" /c:"^ *[A-Za-z_][A-Za-z0-9_]*: *$" >nul
exit /b %errorlevel%

:: -------------------------------------------------------------------------------------
:: Encrypt the vault in place. After a change with the recovery key (menu key D), the key of the PC was renamed
:: as lost: a new one is made first, so that the vault is encrypted for it.
:: A vault in clear with every value empty is the template not filled in yet: it is not encrypted, the run asks for
:: the values.
:encrypt
if exist "%SETUP_VAULT%" if not exist "%_key%" (
    echo the key of this PC is missing: a new one is made
    call :key_make || exit /b 1
)
set "_rc=0"
if exist "%SETUP_VAULT%" goto :encrypt_keys
copy /y "%SETUP_TEMPLATES%\vault.template.yaml" "%SETUP_VAULT%" >nul
if not exist "%SETUP_VAULT%" (
    echo ERROR: the template could not be copied to %SETUP_VAULT%
    exit /b 1
)
echo ACTION: fill in %SETUP_VAULT%, then run setup.cmd again
set "_rc=3001"
goto :encrypt_end

:: The recovery key of a vault in clear: the one whose file opened the vault in this mode (_recovered), else the one
:: that the vault held before the key D decrypted it (SETUP_VAULT_REC), else a new one for a first encryption.
:encrypt_keys
call :pc_public _pc
if not defined _pc (
    echo ERROR: the key of this PC cannot be read
    exit /b 1
)
call :is_encrypted && goto :encrypt_rotate
call :vault_filled || (
    echo ACTION: fill in %SETUP_VAULT%, every value is empty, then run setup.cmd again
    set "_rc=3001"
    goto :encrypt_end
)
set "_newrec="
set "_rec=%_recovered%"
if not defined _rec set "_rec=%SETUP_VAULT_REC%"
if not defined _rec call :rec_make || exit /b 1
if not "%_rec:~0,4%"=="age1" (
    echo ERROR: the recovery key of the vault is not an age key: nothing is encrypted
    exit /b 1
)
if "%_pc%"=="%_rec%" (
    echo ERROR: the recovery key is the key of this PC: nothing is encrypted
    exit /b 1
)
"%SOPS_EXE%" --encrypt --in-place --age "%_pc%,%_rec%" "%SETUP_VAULT%" >nul 2>&1
if errorlevel 1 (
    echo ERROR: sops could not encrypt %SETUP_VAULT%: check its YAML
    exit /b 1
)
echo encrypted in place for the key of this PC and the recovery key
if not defined _newrec goto :encrypt_end
echo ACTION: a new recovery key is in %_reckey%: copy it to a USB key or a password manager, then delete it from this PC and run setup.cmd again. It opens the vault when the key of this PC is lost
set "_rc=3001"
goto :encrypt_end

:: An encrypted vault keeps its keys: the key of the PC and the recovery key, nothing is added. A vault that the key
:: of this PC does not open (a key of the PC made again, or the key of a former version that cmd cannot read) opens
:: with the file of the recovery key, asked in the window of setup.cmd, then is encrypted again for a new key of
:: this PC and the same recovery key. setup.cmd runs the entries with an empty input: without SETUP_CONSOLE, exit
:: code 3002 asks it to run this mode again in its window.
:encrypt_rotate
"%SOPS_EXE%" --decrypt "%SETUP_VAULT%" >nul 2>&1
if not errorlevel 1 goto :encrypt_rotate_open
call :recipients "" || exit /b 1
if not defined SETUP_CONSOLE (
    echo ACTION: the key of this PC does not open the vault: the file of the recovery key opens it, setup.cmd asks for its path in its window, which a run with /yes cannot do
    exit /b 3002
)
echo The key of this PC does not open the vault. The file of the recovery key opens it, then the vault is
echo encrypted again for a new key of this PC. A vault changed by hand while encrypted opens with no key: delete
echo it and run setup.cmd to fill it in again.
call :decrypt_recovery || exit /b 1
goto :encrypt

:encrypt_rotate_open
call :recipients "%_pc%" || exit /b 1
echo the vault is encrypted for the key of this PC and the recovery key

:: A vault filled in or encrypted: access for this user and SYSTEM only; sops encrypts its values. Once the vault
:: opens with the key of the PC, the former keys are deleted.
:encrypt_end
call :acl_set "%SETUP_VAULT%" file || exit /b 1
if not "%_rc%"=="0" exit /b %_rc%
call :purge_keys
exit /b %errorlevel%

:: Exit 0 when the encrypted vault holds exactly two age keys. sops writes a line "recipient: age1..." for each key in
:: its sops: block, and a value of the vault is never in clear there. With the key of this PC as %1, that key must be
:: one of the two, and _rec gets the other one: the recovery key. A third key, or one key only, fails: the setup never
:: adds a key to the vault, and never encrypts it for a key that it did not hold.
:recipients
set "_rec="
set "_nkeys="
for /f %%n in ('find /c "recipient: age1" ^< "%SETUP_VAULT%"') do set "_nkeys=%%n"
if not "%_nkeys%"=="2" (
    echo ERROR: the vault holds %_nkeys% age keys, not two: the key of this PC and the recovery key. The vault is not changed
    exit /b 1
)
if "%~1"=="" exit /b 0
findstr /c:"recipient: %~1" "%SETUP_VAULT%" >nul || (
    echo ERROR: the key of this PC is not a key of the vault
    exit /b 1
)
:: sops 3.13 writes "recipient: age1...", an older sops "- recipient: age1...": the key is the last of the words
for /f "tokens=2,3" %%a in ('findstr /c:"recipient: age1" "%SETUP_VAULT%"') do (
    if "%%b"=="" (
        if not "%%a"=="%~1" set "_rec=%%a"
    ) else (
        if not "%%b"=="%~1" set "_rec=%%b"
    )
)
if not defined _rec (
    echo ERROR: the vault holds the key of this PC twice and no recovery key. The vault is not changed
    exit /b 1
)
exit /b 0

:: The former files are deleted once the vault opens with age-key.txt: a key of the PC set aside by a recovery
:: (age-key.lost-<n>.txt), the key of a former version (age-key.dpapi.unread), and the recovery.pub of a former
:: version, now that the vault names its recovery key itself. The vault is no longer encrypted for those keys, and
:: the recovery key opens every former copy of it: a private key that opens nothing is never left on the disk, and
:: none is deleted before the vault opens with the key that replaces it.
:purge_keys
call :old_keys || exit /b 0
"%SOPS_EXE%" --decrypt "%SETUP_VAULT%" >nul 2>&1
if errorlevel 1 (
    echo ERROR: the vault does not open with %_key%: the former files are kept
    exit /b 1
)
del /q "%SETUP_VAULT_DIR%\age-key.lost-*.txt" "%SETUP_VAULT_DIR%\age-key.dpapi.unread" "%SETUP_VAULT_DIR%\recovery.pub" >nul 2>&1
call :old_keys && (
    echo ERROR: a former file could not be deleted from %SETUP_VAULT_DIR%
    exit /b 1
)
echo the former files, which the vault no longer needs, are deleted
exit /b 0

:: Exit 0 when a former file is still in the folder of the vault.
:old_keys
if exist "%SETUP_VAULT_DIR%\age-key.lost-*.txt" exit /b 0
if exist "%SETUP_VAULT_DIR%\age-key.dpapi.unread" exit /b 0
if exist "%SETUP_VAULT_DIR%\recovery.pub" exit /b 0
exit /b 1

:check
if not exist "%SETUP_VAULT%" (
    echo no vault yet
    exit /b 1
)
call :is_encrypted || (
    echo the vault is in clear
    exit /b 1
)
call :pc_public _pc
if not defined _pc (
    echo the key of this PC cannot be read
    exit /b 1
)
call :recipients "%_pc%" || exit /b 1
"%SOPS_EXE%" --decrypt "%SETUP_VAULT%" >nul 2>&1
if errorlevel 1 (
    echo sops cannot open the vault: a value changed by hand, or the key of this PC lost
    exit /b 1
)
echo encrypted for the key of this PC and the recovery key only, opens with the key of this PC
call :old_keys && (
    echo a former file that the vault no longer needs is still in %SETUP_VAULT_DIR%
    exit /b 1
)
call :acl_check "%SETUP_VAULT%"
exit /b %errorlevel%

:: -------------------------------------------------------------------------------------
:: Decrypt in place for a change (menu key D), with the key of this PC, else with the file of the recovery key. The
:: user types the path of that file, never the key: sops reads it from the file. The vault must hold exactly two keys
:: first. The recovery key of the vault goes to setup.cmd in SETUP_VAULT_REC, which calls this file in its own
:: command prompt: the encryption after the change uses it, so the vault keeps the same recovery key.
:decrypt
if not exist "%SETUP_VAULT%" (
    echo ERROR: %SETUP_VAULT% is missing, run setup.cmd: it makes it from the template
    exit /b 1
)
call :is_encrypted || (
    echo the vault is already in clear: %SETUP_VAULT%
    exit /b 0
)
call :recipients "" || exit /b 1
call :pc_public _pc
if not defined _pc goto :decrypt_by_recovery
findstr /c:"recipient: %_pc%" "%SETUP_VAULT%" >nul || goto :decrypt_by_recovery_say
call :recipients "%_pc%" || exit /b 1
"%SOPS_EXE%" --decrypt --in-place "%SETUP_VAULT%" >nul 2>&1
if errorlevel 1 goto :decrypt_by_recovery_say
echo the vault is decrypted with the key of this PC
endlocal & set "SETUP_VAULT_REC=%_rec%" & exit /b 0

:decrypt_by_recovery_say
echo the key of this PC does not open the vault: the recovery key is needed

:decrypt_by_recovery
call :decrypt_recovery || exit /b 1
endlocal & set "SETUP_VAULT_REC=%_recovered%" & exit /b 0

:: Called: the file of the recovery key, recovery-key.txt when it is still in the folder, else the path that the user
:: types. Its public key must be one of the two keys of the vault. On success the vault is in clear, the key of this
:: PC is renamed as lost, and _recovered holds the recovery key for the encryption that follows.
:decrypt_recovery
setlocal EnableDelayedExpansion
set "_recfile=%SETUP_VAULT_DIR%\recovery-key.txt"
if exist "!_recfile!" goto :decrypt_with_file
echo The recovery key opens the vault. Plug in the USB key that holds recovery-key.txt, or open the folder where
echo you keep it, then type the path of the file.
set "_recfile="
set /p "_recfile=Path of recovery-key.txt, for example E:\recovery-key.txt: "
if not defined _recfile (
    echo ERROR: no path given, the vault stays encrypted
    exit /b 1
)
set "_recfile=!_recfile:"=!"
if not exist "!_recfile!" (
    echo ERROR: !_recfile! does not exist, the vault stays encrypted
    exit /b 1
)
findstr /B /C:"AGE-SECRET-KEY-" "!_recfile!" >nul 2>&1 || (
    echo ERROR: !_recfile! holds no age key, the vault stays encrypted
    exit /b 1
)

:: The file must give one of the two keys of the vault: the encryption that follows keeps that key
:decrypt_with_file
set "_filepub="
for /f "usebackq delims=" %%p in (`call "%AGE_KEYGEN_EXE%" -y "!_recfile!" 2^>nul`) do set "_filepub=%%p"
if not defined _filepub (
    echo ERROR: !_recfile! holds no age key, the vault stays encrypted
    exit /b 1
)
findstr /c:"recipient: !_filepub!" "%SETUP_VAULT%" >nul || (
    echo ERROR: !_recfile! is not a key of the vault, the vault stays encrypted
    exit /b 1
)
set "SOPS_AGE_KEY_FILE=!_recfile!"
"%SOPS_EXE%" --decrypt --in-place "%SETUP_VAULT%" >nul 2>&1
set "_rc=!errorlevel!"
set "SOPS_AGE_KEY_FILE=%_key%"
if not "!_rc!"=="0" (
    echo ERROR: !_recfile! does not open the vault, exit code !_rc!. A vault changed by hand while encrypted cannot be opened: delete it and run setup.cmd to fill it in again
    exit /b 1
)
if not exist "%_key%" goto :decrypt_done
call :key_lost || exit /b 1

:decrypt_done
echo the vault is decrypted with !_recfile!
endlocal & set "_recovered=%_filepub%"
exit /b 0

:: The key of this PC did not open the vault: renamed age-key.lost-<n>.txt with the first free number. The
:: encryption that follows makes a new one, and deletes the renamed key once the vault opens with the new one.
:key_lost
set /a _n=1
:key_lost_next
if exist "%SETUP_VAULT_DIR%\age-key.lost-%_n%.txt" (
    set /a _n+=1
    goto :key_lost_next
)
ren "%_key%" "age-key.lost-%_n%.txt" || exit /b 1
echo the key of this PC did not open the vault, it is renamed age-key.lost-%_n%.txt: the encryption that follows makes a new one
exit /b 0

:: -------------------------------------------------------------------------------------
:: The security identifier of this user in _sid, from whoami in CSV: "<domain>\<user>","S-1-5-21-...".
:user_sid
set "_sid="
for /f "tokens=2 delims=," %%s in ('whoami /user /fo csv /nh 2^>nul') do set "_sid=%%~s"
if not defined _sid (
    echo ERROR: whoami gives no security identifier for this user
    exit /b 1
)
exit /b 0

:: Access for this user and SYSTEM only, inheritance cut, this user as owner: %1 the path, %2 dir or file.
:: icacls names the accounts by their identifiers, with a star: *S-1-5-18 is SYSTEM.
:acl_set
call :user_sid || exit /b 1
set "_inherit="
if /I "%~2"=="dir" set "_inherit=(OI)(CI)"
"%_icacls%" "%~1" /reset >nul 2>&1
"%_icacls%" "%~1" /inheritance:r /grant:r "*%_sid%:%_inherit%F" "*S-1-5-18:%_inherit%F" >nul 2>&1
if errorlevel 1 (
    echo ERROR: icacls cannot set the access of %~1
    exit /b 1
)
"%_icacls%" "%~1" /setowner "*%_sid%" >nul 2>&1
if errorlevel 1 (
    echo ERROR: icacls cannot make this user the owner of %~1
    exit /b 1
)
call :acl_check "%~1"
exit /b %errorlevel%

:: Exit 0 when the access of %1 is this user and SYSTEM only, not inherited. The flags of icacls are the same in
:: every language: (I) marks an inherited entry, and each entry holds ":(". /findsid finds an account by its
:: identifier and prints the path of the file that names it.
:acl_check
call :user_sid || exit /b 1
"%_icacls%" "%~1" 2>nul | find "(I)" >nul && (
    echo access of %~1: inherited from its parent folder
    exit /b 1
)
set "_entries="
for /f %%n in ('call "%_icacls%" "%~1" 2^>nul ^| find /c ":("') do set "_entries=%%n"
if not "%_entries%"=="2" (
    echo access of %~1: %_entries% entries, not this user and SYSTEM only
    exit /b 1
)
"%_icacls%" "%~1" /findsid "*%_sid%" 2>nul | find /i "%~1" >nul || (
    echo access of %~1: this user is missing
    exit /b 1
)
"%_icacls%" "%~1" /findsid *S-1-5-18 2>nul | find /i "%~1" >nul || (
    echo access of %~1: SYSTEM is missing
    exit /b 1
)
echo access of %~1: this user and SYSTEM only
exit /b 0
