# Retain Nixpkgs' seven Darwin stages and their bootstrap assertions.
# Supply the tools and SDK before the first stage creates its wrappers.
{
  nixpkgs,
  seed,
  system ? "x86_64-darwin",
}:
let
  intel = system == "x86_64-darwin";
  source = seed.seed-sdk-source;
  llvmName = if system == "aarch64-darwin" then "llvmPackages_23" else "llvmPackages_21";
  opensslName = if intel then "openssl_3_6" else "openssl_3_5";
  sdk = seed.seed-apple-sdk;
  headers = seed.seed-libcxx-headers;
  libcxxVersion =
    if system == "aarch64-darwin" then "22.1.6+apple-sdk-27.0" else "21.1.6+apple-sdk-26.4";
  bootstrapFiles = {
    bootstrapTools = seed.seed-bootstrap-tools;
    unpack = seed.seed-bootstrap-unpack;
  };
  # Adapt the internal package sets. Changes to the final package set
  # arrive too late to affect the first compiler wrapper.
  stdenvStages =
    upstream:
    let
      upstreamStages = import (nixpkgs + "/pkgs/stdenv") upstream;
      adapt =
        makeStage: prev:
        let
          stage = makeStage prev;
          inherit (stage) stdenv;
          stage0 = stdenv.name == "bootstrap-stage0-stdenv-darwin";
          stage1 = stdenv.name == "bootstrap-stage1-stdenv-darwin";
          xclang = stdenv.name == "bootstrap-stage-xclang-stdenv-darwin";
          buildCompiler = xclang || stdenv.name == "bootstrap-stage3-stdenv-darwin";
          # Normalize source archives with the first native shell. Walk
          # back from this stage so a fetch cannot depend on a later one.
          fetch = import ./fetch.nix {
            stdenv = if stage0 then stdenv else (upstream.lib.last (stages prev)).stdenv;
          };
        in
        if stdenv.name == "stdenv-darwin" then
          stage
        else
          stage
          // {
            stdenv = stdenv // {
              # Perl and libxcrypt call this directly.
              fetchurlBoot = fetch stdenv.fetchurlBoot;
              overrides =
                self: super:
                let
                  original = stdenv.overrides self super;
                  # These two scripts normally request signing only on Arm.
                  # Our Intel linker signs too. Replacing a store hash with
                  # another string of the same length changes the signed bytes.
                  signEdits =
                    package:
                    package.override {
                      replaceVarsWith =
                        args:
                        self.replaceVarsWith (
                          upstream.lib.recursiveUpdate args {
                            replacements.signingUtils = prev.darwin.signingUtils;
                          }
                        );
                    };
                in
                original
                // {
                  fetchurl = fetch original.fetchurl;
                  # The first grep has no Perl regular expressions. A failed
                  # grep -P inside an if statement would skip this check.
                  replaceVarsWith =
                    args:
                    let
                      keep = upstream.lib.filterAttrs (_: v: v == null) args.replacements;
                      names = upstream.lib.escapeShellArgs (builtins.attrNames keep);
                    in
                    (super.replaceVarsWith args).overrideAttrs {
                      checkPhase = ''
                        runHook preCheck
                        LC_ALL=C awk -f ${./check-vars.awk} "$target" ${names}
                        runHook postCheck
                      '';
                    };
                  # Later SDK recipes propagate additional packages. Share
                  # just the raw source so each stage can keep its own hooks.
                  apple-sdk =
                    if stage0 then
                      sdk
                    else if original ? apple-sdk then
                      # This stage inherited the prepared recipe.
                      original.apple-sdk
                    else
                      assert super.apple-sdk.version == "14.4";
                      super.apple-sdk.overrideAttrs (old: {
                        src = source;
                        preInstall = (old.preInstall or "") + ''
                          source ${../darwin-sdk/remove-binaries.sh}
                        '';
                      });
                }
                // upstream.lib.optionalAttrs stage1 {
                  # The runtime, tools and libtextstyle ask many of the
                  # same configure questions. Share answers within this build.
                  gettext = (original.gettext or super.gettext).overrideAttrs (old: {
                    configureFlags = old.configureFlags ++ [ "--config-cache" ];
                  });

                  # Only install the programs, headers and libraries here.
                  # Python 3.14 asks for openssl_3_5 by name. Override the
                  # versioned package so it shares OpenSSL with sigtool.
                  ${opensslName} = super.${opensslName}.overrideAttrs (
                    old:
                    {
                      configureFlags = old.configureFlags ++ [ "no-docs" ];
                      outputs = upstream.lib.subtractLists [ "man" "doc" ] old.outputs;
                    }
                    // upstream.lib.optionalAttrs intel {
                      # The Arm pin already passes these settings. OpenSSL's
                      # test harness ignores HARNESS_JOBS with VERBOSE=y.
                      checkTarget = "test";
                      checkFlags = [ "VERBOSE_FAILURE_PROGRESS=1" ];
                      preCheck = old.preCheck + ''
                        export HARNESS_JOBS=''${enableParallelChecking:+$NIX_BUILD_CORES}
                      '';
                    }
                  );

                  # Stage 1 uses Perl to run build scripts. Reuse the
                  # interpreter Nixpkgs builds before it has libxcrypt.
                  perl =
                    ((original.perl or super.perl).override {
                      self = self.perl;
                      enableCrypt = false;
                    }).overrideAttrs
                      (old: {
                        # Configure creates helper scripts before parsing -Dsh.
                        postPatch = (old.postPatch or "") + ''
                          substituteInPlace Configure \
                            --replace-fail "xxx='/bin/sh'" 'xxx="$CONFIG_SHELL"' \
                            --replace-fail "xcat=/bin/cat" "xcat='$(type -P cat)'"
                        '';
                        # The strip hook starts a process for every file in lib.
                        preFixup = (old.preFixup or "") + ''
                          stripExclude+=('*.pm' '*.pl' '*.pod' '*.h')
                        '';
                      });

                  # help2man asks the module set for its interpreter. Keep
                  # Locale::gettext on the same Perl as the other tools.
                  perlPackages = self.perl.pkgs;
                }
                // upstream.lib.optionalAttrs (stage1 && intel) {
                  removeReferencesTo = signEdits (original.removeReferencesTo or super.removeReferencesTo);
                  nukeReferences = signEdits (original.nukeReferences or super.nukeReferences);

                  # Assemble each startup object in one pass until we have
                  # an ld64 that understands relocatable links.
                  darwin = original.darwin.overrideScope (
                    _: previous: {
                      Csu = previous.Csu.overrideAttrs (old: {
                        patches = (old.patches or [ ]) ++ [ ./csu.patch ];
                      });
                    }
                  );

                  # GMP shares a tail between its two carry entry points.
                  # Mark the second entry so Clang can resolve jrcxz locally.
                  gmp = (original.gmp or super.gmp).overrideAttrs (old: {
                    patches = (old.patches or [ ]) ++ [ ./gmp-alt-entry.patch ];
                  });
                }
                // upstream.lib.optionalAttrs (buildCompiler && intel) {
                  # Both rebuilds of ld64 replace a linker that signs Intel
                  # executables. Keep that default for configure probes.
                  ld64 = (original.ld64 or super.ld64).overrideAttrs (old: {
                    patches = old.patches ++ [ ./ld64-sign-intel.patch ];
                    postFixup = (old.postFixup or "") + ''
                      otool -l "$out/bin/ld" > commands
                      grep -q LC_CODE_SIGNATURE commands
                      echo 'int main(void) { return 0; }' > probe.c
                      "$CC" --ld-path="$out/bin/ld" -L"$SDKROOT/usr/lib" probe.c -o probe
                      otool -l probe > commands
                      grep -q LC_CODE_SIGNATURE commands
                    '';
                  });
                }
                // upstream.lib.optionalAttrs buildCompiler {
                  ${llvmName} = import ./llvm.nix {
                    inherit (upstream) lib;
                    llvm = original.${llvmName} or super.${llvmName};
                    arm64 = !intel;
                    firstBuild = xclang;
                  };
                }
                // upstream.lib.optionalAttrs xclang {
                  darwin = original.darwin.overrideScope (
                    _: previous: {
                      libcxx =
                        assert previous.libcxx.version == libcxxVersion;
                        previous.libcxx.overrideAttrs { src = headers; };
                    }
                  );
                };
            };
          };
    in
    [ (builtins.head upstreamStages) ] ++ map adapt (builtins.tail upstreamStages);

  packageSet =
    options:
    import nixpkgs (
      {
        inherit system;
        overlays = [ ];
        config = { };
      }
      // options
    );
  experiment = packageSet {
    inherit stdenvStages;
    config.replaceBootstrapFiles = _: bootstrapFiles;
  };

  # The last stage re-exports the previous stdenv. Walk its boot
  # packages once so a checkpoint uses the very same derivation.
  stages =
    pkgs:
    let
      env = pkgs.stdenv;
    in
    [ pkgs ]
    ++ (if env.name == "bootstrap-stage0-stdenv-darwin" then [ ] else stages env.__bootPackages);
  byName = builtins.listToAttrs (
    map (value: {
      name = value.stdenv.name;
      inherit value;
    }) (stages experiment.stdenv.__bootPackages)
  );
  first = byName.bootstrap-stage1-stdenv-darwin;
  second = byName.bootstrap-stage2-stdenv-darwin;
  describe =
    pkgs:
    let
      previous = pkgs.stdenv.__bootPackages;
      describeStage =
        p:
        let
          env = p.stdenv;
        in
        {
          inherit (env) name drvPath;
          compiler = if env.name == "bootstrap-stage0-stdenv-darwin" then null else env.cc.drvPath;
        };
    in
    assert pkgs.stdenv.drvPath == previous.stdenv.drvPath;
    map describeStage (stages previous);
