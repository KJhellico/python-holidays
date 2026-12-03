[windows]
set shell := ["cmd.exe", "/c"]

venv_uv := if os_family() == "windows" { '.venv\Scripts\uv.exe' } else { ".venv/bin/uv" }
uv := if path_exists(venv_uv) == "true" { venv_uv } else { "uv" }
run := uv + " run --no-sync"

# show summary of available commands
default:
    @just --list --unsorted

# update URLs using Wayback Machine
archive-links:
    {{run}} scripts/archive_links.py

# run pre-commit and tests
check: l10n pre-commit doc test

# clean development environment
[unix]
clean:
    find . -type f \( -name "*.mo" -o -name "*.pot" -o -name "*.pyc" \) -delete
    rm -rf .mypy_cache .pytest_cache dist

# clean development environment
[windows]
clean:
    del /s /q *.mo *.pot *.pyc >nul 2>&1
    for %d in (.mypy_cache .pytest_cache dist) do @if exist %d rd /s /q %d

# run documentation build process
doc:
    {{run}} properdocs build -f .properdocs.yml

# serve documentation locally
doc-serve:
    {{run}} properdocs serve -f .properdocs.yml

# generate JSON and ICS data files
icalendar: mo
    {{run}} scripts/generate_site_assets.py

# update .pot and .po files
l10n: po mo

[private]
[unix]
po:
    find . -type f -name "*.pot" -delete
    {{run}} scripts/l10n/generate_po_files.py 2>/dev/null

[private]
[windows]
po:
    del /s /q *.pot >nul 2>&1
    {{run}} scripts/l10n/generate_po_files.py 2>nul

[private]
mo:
    {{run}} scripts/l10n/generate_mo_files.py

# build package distribution
package: mo
    {{uv}} build

# run pre-commit against all files
pre-commit:
    {{run}} pre-commit run --all-files

# generate release notes
release-notes:
    {{run}} scripts/generate_release_notes.py

# generate CycloneDX SBOM from the built wheel
[unix]
sbom:
    #!/usr/bin/env bash
    set -euo pipefail
    version="$(tr -d '[:space:]' < VERSION)"
    wheel="dist/holidays-${version}-py3-none-any.whl"
    if [ ! -f "$wheel" ]; then
        echo "No wheel for version ${version} in dist/; run 'just package' first." >&2
        exit 1
    fi
    tools_env="$(mktemp -d)"
    sbom_env="$(mktemp -d)"
    trap 'rm -rf "$tools_env" "$sbom_env"' EXIT
    UV_PROJECT_ENVIRONMENT="$tools_env" {{uv}} sync --frozen --no-build --no-default-groups --no-install-project --only-group ci >/dev/null
    {{uv}} venv "$sbom_env" >/dev/null
    {{uv}} pip install --python "$sbom_env" "$wheel" >/dev/null
    UV_PROJECT_ENVIRONMENT="$tools_env" {{run}} -- cyclonedx-py environment "$sbom_env"

# generate CycloneDX SBOM from the built wheel
[windows]
[script("cmd.exe", "/c")]
[extension(".cmd")]
sbom:
    @echo off
    setlocal enabledelayedexpansion
    set /p VERSION=<VERSION
    set "WHEEL=dist\holidays-!VERSION!-py3-none-any.whl"
    if not exist "!WHEEL!" (
        echo No wheel for version !VERSION! in dist/; run 'just package' first. 1>&2
        exit /b 1
    )
    set "TOOLS_ENV=%TEMP%\holidays-sbom-tools-%RANDOM%"
    set "SBOM_ENV=%TEMP%\holidays-sbom-%RANDOM%"
    set "UV_PROJECT_ENVIRONMENT=!TOOLS_ENV!"
    {{uv}} sync --frozen --no-build --no-default-groups --no-install-project --only-group ci >nul && {{uv}} venv "!SBOM_ENV!" >nul && {{uv}} pip install --python "!SBOM_ENV!" "!WHEEL!" >nul && {{run}} -- cyclonedx-py environment "!SBOM_ENV!"
    set "SBOM_ERROR=!errorlevel!"
    if exist "!TOOLS_ENV!" rd /s /q "!TOOLS_ENV!"
    if exist "!SBOM_ENV!" rd /s /q "!SBOM_ENV!"
    exit /b !SBOM_ERROR!

# setup development environment
setup: && l10n package
    uv venv --clear --python 3.15
    uv sync --frozen --no-install-project --only-group ci
    {{venv_uv}} sync --all-groups
    {{venv_uv}} run --no-sync pre-commit install --hook-type pre-commit || echo warning: could not install pre-commit hooks, check git core.hooksPath >&2
    {{venv_uv}} run --no-sync pre-commit install --hook-type pre-push || echo warning: could not install pre-push hooks, check git core.hooksPath >&2

# generate project snapshots
snapshot: mo
    {{run}} scripts/generate_snapshots.py

# run tests (in parallel)
test: mo
    {{run}} pytest --cov=. --cov-config=pyproject.toml --cov-report term-missing --cov-report xml --durations 10 --durations-min=0.75 --dist loadscope --no-cov-on-fail --numprocesses auto

# run dependency upgrade
upgrade:
    {{run}} pre-commit autoupdate
    {{uv}} lock --upgrade
    {{uv}} sync --all-groups
