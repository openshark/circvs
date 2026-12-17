FROM swift:6.3-noble AS build

RUN export DEBIAN_FRONTEND=noninteractive DEBCONF_NONINTERACTIVE_SEEN=true \
    && apt-get -q update \
    && apt-get -q dist-upgrade -y \
    && apt-get install -y libjemalloc-dev

WORKDIR /build

# Only what the compiler reads, so a change to the pages, VERSION or docs skips the build step.
COPY Package.swift Package.resolved ./
COPY Sources ./Sources
COPY Tests ./Tests

# `.build` is a cache mount, so it exists only during this RUN: stage everything needed from it here.
# N.B.: The static version of jemalloc is incompatible with the static Swift runtime.
RUN --mount=type=cache,id=circvs-swift-build,target=/build/.build,sharing=locked \
    set -e; \
    swift package resolve --force-resolved-versions; \
    swift build -c release \
        --product App \
        --static-swift-stdlib \
        -Xlinker -ljemalloc; \
    bin="$(swift build -c release --show-bin-path)"; \
    mkdir /staging; \
    cp "$bin/App" /staging/; \
    find -L "$bin/" -regex '.*\.resources$' -exec cp -Ra {} /staging/ \;

WORKDIR /staging

RUN cp "/usr/libexec/swift/linux/swift-backtrace-static" ./

COPY VERSION ./
COPY Public ./Public
RUN chmod -R a-w ./Public

FROM ubuntu:noble

RUN export DEBIAN_FRONTEND=noninteractive DEBCONF_NONINTERACTIVE_SEEN=true \
    && apt-get -q update \
    && apt-get -q dist-upgrade -y \
    && apt-get -q install -y \
      libjemalloc2 \
      ca-certificates \
      tzdata \
    && rm -r /var/lib/apt/lists/*

RUN useradd --user-group --create-home --system --skel /dev/null --home-dir /app vapor

WORKDIR /app

COPY --from=build --chown=vapor:vapor /staging /app

# Late in the file: .git isn't in the build context, and a new commit mustn't rebuild the layers above.
ARG GIT_SHA=dev
ENV GIT_SHA=$GIT_SHA

ENV SWIFT_BACKTRACE=enable=yes,sanitize=yes,threads=all,images=all,interactive=no,swift-backtrace=./swift-backtrace-static

USER vapor:vapor

EXPOSE 8080

ENTRYPOINT ["./App"]
CMD ["serve", "--env", "production", "--hostname", "0.0.0.0", "--port", "8080"]
