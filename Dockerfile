FROM public.ecr.aws/d3j8x8q7/olympus-base-rust:latest

ENV DEBIAN_FRONTEND=noninteractive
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
    clang=1:14.0-55.7~deb12u1 \
    libclang-dev=1:14.0-55.7~deb12u1 \
    llvm=1:14.0-55.7~deb12u1 \
    cmake=3.25.1-1 \
    protobuf-compiler=3.21.12-3+deb12u1 \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

ARG RUST_TOOLCHAIN=1.93.0
ENV RUSTUP_TOOLCHAIN=${RUST_TOOLCHAIN}
RUN rustup toolchain install "${RUST_TOOLCHAIN}" --profile minimal \
      --component rust-src --target wasm32v1-none && \
    rustc --version && \
    cargo --version

COPY --from=ghcr.io/astral-sh/uv:0.10.7@sha256:edd1fd89f3e5b005814cc8f777610445d7b7e3ed05361f9ddfae67bebfe8456a /uv /uvx /usr/local/bin/

ARG NEXTEST_VERSION=0.9.100
RUN cargo install --locked cargo-nextest --version "${NEXTEST_VERSION}" && \
    cargo nextest --version


ENV SKIP_WASM_BUILD=1 \
    CARGO_TERM_COLOR=never \
    RUST_BACKTRACE=1 \
    QUICKCHECK_TESTS=0

ARG POLKADOT_SDK_REF=3f06135e662e854fe0573ce962e4a6904c07bac1
WORKDIR /app

RUN git init && \
    git remote add origin https://github.com/paritytech/polkadot-sdk.git && \
    git fetch --depth 1 origin "${POLKADOT_SDK_REF}" && \
    git checkout FETCH_HEAD

RUN unset RUSTFLAGS CARGO_ENCODED_RUSTFLAGS && cargo fetch --locked

RUN unset RUSTFLAGS CARGO_ENCODED_RUSTFLAGS && \
    CARGO_TARGET_DIR=/app/target-base \
      cargo nextest run -p sc-network -p sc-network-gossip -p sc-consensus-grandpa --lib --tests --no-run && \
    CARGO_TARGET_DIR=/app/target-new \
      RUSTFLAGS="--cfg hidden --check-cfg=cfg(hidden)" \
      cargo nextest run -p sc-network -p sc-network-gossip --lib --tests --no-run && \
    chmod -R a+rwX /app /opt/cargo

RUN printf '\ntarget-base\ntarget-new\n' >> .gitignore