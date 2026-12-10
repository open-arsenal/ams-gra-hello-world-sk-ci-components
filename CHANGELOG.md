# Changelog

All notable changes to Hello World Starter Kit (HWSK) `ci-components` will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [v2.0.1](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/releases/v2.0.1) ([diff](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/compare/v1.3.1...v2.0.1))

### Added

- `hwsk-resolve-ref` utility to resolve HWSK dependency references across release branches and release tags.
- Optional two-tier `dev` and `deps` builder image caching and automatic vcpkg binary caching in `hwsk-service`.
- GitLab Dependency Scanning and Advanced Static Application Security Testing (SAST) gates in `hwsk-service`.
- Container Registry cleanup policy guidance in `README.md`.

### Changed

- Migrated release publication to GitLab CLI (`glab`) `v1.130.0`, extracting release notes automatically from root `CHANGELOG.md`.
- Upgraded `hwsk-ci-tools` to Buildah `v1.43.4` and Anchore Syft `v1.52.0`.
- Enabled interruptible pipelines with deduplication and extended Software Bill of Materials (SBOM), bundling, and security scanning jobs to `release/v*` branches.

### Removed

- Removed `builder_image_base` and `runtime_image_base` inputs from `hwsk-service` so each repository pins base images directly in its `Containerfile`.
- Removed `release-cli` from `hwsk-ci-tools` and pipeline release jobs.

### Fixed

- Restricted `:latest` manifest promotion to protected final release tags on the default branch.

### Security

- Added transient, host-scoped Git HTTP Basic Authentication in builder builds with automatic cleanup on exit.

## [v1.3.1](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/releases/v1.3.1) ([diff](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/compare/v1.2.5...v1.3.1))

### Added

- Centralized `deps` builder base image caching in `hwsk-service`.
- Repository contribution guide (`CONTRIBUTING.md`) and root governance checks.

### Fixed

- Required `validate-amd64` and `validate-arm64` to pass before publishing multi-architecture builder manifests.

## [v1.2.5](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/releases/v1.2.5)

### Added

- Initial release.

---

## Releases

- **[v2.0.1](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/releases/v2.0.1)** ([diff](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/compare/v1.3.1...v2.0.1))
- **[v1.3.1](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/releases/v1.3.1)** ([diff](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/compare/v1.2.5...v1.3.1))
- **[v1.2.5](https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/releases/v1.2.5)**

[v2.0.1]: https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/compare/v1.3.1...v2.0.1
[v1.3.1]: https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/compare/v1.2.5...v1.3.1
[v1.2.5]: https://gitlab.com/open-arsenal/ams-gra/hello-world-sk/ci-components/-/releases/v1.2.5
