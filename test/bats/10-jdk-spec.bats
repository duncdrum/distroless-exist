#!/usr/bin/env bats

# Expects a running container named `exist-ci`.
# Guards against a stale base image: the running JDK must be at least the version in
# fixtures/min-jdk-version. Raise that file when a newer JDK fixes something we depend on
# (21.0.13.1: CVE-2026-114938, JIT Base64 intrinsic).

@test "base image JDK is at least the minimum in fixtures/min-jdk-version" {
  minimum=$(tr -d '[:space:]' < "${BATS_TEST_DIRNAME}/fixtures/min-jdk-version")
  version=$(docker exec exist-ci java -version 2>&1 | sed -n 's/^openjdk version "\(.*\)".*/\1/p')
  [ -n "$minimum" ] && [ -n "$version" ]
  lowest=$(printf '%s\n' "$minimum" "${version%%+*}" | sort -V | head -n1)
  [ "$lowest" = "$minimum" ]
}
