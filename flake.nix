{
  description = "Blood v0.0.25 ESP32-C3/P4/S3 + FreeRTOS compiler fork and sealed std-esp store";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      packages = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          lib = pkgs.lib;
          llvmPkgs = pkgs.llvmPackages_21;

          # Hermetic host clang + lld toolchain for Blood host/WASM links.
          # Clearing outer NIX_CC_WRAPPER / NIX_BINTOOLS_WRAPPER state ensures
          # Nix's clang-wrapper always loads its own glibc/libgcc CRT paths
          # even when invoked from a GCC stdenv derivation or devShell.
          hostToolchain = pkgs.runCommand "blood-host-toolchain" { } ''
            mkdir -p "$out/bin"
            cat > "$out/bin/clang" <<'EOF'
            #!${pkgs.runtimeShell}
            for v in $(${pkgs.coreutils}/bin/env | ${pkgs.gnused}/bin/sed -n 's/^\(NIX_[^=]*\)=.*/\1/p'); do
              unset "$v"
            done
            export NIX_HARDENING_ENABLE=""
            export PATH="${llvmPkgs.bintools}/bin:${llvmPkgs.lld}/bin:${llvmPkgs.llvm}/bin:$PATH"
            exec "${llvmPkgs.clang}/bin/clang" "$@"
            EOF
            chmod +x "$out/bin/clang"
            ln -s "${llvmPkgs.bintools}/bin/ld.lld" "$out/bin/ld.lld"
            ln -s "${llvmPkgs.lld}/bin/wasm-ld" "$out/bin/wasm-ld"
            ln -s "${llvmPkgs.llvm}/bin/llvm-ar" "$out/bin/llvm-ar"
            ln -s "${llvmPkgs.llvm}/bin/llvm-ar" "$out/bin/ar"
          '';

          # Minimal compiler + std bootstrap closure matching tools/bootstrap-members.txt.
          compilerSrc = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./package.blood
              ./LICENSE
              ./THIRD-PARTY-NOTICES.md
              ./std
              ./compiler
              ./pkg/binfmt
              ./pkg/core
              ./pkg/diff
              ./pkg/verify
              ./tools/bootstrap-members.txt
              ./tools/stage-bootstrap-ws.sh
            ];
          };

          # Upstream Blood v0.0.25 release toolchain used solely to build Stage 1.
          blood-bootstrap = pkgs.stdenvNoCC.mkDerivation {
            pname = "blood-bootstrap";
            version = "0.0.25";

            src = pkgs.fetchurl {
              url = "https://github.com/anomalyco/blood/releases/download/v0.0.25/blood-0.0.25-linux-x86_64.tar.gz";
              sha256 = "0c5e90877eda2a174500dbe02f37b35b0c5e771a7e60919b3eb42cb517fd7e84";
            };

            nativeBuildInputs = [ pkgs.autoPatchelfHook ];
            sourceRoot = ".";

            installPhase = ''
              runHook preInstall
              mkdir -p "$out/libexec/blood-bootstrap"
              if [ -x "./blood" ]; then
                cp -a ./* "$out/libexec/blood-bootstrap/"
              else
                top=$(find . -mindepth 1 -maxdepth 1 -type d | head -n 1)
                cp -a "$top"/* "$out/libexec/blood-bootstrap/"
              fi
              chmod +x "$out/libexec/blood-bootstrap/blood"
              runHook postInstall
            '';
          };

          # Two-stage self-hosted release build of the ESP32-enabled Blood compiler.
          blood-esp-unwrapped = pkgs.stdenvNoCC.mkDerivation {
            pname = "blood-esp-unwrapped";
            version = "0.0.25-esp";
            src = compilerSrc;

            nativeBuildInputs = [
              hostToolchain
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.gnused
            ];

            dontConfigure = true;

            buildPhase = ''
              runHook preBuild
              export HOME="$TMPDIR/home"
              export XDG_CACHE_HOME="$TMPDIR/cache"
              export BLOOD_CPU="x86-64-v2"
              export BLOOD_CC="${hostToolchain}/bin/clang"
              mkdir -p "$HOME" "$XDG_CACHE_HOME"
              unset BLOOD_STD_STORE BLOOD_OBJ_CACHE BLOOD_PKG_CACHE

              # Stage 1: build with upstream v0.0.25 against a copy where std.os.rtos() = false.
              stage1_ws="$TMPDIR/stage1-ws"
              sh "$PWD/tools/stage-bootstrap-ws.sh" "$stage1_ws" "$PWD"
              grep -rl 'rtos()' "$stage1_ws/std" | while IFS= read -r f; do
                sed -e 's/ = @intrinsic("target_rtos");/ { false }/' \
                    -e '/fn std\.os\.rtos()/!s/std\.os\.rtos()/false/g' \
                    "$f" > "$f.new"
                mv "$f.new" "$f"
              done
              (
                cd "$stage1_ws"
                "${blood-bootstrap}/libexec/blood-bootstrap/blood" \
                  build --dev blood.drive.main -o "$TMPDIR/blood-esp-stage1"
              )

              # Stage 2: self-host the release compiler with the unpatched ESP32 std + intrinsics.
              stage2_ws="$TMPDIR/stage2-ws"
              sh "$PWD/tools/stage-bootstrap-ws.sh" "$stage2_ws" "$PWD"
              (
                cd "$stage2_ws"
                "$TMPDIR/blood-esp-stage1" \
                  build --release blood.drive.main -o "$TMPDIR/blood-esp"
              )
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              install -Dm755 "$TMPDIR/blood-esp" "$out/bin/blood-esp"
              install -Dm644 LICENSE "$out/share/licenses/blood-esp/LICENSE"
              install -Dm644 THIRD-PARTY-NOTICES.md "$out/share/licenses/blood-esp/THIRD-PARTY-NOTICES.md"
              runHook postInstall
            '';
          };

          # Sealed K2 standard-library sysroot built by blood-esp itself.
          std-esp = pkgs.stdenvNoCC.mkDerivation {
            pname = "blood-std-esp";
            version = "0.0.25-esp";
            src = compilerSrc;

            nativeBuildInputs = [
              hostToolchain
              pkgs.coreutils
            ];

            dontConfigure = true;
            dontInstall = true;

            buildPhase = ''
              runHook preBuild
              export HOME="$TMPDIR/home"
              export XDG_CACHE_HOME="$TMPDIR/cache"
              export BLOOD_CPU="x86-64-v2"
              export BLOOD_CC="${hostToolchain}/bin/clang"
              mkdir -p "$HOME" "$XDG_CACHE_HOME"
              unset BLOOD_STD_STORE BLOOD_OBJ_CACHE BLOOD_PKG_CACHE

              ws="$TMPDIR/std-ws"
              sh "$PWD/tools/stage-bootstrap-ws.sh" "$ws" "$PWD"
              (
                cd "$ws"
                "${blood-esp-unwrapped}/bin/blood-esp" build --std-store "$out"
              )
              runHook postBuild
            '';
          };

          # Wrapped blood-esp with default BLOOD_STD_STORE and hermetic host LLVM fallback.
          blood-esp = pkgs.stdenvNoCC.mkDerivation {
            pname = "blood-esp";
            version = "0.0.25-esp";
            dontUnpack = true;
            dontConfigure = true;
            dontBuild = true;

            nativeBuildInputs = [ pkgs.makeWrapper ];

            installPhase = ''
              runHook preInstall
              mkdir -p "$out/bin" "$out/share/blood"
              ln -s "${std-esp}" "$out/share/blood/std-store"
              makeWrapper "${blood-esp-unwrapped}/bin/blood-esp" "$out/bin/blood-esp" \
                --set-default BLOOD_STD_STORE "${std-esp}" \
                --set-default BLOOD_WASM_LD "${hostToolchain}/bin/wasm-ld" \
                --suffix PATH : "${hostToolchain}/bin"
              ln -s blood-esp "$out/bin/blood"
              runHook postInstall
            '';

            passthru = {
              unwrapped = blood-esp-unwrapped;
              stdStore = std-esp;
              bootstrap = blood-bootstrap;
              inherit hostToolchain;
              llvmPackages = llvmPkgs;
            };
          };
        in
        {
          inherit blood-bootstrap blood-esp-unwrapped std-esp blood-esp hostToolchain;
          default = blood-esp;
        }
      );

      checks = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          selfPkgs = self.packages.${system};
        in
        {
          smoke = pkgs.runCommand "blood-esp-smoke" { } ''
            export HOME="$TMPDIR/home"
            export XDG_CACHE_HOME="$TMPDIR/cache"
            mkdir -p "$HOME" "$XDG_CACHE_HOME" "$TMPDIR/proj"
            "${selfPkgs.blood-esp}/bin/blood-esp" --version
            printf 'Package {\n  name: "smoke"\n  entry: "smoke.main"\n}\n' > "$TMPDIR/proj/package.blood"
            printf 'namespace smoke;\npub fn main() { let x: u64 = 40u64 + 2u64; let _ = x }\n' > "$TMPDIR/proj/main.blood"
            (cd "$TMPDIR/proj" && "${selfPkgs.blood-esp}/bin/blood-esp" build --release smoke -o "$TMPDIR/smoke")
            "$TMPDIR/smoke"
            touch "$out"
          '';
        }
      );

      devShells = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          selfPkgs = self.packages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = [
              selfPkgs.blood-esp
              selfPkgs.hostToolchain
              pkgs.git
              pkgs.ripgrep
            ];
            shellHook = ''
              export BLOOD="${selfPkgs.blood-esp}/bin/blood-esp"
              export BLOOD_STD_STORE="${selfPkgs.std-esp}"
            '';
          };
        }
      );
    };
}
