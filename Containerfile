ARG BASE_IMAGE=quay.io/buildah/stable:v1.43.4-immutable
ARG SYFT_VERSION=v1.52.0
ARG GLAB_IMAGE=registry.gitlab.com/gitlab-org/cli:v1.130.0
ARG SHFMT_IMAGE=docker.io/mvdan/shfmt:v3.14.1

FROM ${SHFMT_IMAGE} AS shfmt-src

FROM ${GLAB_IMAGE} AS glab-src

FROM ${BASE_IMAGE}

ARG SYFT_VERSION

USER root

RUN (dnf install -y --setopt=install_weak_deps=False --nodocs epel-release || true) \
    && dnf install -y --setopt=install_weak_deps=False --nodocs \
        binutils jq curl git tar gzip which make python3 python3-pyyaml \
    && dnf clean all \
    && rm -rf /var/cache/dnf

# Install shfmt
COPY --from=shfmt-src /bin/shfmt /usr/local/bin/shfmt

# Install Syft
ARG SYFT_SHA256_AMD64=caeedb81fb0491615f1ebd1761e4145d41ee86dd2cc7bf80669f9f5ad9d6133d
ARG SYFT_SHA256_ARM64=c46d5e4c28e12aa4c5becfaa343ef1c7f89045b6b895f2c21d471c62db09c706
RUN ARCH_SUFFIX=$(uname -m | sed 's/x86_64/amd64/' | sed 's/aarch64/arm64/') \
    && EXPECTED_SYFT_SHA="${SYFT_SHA256_AMD64}" \
    && if [ "${ARCH_SUFFIX}" = "arm64" ]; then EXPECTED_SYFT_SHA="${SYFT_SHA256_ARM64}"; fi \
    && curl -sSfL -o /tmp/syft.tar.gz "https://github.com/anchore/syft/releases/download/${SYFT_VERSION}/syft_${SYFT_VERSION#v}_linux_${ARCH_SUFFIX}.tar.gz" \
    && echo "${EXPECTED_SYFT_SHA}  /tmp/syft.tar.gz" | sha256sum -c - \
    && tar -xzf /tmp/syft.tar.gz -C /usr/local/bin syft \
    && rm -f /tmp/syft.tar.gz \
    && chmod +x /usr/local/bin/syft

# Install GitLab CLI (glab)
COPY --from=glab-src /usr/bin/glab /usr/local/bin/glab

# Copy HWSK CI utility scripts
COPY bin/hwsk-push-retry /usr/local/bin/hwsk-push-retry
COPY bin/hwsk-manifest-create /usr/local/bin/hwsk-manifest-create
COPY bin/hwsk-promote-images /usr/local/bin/hwsk-promote-images
COPY bin/hwsk-bundle-upload /usr/local/bin/hwsk-bundle-upload
COPY bin/hwsk-resolve-ref /usr/local/bin/hwsk-resolve-ref

RUN chmod +x /usr/local/bin/hwsk-*

CMD ["/bin/bash"]
