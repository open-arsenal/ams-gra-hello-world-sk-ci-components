#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# HWSK CI Components Unit Test Suite
# ==============================================================================

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${TEST_DIR}/.." && pwd)"
BIN_DIR="${REPO_ROOT}/bin"

# Sanitize ambient CI environment variables for test isolation
for var in $(compgen -v CI_ 2>/dev/null || true); do
  unset "$var"
done
unset HWSK_RELEASE_CONTEXT

PASSED=0
FAILED=0

assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="$3"
  if [[ $expected != "$actual" ]]; then
    echo "FAIL: $msg (expected: '$expected', got: '$actual')" >&2
    FAILED=$((FAILED + 1))
    return 1
  else
    echo "PASS: $msg"
    PASSED=$((PASSED + 1))
    return 0
  fi
}

assert_exit_code() {
  local expected="$1"
  local cmd="$2"
  local msg="$3"
  local actual=0
  set +e
  eval "$cmd" >/dev/null 2>&1
  actual=$?
  set -e
  assert_eq "$expected" "$actual" "$msg"
}

# ── 1. Help Flag Verification ────────────────────────────────────────────────
echo "=== Running Help Tests ==="
for script in hwsk-push-retry hwsk-manifest-create hwsk-promote-images hwsk-bundle-upload hwsk-resolve-ref; do
  assert_exit_code 0 "${BIN_DIR}/${script} --help" "${script} --help returns 0"
  assert_exit_code 0 "${BIN_DIR}/${script} -h" "${script} -h returns 0"
done

# ── 2. Argument Validation Tests ─────────────────────────────────────────────
echo "=== Running Argument Validation Tests ==="
assert_exit_code 1 "${BIN_DIR}/hwsk-push-retry" "hwsk-push-retry requires image argument"
assert_exit_code 1 "${BIN_DIR}/hwsk-push-retry --image" "hwsk-push-retry rejects missing --image value"
assert_exit_code 1 "${BIN_DIR}/hwsk-manifest-create" "hwsk-manifest-create requires image and sha"
assert_exit_code 1 "${BIN_DIR}/hwsk-manifest-create --image foo" "hwsk-manifest-create requires sha"
assert_exit_code 1 "${BIN_DIR}/hwsk-manifest-create --image" "hwsk-manifest-create rejects missing --image value"
assert_exit_code 1 "${BIN_DIR}/hwsk-promote-images" "hwsk-promote-images requires image, sha, and tag"
assert_exit_code 1 "${BIN_DIR}/hwsk-promote-images --image" "hwsk-promote-images rejects missing --image value"
assert_exit_code 1 "${BIN_DIR}/hwsk-bundle-upload" "hwsk-bundle-upload requires project and tag"
assert_exit_code 1 "${BIN_DIR}/hwsk-bundle-upload --project" "hwsk-bundle-upload rejects missing --project value"
assert_exit_code 1 "${BIN_DIR}/hwsk-resolve-ref" "hwsk-resolve-ref requires --dep-version"
assert_exit_code 1 "${BIN_DIR}/hwsk-resolve-ref --dep-version v2026.11.01 --mode bad" "hwsk-resolve-ref rejects invalid --mode"

# ── 3. hwsk-push-retry Mock Execution Tests ──────────────────────────────────
echo "=== Running hwsk-push-retry Mock Tests ==="
TMP_DIR=$(mktemp -d)
trap 'rm -rf "${TMP_DIR}"' EXIT

MOCK_PUSH_LOG="${TMP_DIR}/push.log"
MOCK_BUILDAH_PASS="${TMP_DIR}/mock_buildah_pass.sh"
cat <<EOF >"$MOCK_BUILDAH_PASS"
#!/usr/bin/env bash
echo "\$*" >> "${MOCK_PUSH_LOG}"
exit 0
EOF
chmod +x "$MOCK_BUILDAH_PASS"

rm -f "$MOCK_PUSH_LOG"
BUILDAH_BIN="$MOCK_BUILDAH_PASS" assert_exit_code 0 \
  "${BIN_DIR}/hwsk-push-retry --image test-img:v1.0.0" \
  "hwsk-push-retry succeeds on first try"
assert_exit_code 0 \
  "grep -q '^push --compression-format gzip --compression-level 1 --retry 5 --retry-delay 5s test-img:v1.0.0$' '${MOCK_PUSH_LOG}'" \
  "hwsk-push-retry passes gzip level-1 compression flags to buildah push"

MOCK_BUILDAH_FAIL="${TMP_DIR}/mock_buildah_fail.sh"
cat <<'EOF' >"$MOCK_BUILDAH_FAIL"
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$MOCK_BUILDAH_FAIL"

BUILDAH_BIN="$MOCK_BUILDAH_FAIL" assert_exit_code 1 \
  "${BIN_DIR}/hwsk-push-retry --image test-img:v1.0.0 --attempts 2 --delay 0" \
  "hwsk-push-retry fails when all attempts fail"