in
{
  # Let callers use the same final package set that produced the plan.
  pkgs = experiment;

  plan = {
    stock = describe (packageSet { });
    experiment = describe experiment;
    selected = {
      raw = source.drvPath;
      sdk = sdk.drvPath;
      libcxx = headers.drvPath;
      response = first.stdenv.__bootPackages.expand-response-params.drvPath;
      bundle = bootstrapFiles.bootstrapTools.drvPath;
      unpack = bootstrapFiles.unpack.drvPath;
    };
  };

  packages = {
    seed-stage1-stdenv = first.stdenv;
    seed-stage1-check = import ./check.nix {
      inherit (first) stdenv;
      name = "darwin-seed-stage1-check";
      libcxx = "${seed.seed-runtimes}/lib/libc++.1.dylib";
    };
    # Hello asks for -liconv before the SDK propagates it. Use the
    # same GNU library that Nixpkgs gives gettext at this stage.
    seed-stage1-hello = first.hello.overrideAttrs (old: {
      buildInputs = old.buildInputs ++ [ first.libiconvReal ];
      # The C program needs the conversion library at run time.
      # Check the whole closure, including dependencies of libiconv.
      allowedRequisites = [
        "out"
        first.libiconvReal
      ];
    });
    seed-stage-xclang-stdenv = byName.bootstrap-stage-xclang-stdenv-darwin.stdenv;
    seed-stage2-stdenv = second.stdenv;
    seed-stage2-check = import ./check.nix {
      inherit (second) stdenv;
      inherit (second.stdenv.__bootPackages.darwin) libiconv;
      name = "darwin-seed-stage2-check";
    };
    seed-stage3-stdenv = byName.bootstrap-stage3-stdenv-darwin.stdenv;
    seed-stage4-stdenv = byName.bootstrap-stage4-stdenv-darwin.stdenv;
    seed-darwin-stdenv = experiment.stdenv;
    seed-darwin-check = import ./check.nix {
      inherit (experiment) stdenv;
      inherit (experiment.darwin) libiconv;
      name = "darwin-seed-final-check";
    };
    # At the far end of the bootstrap, use the unmodified Nixpkgs recipe.
    seed-darwin-hello = experiment.hello;
  };
}
