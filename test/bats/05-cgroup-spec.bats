#!/usr/bin/env bats

# These tests expect a running container at port 8080 with the name "exist-ci"
# These test will create a container "cgroup" running on port 8899

# create an empty named docker volume for use at startup -v autodeploy:/exist/autodeploy
# -v ./exist/autodeploy:/exist/autodeploy

@test "create cgroup container" {
  # Test the image under test (CI sets TEST_TAG); fall back to the published image locally.
  # 500m was too tight: startup thrashes and the container can die before the check.
  run docker create -it -p 8899:8080 -m 1g --cpus="1" --name cgroup --rm "${TEST_TAG:-duncdrum/existdb}"
  [ "$status" -eq 0 ]
  run docker start cgroup
  [ "$status" -eq 0 ]
}

# Tests for modifying container memory
@test "memory flag is used at startup" {
  result=$(docker ps | grep -o 'cgroup')
  [ "$result" == 'cgroup' ]
  # poll for the startup log line instead of a fixed sleep
  for _ in $(seq 1 30); do
    docker logs cgroup 2>&1 | grep -q "Approximate maximum amount of memory for JVM:" && break
    sleep 3
  done
  result=$(docker logs cgroup | grep -o -m 1 "Approximate maximum amount of memory for JVM:")
  [ "$result" == 'Approximate maximum amount of memory for JVM:' ]
}

# Tests for modifying container cpu shares
# Seems bugged, and use the value defined via daemon preferences instead
@test "cpu shares are used at startup" {
  skip
  result=$(docker logs cgroup | grep "Number of processors available to JVM:" | tail -c 4)
  [ "$status" -eq 0 ]
  # ["$result" == '1.5' ]
}

# Check for cgroup config warning 
@test "check logs for cgroup file warning" {
  result=$(docker logs cgroup | grep -ow -c 'Unable to open cgroup memory limit file' || true )
  [ "$result" -eq 0 ]
}

@test "teardown cgroup container" {
  run docker stop cgroup
  [ "$status" -eq 0 ]
  [ "$output" == "cgroup" ] 
}