# ── 4. hwsk-manifest-create Mock Tests ───────────────────────────────────────
echo "=== Running hwsk-manifest-create Mock Tests ==="
MOCK_LOG="${TMP_DIR}/manifest.log"
MOCK_BUILDAH_LOG="${TMP_DIR}/mock_buildah_log.sh"
cat <<EOF >"$MOCK_BUILDAH_LOG"
#!/usr/bin/env bash
echo "\$*" >> "${MOCK_LOG}"
exit 0
EOF
chmod +x "$MOCK_BUILDAH_LOG"

rm -f "$MOCK_LOG"
BUILDAH_BIN="$MOCK_BUILDAH_LOG" "${BIN_DIR}/hwsk-manifest-create" \
  --image "registry.example.com/test/proj" \
  --sha "abcdef1" \
  --ref "main" \
  --archs "amd64 arm64"

assert_exit_code 0 "grep -q 'manifest create registry.example.com/test/proj:abcdef1' '${MOCK_LOG}'" \
  "hwsk-manifest-create created commit sha manifest"
assert_exit_code 0 "grep -q 'manifest create registry.example.com/test/proj:main' '${MOCK_LOG}'" \
  "hwsk-manifest-create created ref slug manifest"
assert_exit_code 0 "grep -q 'manifest add registry.example.com/test/proj:abcdef1 docker://registry.example.com/test/proj:abcdef1-amd64' '${MOCK_LOG}'" \
  "hwsk-manifest-create added amd64 slice to sha manifest"
assert_exit_code 0 "grep -q 'manifest add registry.example.com/test/proj:abcdef1 docker://registry.example.com/test/proj:abcdef1-arm64' '${MOCK_LOG}'" \
  "hwsk-manifest-create added arm64 slice to sha manifest"

# ── 5. hwsk-promote-images Mock Tests ────────────────────────────────────────
echo "=== Running hwsk-promote-images Mock Tests ==="
MOCK_PROMOTE_LOG="${TMP_DIR}/promote.log"
MOCK_BUILDAH_PROMOTE="${TMP_DIR}/mock_buildah_promote.sh"
cat <<EOF >"$MOCK_BUILDAH_PROMOTE"
#!/usr/bin/env bash
echo "\$*" >> "${MOCK_PROMOTE_LOG}"
exit 0
EOF
chmod +x "$MOCK_BUILDAH_PROMOTE"

MOCK_GIT="${TMP_DIR}/mock_git.sh"
cat <<'EOF' >"$MOCK_GIT"
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$MOCK_GIT"

rm -f "$MOCK_PROMOTE_LOG"
BUILDAH_BIN="$MOCK_BUILDAH_PROMOTE" GIT_BIN="$MOCK_GIT" "${BIN_DIR}/hwsk-promote-images" \
  --image "registry.example.com/test/proj" \
  --sha "abcdef1" \
  --tag "v1.2.3" \
  --commit-sha "abcdef1234567890" \
  --protected "true"

assert_exit_code 0 "grep -q 'manifest inspect registry.example.com/test/proj:abcdef1' '${MOCK_PROMOTE_LOG}'" \
  "hwsk-promote-images inspected pre-built sha image"
assert_exit_code 0 "grep -q 'manifest create registry.example.com/test/proj:v1.2.3' '${MOCK_PROMOTE_LOG}'" \
  "hwsk-promote-images created release tag manifest"
assert_exit_code 0 "grep -q 'manifest create registry.example.com/test/proj:latest' '${MOCK_PROMOTE_LOG}'" \
  "hwsk-promote-images created latest manifest on protected ref"

# ── 6. hwsk-bundle-upload Mock Tests ─────────────────────────────────────────
echo "=== Running hwsk-bundle-upload Mock Tests ==="
WORK_DIR="${TMP_DIR}/bundle_work"
mkdir -p "${WORK_DIR}/scripts"
cat <<'EOF' >"${WORK_DIR}/scripts/bundle.sh"
#!/usr/bin/env bash
variant="$1"
tag="$2"
arch="$3"
if [[ "$variant" == "devkit" ]]; then
  touch "testproj-${tag}-devkit-${arch}.tar.gz"
else
  touch "testproj-${tag}-${arch}.tar.gz"
fi
exit 0
EOF
chmod +x "${WORK_DIR}/scripts/bundle.sh"

MOCK_CURL_LOG="${TMP_DIR}/curl.log"
MOCK_CURL="${TMP_DIR}/mock_curl.sh"
cat <<EOF >"$MOCK_CURL"
#!/usr/bin/env bash
echo "\$*" >> "${MOCK_CURL_LOG}"
exit 0
EOF
chmod +x "$MOCK_CURL"

(
  cd "$WORK_DIR"
  rm -f "$MOCK_CURL_LOG"
  CURL_BIN="$MOCK_CURL" "${BIN_DIR}/hwsk-bundle-upload" \
    --project "testproj" \
    --tag "v1.0.0" \
    --arch "amd64" \
    --variant "runtime" \
    --api-url "https://gitlab.example.com/api/v4" \
    --project-id "1234" \
    --token "gl-job-token"
)

