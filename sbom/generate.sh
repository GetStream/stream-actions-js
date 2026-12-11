#!/usr/bin/env bash
# Writes a CycloneDX 1.6 SBOM for each package directory given as an argument, to
# $SBOM_OUTPUT/<package name without its scope>-<version>.cdx.json, and lists the
# files it wrote in $SBOM_OUTPUT/files.txt as "<package name> <file>" lines.
#
# The tool depends on the lockfile found in the package directory or above it:
# - Yarn 2 or later: the CycloneDX Yarn plugin, over the installed project, with
#   the production dependencies only. Dependencies must be installed.
# - npm, or Yarn 1: cyclonedx-npm, over a copy of the package without its
#   devDependencies, with the lockfile, which npm reduces to what the package
#   uses, keeping the locked versions. Nothing needs to be installed.
#
# SBOM_TOOLS is the directory where the locked CycloneDX tools are installed.
set -euo pipefail

: "${SBOM_TOOLS:?}" "${SBOM_OUTPUT:?}"
mkdir -p "$SBOM_OUTPUT"
: > "$SBOM_OUTPUT/files.txt"
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)

find_lockfile() {
  local dir=$1
  while :; do
    for name in yarn.lock package-lock.json npm-shrinkwrap.json; do
      [ -f "$dir/$name" ] && { echo "$dir/$name"; return; }
    done
    [ "$dir" = "$root" ] || [ "$dir" = / ] && return 1
    dir=$(dirname "$dir")
  done
}

for package in "$@"; do
  dir=$(cd "$package" && pwd)
  [ -f "$dir/package.json" ] || { echo "::error::$package has no package.json."; exit 1; }
  name=$(node -p 'require(process.argv[1]).name' "$dir/package.json")
  version=$(node -p 'require(process.argv[1]).version' "$dir/package.json")
  file="$SBOM_OUTPUT/${name#@*/}-$version.cdx.json"
  lockfile=$(find_lockfile "$dir") || { echo "::error::No lockfile for $package."; exit 1; }

  if [ "$(basename "$lockfile")" = yarn.lock ] && grep -q '^__metadata:' "$lockfile"; then
    echo "$name $version: Yarn project, lockfile $lockfile"
    (cd "$dir" && node "$SBOM_TOOLS/node_modules/@cyclonedx/yarn-plugin-cyclonedx/bin/cyclonedx-yarn-cli.js" \
      --production --spec-version 1.6 --mc-type library --output-file "$file")
  else
    echo "$name $version: npm lockfile $lockfile"
    project=$(mktemp -d)
    # Without devDependencies and devEngines, which are about developing the package, and workspaces
    # and scripts, which do not apply to the copy.
    node -e '
      const [from, to] = process.argv.slice(1), p = require(from)
      for (const key of ["devDependencies", "devEngines", "workspaces", "scripts"]) delete p[key]
      require("fs").writeFileSync(to, JSON.stringify(p, null, 2))' "$dir/package.json" "$project/package.json"
    cp "$lockfile" "$project/"
    # Settings such as legacy-peer-deps change how npm reads the lockfile.
    lockdir=$(dirname "$lockfile")
    [ -f "$lockdir/.npmrc" ] && cp "$lockdir/.npmrc" "$project/"
    (cd "$project" \
      && npm install --package-lock-only --ignore-scripts --no-audit --no-fund >/dev/null \
      && node "$SBOM_TOOLS/node_modules/@cyclonedx/cyclonedx-npm/bin/cyclonedx-npm-cli.js" \
        --package-lock-only --omit dev --omit peer --spec-version 1.6 --mc-type library --output-file "$file")
    rm -rf "$project"
  fi
  echo "$name $file" >> "$SBOM_OUTPUT/files.txt"
done
