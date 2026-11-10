# ==============================================================================
# HWSK CI Components Makefile (Two-Tier Parity Model with Container Switch)
# ==============================================================================

SHELL := /usr/bin/env bash

# Execution Mode: 0 = native direct execution (default), 1 = wrap in Podman dev container
CONTAINER  ?= 0
IMAGE_NAME ?= hwsk-ci-tools
TAG        ?= v1.3.1

ifeq ($(CONTAINER),1)
EXEC := podman run --rm \
	$(if $(shell [ -t 0 ] && echo 1),-it,) \
	--userns=keep-id \
	-v $(CURDIR):/workspace:Z \
	-w /workspace \
	$(IMAGE_NAME)-dev:$(TAG)
else
EXEC :=
endif

# Command Definitions
CMD_CHECK_FMT  ?= shfmt -i 2 -s -ci -d bin/ tests/
CMD_FMT        ?= shfmt -i 2 -s -ci -w bin/ tests/
CMD_CHECK_BASH ?= for f in bin/* tests/*.sh; do [ -f "$$f" ] && bash -n "$$f" || exit 1; done
CMD_CHECK_YAML ?= python3 -c "import yaml; list(yaml.safe_load_all(open('templates/hwsk-service.yml'))); list(yaml.safe_load_all(open('.gitlab-ci.yml')))"
CMD_TEST       ?= tests/run_tests.sh

.PHONY: build test test-fast check check-fast fmt audit licenses gate gate-fast clean \
	build-builder-image build-runtime-image image

# ── CANONICAL DEVELOPMENT TARGETS (Native or Container-Switched) ─────────────
build:
	@echo "Scripts require no compilation."

test:
	$(EXEC) $(CMD_TEST)

test-fast:
	$(EXEC) $(CMD_TEST)

check:
	$(EXEC) $(CMD_CHECK_FMT)
	$(EXEC) bash -c '$(CMD_CHECK_BASH)'
	$(EXEC) $(CMD_CHECK_YAML)
	@echo "Syntax and format check passed."

check-fast: check

fmt:
	$(EXEC) $(CMD_FMT)

audit:
	@test -f LICENSE || test -f LICENSE.md || { echo "ERROR: LICENSE or LICENSE.md must exist at repository root"; exit 1; }
	@test -f INTENT.md || { echo "ERROR: INTENT.md must exist at repository root"; exit 1; }
	@test -f README.md || { echo "ERROR: README.md must exist at repository root"; exit 1; }
	@test -f CONTRIBUTING.md || { echo "ERROR: CONTRIBUTING.md must exist at repository root"; exit 1; }
	@echo "No third-party packages to audit."

licenses:
	@echo "Apache-2.0 / Public Domain"

gate-fast: check-fast test-fast
	@echo "gate-fast passed."

gate: check test audit build-runtime-image
	@echo "gate passed."

clean:
	rm -rf build/ dist/ tmp/ *.tar.gz *.log

# ── CONTAINER IMAGE ASSEMBLY ──────────────────────────────────────────────────
build-builder-image:
	podman build -t $(IMAGE_NAME):$(TAG) -t $(IMAGE_NAME)-dev:$(TAG) -t $(IMAGE_NAME):latest -f Containerfile .

build-runtime-image:
	podman build -t $(IMAGE_NAME):$(TAG) -t $(IMAGE_NAME)-dev:$(TAG) -t $(IMAGE_NAME):latest -f Containerfile .

image: build-runtime-image
