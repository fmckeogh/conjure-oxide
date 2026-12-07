{
  description = "A Nix Flake for Conjure Oxide development";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    utils.url = "github:numtide/flake-utils";
    rust-overlay.url = "github:oxalica/rust-overlay";
    # Conjure built from source, with Savile Row, Minion and Chuffed on its PATH.
    # It keeps its own nixpkgs, so it is built against the one it is tested with.
    conjure.url = "github:conjure-cp/conjure";
  };

  outputs = { self, nixpkgs, utils, rust-overlay, ... }@inputs:
    utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; overlays = [ rust-overlay.overlays.default ]; };
        # The Rust toolchain rust-toolchain.toml pins, for both the package and the dev shell.
        rustToolchain = pkgs.rust-bin.fromRustupToolchainFile ./rust-toolchain.toml;
        conjure = inputs.conjure.packages.${system}.conjure;
        conjure-oxide = pkgs.callPackage ./package.nix {
          inherit conjure rustToolchain;
          # What `git describe` would report, for the `git_version!()` macros.
          gitVersion = self.shortRev or self.dirtyShortRev or "unknown";
        };

        # What `nix run .#test` runs, on the working tree: the unit tests, then the integration
        # suite. The suite runs `conjure-oxide` and `conjure-oxide-debug`, the names `make install`
        # gives the release and dev builds. Here the release build is the Nix package and the dev
        # build is Cargo's, and both are put on PATH under those names.
        runTests = pkgs.writeShellScript "conjure-oxide-run-tests" ''
          set -euo pipefail
          cd "$(git rev-parse --show-toplevel)"

          cargo build --bin conjure-oxide
          target_dir="$(cd "''${CARGO_TARGET_DIR:-target}" && pwd)"
          bin_dir="$target_dir/test-bin"
          mkdir -p "$bin_dir"
          ln -sf ${conjure-oxide}/bin/conjure-oxide "$bin_dir/conjure-oxide"
          ln -sf ../debug/conjure-oxide "$bin_dir/conjure-oxide-debug"
          export PATH="$bin_dir:$PATH"

          cargo test
          cargo nextest run -p test-suite
        '';
      in
      {
        packages = {
          inherit conjure-oxide;
          default = conjure-oxide;
        };

        apps.test = {
          type = "app";
          # Cargo needs the dev shell's toolchain, libraries and solvers, so run in there.
          # `path:` makes nix read the store path as a flake, not as a store path to build.
          program = "${pkgs.writeShellScript "conjure-oxide-test" ''
            exec nix --extra-experimental-features 'nix-command flakes' \
              develop path:${self} --command ${runTests}
          ''}";
          meta.description = "Run the unit tests and the integration test suite";
        };

        devShells.default = import ./shell.nix { inherit pkgs conjure rustToolchain; };
      });
}
