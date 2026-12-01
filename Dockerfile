# syntax=docker/dockerfile:1
# Debian 12.15 (bookworm), image built 2026-11-23. Pinned by digest.
FROM debian:bookworm@sha256:1d04200c2ece1d4d75a2a6f8e11ebce7d86a2ae28b34bb2c9cbb3ee9f4953e75

ENV DEBIAN_FRONTEND=noninteractive
# apt is pinned to the snapshot.debian.org archive matching the base image date, so the exact
# package versions below (and all their dependencies) stay installable and reproducible.
ARG DEBIAN_SNAPSHOT=20261123T000000Z
RUN rm -f /etc/apt/sources.list.d/debian.sources && \
    printf '%s\n' \
      "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/${DEBIAN_SNAPSHOT}/ bookworm main" \
      "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/${DEBIAN_SNAPSHOT}/ bookworm-updates main" \
      "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/${DEBIAN_SNAPSHOT}/ bookworm-security main" \
      > /etc/apt/sources.list && \
    echo 'Acquire::Retries "5";' > /etc/apt/apt.conf.d/80retries && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
    ca-certificates=20250419~deb12u2 \
    curl=7.88.1-10+deb12u15 \
    git=1:2.39.5-0+deb12u3 \
    patch=2.7.6-7 \
    build-essential=12.9 \
    clang=1:14.0-55.7~deb12u1 \
    libclang-dev=1:14.0-55.7~deb12u1 \
    llvm=1:14.0-55.7~deb12u1 \
    cmake=3.25.1-1 \
    pkg-config=1.8.1-1 \
    libssl-dev=3.0.22-1~deb12u2 \
    protobuf-compiler=3.21.12-3+deb12u1 \
    python3=3.11.2-1+b1 \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

ENV RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:${PATH}
# SKIP_WASM_BUILD is intentionally not set here. Crates that depend on substrate-test-runtime-client
# (for example sc-consensus-grandpa and sc-network-test users) panic at runtime without the real
# WASM blob, so the blob is built once and cached with the rest of the dependency tree.

# rustup-init 1.29.3, verified by sha256; toolchain pinned to an exact release.
# 1.93.0 is the toolchain of the CI image in .github/env (bookworm-1.93.0).
ARG RUSTUP_VERSION=1.29.3
ARG RUST_TOOLCHAIN=1.93.0
RUN case "$(uname -m)" in \
      x86_64)  triple=x86_64-unknown-linux-gnu;  sha=b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55 ;; \
      aarch64) triple=aarch64-unknown-linux-gnu; sha=9f608c142e0e38a78957d0661ba1dfaf0b6fb37184cfaa4b9a0aa57af6184282 ;; \
      *) echo "unsupported arch" >&2; exit 1 ;; \
    esac && \
    curl -sSfo /tmp/rustup-init "https://static.rust-lang.org/rustup/archive/${RUSTUP_VERSION}/${triple}/rustup-init" && \
    echo "${sha}  /tmp/rustup-init" | sha256sum -c - && \
    chmod +x /tmp/rustup-init && \
    /tmp/rustup-init -y --profile minimal --default-toolchain "${RUST_TOOLCHAIN}" && \
    rm /tmp/rustup-init && \
    # wasm32v1-none builds the test-runtime blob directly, so no build-std (and no rust-src) fallback.
    rustup target add wasm32v1-none && \
    rustup component add rust-src

# cargo-nextest runs the hidden tests and writes the junit report. Built from crates.io at the
# pinned version rather than downloaded from get.nexte.st, which is not reachable from every
# build network. Takes a few minutes; the result is cached in the image layer.
ARG NEXTEST_VERSION=0.9.100
RUN cargo install --locked cargo-nextest --version "${NEXTEST_VERSION}" && \
    cargo nextest --version

# uv runs test.sh (`uvx --python '>=3.12,<3.14' ...`). Debian bookworm ships Python 3.11,
# so pre-install a 3.12 interpreter into a world-readable dir to avoid a download at verify time.
COPY --from=ghcr.io/astral-sh/uv:0.10.7@sha256:edd1fd89f3e5b005814cc8f777610445d7b7e3ed05361f9ddfae67bebfe8456a /uv /uvx /usr/local/bin/
ENV UV_PYTHON_INSTALL_DIR=/usr/local/uv-python
RUN uv python install 3.12.12 && chmod -R a+rX /usr/local/uv-python

# Base commit of the task branch (claude/vibrant-gates-sigltr). The hidden tests are added on top
# at verify time. Blob check: substrate/frame/support/src/storage/mod.rs must be f0e01da at this commit.
ARG POLKADOT_SDK_REF=3f06135e662e854fe0573ce962e4a6904c07bac1
WORKDIR /app

RUN git init && \
    git remote add origin https://github.com/paritytech/polkadot-sdk.git && \
    git fetch --depth 1 origin "${POLKADOT_SDK_REF}" && \
    git checkout FETCH_HEAD

ENV CARGO_TERM_COLOR=never \
    RUST_BACKTRACE=1

# Fetch all dependencies so verify time needs no network, then precompile exactly what test.sh
# builds, with the same flags and without SKIP_WASM_BUILD, so the cached fingerprints match.
# The WASM blobs for substrate-test-runtime are built here too.
RUN cargo fetch --locked && \
    cargo nextest run -p sc-network -p sc-network-gossip -p sc-consensus-grandpa --lib --tests --no-run && \
    chmod -R a+rwX /app /usr/local/cargo