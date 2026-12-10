#
# eXist-db Open Source Native XML Database
# Copyright (C) 2001 The eXist-db Authors
#
# info@exist-db.org
# http://www.exist-db.org
#
# This library is free software; you can redistribute it and/or
# modify it under the terms of the GNU Lesser General Public
# License as published by the Free Software Foundation; either
# version 2.1 of the License, or (at your option) any later version.
#
# This library is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
# Lesser General Public License for more details.
#
# You should have received a copy of the GNU Lesser General Public
# License along with this library; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301  USA
#

ARG DISTRO_TAG=latest
ARG FLAVOR=full
# VECTOR=true builds the vector search variant (ONNX model, vector module enabled)
ARG VECTOR=false

FROM maven:3.9.16-eclipse-temurin-21 AS clone
ARG BRANCH=develop
ARG CLONE_FRESH
RUN git clone --single-branch --branch=${BRANCH} --depth=1 https://github.com/eXist-db/exist.git

FROM maven:3.9.16-eclipse-temurin-21 AS builder
ARG GITHUB_USERNAME
ARG VECTOR
COPY --from=clone /exist /exist
RUN mkdir no-auto
# Files added on top of the distribution; distroless has no shell, so assemble them here:
# an empty data folder (mount point), and the JVM argument file read by the entrypoint
RUN mkdir -p /extra/data /extra/etc && touch /extra/etc/jvm.args

WORKDIR /exist
# Copy Maven settings template
COPY settings.xml.template /tmp/settings.xml.template
# Configure Maven settings.xml with GitHub authentication
# The secret is required for accessing GitHub Maven registry dependencies
# According to https://hub.docker.com/_/maven/, settings.xml in /usr/share/maven/ref/ is automatically used
# Yay for buildkit
# Create settings.xml and run Maven in the same step to ensure settings.xml is available
# The cache mount for /root/.m2 is set up, then we create settings.xml, then run mvn
RUN --mount=type=cache,id=maven,target=/root/.m2 \
    --mount=type=secret,id=github_token \
    sh -c 'mkdir -p /root/.m2 && \
        GITHUB_TOKEN=$(cat /run/secrets/github_token) && \
        GITHUB_USERNAME="${GITHUB_USERNAME:-duncdrum}" && \
        awk -v username="$GITHUB_USERNAME" -v token="$GITHUB_TOKEN" \
            "{gsub(/\\$\\{GITHUB_USERNAME\\}/, username); gsub(/\\$\\{GITHUB_TOKEN\\}/, token); print}" \
            /tmp/settings.xml.template > /root/.m2/settings.xml && \
        test -f /root/.m2/settings.xml || (echo "ERROR: settings.xml not found!" && exit 1) && \
        PROFILES=$(if [ "$VECTOR" = "true" ]; then echo skip-build-dist-archives,onnx-model; else echo skip-build-dist-archives; fi) && \
        mvn -s /root/.m2/settings.xml -V -B --no-transfer-progress -q \
            -P"$PROFILES" \
            -DskipTests -Ddependency-check.skip=true -Ddocker=false \
            clean package && \
        rm -f /root/.m2/settings.xml && \
        echo "Cleaned up settings.xml to prevent token exposure"'

# Vector variant: overlay vector defaults onto stock conf.xml, ship the model, add the JVM options
COPY vector/conf-docker.xslt /tmp/conf-docker.xslt
RUN if [ "$VECTOR" = "true" ]; then \
        LIB=$(echo /exist/exist-distribution/target/exist-distribution*-dir/lib) && \
        CONF="$LIB/../etc/conf.xml" && \
        test -d "$LIB" && test -f "$CONF" && \
        java -cp "$LIB/*" net.sf.saxon.Transform -s:"$CONF" -xsl:/tmp/conf-docker.xslt -o:/tmp/conf.xml && \
        mv /tmp/conf.xml "$CONF" && \
        cp -r /exist/exist-distribution/target/onnx-models /extra/onnx-models && \
        printf '%s\n' '--enable-native-access=ALL-UNNAMED' '--add-modules=jdk.incubator.vector' > /extra/etc/jvm.args; \
    fi

