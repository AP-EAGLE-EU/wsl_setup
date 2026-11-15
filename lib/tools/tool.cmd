@echo off
:: Install a program of the setup from the release file of its project, pinned by SHA256, run by commands.lst:
::     tool.cmd install <tool>    download, check both SHA256, copy the program into SETUP_TOOLS, then check
::     tool.cmd check <tool>      exit 0 when SETUP_TOOLS holds the program with its pinned SHA256
:: tools.txt, in the folder of this file, gives the line of each tool for the processor SETUP_ARCH. The program
:: never comes from winget or from PATH: winget could not move the folder of the age archive on a PC, and a copy
:: found in PATH can be older or planted. SETUP_TOOLS is in %ProgramFiles%: only an administrator can write there.
:: The check at each run finds a program that was replaced, and the install puts the pinned one back.
:: The download goes into its own folder of %TEMP%, deleted after the install.
setlocal EnableExtensions DisableDelayedExpansion

for %%v in (SETUP_TOOLS SETUP_ARCH) do if not defined %%v (
    echo ERROR: %%v is not set, run this file through setup.cmd
    exit /b 1
)
set "_mode=%~1"
set "_tool=%~2"
if not defined _tool goto :usage
if /I not "%_mode%"=="install" if /I not "%_mode%"=="check" goto :usage

set "_url="
for /f "usebackq eol=# tokens=1-7" %%a in ("%~dp0tools.txt") do (
    if /I "%%a"=="%_tool%" if /I "%%b"=="%SETUP_ARCH%" (
        set "_url=%%c"
        set "_url_sha=%%d"
        set "_member=%%e"
        set "_program=%%f"
        set "_program_sha=%%g"
    )
)
if not defined _url (
    echo ERROR: %~dp0tools.txt has no line for %_tool% on %SETUP_ARCH%
    exit /b 1
)
set "_file=%SETUP_TOOLS%\%_program%"
if /I "%_mode%"=="check" goto :check

:: Download, check the SHA256 of the download (certutil), take the program out of the zip (the tar of Windows),
:: check its SHA256, copy it. A download that is the program itself is saved under the name of the program.
set "_work=%TEMP%\wsl_setup_%_tool%"
if exist "%_work%\" rd /s /q "%_work%"
mkdir "%_work%" 2>nul
if not exist "%_work%\" (
    echo ERROR: cannot make %_work%
    exit /b 1
)
set "_download=%_work%\download.zip"
if "%_member%"=="-" set "_download=%_work%\%_program%"
echo download %_url%
"%SystemRoot%\System32\curl.exe" --fail --silent --show-error --location --retry 3 --output "%_download%" "%_url%"
if not "%errorlevel%"=="0" (
    echo ERROR: the download of %_url% failed
    rd /s /q "%_work%"
    exit /b 1
)
call :install
set "_rc=%errorlevel%"
rd /s /q "%_work%"
if not "%_rc%"=="0" exit /b %_rc%

:check
if not exist "%_file%" (
    echo ERROR: %_file% is missing
    exit /b 1
)
call :sha256 "%_file%" _h
if /I "%_h%"=="%_program_sha%" goto :check_ok
echo ERROR: %_file% has the SHA256 %_h%, not the pinned %_program_sha%
exit /b 1

:check_ok
echo %_file%: SHA256 as pinned in tools.txt
exit /b 0

:install
call :sha256 "%_download%" _h
if /I "%_h%"=="%_url_sha%" goto :install_member
echo ERROR: the download has the SHA256 %_h%, not the pinned %_url_sha%: nothing installed
exit /b 1

:install_member
set "_src=%_download%"
if "%_member%"=="-" goto :install_program
mkdir "%_work%\zip" 2>nul
"%SystemRoot%\System32\tar.exe" -xf "%_download%" -C "%_work%\zip" "%_member%" >nul 2>&1
set "_src=%_work%\zip\%_member:/=\%"
if exist "%_src%" goto :install_program
echo ERROR: %_member% is not in the download
exit /b 1

:install_program
call :sha256 "%_src%" _h
if /I "%_h%"=="%_program_sha%" goto :install_copy
echo ERROR: %_program% has the SHA256 %_h%, not the pinned %_program_sha%: nothing installed
exit /b 1

:: robocopy copies the program and tries again by itself: three tries, 5 seconds apart, because an antivirus can
:: keep a new program open while it scans it. The commands of the list run with an empty input, which timeout
:: refuses, so the wait is the one of robocopy. The source file has the name of the program; /IS and /IT copy it
:: even over a program of the same size and date. Exit codes 0 to 7 mean done, 8 and more a failure. The check
:: that follows reads the SHA256 of the copy.
:install_copy
if not exist "%SETUP_TOOLS%\" mkdir "%SETUP_TOOLS%"
for %%f in ("%_src%") do set "_srcdir=%%~dpf."
"%SystemRoot%\System32\robocopy.exe" "%_srcdir%" "%SETUP_TOOLS%" "%_program%" /IS /IT /R:2 /W:5 /NP /NJH /NJS /NFL /NDL >nul 2>&1
if errorlevel 8 (
    echo ERROR: %_program% could not be copied to %_file%, three tries 5 seconds apart
    exit /b 1
)
echo installed %_file%
exit /b 0

:: The SHA256 of the file %1 in the variable named by %2. certutil prints a translated line, the hash, then
:: another translated line: the hash is the second line.
:sha256
set "%~2="
for /f "skip=1 delims=" %%h in ('call "%SystemRoot%\System32\certutil.exe" -hashfile "%~1" SHA256 2^>nul') do if not defined %~2 set "%~2=%%h"
exit /b 0

:usage
echo ERROR: usage: tool.cmd install ^<tool^> or tool.cmd check ^<tool^>, with a tool of tools.txt
exit /b 2
