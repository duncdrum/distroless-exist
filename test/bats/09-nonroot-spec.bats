#!/usr/bin/env bats

# Expects the prebuilt image duncdrum/existdb:exist-ci-nonroot (see 07-slim-spec.bats).
# Kubernetes can only verify runAsNonRoot for a numeric user, so the image must not use a name.

IMAGE=duncdrum/existdb:exist-ci-nonroot

teardown() {
  docker rm -f nonroot-volume >/dev/null 2>&1 || true
  docker volume rm -f nonroot-data-vol >/dev/null 2>&1 || true
}

@test "nonroot image is configured with a numeric user" {
  user=$(docker inspect -f '{{.Config.User}}' "$IMAGE")
  [[ "$user" =~ ^[1-9][0-9]*(:[0-9]+)?$ ]]
}

@test "container with a fresh named volume on /exist/data becomes healthy" {
  docker run -d --name nonroot-volume -v nonroot-data-vol:/exist/data "$IMAGE"
  for i in $(seq 1 60); do
    status=$(docker inspect -f '{{.State.Health.Status}}' nonroot-volume)
    [ "$status" = "healthy" ] && break
    sleep 5
  done
  [ "$status" = "healthy" ]
}