assert_exit_code 0 "grep -q 'https://gitlab.example.com/api/v4/projects/1234/packages/generic/testproj/v1.0.0/testproj-v1.0.0-amd64.tar.gz' '${MOCK_CURL_LOG}'" \
  "hwsk-bundle-upload uploaded runtime package via curl"

# Test 6b: hwsk-bundle-upload with empty array artifacts (should skip artifact extraction)
MOCK_BUILDAH_BUNDLE="${TMP_DIR}/mock_buildah_bundle.sh"
cat <<'EOF' >"$MOCK_BUILDAH_BUNDLE"
#!/usr/bin/env bash
cmd="$1"
shift
case "$cmd" in
  from)
    echo "mock-ctr-123"
    ;;
  run)
    shift # skip container id
    if [[ "$1" == "cat" ]]; then
      echo "mock binary content"
    fi
    ;;
  rm)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
EOF
chmod +x "$MOCK_BUILDAH_BUNDLE"

(
  cd "$WORK_DIR"
  rm -f "$MOCK_CURL_LOG"
  BUILDAH_BIN="$MOCK_BUILDAH_BUNDLE" CURL_BIN="$MOCK_CURL" "${BIN_DIR}/hwsk-bundle-upload" \
    --project "testproj" \
    --tag "v1.0.0" \
    --arch "amd64" \
    --variant "runtime" \
    --image "registry.example.com/test/proj" \
    --artifacts "[]" \
    --api-url "https://gitlab.example.com/api/v4" \
    --project-id "1234" \
    --token "gl-job-token"
)
assert_exit_code 1 "grep -q 'testproj/v1.0.0/\[\]-v1.0.0-el10-amd64' '${MOCK_CURL_LOG}'" \
  "hwsk-bundle-upload with empty array does not attempt to upload '[]' artifact"

# Test 6c: hwsk-bundle-upload with array artifacts (should strip brackets/quotes and extract)
(
  cd "$WORK_DIR"
  rm -f "$MOCK_CURL_LOG"
  BUILDAH_BIN="$MOCK_BUILDAH_BUNDLE" CURL_BIN="$MOCK_CURL" "${BIN_DIR}/hwsk-bundle-upload" \
    --project "testproj" \
    --tag "v1.0.0" \
    --arch "amd64" \
    --variant "runtime" \
    --image "registry.example.com/test/proj" \
    --artifacts '["/build/target/release/testapp"]' \
    --api-url "https://gitlab.example.com/api/v4" \
    --project-id "1234" \
    --token "gl-job-token"
)
assert_exit_code 0 "grep -q 'https://gitlab.example.com/api/v4/projects/1234/packages/generic/testproj/v1.0.0/testapp-v1.0.0-el10-amd64' '${MOCK_CURL_LOG}'" \
  "hwsk-bundle-upload extracts and uploads cleaned artifact path from array input"

# Test 6d: hwsk-bundle-upload fails fast if scripts/bundle.sh omits expected tarball
MISSING_BUNDLE_DIR="${TMP_DIR}/missing_bundle"
mkdir -p "${MISSING_BUNDLE_DIR}/scripts"
cat <<'EOF' >"${MISSING_BUNDLE_DIR}/scripts/bundle.sh"
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${MISSING_BUNDLE_DIR}/scripts/bundle.sh"

(
  cd "$MISSING_BUNDLE_DIR"
  CURL_BIN="$MOCK_CURL" assert_exit_code 1 \
    "${BIN_DIR}/hwsk-bundle-upload --project testproj --tag v1.0.0 --arch amd64 --variant runtime --api-url https://gitlab.example.com/api/v4 --project-id 1234 --token gl-job-token" \
    "hwsk-bundle-upload fails fast when scripts/bundle.sh does not generate expected tarball"
)

# Test 6e: hwsk-bundle-upload outer retry loop fails after max attempts
MOCK_CURL_FAIL="${TMP_DIR}/mock_curl_fail.sh"
cat <<'EOF' >"$MOCK_CURL_FAIL"
#!/usr/bin/env bash
exit 56
EOF
chmod +x "$MOCK_CURL_FAIL"

(
  cd "$WORK_DIR"
  CURL_BIN="$MOCK_CURL_FAIL" assert_exit_code 1 \
    "${BIN_DIR}/hwsk-bundle-upload --project testproj --tag v1.0.0 --arch amd64 --variant runtime --api-url https://gitlab.example.com/api/v4 --project-id 1234 --token gl-job-token --attempts 2 --delay 0" \
    "hwsk-bundle-upload fails after outer retry attempts are exhausted"
)

