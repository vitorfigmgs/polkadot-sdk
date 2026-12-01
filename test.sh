#!/usr/bin/env bash
#
# Usage:
#   ./test.sh --output_path <file> <base|new>
#
#   base                Run the existing sc-network / sc-network-gossip tests.
#   new (anything else) Run only the tests added by test.patch (*_ote5mc).
#
#   The JUnit report always includes stdout/stderr of passing and failing tests.

export CARGO_TERM_COLOR=never
export RUST_BACKTRACE=1
export NO_PROXY="127.0.0.1,localhost,::1"
export no_proxy="127.0.0.1,localhost,::1"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="${WORKSPACE:-/app}"

OUTPUT_PATH=""
TARGET=""

while [ $# -gt 0 ]; do
    case "$1" in
        --output_path)
            [ $# -ge 2 ] || { echo "Error: --output_path needs a value."; exit 1; }
            OUTPUT_PATH="$2"
            shift 2
            ;;
        *)
            TARGET="$1"
            shift
            ;;
    esac
done

if [ -z "$OUTPUT_PATH" ]; then
    echo "Error: Expected --output_path <file>."
    exit 1
fi

# If the harness dies before nextest writes the JUnit report, leave a parseable failing
# XML behind so the run is never silently lost.
write_failing_junit() {
    [ -n "$OUTPUT_PATH" ] || return 0
    if [ ! -s "$OUTPUT_PATH" ] || ! grep -q "<testsuite" "$OUTPUT_PATH"; then
        mkdir -p "$(dirname "$OUTPUT_PATH")"
        cat > "$OUTPUT_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<testsuites name="nextest-run" tests="1" failures="1" errors="0">
  <testsuite name="nextest-run" tests="1" failures="1" errors="0">
    <testcase name="harness-setup" time="0">
      <failure message="harness exited with code $1 before producing test results">Setup, build, or test collection failed before nextest could write any result. See the harness stderr for the underlying error.</failure>
    </testcase>
  </testsuite>
</testsuites>
EOF
    fi
}
trap 'write_failing_junit $?' EXIT

if [[ "$OUTPUT_PATH" != /* ]]; then
    OUTPUT_PATH="$SCRIPT_DIR/$OUTPUT_PATH"
fi

echo "Output Path captured: $OUTPUT_PATH"
echo "Target Captured: $TARGET"

mkdir -p "$(dirname "$OUTPUT_PATH")"

cd "$WORKSPACE" || exit 1

# nextest "ci" profile with JUnit output. Written to a dedicated config file so the
# result does not depend on what the repo's own nextest config defines.
NEXTEST_CONFIG="$(mktemp --suffix=.toml)"
cat > "$NEXTEST_CONFIG" <<EOF
[profile.ci]
fail-fast = false
retries = 0
slow-timeout = { period = "120s", terminate-after = 30 }

[profile.ci.junit]
path = "junit.xml"
store-success-output = true
store-failure-output = true
EOF

JUNIT_SRC="$WORKSPACE/target/nextest/ci/junit.xml"
rm -f "$JUNIT_SRC"

if [ "$TARGET" = "base" ]; then
    echo "Running existing sc-network / sc-network-gossip tests..."
    FILTER='not test(ote5mc)'
    # These tests bind the IPv6 loopback address (::1). Without it they fail for reasons
    # unrelated to the code, so they are left out only when ::1 is not configured.
    if ! grep -q '^00000000000000000000000000000001 ' /proc/net/if_inet6 2>/dev/null; then
        echo "IPv6 loopback (::1) is not configured: excluding tests that bind it."
        FILTER="$FILTER and not (test(conformance) | test(litep2p_discovery_works))"
    fi
else
    echo "Running new tests (bounded delivery of network events)..."
    # ONLY the tests added by test.patch:
    #   sc-network-gossip: bridge_tests_ote5mc
    #   sc-network:        protocol::notifications::service::bounded_tests_ote5mc
    #                      service::out_events::bounded_tests_ote5mc
    FILTER='test(ote5mc)'
fi

cargo nextest run \
    --config-file "$NEXTEST_CONFIG" \
    --profile ci \
    -p sc-network -p sc-network-gossip \
    --lib --tests \
    --no-fail-fast \
    -E "$FILTER"
STATUS=$?

if [ -s "$JUNIT_SRC" ]; then
    cp "$JUNIT_SRC" "$OUTPUT_PATH"
fi

rm -f "$NEXTEST_CONFIG"
exit $STATUS
