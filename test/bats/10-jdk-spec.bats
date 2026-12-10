#!/usr/bin/env bats

# Expects a running container named `exist-ci`.
# Guards against a stale base image: CVE-2026-114938 (JIT Base64 intrinsic) is fixed in 21.0.13.1.

@test "base image JDK is at least 21.0.13.1" {
  version=$(docker exec exist-ci java -version 2>&1 | sed -n 's/^openjdk version "\(.*\)".*/\1/p')
  lowest=$(printf '%s\n' "21.0.13.1" "${version%%+*}" | sort -V | head -n1)
  [ "$lowest" = "21.0.13.1" ]
}