BUILDAH_BIN="$MOCK_BUILDAH_FAIL" assert_exit_code 1 \
  "${BIN_DIR}/hwsk-manifest-create --image registry.example.com/test/proj --sha abcdef1 --attempts 2 --delay 0" \
  "hwsk-manifest-create fails after outer retry attempts are exhausted"

# ── 7. Component YAML & Zero-Inline-Python Contract Tests ────────────────────
echo "=== Running Component YAML Contract Tests ==="
python3 "${REPO_ROOT}/tests/test_helpers.py" check-yaml-contracts "${REPO_ROOT}"
assert_eq 0 $? "templates/hwsk-service.yml and .gitlab-ci.yml satisfy YAML and job contracts with zero inline Python"

# ── 8. Cleanup Policy Regex and manifest-hwsk-ci-tools Contract Tests ────────
echo "=== Running Cleanup Policy Regex and manifest-hwsk-ci-tools Tests ==="
assert_exit_code 1 "grep -q '\\\\|' '${REPO_ROOT}/README.md'" \
  "README.md contains no backslash-escaped pipe sequences"

mapfile -t README_REGEXES < <(grep -oE '\^\(latest[^"]+\)\$' "${REPO_ROOT}/README.md")
assert_exit_code 0 "[ '${#README_REGEXES[@]}' -ge 2 ]" \
  "README.md documents at least 2 name_regex_keep RE2 expressions"

KEEP_TAGS=(
  "latest"
  "v1.2.5"
  "v1.2.5-amd64"
  "v1.2.5-arm64"
  "v2026.10.01"
  "v2026.11.01-rc.5"
  "main"
  "main-amd64"
  "main-arm64"
  "release-v2026-11-01"
  "dev-2c52fa080cb299ac-amd64"
  "dev-2c52fa080cb299ac-arm64"
  "base-2c52fa080cb299ac-amd64"
  "base-2c52fa080cb299ac-arm64"
)
PRUNE_TAGS=(
  "8a0a016b"
  "8a0a016b-amd64"
  "feat-11-dast-fuzz-sast-ci-components"
  "fix-13-regex-arm64"
  "base-short-amd64"
  "dev-short-amd64"
  "latest|literal"
)

regex_idx=0
for regex in "${README_REGEXES[@]}"; do
  regex_idx=$((regex_idx + 1))
  for tag in "${KEEP_TAGS[@]}"; do
    if [[ $tag =~ $regex ]]; then
      assert_eq "match" "match" "README name_regex_keep #${regex_idx} keeps tag '${tag}'"
    else
      assert_eq "match" "no-match" "README name_regex_keep #${regex_idx} keeps tag '${tag}'"
    fi
  done
  for tag in "${PRUNE_TAGS[@]}"; do
    if [[ $tag =~ $regex ]]; then
      assert_eq "no-match" "match" "README name_regex_keep #${regex_idx} rejects tag '${tag}'"
    else
      assert_eq "no-match" "no-match" "README name_regex_keep #${regex_idx} rejects tag '${tag}'"
    fi
  done
done

MANIFEST_JOB_SCRIPT="${TMP_DIR}/manifest_hwsk_ci_tools.sh"
{
  echo "#!/usr/bin/env bash"
  echo "set -euo pipefail"
  python3 "${REPO_ROOT}/tests/test_helpers.py" dump-job-script "${REPO_ROOT}/.gitlab-ci.yml" "manifest-hwsk-ci-tools"
} >"$MANIFEST_JOB_SCRIPT"
chmod +x "$MANIFEST_JOB_SCRIPT"

MOCK_CI_BIN_DIR="${TMP_DIR}/ci_mock_bin"
mkdir -p "$MOCK_CI_BIN_DIR"
CI_MANIFEST_LOG="${TMP_DIR}/ci_manifest_buildah.log"

cat <<EOF >"${MOCK_CI_BIN_DIR}/buildah"
#!/usr/bin/env bash
echo "\$*" >> "${CI_MANIFEST_LOG}"
exit 0
EOF
chmod +x "${MOCK_CI_BIN_DIR}/buildah"

cat <<'EOF' >"${MOCK_CI_BIN_DIR}/git"
#!/usr/bin/env bash
exit "${MOCK_GIT_EXIT_CODE:-0}"
EOF
chmod +x "${MOCK_CI_BIN_DIR}/git"

# Case 8a: Protected default-branch release tag promotes :latest
rm -f "$CI_MANIFEST_LOG"
(
  cd "$REPO_ROOT"
  PATH="${MOCK_CI_BIN_DIR}:${PATH}" \
    BUILDAH_BIN="${MOCK_CI_BIN_DIR}/buildah" \
    MOCK_GIT_EXIT_CODE=0 \
    CI_REGISTRY_IMAGE="registry.example.com/group/ci-components" \
    CI_COMMIT_TAG="v2026.10.01" \
    CI_COMMIT_SHA="abcdef1234567890abcdef1234567890abcdef12" \
    CI_COMMIT_SHORT_SHA="abcdef12" \
    CI_COMMIT_REF_PROTECTED="true" \
    CI_DEFAULT_BRANCH="main" \
    "$MANIFEST_JOB_SCRIPT" >/dev/null
)
assert_exit_code 0 "grep -q 'manifest create registry.example.com/group/ci-components/hwsk-ci-tools:v2026.10.01' '${CI_MANIFEST_LOG}'" \
  "manifest-hwsk-ci-tools creates release tag manifest for v2026.10.01"
