# Multi-stage build for the Blood EUMETNET OPERA radar worker.
# Produces a tiny Linux x86_64 native binary (~800 KB) running on debian:trixie-slim
# with only curl + ca-certificates (<60 MiB RAM in production).
FROM debian:trixie-slim AS builder

ARG BLOOD_VERSION=0.0.25
ARG BLOOD_SHA256_X86_64=0c5e90877eda2a174500dbe02f37b35b0c5e771a7e60919b3eb42cb517fd7e84
ARG BLOOD_SHA256_ARM64=68a0dd09f4386ee8a39c4120857e015fc94afa1830ca98341bb7a0fb294b2249

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl clang lld binutils \
    && rm -rf /var/lib/apt/lists/*

# Download and verify the official Blood toolchain against pinned SHA-256 hashes.
RUN set -eu; \
    arch="$(uname -m)"; \
    case "$arch" in \
      x86_64) host="linux-x86_64"; want_sha="${BLOOD_SHA256_X86_64}" ;; \
      aarch64) host="linux-arm64"; want_sha="${BLOOD_SHA256_ARM64}" ;; \
      *) echo "Unsupported arch: $arch" >&2; exit 1 ;; \
    esac; \
    archive="blood-${BLOOD_VERSION}-${host}.tar.gz"; \
    base="https://github.com/anomalyco/blood/releases/download/v${BLOOD_VERSION}"; \
    mkdir -p /opt/blood /tmp/blood-dl; \
    curl -fsSL "${base}/${archive}" -o "/tmp/blood-dl/${archive}"; \
    printf '%s  %s\n' "${want_sha}" "/tmp/blood-dl/${archive}" | sha256sum -c -; \
    tar -xzf "/tmp/blood-dl/${archive}" -C /opt/blood; \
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

HEALTHCHECK --interval=2m --timeout=5s --start-period=30s --retries=3 \
  CMD test -f /data/frames.json && test -n "$(find /data/frames.json -mmin -25)"

ENTRYPOINT ["/usr/local/bin/radar-worker"]
CMD ["--out", "/data", "--interval", "60"]
