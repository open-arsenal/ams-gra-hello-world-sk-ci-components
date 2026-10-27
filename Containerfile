ARG BASE_IMAGE=quay.io/buildah/stable:v1.43.0-immutable
ARG SYFT_VERSION=v1.42.3
ARG RELEASE_CLI_VERSION=v0.24.0
ARG SHFMT_IMAGE=docker.io/mvdan/shfmt:v3.14.1

FROM ${SHFMT_IMAGE} AS shfmt-src

FROM ${BASE_IMAGE}

ARG SYFT_VERSION
ARG RELEASE_CLI_VERSION

USER root

RUN dnf install -y binutils jq curl git tar gzip which make python3 python3-pyyaml && dnf clean all

# Install shfmt
COPY --from=shfmt-src /bin/shfmt /usr/local/bin/shfmt

# Install Syft
ARG SYFT_SHA256_AMD64=0d6be741479eddd2c8644a288990c04f3df0d609bbc1599a005532a9dff63509
ARG SYFT_SHA256_ARM64=dc630590c953347789d08f8ebf57c7d8094db89100785fcd94b1cddeac791804
RUN ARCH_SUFFIX=$(uname -m | sed 's/x86_64/amd64/' | sed 's/aarch64/arm64/') \
    && EXPECTED_SYFT_SHA="${SYFT_SHA256_AMD64}" \
    && if [ "${ARCH_SUFFIX}" = "arm64" ]; then EXPECTED_SYFT_SHA="${SYFT_SHA256_ARM64}"; fi \
    && curl -sSfL -o /tmp/syft.tar.gz "https://github.com/anchore/syft/releases/download/${SYFT_VERSION}/syft_${SYFT_VERSION#v}_linux_${ARCH_SUFFIX}.tar.gz" \
    && echo "${EXPECTED_SYFT_SHA}  /tmp/syft.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/syft.tar.gz -C /usr/local/bin syft \
    && rm -f /tmp/syft.tar.gz \
    && chmod +x /usr/local/bin/syft

# Install GitLab Release CLI
ARG RELEASE_CLI_SHA256_AMD64=f979ef752c648b2804051b052a3a7624e06f6fd278b077905b3a51b6e86f0221
ARG RELEASE_CLI_SHA256_ARM64=5eb3edb45bd5496ceb9195226ef88cdeb85d131b619dd955872cd75f4eb95379
RUN ARCH_SUFFIX=$(uname -m | sed 's/x86_64/amd64/' | sed 's/aarch64/arm64/') \
    && EXPECTED_SHA="${RELEASE_CLI_SHA256_AMD64}" \
    && if [ "${ARCH_SUFFIX}" = "arm64" ]; then EXPECTED_SHA="${RELEASE_CLI_SHA256_ARM64}"; fi \
    && curl -sSfL -o /usr/local/bin/release-cli "https://gitlab.com/api/v4/projects/gitlab-org%2Frelease-cli/packages/generic/release-cli/${RELEASE_CLI_VERSION}/release-cli-linux-${ARCH_SUFFIX}" \
    && echo "${EXPECTED_SHA}  /usr/local/bin/release-cli" | sha256sum -c - \
    && chmod +x /usr/local/bin/release-cli

# Copy HWSK CI utility scripts
COPY bin/hwsk-push-retry /usr/local/bin/hwsk-push-retry
COPY bin/hwsk-manifest-create /usr/local/bin/hwsk-manifest-create
COPY bin/hwsk-promote-images /usr/local/bin/hwsk-promote-images
COPY bin/hwsk-bundle-upload /usr/local/bin/hwsk-bundle-upload

RUN chmod +x /usr/local/bin/hwsk-*

CMD ["/bin/bash"]