assert_exit_code 0 "grep -q 'manifest create registry.example.com/group/ci-components/hwsk-ci-tools:latest' '${CI_MANIFEST_LOG}'" \
  "manifest-hwsk-ci-tools promotes :latest for protected default-branch release tag v2026.10.01"

# Case 8b: Release-candidate (-rc.) tag skips :latest promotion
rm -f "$CI_MANIFEST_LOG"
(
  cd "$REPO_ROOT"
  PATH="${MOCK_CI_BIN_DIR}:${PATH}" \
    BUILDAH_BIN="${MOCK_CI_BIN_DIR}/buildah" \
    MOCK_GIT_EXIT_CODE=0 \
    CI_REGISTRY_IMAGE="registry.example.com/group/ci-components" \
    CI_COMMIT_TAG="v2026.11.01-rc.5" \
    CI_COMMIT_SHA="67fefcbba9b05cb7944065da1a0dcf6413831433" \
    CI_COMMIT_SHORT_SHA="67fefcbb" \
    CI_COMMIT_REF_PROTECTED="true" \
    CI_DEFAULT_BRANCH="main" \
    "$MANIFEST_JOB_SCRIPT" >/dev/null
)
assert_exit_code 0 "grep -q 'manifest create registry.example.com/group/ci-components/hwsk-ci-tools:v2026.11.01-rc.5' '${CI_MANIFEST_LOG}'" \
  "manifest-hwsk-ci-tools creates release tag manifest for v2026.11.01-rc.5"
assert_exit_code 1 "grep -q 'manifest create registry.example.com/group/ci-components/hwsk-ci-tools:latest' '${CI_MANIFEST_LOG}'" \
  "manifest-hwsk-ci-tools skips :latest promotion for release-candidate tag v2026.11.01-rc.5"

# Case 8c: Non-ancestor tag skips :latest promotion
rm -f "$CI_MANIFEST_LOG"
(
  cd "$REPO_ROOT"
  PATH="${MOCK_CI_BIN_DIR}:${PATH}" \
    BUILDAH_BIN="${MOCK_CI_BIN_DIR}/buildah" \
    MOCK_GIT_EXIT_CODE=1 \
    CI_REGISTRY_IMAGE="registry.example.com/group/ci-components" \
    CI_COMMIT_TAG="v1.2.5" \
    CI_COMMIT_SHA="8a0a016bf5473d097052310f41758b8d73481ccd" \
    CI_COMMIT_SHORT_SHA="8a0a016b" \
    CI_COMMIT_REF_PROTECTED="true" \
    CI_DEFAULT_BRANCH="main" \
    "$MANIFEST_JOB_SCRIPT" >/dev/null
)
assert_exit_code 0 "grep -q 'manifest create registry.example.com/group/ci-components/hwsk-ci-tools:v1.2.5' '${CI_MANIFEST_LOG}'" \
  "manifest-hwsk-ci-tools creates release tag manifest for non-ancestor tag v1.2.5"
assert_exit_code 1 "grep -q 'manifest create registry.example.com/group/ci-components/hwsk-ci-tools:latest' '${CI_MANIFEST_LOG}'" \
  "manifest-hwsk-ci-tools skips :latest promotion for non-ancestor tag v1.2.5"

# Case 8d: manifest-builder in templates/hwsk-service.yml requires validate-amd64 and validate-arm64
HWSK_SERVICE_BODY="${TMP_DIR}/hwsk_service_body.yml"
awk '/^---$/{in_body=1; next} in_body{print}' "${REPO_ROOT}/templates/hwsk-service.yml" >"$HWSK_SERVICE_BODY"
assert_exit_code 0 "python3 '${REPO_ROOT}/tests/test_helpers.py' check-manifest-builder-needs '${HWSK_SERVICE_BODY}'" \
  "manifest-builder requires validate-amd64 and validate-arm64 in needs"

# ── 9. hwsk-resolve-ref Unit Tests ───────────────────────────────────────────
echo "=== Running hwsk-resolve-ref Unit Tests ==="
chmod +x "${BIN_DIR}/hwsk-resolve-ref"

# Standard CI context resolution
assert_eq "release/v2026.11.01" "$(CI_COMMIT_BRANCH='release/v2026.11.01' CI_COMMIT_TAG='' "${BIN_DIR}/hwsk-resolve-ref" --dep-version v2026.11.01 --mode git)" \
  "hwsk-resolve-ref maps matching dep version to release/v* on release branch (git mode)"
