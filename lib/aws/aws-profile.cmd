@echo off
:: AWS CLI default profile settings read from the vault, run by commands.lst:
::     aws-profile.cmd region-apply     sets the default region to aws.default.Region of the vault
::     aws-profile.cmd region-check     exit 0 when the default region is aws.default.Region
::     aws-profile.cmd identity-check   exit 0 when the access key belongs to aws.default.IAMUser
:: The two values are read with sops from the vault %SETUP_VAULT%; neither is a secret. A batch
:: file reads them: on a cmd /c line, the %r of "for /f" and the %VARIABLES% would mix.
setlocal EnableExtensions DisableDelayedExpansion

set "_mode=%~1"
for %%v in (SETUP_VAULT SOPS_EXE) do if not defined %%v (
    echo ERROR: %%v is not set, run this file through setup.cmd
    exit /b 1
)
set "_vault=%SETUP_VAULT%"

if /I "%_mode%"=="region-apply" goto :region_apply
if /I "%_mode%"=="region-check" goto :region_check
if /I "%_mode%"=="identity-check" goto :identity_check
echo ERROR: usage: aws-profile.cmd region-apply, region-check or identity-check
exit /b 2

:: Set the default region of the profile to the region of the vault.
:region_apply
call :read_value Region _region || exit /b 1
aws configure set region %_region%
if errorlevel 1 (
    echo ERROR: aws configure set region %_region% failed
    exit /b 1
)
echo default region set to %_region%
exit /b 0

:: Exit 0 when the default region of the profile is the region of the vault.
:region_check
call :read_value Region _region || exit /b 1
set "_current="
for /f "usebackq delims=" %%r in (`aws configure get region`) do set "_current=%%r"
echo default region: %_current%, vault Region: %_region%
if /I "%_current%"=="%_region%" exit /b 0
exit /b 1

:: Exit 0 when the caller of the access key is the IAM user of the vault: its ARN ends with /<user>.
:identity_check
call :read_value IAMUser _user || exit /b 1
set "_arn="
for /f "usebackq delims=" %%a in (`aws sts get-caller-identity --query Arn --output text`) do set "_arn=%%a"
echo caller: %_arn%, vault IAMUser: %_user%
if not defined _arn exit /b 1
echo(%_arn%| findstr /e /l /c:"/%_user%" >nul
if errorlevel 1 exit /b 1
exit /b 0

:: Read aws.default.<key> of the vault into the variable named by the second argument. The error output of
:: sops is dropped: sops can quote a value of the vault in it, and this output goes to the log.
:read_value
set "%~2="
for /f "usebackq delims=" %%v in (`call "%SOPS_EXE%" --decrypt --extract "[\"aws\"][\"default\"][\"%~1\"]" "%_vault%" 2^>nul`) do set "%~2=%%v"
if not defined %~2 (
    echo ERROR: aws.default.%~1 is missing or empty in %_vault%, or sops could not read the vault
    exit /b 1
)
exit /b 0
