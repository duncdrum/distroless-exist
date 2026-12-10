#!/usr/bin/env bats

# These tests expect a running container at port 8080 with the name "exist-ci"

@test "logs show use of incubator module" {
  result=$(docker logs exist-ci 2>&1 | grep -o 'Using incubator modules: jdk.incubator.vector')
  [ "$result" == 'Using incubator modules: jdk.incubator.vector' ]
}

@test "default model is present" {
  # distroless has no ls: list the folder through docker cp
  run bash -c "docker cp exist-ci:/exist/onnx-models - | tar -t | grep -q 'onnx-models/all-MiniLM-L6-v2/'"
  [ "$status" -eq 0 ]
}

@test "conf.xml enables the vector module" {
  result=$(docker cp exist-ci:/exist/etc/conf.xml - | tar -xO | grep -A2 'uri="http://exist-db.org/xquery/vector"')
  [[ "$result" == *'enabled="yes"'* ]]
}

@test "conf.xml keeps upstream enabled attributes" {
  result=$(docker cp exist-ci:/exist/etc/conf.xml - | tar -xO | grep -B1 'BouncyCastleJceProviderStartupTrigger')
  [[ "$result" == *'enabled="yes"'* ]]
}

@test "xquery vector module responds" {
  run docker exec exist-ci java org.exist.start.Main client -q -u admin -P '' -x 'vector:diagnostics()'
  [ "$status" -eq 0 ]
  [[ "$output" == *'id="all-MiniLM-L6-v2" source="registry+builtin"'* ]]
  [[ "$output" == *'status="available"'* ]]
}
