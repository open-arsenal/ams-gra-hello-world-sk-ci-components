#!/usr/bin/env python3
"""Standalone Python verification helpers invoked by tests/run_tests.sh."""

from __future__ import annotations

import glob
import os
import re
import sys
import yaml


def check_yaml_contracts(repo_root: str) -> None:
    yaml_files = sorted(glob.glob(os.path.join(repo_root, "templates", "*.yml"))) + [
        os.path.join(repo_root, ".gitlab-ci.yml")
    ]
    inline_re = re.compile(r"python3?\s+(?:-?\s*<<|-c\b)")

    assert sorted(os.path.basename(p) for p in glob.glob(os.path.join(repo_root, "templates", "*.yml"))) == [
        "hwsk-service.yml"
    ], "Expected only templates/hwsk-service.yml in templates/"

    for path in yaml_files:
        with open(path, "r", encoding="utf-8") as f:
            raw = f.read()
        assert not inline_re.search(raw), f"Inline Python script found in {path}"
        sanitized = re.sub(r"\$\[\[\s*inputs\.[A-Za-z0-9_.-]+\s*\]\]", "INPUT_PLACEHOLDER", raw)
        docs = list(yaml.safe_load_all(sanitized))
        assert len(docs) >= 1, f"Empty YAML in {path}"

    svc_path = os.path.join(repo_root, "templates", "hwsk-service.yml")
    with open(svc_path, "r", encoding="utf-8") as f:
        svc_raw = f.read()

    assert "CARGO_TOOLS_URL" not in svc_raw, "CARGO_TOOLS_URL must be removed from templates/hwsk-service.yml"
    assert "http.server" not in svc_raw, "Loopback HTTP server must be removed from templates/hwsk-service.yml"
    assert "hwsk-cargo-tools" not in svc_raw, "hwsk-cargo-tools references must be removed"
    assert "RESOLVED_LA_CAL_HARNESS_TAG" not in svc_raw, "DAST-only RESOLVED_LA_CAL_HARNESS_TAG must be removed"
    assert "DEV_BASE_IMAGE" in svc_raw, "Separate dev base caching (DEV_BASE_IMAGE) must be configured"
    assert "/tmp/hwsk-gitconfig:/etc/gitconfig:ro" in svc_raw, "Transient gitconfig mount must be configured"
    assert "Authorization: Basic" in svc_raw, "Transient gitconfig must use HTTP Basic Auth for Git Smart HTTP"
    assert "extraHeader = JOB-TOKEN:" not in svc_raw, "Transient gitconfig must not send REST-only JOB-TOKEN header to Git Smart HTTP"
    gitconfig_block = svc_raw.split("install -m 0600 /dev/null /tmp/hwsk-gitconfig", 1)[1].split(
        'GITCONFIG_VOL_ARGS=(-v "/tmp/hwsk-gitconfig:/etc/gitconfig:ro")', 1
    )[0]
    assert "OPEN_ARSENAL_NAMESPACE" not in gitconfig_block, (
        "Transient gitconfig must never reference OPEN_ARSENAL_NAMESPACE"
    )

    svc_docs = list(
        yaml.safe_load_all(
            re.sub(r"\$\[\[\s*inputs\.[A-Za-z0-9_.-]+\s*\]\]", "INPUT_PLACEHOLDER", svc_raw)
        )
    )
    svc_body = svc_docs[1]
    assert "workflow" in svc_body and "rules" in svc_body["workflow"]
    assert svc_body["variables"].get("GITLAB_ADVANCED_SAST_ENABLED") == "true"
    assert svc_body["variables"].get("DS_ENFORCE_NEW_ANALYZER") == "true"
    assert any(
        inc.get("template") == "Jobs/Dependency-Scanning.latest.gitlab-ci.yml"
        for inc in svc_body["include"]
    )
    for sec_job in (
        "dependency-scanning",
        "kics-iac-sast",
        "semgrep-sast",
        "gitlab-advanced-sast",
        "gitlab-advanced-sast-ext",
    ):
        assert sec_job in svc_body, f"Missing {sec_job} in templates/hwsk-service.yml"
        assert svc_body[sec_job]["stage"] == "security"
        assert svc_body[sec_job]["needs"] == []
    for cs_job in ("container_scanning_amd64", "container_scanning_arm64"):
        assert svc_body[cs_job]["variables"]["CI_GITLAB_FIPS_MODE"] == "false"
        assert svc_body[cs_job]["variables"]["FIPS_MODE"] == "false"
    assert "cyclonedx" in svc_body[".sbom-base"]["artifacts"]["reports"]

    manifest_needs = [
        n["job"] if isinstance(n, dict) else n for n in svc_body["manifest-runtime"]["needs"]
    ]
    for req_need in (
        "build-runtime-amd64",
        "build-runtime-arm64",
        "container_scanning_amd64",
        "container_scanning_arm64",
        "dependency-scanning",
        "secret_detection",
        "kics-iac-sast",
        "semgrep-sast",
        "gitlab-advanced-sast",
        "gitlab-advanced-sast-ext",
        "test-harness-amd64",
        "test-harness-arm64",
    ):
        assert req_need in manifest_needs, f"Missing expected need {req_need} in manifest-runtime"

    for retired_need in (
        "cppcheck-sast",
        "gitlab-advanced-sast-cpp",
        "fuzz-rust",
        "fuzz-cpp",
        "dast-protocol-owp-ws",
        "dast-protocol-dis-udp",
        "dast-protocol-flightgear-udp",
        "dast-protocol-vita49-udp",
        "dast-protocol-couloir-grpc",
        "dast-protocol-ecosystem",
        "dast_api_admin",
        "dast_api_service",
        "dast_api_rf",
        "dast_api_optical",
        "dast_api_couloir",
    ):
        assert retired_need not in manifest_needs, f"Retired deferred job {retired_need} still in manifest-runtime"


def dump_job_script(ci_yaml_path: str, job_name: str) -> None:
    with open(ci_yaml_path, "r", encoding="utf-8") as f:
        raw = f.read()
        raw = re.sub(r"\$\[\[\s*inputs\.[A-Za-z0-9_.-]+\s*\]\]", "INPUT_PLACEHOLDER", raw)
    docs = list(yaml.safe_load_all(raw))
    cfg = docs[-1]
    print("\n".join(cfg[job_name]["script"]))


def check_manifest_builder_needs(body_yaml_path: str) -> None:
    with open(body_yaml_path, "r", encoding="utf-8") as f:
        cfg = yaml.safe_load(f)
    needs = cfg["manifest-builder"]["needs"]
    assert "validate-amd64" in needs and "validate-arm64" in needs


def main() -> None:
    cmd = sys.argv[1]
    if cmd == "check-yaml-contracts":
        check_yaml_contracts(sys.argv[2])
    elif cmd == "dump-job-script":
        dump_job_script(sys.argv[2], sys.argv[3])
    elif cmd == "check-manifest-builder-needs":
        check_manifest_builder_needs(sys.argv[2])
    else:
        raise SystemExit(f"Unknown helper command: {cmd}")


if __name__ == "__main__":
    main()
