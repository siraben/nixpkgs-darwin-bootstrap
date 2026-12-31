# The first Nixpkgs wrapper still uses the seed Clang and LLD.
# These changes apply only to packages built with that wrapper.
{
  lib,
  intel,
  signingUtils,
}:
final: prev:
let
  opensslName = if intel then "openssl_3_6" else "openssl_3_5";

  # Use the interpreter Nixpkgs builds before it has libxcrypt.
  buildPerl = prev.perl.override {
    self = final.perl;
    enableCrypt = false;
  };

  # remove-references-to and nuke-refs normally re-sign only on Arm.
  # The Intel linker signs too. Even a same-length edit to a store
  # path changes the signed bytes.
  signEdits =
    package:
    package.override {
      replaceVarsWith =
        args:
        final.replaceVarsWith (
          lib.recursiveUpdate args {
            replacements = { inherit signingUtils; };
          }
        );
    };
in
{
  # The runtime, tools and libtextstyle ask many of the
  # same configure questions. Share answers within this build.
  gettext = prev.gettext.overrideAttrs (old: {
    configureFlags = old.configureFlags ++ [ "--config-cache" ];
  });

  # Only install the programs, headers and libraries here.
  # Python 3.14 asks for openssl_3_5 by name. Override the
  # versioned package so it shares OpenSSL with sigtool.
  ${opensslName} = prev.${opensslName}.overrideAttrs (
    old:
    {
      configureFlags = old.configureFlags ++ [ "no-docs" ];
      outputs = lib.subtractLists [ "man" "doc" ] old.outputs;
    }
    // lib.optionalAttrs intel {
      # The Arm pin already passes these settings. OpenSSL's
      # test harness ignores HARNESS_JOBS with VERBOSE=y.
      checkTarget = "test";
      checkFlags = [ "VERBOSE_FAILURE_PROGRESS=1" ];
      preCheck = old.preCheck + ''
        export HARNESS_JOBS=''${enableParallelChecking:+$NIX_BUILD_CORES}
      '';
    }
  );

  perl = buildPerl.overrideAttrs (old: {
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
  perlPackages = final.perl.pkgs;
}
// lib.optionalAttrs intel {
  removeReferencesTo = signEdits prev.removeReferencesTo;
  nukeReferences = signEdits prev.nukeReferences;

  # Assemble each startup object in one pass until we have
  # an ld64 that understands relocatable links.
  darwin = prev.darwin.overrideScope (
    _: previous: {
      Csu = previous.Csu.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./csu.patch ];
      });
    }
  );

  # GMP shares a tail between its two carry entry points.
  # Mark the second entry so Clang can resolve jrcxz locally.
  gmp = prev.gmp.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./gmp-alt-entry.patch ];
  });
}