# Logging: prefer the container config of the distribution (console only, request log opt-in via
# EXIST_REQUEST_LOG_LEVEL); older branches do not have it and keep the log4j2.xml from this repo.
RUN CONTAINER_LOG=$(echo /exist/exist-distribution/target/exist-distribution*-dir/etc/log4j2-container.xml) && \
    if [ -f "$CONTAINER_LOG" ]; then cp "$CONTAINER_LOG" /extra/etc/log4j2.xml; fi

COPY healthcheck/HealthCheck.java /tmp/healthcheck/HealthCheck.java
RUN javac -d /tmp/healthcheck /tmp/healthcheck/HealthCheck.java


FROM gcr.io/distroless/java21-debian13:${DISTRO_TAG} AS build_full
ARG USR=root
# Copy autodeploy folder from dist
ONBUILD COPY --from=builder --chown=${USR} /exist/exist-distribution/target/exist-distribution*-dir/autodeploy /exist/autodeploy


FROM gcr.io/distroless/java21-debian13:${DISTRO_TAG} AS build_slim
ARG USR=root
ONBUILD COPY --from=builder --chown=${USR} /no-auto /exist/autodeploy


FROM build_${FLAVOR}
ARG USR=root
# Copy eXist-db
COPY --from=builder --chown=${USR} /exist/exist-distribution/target/exist-distribution*-dir/LICENSE /exist/LICENSE
COPY --from=builder --chown=${USR} /exist/exist-distribution/target/exist-distribution*-dir/etc /exist/etc
COPY --from=builder --chown=${USR} /exist/exist-distribution/target/exist-distribution*-dir/lib /exist/lib
COPY --from=builder --chown=${USR} /exist/exist-distribution/target/exist-distribution*-dir/schema /exist/schema
COPY --from=builder --chown=${USR} /tmp/healthcheck/HealthCheck.class /exist/healthcheck/HealthCheck.class
COPY --chown=${USR} log4j2.xml /exist/etc
# Empty data folder (so a fresh named volume on /exist/data inherits ownership of ${USR}),
# jvm.args, and for the vector variant the ONNX models
COPY --from=builder --chown=${USR} /extra/ /exist/


EXPOSE 8080 8443

# make CACHE_MEM and MAX_BROKER available to users
ARG CACHE_MEM
ARG MAX_BROKER
ARG JVM_MAX_RAM_PERCENTAGE

ENV EXIST_HOME=/exist
ENV CLASSPATH=/exist/lib/*


ENV JAVA_TOOL_OPTIONS="\
  -Dfile.encoding=UTF8 \
  -Dsun.jnu.encoding=UTF-8 \
  -Djava.awt.headless=true \
  -Dorg.exist.db-connection.cacheSize=${CACHE_MEM:-256}M \
  -Dorg.exist.db-connection.pool.max=${MAX_BROKER:-20} \
  -Dlog4j.configurationFile=/exist/etc/log4j2.xml \
  -Dexist.home=/exist \
  -Dexist.configurationFile=/exist/etc/conf.xml \
  -Djetty.home=/exist \
  -Dexist.jetty.config=/exist/etc/jetty/standard.enabled-jetty-configs \
  -XX:+UseNUMA \
  -XX:+UseZGC \
  -XX:+UseStringDeduplication \
  -XX:+UseContainerSupport \
  -XX:MaxRAMPercentage=${JVM_MAX_RAM_PERCENTAGE:-75.0} \
  -XX:-UseBASE64Intrinsics \
  -XX:+ExitOnOutOfMemoryError"

USER ${USR}

HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 CMD [ \
    "java", "-Xms4m", "-Xmx16m", \
    "-XX:-UseZGC", "-XX:-UseG1GC", "-XX:+UseSerialGC", \
    "-XX:-UseStringDeduplication", "-XX:-UseNUMA", \
    "-XX:TieredStopAtLevel=1", "-XX:ActiveProcessorCount=1", \
    "-cp", "/exist/healthcheck", "HealthCheck" ]

# JVM options for the application only (the healthcheck JVM does not read this file),
# users can mount their own file over /exist/etc/jvm.args
ENTRYPOINT [ "java", "@/exist/etc/jvm.args", "org.exist.start.Main"]

CMD ["jetty"]
