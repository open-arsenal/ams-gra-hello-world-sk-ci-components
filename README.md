# Hello World Starter Kit - CI/CD Components

This repository publishes reusable GitLab CI/CD catalog components and standardized build tooling for all Hello World Starter Kit (HWSK) services.

## Overview

Historically, HWSK repositories maintained duplicate, bespoke `.gitlab-ci.yml` files, resulting in pipeline drift, fragile inline shell scripts, and broken release workflows.

This repository centralizes those pipeline contracts into:
1. **`templates/hwsk-service.yml`**: A declarative, 9-stage GitLab CI component enforcing multi-architecture compilation, security auditing, container scanning, CycloneDX SBOM generation, and release packaging.
2. **`hwsk-ci-tools`**: A companion container image pre-packaging Buildah, Syft, Release CLI, shfmt, and POSIX shell helper scripts (`hwsk-*`) for reliable pipeline execution.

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
  - component: $CI_SERVER_FQDN/$HELLO_WORLD_SK_NAMESPACE/ci-components/hwsk-service@v1.3.1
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
| `ci_tools_image` | string | `$CI_REGISTRY/$HELLO_WORLD_SK_NAMESPACE/ci-components/hwsk-ci-tools:v1.3.1` | Container image containing CI helper utilities |
| `builder_image_base` | string | `quay.io/almalinuxorg/almalinux:10.1-20260129` | Base image for the dev/builder stages |
| `runtime_image_base` | string | `quay.io/almalinuxorg/10-micro:10.1-20260129` | Base image for minimal production runtime slices |

### Pipeline Stages

The component enforces an invariant 9-stage progression:

```
build-builder ➔ validate ➔ build-runtime ➔ test ➔ security ➔ manifest ➔ promote ➔ sbom ➔ release
```

1. **`build-builder`**: Assembles and pushes architecture-specific `builder:${CI_COMMIT_SHORT_SHA}-${ARCH}` images.
2. **`validate`**: Runs native `make gate` inside the freshly built builder container.
3. **`build-runtime`**: Builds minimal production runtime container slices using the cached builder.
4. **`test`**: Optional service-specific black-box integration test stage (e.g. `la-cal-harness`).
5. **`security`**: Container layer scanning (CVE inspection) and secret detection.
6. **`manifest`**: Creates and pushes multi-architecture container manifests only after validate, test, and security pass.
7. **`promote`**: Tags pre-built SHA images with the release tag and promotes to `:latest` on protected branches.
8. **`sbom`**: Generates dual-architecture CycloneDX JSON SBOMs via Syft for both runtime and builder containers.
9. **`release`**: Extracts release binaries/libraries, creates distribution tarballs, uploads to GitLab Generic Packages, and generates the GitLab Release.

---

## Utility Tools (`hwsk-ci-tools`)

The container image `hwsk-ci-tools` bundles the following command-line utilities in `/usr/local/bin`:

- **`hwsk-push-retry`**: Pushes container images with 5 retry attempts and exponential backoff.
- **`hwsk-manifest-create`**: Creates and pushes multi-architecture manifests for commit short SHA and branch ref slug.
- **`hwsk-promote-images`**: Inspects pre-built commit images, tags release manifests, and verifies git ancestry against `origin/main` before updating `:latest`.
- **`hwsk-bundle-upload`**: Executes `scripts/bundle.sh`, unpacks binary/`.so` artifacts from container layers, and uploads release assets via HTTP/1.1 to the Generic Package Registry.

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
make build-runtime-image    # Build hwsk-ci-tools:v1.3.1
make image                  # Alias to build-runtime-image
```

---

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for the local verification workflow, code style guidelines, and merge request requirements.

## License

This project is licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) and [INTENT.md](INTENT.md) for details.
