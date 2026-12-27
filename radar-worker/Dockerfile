# Multi-stage build for the Blood EUMETNET OPERA radar worker.
# Produces a tiny Linux x86_64 native binary (~800 KB) running on debian:bookworm-slim
# with only curl + ca-certificates (~30 MB RAM limit in production).
FROM debian:trixie-slim AS builder

ARG BLOOD_VERSION=0.0.25

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl clang lld binutils \
    && rm -rf /var/lib/apt/lists/*

# Download and SHA-256 verify the official Blood Linux x86_64 toolchain.
RUN set -eu; \
    arch="$(uname -m)"; \
    case "$arch" in \
      x86_64) host="linux-x86_64" ;; \
      aarch64) host="linux-arm64" ;; \
      *) echo "Unsupported arch: $arch" >&2; exit 1 ;; \
    esac; \
    archive="blood-${BLOOD_VERSION}-${host}.tar.gz"; \
    base="https://github.com/anomalyco/blood/releases/download/v${BLOOD_VERSION}"; \
    mkdir -p /opt/blood /tmp/blood-dl; \
    curl -fsSL "${base}/${archive}" -o "/tmp/blood-dl/${archive}"; \
    curl -fsSL "${base}/SHA256SUMS.txt" -o "/tmp/blood-dl/SHA256SUMS.txt"; \
    cd /tmp/blood-dl; \
    grep "  ${archive}\$" SHA256SUMS.txt > archive.sha256; \
    sha256sum -c archive.sha256; \
    tar -xzf "${archive}" -C /opt/blood; \
    rm -rf /tmp/blood-dl

ENV PATH="/opt/blood:${PATH}"
ENV BLOOD_CPU=generic

WORKDIR /src
COPY package.blood *.blood ./

RUN blood check && blood test && blood lint && blood build -o /out/radar-worker && strip /out/radar-worker

FROM debian:trixie-slim AS runtime

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -r -u 10001 -s /usr/sbin/nologin radar

COPY --from=builder /out/radar-worker /usr/local/bin/radar-worker

USER radar
VOLUME ["/data"]

ENTRYPOINT ["/usr/local/bin/radar-worker"]
CMD ["--out", "/data", "--interval", "60"]
