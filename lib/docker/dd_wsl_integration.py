"""Turn on the Docker Desktop WSL integration of one distribution in the Docker Desktop settings file.

setup.cmd runs it with python3 inside the distribution, the script read from standard input:

    type dd_wsl_integration.py | wsl -d Ubuntu -- python3 - apply "$DD_SETTINGS_DIR" Ubuntu
    type dd_wsl_integration.py | wsl -d Ubuntu -- python3 - check "$DD_SETTINGS_DIR" Ubuntu

DD_SETTINGS_DIR is the Docker folder of the Windows APPDATA, translated to its /mnt/c path by WSLENV.
The settings file is settings-store.json (PascalCase keys) or, on an older Docker Desktop, settings.json
(camelCase keys); a key is matched whatever its case. apply adds the distribution to the integrated
distributions and turns on the default-distribution integration and the WSL 2 engine, then reads the
file again to prove it. Docker Desktop must be stopped first: it rewrites the file when it exits.
check exits 0 when all of it holds. A second apply changes nothing.
"""

import json
import logging
import os
import sys
from typing import Any

SETTINGS_FILES         = ("settings-store.json", "settings.json")
INTEGRATED_DISTROS_KEY = "integratedWslDistros"
DEFAULT_DISTRO_KEY     = "enableIntegrationWithDefaultWslDistro"
WSL_ENGINE_KEY         = "wslEngineEnabled"
MODES                  = ("apply", "check")
TEMP_SUFFIX            = ".setup-tmp"

logger = logging.getLogger("dd_wsl_integration")

# ---------------------------------------------------------------------------
def settings_key(settings: dict[str, Any], name: str) -> str:
    """Return the key of settings that matches name whatever its case; when there is none, name in the
    case the file uses (PascalCase when one key starts with a capital). The values of a JSON file are
    untyped, hence Any."""
    step = "settings_key"
    try:
        for key in settings:
            if key.lower() == name.lower():
                return key
        if any(key[:1].isupper() for key in settings):
            return name[0].upper() + name[1:]
        return name
    except (AttributeError, TypeError) as exc:
        logger.error(f"cannot match the key {name} in the settings: {exc}", extra={"stepname": step})
        raise ValueError(f"cannot match the key {name} in the settings: {exc}") from exc

# ---------------------------------------------------------------------------
def find_settings_file(settings_dir: str) -> tuple[bool, str, Any]:
    """Return (True, "", path) for the Docker Desktop settings file of settings_dir, settings-store.json first."""
    step = "find_settings_file"
    try:
        for name in SETTINGS_FILES:
            path = os.path.join(settings_dir, name)
            if os.path.isfile(path):
                logger.info(f"--> settings file {path}", extra={"stepname": step})
                return True, "", path
        error = f"no {' or '.join(SETTINGS_FILES)} in {settings_dir}: start Docker Desktop once, then run again"
        logger.error(error, extra={"stepname": step})
        return False, error, None
    except (OSError, TypeError) as exc:
        error = f"cannot look for the settings file in {settings_dir}: {exc}"
        logger.error(error, extra={"stepname": step})
        return False, error, None

# ---------------------------------------------------------------------------
def read_settings(path: str) -> tuple[bool, str, Any]:
    """Return (True, "", settings) with the JSON object of the settings file."""
    step = "read_settings"
    try:
        with open(path, encoding="utf-8-sig") as handle:
            settings = json.load(handle)
        if not isinstance(settings, dict):
            error = f"{path} does not hold a JSON object"
            logger.error(error, extra={"stepname": step})
            return False, error, None
        return True, "", settings
    except (OSError, json.JSONDecodeError) as exc:
        error = f"cannot read {path}: {exc}"
        logger.error(error, extra={"stepname": step})
        return False, error, None

# ---------------------------------------------------------------------------
def integration_gaps(settings: dict[str, Any], distro: str) -> tuple[bool, str, Any]:
    """Return (True, "", gaps): the settings that keep distro out of the integration, an empty list when none."""
    step = "integration_gaps"
    try:
        gaps        = []
        distros_key = settings_key(settings, INTEGRATED_DISTROS_KEY)
        if distro not in (settings.get(distros_key) or []):
            gaps.append(f"{distros_key} lacks {distro}")
        for name in (DEFAULT_DISTRO_KEY, WSL_ENGINE_KEY):
            key = settings_key(settings, name)
            if settings.get(key) is not True:
                gaps.append(f"{key} is not true")
        return True, "", gaps
    except (ValueError, TypeError) as exc:
        error = f"cannot compare the settings with the integration of {distro}: {exc}"
        logger.error(error, extra={"stepname": step})
        return False, error, None

