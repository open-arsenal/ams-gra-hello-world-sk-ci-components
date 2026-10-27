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
for script in hwsk-push-retry hwsk-manifest-create hwsk-promote-images hwsk-bundle-upload; do
  assert_exit_code 0 "${BIN_DIR}/${script} --help" "${script} --help returns 0"
  assert_exit_code 0 "${BIN_DIR}/${script} -h" "${script} -h returns 0"
done

# ── 2. Argument Validation Tests ─────────────────────────────────────────────
echo "=== Running Argument Validation Tests ==="
assert_exit_code 1 "${BIN_DIR}/hwsk-push-retry" "hwsk-push-retry requires image argument"
assert_exit_code 1 "${BIN_DIR}/hwsk-manifest-create" "hwsk-manifest-create requires image and sha"
assert_exit_code 1 "${BIN_DIR}/hwsk-manifest-create --image foo" "hwsk-manifest-create requires sha"
assert_exit_code 1 "${BIN_DIR}/hwsk-promote-images" "hwsk-promote-images requires image, sha, and tag"
assert_exit_code 1 "${BIN_DIR}/hwsk-bundle-upload" "hwsk-bundle-upload requires project and tag"

# ── 3. hwsk-push-retry Mock Execution Tests ──────────────────────────────────
echo "=== Running hwsk-push-retry Mock Tests ==="
TMP_DIR=$(mktemp -d)
trap 'rm -rf "${TMP_DIR}"' EXIT

MOCK_BUILDAH_PASS="${TMP_DIR}/mock_buildah_pass.sh"
cat <<'EOF' >"$MOCK_BUILDAH_PASS"
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$MOCK_BUILDAH_PASS"

BUILDAH_BIN="$MOCK_BUILDAH_PASS" assert_exit_code 0 \
  "${BIN_DIR}/hwsk-push-retry --image test-img:v1.0.0" \
  "hwsk-push-retry succeeds on first try"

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

# Test 6d: hwsk-bundle-upload outer retry loop fails after max attempts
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

echo "=============================================================================="
echo "Tests complete: ${PASSED} passed, ${FAILED} failed."
echo "=============================================================================="

if [[ $FAILED -ne 0 ]]; then
  exit 1
fi
exit 0
