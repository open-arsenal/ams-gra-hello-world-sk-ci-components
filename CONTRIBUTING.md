# Contributing to HWSK CI Components

`ci-components` publishes the reusable GitLab CI/CD component [`templates/hwsk-service.yml`](templates/hwsk-service.yml) and the [`hwsk-ci-tools`](Containerfile) utility container image. These assets standardize pipelines across Agile Mission Suite Government Reference Architecture (AMS GRA) Hello World Starter Kit (HWSK) repositories.


## Prerequisites

Install the following tools for container builds and version control:

- [Podman](https://podman.io/getting-started/installation) (or Docker)
- Git
- GNU Make


Install the following host tools for default native execution (`CONTAINER=0` in [`Makefile`](Makefile)):

- Bash (`#!/usr/bin/env bash`, used by [`Makefile`](Makefile), `bin/hwsk-*`, and [`tests/run_tests.sh`](tests/run_tests.sh))
- `shfmt` (`mvdan/shfmt`, invoked by `make check` and `make fmt`)
- Python 3 with `PyYAML` (`python3` and `import yaml`, invoked by `make check` to parse [`templates/hwsk-service.yml`](templates/hwsk-service.yml) and [`.gitlab-ci.yml`](.gitlab-ci.yml))


For containerized execution (`CONTAINER=1`) and image assembly, [`Containerfile`](Containerfile) builds `hwsk-ci-tools:$(TAG)` and `hwsk-ci-tools-dev:$(TAG)` on the Buildah base image pinned in [`Containerfile`](Containerfile). The image installs `epel-release`, `binutils`, `jq`, `curl`, `git`, `tar`, `gzip`, `which`, `make`, `python3`, `python3-pyyaml`, `shfmt`, Anchore `syft`, GitLab CLI (`glab`), and `bin/hwsk-*` in `/usr/local/bin/`.


## Building and testing locally

[`Makefile`](Makefile) implements the Two-Tier Parity Model with a container switch. By default (`CONTAINER ?= 0`, `IMAGE_NAME ?= hwsk-ci-tools`), Make runs commands directly on the host. If you set `CONTAINER=1`, Make runs commands inside `podman run --rm --userns=keep-id -v $(CURDIR):/workspace:Z -w /workspace $(IMAGE_NAME)-dev:$(TAG)`.

```bash
# Run the full verification gate (check, test, audit, and build-runtime-image) before opening a Merge Request (MR)
make gate

# Run the fast verification gate (check-fast and test-fast) during iteration
make gate-fast

# Check shell formatting, Bash syntax, and YAML template parsing
make check
make check-fast

# Run the unit and mock-execution test suite (tests/run_tests.sh)
make test
make test-fast

# Format shell scripts in bin/ and tests/ with shfmt
make fmt

# Verify that required root governance files exist
make audit

# Print the repository license summary
make licenses

# Run the no-op build target for script parity
make build

# Build the hwsk-ci-tools container image tags from Containerfile
make build-builder-image
make build-runtime-image
make image

# Remove build/, dist/, tmp/, *.tar.gz, and *.log artifacts
make clean
```

| Target | Command / behavior |
|---|---|
| `make gate` | Runs `check`, `test`, `audit`, and `build-runtime-image`. Run this target before opening an MR. |
| `make gate-fast` | Runs `check-fast` and `test-fast` for fast local feedback without rebuilding the container image. |
| `make check` / `make check-fast` | Runs `shfmt -i 2 -s -ci -d bin/ tests/`, runs `bash -n` on `bin/*` and `tests/*.sh`, and parses [`templates/hwsk-service.yml`](templates/hwsk-service.yml) and [`.gitlab-ci.yml`](.gitlab-ci.yml) with `python3` and `yaml.safe_load_all`. |
| `make test` / `make test-fast` | Executes [`tests/run_tests.sh`](tests/run_tests.sh) to run unit and mock tests for `hwsk-push-retry`, `hwsk-manifest-create`, `hwsk-promote-images`, and `hwsk-bundle-upload`. |
| `make fmt` | Formats shell scripts in `bin/` and `tests/` in place (`shfmt -i 2 -s -ci -w bin/ tests/`). |
| `make audit` | Verifies that `LICENSE` (or `LICENSE.md`), `INTENT.md`, `README.md`, and `CONTRIBUTING.md` exist at the repository root. |
| `make licenses` | Prints `Apache-2.0 / Public Domain`. |
| `make build` | Prints `Scripts require no compilation.` |
| `make build-builder-image` / `make build-runtime-image` / `make image` | Builds `$(IMAGE_NAME):$(TAG)`, `$(IMAGE_NAME)-dev:$(TAG)`, and `$(IMAGE_NAME):latest` from [`Containerfile`](Containerfile) with `podman build`. |
| `make clean` | Removes `build/`, `dist/`, `tmp/`, `*.tar.gz`, and `*.log` (`rm -rf build/ dist/ tmp/ *.tar.gz *.log`). |


### Containerized execution and image builds

Build the local `hwsk-ci-tools` container image to run Make targets inside the container or verify installed utilities:

```bash
# Build $(IMAGE_NAME):$(TAG), $(IMAGE_NAME)-dev:$(TAG), and $(IMAGE_NAME):latest
make build-runtime-image

# Run checks and unit tests inside $(IMAGE_NAME)-dev:$(TAG)
make check CONTAINER=1
make test CONTAINER=1
make gate-fast CONTAINER=1

# Run a smoke check on the packaged container tools and hwsk-* CLI scripts
podman run --rm hwsk-ci-tools:latest bash -c "buildah --version && syft --version && glab --version && hwsk-push-retry --help >/dev/null && hwsk-manifest-create --help >/dev/null && hwsk-promote-images --help >/dev/null && hwsk-bundle-upload --help >/dev/null"
```


## Code style and testing guidelines

### Code style and linting

- **Shell scripts (`bin/hwsk-*` and [`tests/run_tests.sh`](tests/run_tests.sh)):** Start every script with `#!/usr/bin/env bash` and `set -euo pipefail`. Format scripts with `make fmt` (`shfmt -i 2 -s -ci -w bin/ tests/`) and verify syntax with `bash -n` via `make check`. Support `-h` and `--help` flags and override variables (`BUILDAH_BIN`, `GIT_BIN`, `CURL_BIN`, `MAX_ATTEMPTS`, and `BASE_DELAY`) in `bin/hwsk-*`.
- **Component and pipeline YAML ([`templates/hwsk-service.yml`](templates/hwsk-service.yml) and [`.gitlab-ci.yml`](.gitlab-ci.yml)):** Validate YAML Ain't Markup Language (YAML) syntax with `python3` and `yaml.safe_load_all` via `make check`. Parameterize GitLab hosts, Open Container Initiative (OCI) registries, and namespaces with `${CI_SERVER_FQDN}`, `${CI_API_V4_URL}`, `${CI_REGISTRY}`, `${CI_JOB_TOKEN}`, and `${HELLO_WORLD_SK_NAMESPACE}`. Do not commit hardcoded internal hostnames, namespaces, or tokens.
- **Container supply-chain verification ([`Containerfile`](Containerfile)):** Pin base images and external tool versions explicitly. Verify downloaded `syft` archives on `amd64` and `arm64` using Secure Hash Algorithm (SHA) 256 checksums (`sha256sum -c`) and copy `shfmt` and `glab` from pinned upstream images. Do not pipe remote scripts to a shell.
- **Documentation and acronyms ([`README.md`](README.md) and [`CONTRIBUTING.md`](CONTRIBUTING.md)):** Expand standard acronyms canonically on first use, including AMS GRA, HWSK, and Software Bill of Materials (SBOM). Also expand Static Application Security Testing (SAST) and Infrastructure as Code (IaC) on first use. Use `GitLab CI`, `CI/CD`, or lowercase `continuous integration` in prose because Open Mission Systems (OMS) v2.5 reserves `CI` for `Configuration Item` and `Controlled Interface`.


### Testing guidelines

- Test observable CLI behavior, exit codes, required-argument validation, retry loops, and command arguments in [`tests/run_tests.sh`](tests/run_tests.sh) using `assert_eq` and `assert_exit_code`.
- Unset ambient `CI_*` variables at test startup. Use temporary directories (`mktemp -d` with `trap ... EXIT`) and mock executables (`BUILDAH_BIN`, `GIT_BIN`, and `CURL_BIN`) for deterministic offline tests.
- Do not grep source code as test assertions.
- Do not test file existence or repository directory structure in unit tests.
- Cover both success paths and retry-exhaustion failure paths when adding or modifying options in `bin/hwsk-*`.


## Merge request guidelines

Before opening an MR, verify the following items:

1. **Full gate passes:** Run `make gate` (`make gate-fast` during iteration). Confirm that `check`, `test`, `audit`, and `build-runtime-image` succeed.
2. **Scripts and YAML are formatted and valid:** Run `make fmt` and `make check`. Confirm that `shfmt -i 2 -s -ci -d bin/ tests/`, `bash -n`, and `yaml.safe_load_all` report zero errors.
3. **Unit tests cover the change:** If you modify `bin/hwsk-*` flags, retry loops, or registry commands, update [`tests/run_tests.sh`](tests/run_tests.sh).
4. **Documentation is updated:** If you change [`templates/hwsk-service.yml`](templates/hwsk-service.yml) inputs or stages, `bin/hwsk-*` options, CI/CD variables, or [`Makefile`](Makefile) targets, update [`README.md`](README.md).
5. **Commit messages are clear:** Describe what changed and why.


On merge requests and branches, the GitLab CI pipeline ([`.gitlab-ci.yml`](.gitlab-ci.yml)) runs these stages:

- `build` stage (`build-hwsk-ci-tools-amd64` and `build-hwsk-ci-tools-arm64`): builds and pushes `amd64` and `arm64` `hwsk-ci-tools` container images from [`Containerfile`](Containerfile) using Buildah and `bin/hwsk-push-retry`.
- `manifest` stage (`manifest-hwsk-ci-tools`): creates and pushes the multi-architecture `hwsk-ci-tools` manifest list using `bin/hwsk-manifest-create`.
- `validate` stage (`validate-scripts`, `smoke-test-amd64`, and `smoke-test-arm64`): runs `make check` and `make test` inside the built `hwsk-ci-tools` image. It also checks `buildah --version`, `syft --version`, `glab --version`, and `hwsk-* --help` on `amd64` and `arm64`.


All required GitLab CI jobs must pass before merge.


## Licensing

`ci-components` is licensed under the Apache License 2.0. See [`LICENSE`](LICENSE) and [`INTENT.md`](INTENT.md).


`make audit` verifies that `LICENSE` (or `LICENSE.md`), `INTENT.md`, `README.md`, and `CONTRIBUTING.md` exist at the repository root, and `make licenses` prints `Apache-2.0 / Public Domain`.
