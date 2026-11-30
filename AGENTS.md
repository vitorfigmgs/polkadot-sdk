# Repository guidance

Before editing or creating a file, read every `AGENTS.md` along its directory path, starting at the
repository root. Follow each file's instructions within its directory and descendants. More specific
instructions take precedence within their scope. Do this even when the session starts at the
repository root.

## Repository Overview

The Polkadot SDK is a monorepo containing all components needed to build on the Polkadot network. It was formed by
merging three previously separate repositories:

- **Substrate** (`substrate/`): Core blockchain framework providing consensus, networking, storage, and runtime
  execution
- **Polkadot** (`polkadot/`): Relay chain implementation including the validator node
- **Cumulus** (`cumulus/`): SDK for building parachains that connect to Polkadot
- **Bridges** (`bridges/`): Cross-chain bridge infrastructure including Snowbridge (Ethereum bridge)

## Rust Toolchain

This repository is meant to be compiled with a stable Rust toolchain. A nightly toolchain is only required
to run `cargo +nightly fmt`. It should always compile with the latest Rust version. However, the CI will
use the version referenced in `.github/env`. Using features not available in that version will not pass CI.
Additionally, newer versions will likely result in warnings when compiling the repository.

The toolchain requires the `rust-src` component to build for the PolkaVM target.
We also need the `wasm32v1-none` target to compile the WASM runtimes.

## Build Commands

```bash
# Check or clippy the entire workspace
# This skips the time-intensive building of the WASM runtimes
SKIP_WASM_BUILD=1 cargo check --workspace --all-targets --all-features
SKIP_WASM_BUILD=1 cargo clippy --workspace --all-targets --all-features

# Build specific binary
cargo build -p polkadot --release
cargo build -p polkadot-parachain-bin --release

# Build specific runtime
cargo build -p kitchensink-runtime --release --features runtime-benchmarks
```

## Testing

```bash
# Run all tests (testnet is a release profile with debugging)
cargo test --workspace --profile testnet
```

### Keeping test runs short

A cold build of this workspace takes a long time, and most slow runs come from building more, or
differently, than needed. In a sandbox, only the build profile and packages that were precompiled
are cached, so stay on the same ones.

- Test one crate at a time with `cargo nextest run -p <crate> --lib --tests`, and add a test name
  filter while iterating. Do not use `--workspace`, `--all-features`, `--release` or
  `--profile testnet` for iteration: each is a different, unshared build of the whole dependency
  tree. The `--profile testnet` command above is meant for CI and full runs.
- Add `--profile agent` (see `.config/nextest.toml`): it does not retry failures (the default
  profile re-runs a failing test 5 times) and kills tests that hang for more than 5 minutes.
- Run long commands in the background with `timeout`, send the output to a log file, and read the
  log, rather than waiting on one blocking call.
- If `SKIP_WASM_BUILD=1` is already set in the environment, leave it set: the runtime WASM is
  built in a separate release-profile build (even when the main build is `dev`), and
  `substrate-test-runtime` builds three blobs. Tests that build a test client (crates with
  `substrate-test-runtime-client` in their dev-dependencies, directly or through `sc-network-test`)
  need the real blob and panic with `Development wasm binary is not available`. For those, install
  the `wasm32v1-none` target first (`rustup target add wasm32v1-none`; without it the builder falls
  back to `wasm32-unknown-unknown` plus a `build-std` build of `core` and `alloc`, which is slower
  and needs `rust-src`). `WASM_BUILD_TYPE=debug` compiles the blob faster at the cost of a slower
  runtime. Changing `SKIP_WASM_BUILD` invalidates the cached builds of everything
  that depends on the test runtime, so use a separate `CARGO_TARGET_DIR` when switching.

## Formatting and Linting

```bash
# Format Rust code (requires nightly)
cargo +nightly fmt

# Format TOML files
taplo format --config .config/taplo.toml
```

## Architecture

### Runtime vs Node

The SDK separates **runtime** (on-chain logic, compiled to WASM) from **node** (off-chain client):
- Runtime code lives in `*/runtime/` directories and must be `no_std` compatible
- Node/client code lives in `*/client/` and `*/node/` directories

### FRAME Pallets

Pallets are modular runtime components in `substrate/frame/`. Each pallet:
- Has a `Config` trait for configuration
- May have storage items, dispatchables (extrinsics), events, and errors
- Uses macros from `frame_support` (`#[pallet::*]`)

### XCM (Cross-Consensus Messaging)

Located in `polkadot/xcm/`. XCM is the messaging format for cross-chain communication:
- `xcm/` - Core XCM types and versioning
- `xcm-builder/` - Configurable components for XCM execution
- `xcm-executor/` - XCM instruction executor
- `pallet-xcm/` - Runtime pallet for XCM

### Key Directories

- `substrate/primitives/` - Core types shared across the codebase
- `substrate/frame/support/` - FRAME macros and support code
- `polkadot/node/` - Polkadot validator node subsystems
- `cumulus/pallets/parachain-system/` - Core parachain runtime support
- `cumulus/parachains/runtimes/` - System parachain runtimes (Asset Hub, Bridge Hub, etc.)
- `substrate/client/statement-store/` - Statement store (off-chain signed-statement gossip store);

## Code Style

- **Indentation**: Tabs (not spaces)
- **Line width**: 100 characters max
- **Panickers**: Avoid `unwrap()`; if used, add proof comment ending with `; qed`
- **Unsafe code**: Requires explicit safety justification

## PR Requirements

1. All PRs need a `prdoc` file unless labeled `R0-silent`
2. Use `/cmd prdoc` in PR comments to generate prdoc (paritytech org members)
3. Use `/cmd fmt` to format code
4. Use `/cmd bench` for weight generation
5. Tag PRs with at least one `T*` label indicating the component changed

When a prdoc is required, a branch has exactly one. Every change made on the branch, including
follow-up work added later, must be folded into that branch's own `prdoc/pr_<NUMBER>.prdoc`. Never
create an additional prdoc file for follow-up work, and never touch a prdoc belonging to
another PR: those describe other people's changes.

The `R0-no-crate-publish-required` label means no crates need publishing; it does not waive the prdoc
requirement. Apply both labels when both conditions hold.

## Running Local Networks

```bash
# Using zombienet (recommended)
zombienet --provider native spawn ./zombienet/examples/small_network.toml

# Manual: Start relay chain
./target/release/polkadot --chain rococo-local --alice --tmp

# Manual: Start parachain collator
./target/release/polkadot-parachain --collator --alice --force-authoring --tmp
```

## UI Tests

UI tests verify macro output. Update them with:
```bash
./scripts/update-ui-tests.sh
# Or for a specific Rust version:
./scripts/update-ui-tests.sh 1.70
```