assert_eq "release-v2026-11-01" "$(CI_COMMIT_BRANCH='release/v2026.11.01' CI_COMMIT_TAG='' "${BIN_DIR}/hwsk-resolve-ref" --dep-version v2026.11.01 --mode slug)" \
  "hwsk-resolve-ref maps matching dep version to release-v* on release branch (slug mode)"
assert_eq "v2026.10.02" "$(CI_COMMIT_BRANCH='release/v2026.11.01' CI_COMMIT_TAG='' "${BIN_DIR}/hwsk-resolve-ref" --dep-version v2026.10.02 --mode slug)" \
  "hwsk-resolve-ref preserves unchanged dep version on release branch"
assert_eq "release-v2026-11-01" "$(CI_COMMIT_BRANCH='' CI_MERGE_REQUEST_TARGET_BRANCH_NAME='release/v2026.11.01' CI_COMMIT_TAG='' "${BIN_DIR}/hwsk-resolve-ref" --dep-version v2026.11.01 --mode slug)" \
  "hwsk-resolve-ref maps matching dep version on MR targeting release branch"
assert_eq "release/v2026.11.01" "$(CI_COMMIT_BRANCH='' CI_COMMIT_TAG='v2026.11.01-rc.2' "${BIN_DIR}/hwsk-resolve-ref" --dep-version v2026.11.01 --mode git)" \
  "hwsk-resolve-ref maps matching dep version on RC tag"
assert_eq "v2026.11.01" "$(CI_COMMIT_BRANCH='' CI_COMMIT_TAG='v2026.11.01' "${BIN_DIR}/hwsk-resolve-ref" --dep-version v2026.11.01 --mode slug)" \
  "hwsk-resolve-ref returns canonical version on final release tag"

# Normalization parity vectors with getting-started/scripts/resolve_ref.py
for input_ver in "v2026.11.01" "release/v2026.11.01" "release-v2026-11-01" "v2026.11.01-rc.3"; do
  assert_eq "release/v2026.11.01" "$(HWSK_RELEASE_CONTEXT='v2026.11.01' "${BIN_DIR}/hwsk-resolve-ref" --dep-version "$input_ver" --mode git)" \
    "hwsk-resolve-ref normalizes '${input_ver}' to release/v2026.11.01 under matching HWSK_RELEASE_CONTEXT (git)"
  assert_eq "release-v2026-11-01" "$(HWSK_RELEASE_CONTEXT='release/v2026.11.01' "${BIN_DIR}/hwsk-resolve-ref" --dep-version "$input_ver" --mode slug)" \
    "hwsk-resolve-ref normalizes '${input_ver}' to release-v2026-11-01 under matching HWSK_RELEASE_CONTEXT (slug)"
  assert_eq "v2026.11.01" "$(HWSK_RELEASE_CONTEXT='none' "${BIN_DIR}/hwsk-resolve-ref" --dep-version "$input_ver" --mode git)" \
    "hwsk-resolve-ref normalizes '${input_ver}' to canonical v2026.11.01 when HWSK_RELEASE_CONTEXT=none"
done

# Explicit disable tokens for HWSK_RELEASE_CONTEXT
for disable_tok in "none" "NONE" "literal" "off" "0" "false"; do
  assert_eq "v2026.11.01" "$(CI_COMMIT_BRANCH='release/v2026.11.01' HWSK_RELEASE_CONTEXT="$disable_tok" "${BIN_DIR}/hwsk-resolve-ref" --dep-version v2026.11.01 --mode git)" \
    "hwsk-resolve-ref honors disable token HWSK_RELEASE_CONTEXT='${disable_tok}'"
done

# Fail-fast validation on malformed HWSK_RELEASE_CONTEXT inputs
for bad_ctx in "2026.11.01" "main" "release/main" "v2026.11.01-rc.1" "release-v2026-11-01" "V2026.11.01" "invalid"; do
  assert_exit_code 1 "HWSK_RELEASE_CONTEXT='${bad_ctx}' '${BIN_DIR}/hwsk-resolve-ref' --dep-version v2026.11.01 --mode git" \
    "hwsk-resolve-ref fails fast on invalid HWSK_RELEASE_CONTEXT='${bad_ctx}'"
done

# ── 10. .build-builder-base Two-Tier Caching & Transient Gitconfig Tests ─────
echo "=== Running .build-builder-base Caching & Gitconfig Tests ==="
BUILD_BUILDER_SCRIPT="${TMP_DIR}/build_builder_base.sh"
{
  echo "#!/usr/bin/env bash"
  echo "set -euo pipefail"
  python3 "${REPO_ROOT}/tests/test_helpers.py" dump-job-script "${REPO_ROOT}/templates/hwsk-service.yml" ".build-builder-base"
} >"$BUILD_BUILDER_SCRIPT"
chmod +x "$BUILD_BUILDER_SCRIPT"

