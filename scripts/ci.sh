#!/usr/bin/env bash
# Keep this project's own build, package and smoke-test commands here.
set -euo pipefail

rust() {
  rustup toolchain install # reads rust-toolchain.toml
  cargo fmt --all --check
  cargo clippy --workspace --all-targets --all-features --locked -- -D warnings
  cargo test --workspace --all-features --locked
}

swift_checks() {
  command -v swiftlint >/dev/null || brew install swiftlint
  swiftlint --strict
  swift build
  swift test
}

go_checks() {
  test -z "$(gofmt -l .)" || { echo "run gofmt" >&2; exit 1; }
  go vet ./...
  go test ./...
}

case "${1:?usage: ci.sh rust|swift|go}" in
  rust) rust ;;
  swift) swift_checks ;;
  go) go_checks ;;
  *) echo "unknown target: $1" >&2; exit 2 ;;
esac
