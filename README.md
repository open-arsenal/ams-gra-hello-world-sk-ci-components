# Hello World Starter Kit - CI/CD Components

This repository publishes reusable GitLab CI/CD catalog components and standardized build tooling for all Hello World Starter Kit (HWSK) services.

## Overview

Historically, HWSK repositories maintained duplicate, bespoke `.gitlab-ci.yml` files, resulting in pipeline drift, fragile inline shell scripts, and broken release workflows.

This repository centralizes those pipeline contracts into:
1. **`templates/hwsk-service.yml`**: A declarative, 9-stage GitLab CI component enforcing multi-architecture compilation, two-tier `dev`/`deps` builder base caching, container scanning, Static Application Security Testing (SAST), CycloneDX Software Bill of Materials (SBOM) generation, and release packaging.
2. **`hwsk-ci-tools`**: A companion container image pre-packaging Buildah, Syft, Release CLI, shfmt, and shell helper scripts (`hwsk-*`) for reliable pipeline execution.

---

## Environment & Group CI/CD Variables

To run HWSK pipelines across different GitLab instances, mirrors, or self-hosted runner fleets, configure the following Group or Project CI/CD variables (or local `Makefile` overrides).

Authoritative upstream references:
- [GitLab Predefined CI/CD Variables](https://docs.gitlab.com/ci/variables/predefined_variables/)
- [GitLab Hosted Runners on Linux](https://docs.gitlab.com/ci/runners/hosted_runners/linux/)

| Variable | Default (`gitlab.com`) | Purpose |
|---|---|---|
| `HELLO_WORLD_SK_NAMESPACE` | `open-arsenal/ams-gra/hello-world-sk` | Root GitLab group namespace for all HWSK repositories (`ci-components`, `libraries/*`, `interfaces/*`, `sensors/*`, `infra/*`, `sim/*`, `viz/*`, `skills/*`, `test/*`, `getting-started`). |
| `OPEN_ARSENAL_NAMESPACE` | `open-arsenal` | Root GitLab group namespace for authoritative Open Arsenal standard specifications (`${OPEN_ARSENAL_NAMESPACE}/uci/standard` and `${OPEN_ARSENAL_NAMESPACE}/oms/standard`). |
| `RUNNER_TAG_LINUX_AMD64_SMALL` | `saas-linux-small-amd64` | Runner tag for lightweight `amd64` jobs (manifest stitching, release CLI, script validation). |
| `RUNNER_TAG_LINUX_AMD64_MEDIUM` | `saas-linux-medium-amd64` | Runner tag for standard `amd64` build, validation, security scan, SBOM, and bundle jobs. |
| `RUNNER_TAG_LINUX_AMD64_LARGE` | `saas-linux-large-amd64` | Runner tag for compute/memory-intensive `amd64` compilation jobs. |
| `RUNNER_TAG_LINUX_ARM64_SMALL` | `saas-linux-small-arm64` | Runner tag for lightweight `arm64` smoke/validation jobs. |
| `RUNNER_TAG_LINUX_ARM64_MEDIUM` | `saas-linux-medium-arm64` | Runner tag for standard `arm64` build, validation, and bundle jobs. |
| `RUNNER_TAG_LINUX_ARM64_LARGE` | `saas-linux-large-arm64` | Runner tag for compute/memory-intensive `arm64` compilation jobs. |
| `CI_SERVER_FQDN` | `gitlab.com` *(GitLab CI predefined)* | Canonical GitLab server FQDN (host and optional port, no scheme) used for CI component `include:`, HTTPS `git clone`, and `glab auth login`. |
| `CI_API_V4_URL` | `https://gitlab.com/api/v4` *(GitLab CI predefined)* | Canonical GitLab REST API v4 base URL used for Generic Package Registry uploads/downloads and Release creation. |
| `CI_REGISTRY` | `registry.gitlab.com` *(GitLab CI predefined)* | Canonical OCI container registry domain used for container image pulls and pushes. |
| `CI_JOB_TOKEN` | *(GitLab CI predefined)* | Ephemeral CI job authentication token used for authenticated `git clone` and Generic Package Registry transfers. |

---

## Component Catalog: `hwsk-service`

### Usage

Include the component in your service repository's `.gitlab-ci.yml`:

```yaml
include:
  - component: $CI_SERVER_FQDN/$HELLO_WORLD_SK_NAMESPACE/ci-components/hwsk-service@v2.0.1
    inputs:
      project_name: "sleet"
      publish_artifacts:
        - "/build/target/release/sleet"
      architectures: ["amd64", "arm64"]
```

### Inputs

| Input | Type | Default | Description |
|---|---|---|---|
| `project_name` | string | *required* | Target service name (e.g. `sleet`, `supercell`, `squall`) |
| `publish_artifacts` | array | `[]` | List of container artifact paths to extract and upload to Generic Packages |
| `architectures` | array | `["amd64", "arm64"]` | List of runner architectures to compile and validate against |
| `ci_tools_image` | string | `$CI_REGISTRY/$HELLO_WORLD_SK_NAMESPACE/ci-components/hwsk-ci-tools:v2.0.1` | Container image containing CI helper utilities |

### Pipeline Stages

The component enforces an invariant 9-stage progression:

```
build-builder ➔ validate ➔ build-runtime ➔ test ➔ security ➔ manifest ➔ promote ➔ sbom ➔ release
```

1. **`build-builder`**: Assembles and pushes architecture-specific `builder:${CI_COMMIT_SHORT_SHA}-${ARCH}` images.
2. **`validate`**: Runs native `make gate` inside the freshly built builder container.
3. **`build-runtime`**: Builds minimal production runtime container slices using the cached builder.
4. **`test`**: Optional service-specific black-box integration test stage (e.g. `la-cal-harness`).
5. **`security`**: Container layer scanning (`container_scanning_amd64` / `container_scanning_arm64`), dependency scanning (`dependency-scanning`), secret detection (`secret_detection`), Infrastructure as Code (IaC) SAST (`kics-iac-sast`), SAST (`semgrep-sast` and `gitlab-advanced-sast`), and Rust Advanced SAST (`gitlab-advanced-sast-ext`, gated automatically on `Cargo.toml` / `**/Cargo.toml`).
6. **`manifest`**: Creates and pushes multi-architecture container manifests only after validate, test, and security pass.
7. **`promote`**: Tags pre-built SHA images with the release tag and promotes to `:latest` on protected branches.
8. **`sbom`**: Generates dual-architecture CycloneDX JSON SBOMs via Syft for both runtime and builder containers and publishes them under `artifacts: reports: cyclonedx:`.
9. **`release`**: Extracts release binaries/libraries, creates distribution tarballs, uploads to GitLab Generic Packages, and generates the GitLab Release.

---

## Container Registry Cleanup Policy

Each HWSK pipeline publishes per-commit tags (`<sha>`), branch slug tags (`<ref-slug>`), and two-tier builder cache tags (`dev-<hash>-<arch>` and `base-<hash>-<arch>`). Multi-architecture `builder` images range from 2 GB to 5 GB per architecture. Configure a GitLab Container Registry cleanup policy on `ci-components` and every downstream service repository.

### Recommended Policy Settings

Configure these values in **Settings ➔ Packages and registries ➔ Cleanup policies** or via `container_expiration_policy_attributes`:

| Setting | API Field | Recommended Value | Purpose |
|---|---|---|---|
| **Enabled** | `enabled` | `true` | Runs automated tag cleanup on a recurring schedule. |
| **Cleanup cadence** | `cadence` | `1d` (Every day) | Reclaims storage daily from merged or superseded feature branches. |
| **Keep most recent tags** | `keep_n` | `25` | Retains the last 4 to 8 multi-architecture commit builds per image repository during inactive periods. |
| **Remove tags older than** | `older_than` | `14d` (14 days) | Keeps recent commit SHA manifests available for `hwsk-promote-images` release tagging for 14 days. |
| **Remove tags matching** | `name_regex` | `.*` | Evaluates all non-exempt tags for expiration. |
| **Keep tags matching** | `name_regex_keep` | See the `name_regex_keep` RE2 pattern below | Protects release tags, protected branch caches, and content-addressable builder cache images. |

Use the following unescaped RE2 expression for `name_regex_keep`:

```text
^(latest|v[0-9].*|main(-amd64|-arm64)?|release-.*|(dev|base)-[0-9a-f]{16}-(amd64|arm64))$
```

### Tag Retention Breakdown

- **Retained permanently (`name_regex_keep`):**
  - `latest`: Default-branch promoted release manifest.
  - `v[0-9].*`: Immutable release manifests and architecture slices (such as `v2026.10.02`, `v2026.10.02-rc.1`, `v2026.10.02-amd64`, `v2026.10.02-arm64`).
  - `main(-amd64|-arm64)?` and `release-.*`: Moving branch tags pulled by `.build-runtime-base` (`EXTRA_TAG`) for layer caching on protected branches.
  - `(dev|base)-[0-9a-f]{16}-(amd64|arm64)`: Pre-compiled `dev` toolchain and `deps` dependency cache images (`builder:dev-<hash>-<arch>` and `builder:base-<hash>-<arch>`). Warm GitLab CI jobs pull these tags without re-pushing them, so registry timestamps do not refresh on cache hits. Exempting `dev-*` and `base-*` prevents cleanup jobs from evicting active builder caches and forcing cold rebuilds.
- **Pruned after 14 days (beyond the 25 newest tags):**
  - Ephemeral commit SHA manifests and slices (`<sha>`, `<sha>-amd64`, `<sha>-arm64`).
  - Feature, fix, and chore branch slug tags (`feat-*`, `fix-*`, `chore-*`).

### GitLabForm Configuration (`gitlab-settings`)

To apply this policy across all HWSK repositories via GitLabForm:

```yaml
project_settings:
  container_expiration_policy_attributes:
    enabled: true
    cadence: "1d"
    keep_n: 25
    older_than: "14d"
    name_regex: ".*"
    name_regex_keep: "^(latest|v[0-9].*|main(-amd64|-arm64)?|release-.*|(dev|base)-[0-9a-f]{16}-(amd64|arm64))$"
```

---

## Utility Tools (`hwsk-ci-tools`)

The container image `hwsk-ci-tools` bundles the following command-line utilities in `/usr/local/bin`:

- **`hwsk-push-retry`**: Pushes container images with configurable layer compression (`gzip` level 1 by default), 5 retry attempts, and linear backoff.
- **`hwsk-manifest-create`**: Creates and pushes multi-architecture manifests for commit short SHA and branch ref slug.
- **`hwsk-promote-images`**: Inspects pre-built commit images, tags release manifests, and verifies git ancestry against `origin/main` before updating `:latest`.
- **`hwsk-bundle-upload`**: Executes `scripts/bundle.sh`, unpacks binary/`.so` artifacts from container layers, and uploads release assets via HTTP/1.1 to the Generic Package Registry.
- **`hwsk-resolve-ref`**: Resolves HWSK dependency versions between `release/vYYYY.MM.NN` pre-release branches and literal `vYYYY.MM.NN` tags, failing fast on invalid `HWSK_RELEASE_CONTEXT` overrides.

---

## Supported Development Paths

This repository supports three standard development workflows:

### 1. Direct Host Execution (Default)
Run validation scripts directly on the host using local tools:
```bash
make fmt         # Format shell scripts using shfmt
make check       # Syntax check bash scripts and YAML templates, verify shell formatting
make test        # Run unit test suite
make gate-fast   # Fast check + test loop
make gate        # Full validation gate (syntax + unit tests + container build)
```

### 2. Containerized Development (`CONTAINER=1`)
Wrap execution in a container without installing local tools:
```bash
export CONTAINER=1
make gate-fast
```

### 3. Container Assembly
Assemble the `hwsk-ci-tools` container image locally:
```bash
make build-runtime-image    # Build hwsk-ci-tools:v2.0.1
make image                  # Alias to build-runtime-image
```

---

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for the local verification workflow, code style guidelines, and merge request requirements.

## License

This project is licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) and [INTENT.md](INTENT.md) for details.