FAKE_SVC_DIR="${TMP_DIR}/fake_svc"
mkdir -p "${FAKE_SVC_DIR}/crates/deep/sub"
git -C "$FAKE_SVC_DIR" init -q
git -C "$FAKE_SVC_DIR" config user.email "test@example.com"
git -C "$FAKE_SVC_DIR" config user.name "Test"
cat <<'EOF' >"${FAKE_SVC_DIR}/Containerfile"
ARG BUILD_IMAGE=registry.example.invalid/mock/base:1.0.0
ARG DEV_BASE_IMAGE=dev
ARG BASE_BUILDER_IMAGE=deps
FROM ${BUILD_IMAGE} AS dev
RUN echo dev
FROM ${DEV_BASE_IMAGE} AS deps
RUN echo deps
FROM ${BASE_BUILDER_IMAGE} AS builder-base
FROM builder-base AS builder
RUN echo build
EOF
printf '[toolchain]\nchannel = "1.98.1"\n' >"${FAKE_SVC_DIR}/rust-toolchain.toml"
printf '[workspace]\n' >"${FAKE_SVC_DIR}/Cargo.toml"
printf 'version = 4\n' >"${FAKE_SVC_DIR}/Cargo.lock"
printf '[package]\nname = "deep"\n' >"${FAKE_SVC_DIR}/crates/deep/sub/Cargo.toml"
git -C "$FAKE_SVC_DIR" add .
git -C "$FAKE_SVC_DIR" commit -q -m "init"

BUILDER_MOCK_BIN="${TMP_DIR}/builder_mock_bin"
mkdir -p "$BUILDER_MOCK_BIN"
BUILDER_CALL_LOG="${TMP_DIR}/builder_calls.log"
GITCONFIG_SNAPSHOT="${TMP_DIR}/gitconfig_snapshot.txt"

cat <<EOF >"${BUILDER_MOCK_BIN}/buildah"
#!/usr/bin/env bash
echo "\$*" >> "${BUILDER_CALL_LOG}"
if [[ "\$1" == "pull" ]]; then
  if [[ "\${MOCK_PULL_MODE:-hit-all}" == "miss-deps-hit-dev" && "\$2" == *":base-"* ]]; then
    exit 1
  fi
  exit 0
fi
if [[ "\$1" == "bud" && -f /tmp/hwsk-gitconfig ]]; then
  cp /tmp/hwsk-gitconfig "${GITCONFIG_SNAPSHOT}"
  stat -c '%a' /tmp/hwsk-gitconfig > "${GITCONFIG_SNAPSHOT}.mode"
fi
exit 0
EOF
chmod +x "${BUILDER_MOCK_BIN}/buildah"

cat <<'EOF' >"${BUILDER_MOCK_BIN}/hwsk-push-retry"
#!/usr/bin/env bash
exit 0
EOF
chmod +x "${BUILDER_MOCK_BIN}/hwsk-push-retry"

# Case 10a: deps cache HIT skips dev pull/build and cleans up /tmp/hwsk-gitconfig
rm -f "$BUILDER_CALL_LOG" "$GITCONFIG_SNAPSHOT" /tmp/hwsk-gitconfig
(
  cd "$FAKE_SVC_DIR"
  PATH="${BUILDER_MOCK_BIN}:${PATH}" \
    MOCK_PULL_MODE="hit-all" \
    CI_REGISTRY_IMAGE="registry.example.com/group/svc" \
    CI_COMMIT_SHORT_SHA="1234567" \
    CI_COMMIT_REF_SLUG="main" \
    CI_SERVER_FQDN="gitlab.example.com" \
    HELLO_WORLD_SK_NAMESPACE="group/hwsk" \
    OPEN_ARSENAL_NAMESPACE="group/open-arsenal" \
    CI_JOB_TOKEN="secret-job-token" \
    ARCH="amd64" \
    BUILDER_IMAGE_SHA="registry.example.com/group/svc/builder:1234567-amd64" \
    EXTRA_TAG="registry.example.com/group/svc/builder:main-amd64" \
    "$BUILD_BUILDER_SCRIPT" >/dev/null
)
assert_exit_code 1 "grep -q ':dev-' '${BUILDER_CALL_LOG}'" \
  ".build-builder-base skips dev pull/build when deps base cache hits"
assert_exit_code 0 "grep -q -- '-v /tmp/hwsk-gitconfig:/etc/gitconfig:ro' '${BUILDER_CALL_LOG}'" \
  ".build-builder-base mounts transient /tmp/hwsk-gitconfig during buildah bud"
EXPECTED_GIT_AUTH_B64=$(printf 'gitlab-ci-token:%s' 'secret-job-token' | base64 | tr -d '\n')
assert_exit_code 0 "grep -q '^\[http \"https://gitlab.example.com/\"\]$' '${GITCONFIG_SNAPSHOT}'" \
  "transient gitconfig scopes Git Smart HTTP auth to CI_SERVER_FQDN on private GitLab hosts"
