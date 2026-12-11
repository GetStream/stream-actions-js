# Stream Actions for JavaScript

GitHub Actions shared by Stream's JavaScript, TypeScript and React Native SDK repositories.

| Action | Does |
|--------|------|
| [`sbom`](#sbom) | Writes a CycloneDX SBOM of what an npm package ships |

Pin an action to a full commit SHA, with the release tag in a comment, so that Dependabot updates it:

```yaml
- uses: GetStream/stream-actions-js/sbom@<commit SHA> # v1.0.0
```

## `sbom`

Writes a [CycloneDX](https://cyclonedx.org) 1.6 SBOM for each given package directory: the package's production
dependencies, at the versions its lockfile locks. Development dependencies are left out. Each package gets
`<package name without its scope>-<version>.cdx.json`, named after its `package.json`.

The tool depends on the lockfile found in the package directory or the nearest directory above it:

| Lockfile | Tool | Needs |
|----------|------|-------|
| `yarn.lock` from Yarn 2 or later | The CycloneDX Yarn plugin, with `--production` | Dependencies installed |
| `package-lock.json`, `npm-shrinkwrap.json`, or `yarn.lock` from Yarn 1 | `cyclonedx-npm`, with `--omit dev --omit peer` | Nothing installed |

For npm and Yarn 1, the action copies the package's `package.json` without its `devDependencies`, with the lockfile and
its `.npmrc`, and lets npm reduce the lockfile to what the package uses, keeping the locked versions. That covers a
library whose dependencies are locked in the root lockfile with an app's, and a Yarn 1 project, whose lockfile npm reads.

The Yarn plugin has no option to leave peer dependencies out, so a Yarn package's SBOM lists the peer dependencies of
its dependencies, such as `react-native`, which the app provides.

Both tools are installed from the lockfile in [`sbom/`](sbom), so every run uses the same reviewed versions of them and of
everything they depend on. Dependabot updates them after a 4-day wait.

### Inputs

| Input | Description | Default |
|-------|-------------|---------|
| `packages` | The package directories, one per line | `.` |
| `output` | The directory to write the files to | `$RUNNER_TEMP/sbom` |

### Outputs

| Output | Description |
|--------|-------------|
| `directory` | The directory holding the SBOM files, and `files.txt`, which lists them as `<package name> <file>` lines |

### Usage

Node.js 20.18 or later must be set up first. Set the released version in `package.json` before the action runs, if the
release does not commit it.

```yaml
sbom:
  needs: release
  # A missing SBOM must not turn a release red.
  continue-on-error: true
  runs-on: ubuntu-latest
  permissions:
    contents: write # upload the SBOM to the GitHub Release
  steps:
    - uses: actions/checkout@<commit SHA> # v7.0.1
      with:
        ref: ${{ needs.release.outputs.tag }}
        persist-credentials: false

    - uses: actions/setup-node@<commit SHA> # v7.2.0
      with:
        node-version: 24

    - run: yarn install --immutable

    - id: sbom
      uses: GetStream/stream-actions-js/sbom@<commit SHA> # v1.0.0

    - env:
        GH_TOKEN: ${{ github.token }}
        TAG: ${{ needs.release.outputs.tag }}
        DIR: ${{ steps.sbom.outputs.directory }}
      run: gh release upload "$TAG" "$DIR"/*.cdx.json --repo "$GITHUB_REPOSITORY" --clobber
```

Run it in a job that holds no publishing credentials or `id-token: write`: the tools run code from the npm registry, and
the Yarn plugin runs inside the project's own Yarn.