# ---------------------------------------------------------------------------
def check_integration(*, path: str, distro: str) -> tuple[bool, str, Any]:
    """Return (True, "", None) when the settings file already integrates distro, (False, gaps, None) otherwise."""
    step = "check_integration"
    try:
        success, error, output = read_settings(path)
        if not success:
            return False, error, None
        success, error, output = integration_gaps(output, distro)
        if not success:
            return False, error, None
        if output:
            error = f"{path}: {'; '.join(output)}"
            logger.error(error, extra={"stepname": step})
            return False, error, None
        logger.info(f"--> {distro} is integrated in {path}", extra={"stepname": step})
        return True, "", None
    except (OSError, TypeError) as exc:
        error = f"cannot check {path}: {exc}"
        logger.error(error, extra={"stepname": step})
        return False, error, None

# ---------------------------------------------------------------------------
def apply_integration(*, path: str, distro: str) -> tuple[bool, str, Any]:
    """Integrate distro in the settings file, through a temporary file renamed over it, then check the result."""
    step = "apply_integration"
    try:
        success, error, output = read_settings(path)
        if not success:
            return False, error, None
        settings = output
        success, error, output = integration_gaps(settings, distro)
        if not success:
            return False, error, None
        if not output:
            logger.info(f"--> {distro} is already integrated in {path}, nothing written", extra={"stepname": step})
            return True, "", None
        distros_key = settings_key(settings, INTEGRATED_DISTROS_KEY)
        distros     = list(settings.get(distros_key) or [])
        if distro not in distros:
            distros.append(distro)
        settings[distros_key]                                 = distros
        settings[settings_key(settings, DEFAULT_DISTRO_KEY)]  = True
        settings[settings_key(settings, WSL_ENGINE_KEY)]      = True
        temp_path = path + TEMP_SUFFIX
        with open(temp_path, "w", encoding="utf-8") as handle:
            json.dump(settings, handle, indent=2)
        os.replace(temp_path, path)
        logger.info(f"Executed: {distros_key} = {distros} and the integration switches written to {path}", extra={"stepname": step})
        success, error, output = check_integration(path=path, distro=distro)
        if not success:
            error = f"[VERIFY-FAIL] {error}"
            logger.error(error, extra={"stepname": step})
            return False, error, None
        return True, "", None
    except (OSError, TypeError, ValueError) as exc:
        error = f"cannot write the integration of {distro} in {path}: {exc}"
        logger.error(error, extra={"stepname": step})
        return False, error, None

# ---------------------------------------------------------------------------
def main() -> int:
    """Run apply or check from the command line; return the exit code of the process."""
    step = "main"
    try:
        # allow logging-setup-outside-helper: a standalone script run inside WSL; the setup folder has no logging helper
        logging.basicConfig(level=logging.INFO, stream=sys.stdout)
        if len(sys.argv) != 4 or sys.argv[1] not in MODES:
            logger.error(f"usage: python3 - apply|check <Docker settings folder> <distribution>, got {sys.argv[1:]}", extra={"stepname": step})
            return 2
        mode, settings_dir, distro = sys.argv[1], sys.argv[2], sys.argv[3]
        logger.info(f"Starting step: {step} {mode} {distro}", extra={"stepname": step})
        success, error, output = find_settings_file(settings_dir)
        if not success:
            return 1
        action = apply_integration if mode == "apply" else check_integration
        success, error, output = action(path=output, distro=distro)
        if not success:
            logger.error(f"Failed: {error}", extra={"stepname": step})
            return 1
        logger.info(f"Completed {step} successfully: {mode} {distro}", extra={"stepname": step})
        return 0
    except Exception as exc:
        logger.error(f"{step} stopped on an unexpected error: {exc}", extra={"stepname": step})
        return 1

if __name__ == "__main__":
    sys.exit(main())