assert_exit_code 0 "grep -q \"extraHeader = Authorization: Basic ${EXPECTED_GIT_AUTH_B64}\" '${GITCONFIG_SNAPSHOT}'" \
  "transient gitconfig uses HTTP Basic Auth with base64(gitlab-ci-token:CI_JOB_TOKEN)"
assert_exit_code 1 "grep -q 'JOB-TOKEN:' '${GITCONFIG_SNAPSHOT}'" \
  "transient gitconfig never writes REST-only JOB-TOKEN header"
assert_exit_code 0 "grep -qx '600' '${GITCONFIG_SNAPSHOT}.mode'" \
  "transient gitconfig is created with mode 0600"
assert_exit_code 1 "grep -q 'open-arsenal' '${GITCONFIG_SNAPSHOT}'" \
  "transient gitconfig never references OPEN_ARSENAL_NAMESPACE"
assert_exit_code 1 "[ -e /tmp/hwsk-gitconfig ]" \
  ".build-builder-base cleans up /tmp/hwsk-gitconfig after buildah bud"

# Case 10b: deps cache MISS reuses cached dev base image and scopes gitlab.com strictly to HELLO_WORLD_SK_NAMESPACE
rm -f "$BUILDER_CALL_LOG" "$GITCONFIG_SNAPSHOT" /tmp/hwsk-gitconfig
(
  cd "$FAKE_SVC_DIR"
  PATH="${BUILDER_MOCK_BIN}:${PATH}" \
    MOCK_PULL_MODE="miss-deps-hit-dev" \
    CI_REGISTRY_IMAGE="registry.example.com/group/svc" \
    CI_COMMIT_SHORT_SHA="1234567" \
    CI_COMMIT_REF_SLUG="main" \
    CI_SERVER_FQDN="gitlab.com" \
    HELLO_WORLD_SK_NAMESPACE="group/hwsk" \
    OPEN_ARSENAL_NAMESPACE="open-arsenal" \
    CI_JOB_TOKEN="secret-job-token" \
    ARCH="amd64" \
    BUILDER_IMAGE_SHA="registry.example.com/group/svc/builder:1234567-amd64" \
    EXTRA_TAG="registry.example.com/group/svc/builder:main-amd64" \
    "$BUILD_BUILDER_SCRIPT" >/dev/null
)
assert_exit_code 0 "grep -q '^\[http \"https://gitlab.com/group/hwsk/\"\]$' '${GITCONFIG_SNAPSHOT}'" \
  "transient gitconfig scopes Git Smart HTTP auth strictly to HELLO_WORLD_SK_NAMESPACE on public gitlab.com"
assert_exit_code 0 "grep -q 'pull registry.example.com/group/svc/builder:dev-' '${BUILDER_CALL_LOG}'" \
  ".build-builder-base pulls cached dev base when deps base cache misses"
assert_exit_code 0 "grep -q -- '--target deps .*--build-arg DEV_BASE_IMAGE=registry.example.com/group/svc/builder:dev-' '${BUILDER_CALL_LOG}'" \
  ".build-builder-base passes DEV_BASE_IMAGE when building deps stage"
assert_exit_code 1 "grep -q -- '--target dev' '${BUILDER_CALL_LOG}'" \
  ".build-builder-base does not rebuild dev stage on dev cache hit"

# Case 10c: uppercase/default-port gitlab.com FQDN stays strictly scoped to HELLO_WORLD_SK_NAMESPACE
rm -f "$BUILDER_CALL_LOG" "$GITCONFIG_SNAPSHOT" /tmp/hwsk-gitconfig
(
  cd "$FAKE_SVC_DIR"
  PATH="${BUILDER_MOCK_BIN}:${PATH}" \
    MOCK_PULL_MODE="hit-all" \
    CI_REGISTRY_IMAGE="registry.example.com/group/svc" \
    CI_COMMIT_SHORT_SHA="1234567" \
    CI_COMMIT_REF_SLUG="main" \
    CI_SERVER_FQDN="GITLAB.COM:443" \
    HELLO_WORLD_SK_NAMESPACE="group/hwsk" \
    OPEN_ARSENAL_NAMESPACE="open-arsenal" \
    CI_JOB_TOKEN="secret-job-token" \
    ARCH="amd64" \
    BUILDER_IMAGE_SHA="registry.example.com/group/svc/builder:1234567-amd64" \
    EXTRA_TAG="registry.example.com/group/svc/builder:main-amd64" \
    "$BUILD_BUILDER_SCRIPT" >/dev/null
)
assert_exit_code 0 "grep -q '^\[http \"https://GITLAB.COM:443/group/hwsk/\"\]$' '${GITCONFIG_SNAPSHOT}'" \
  "transient gitconfig normalizes gitlab.com case and :443 port to namespace scope"

echo "=============================================================================="
echo "Tests complete: ${PASSED} passed, ${FAILED} failed."
echo "=============================================================================="

if [[ $FAILED -ne 0 ]]; then
  exit 1
fi
exit 0
