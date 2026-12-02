FROM public.ecr.aws/d3j8x8q7/olympus-base-rust:latest

ENV DEBIAN_FRONTEND=noninteractive
# Base has: apt sources on deb.debian.org (snapshot 20261104), nodesource repo
ARG DEBIAN_SNAPSHOT=20261123T000000Z
RUN rm -f /etc/apt/sources.list.d/debian.sources && \
    printf '%s\n' \
      "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/${DEBIAN_SNAPSHOT}/ bookworm main" \
      "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian/${DEBIAN_SNAPSHOT}/ bookworm-updates main" \
      "deb [check-valid-until=no] http://snapshot.debian.org/archive/debian-security/${DEBIAN_SNAPSHOT}/ bookworm-security main" \
      > /etc/apt/sources.list && \
    echo 'Acquire::Retries "5";' > /etc/apt/apt.conf.d/80retries && \
    apt-get update && \
    # Base has: ca-certificates, curl, git, patch, build-essential, pkg-config, libssl-dev, python3 (all at pinned versions)
    apt-get install -y --no-install-recommends \
    clang=1:14.0-55.7~deb12u1 \
    libclang-dev=1:14.0-55.7~deb12u1 \
    llvm=1:14.0-55.7~deb12u1 \
    cmake=3.25.1-1 \
    protobuf-compiler=3.21.12-3+deb12u1 \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# Base has: rustup, rustc 1.95.0 (RUSTUP_HOME=/opt/rustup, CARGO_HOME=/opt/cargo); no wasm32v1-none target, no rust-src
ARG RUST_TOOLCHAIN=1.93.0
ENV RUSTUP_TOOLCHAIN=${RUST_TOOLCHAIN}
RUN rustup toolchain install "${RUST_TOOLCHAIN}" --profile minimal \
      --component rust-src --target wasm32v1-none && \
    rustc --version && \
    cargo --version

# Base has: no uv
COPY --from=ghcr.io/astral-sh/uv:0.10.7@sha256:edd1fd89f3e5b005814cc8f777610445d7b7e3ed05361f9ddfae67bebfe8456a /uv /uvx /usr/local/bin/

# Base has: no cargo-nextest
ARG NEXTEST_VERSION=0.9.100
RUN cargo install --locked cargo-nextest --version "${NEXTEST_VERSION}" && \
    cargo nextest --version

# Base has: /usr/local/bin/python3.12 (3.12.16), no uv-managed Python 3.12.12 in /usr/local/uv-python

ENV CARGO_TERM_COLOR=never \
    RUST_BACKTRACE=1

# Base commit of the task branch (claude/vibrant-gates-sigltr). The hidden tests are added on top
# at verify time. Blob check: substrate/frame/support/src/storage/mod.rs must be f0e01da at this commit.
ARG POLKADOT_SDK_REF=3f06135e662e854fe0573ce962e4a6904c07bac1
WORKDIR /app

RUN git init && \
    git remote add origin https://github.com/paritytech/polkadot-sdk.git && \
    git fetch --depth 1 origin "${POLKADOT_SDK_REF}" && \
    git checkout FETCH_HEAD

# Base has: no fetched polkadot-sdk dependencies or precompiled test artifacts
RUN cargo fetch --locked && \
    cargo nextest run -p sc-network -p sc-network-gossip -p sc-consensus-grandpa --lib --tests --no-run && \
    chmod -R a+rwX /app /opt/cargo