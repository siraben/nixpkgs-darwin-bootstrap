# Building libxcrypt needs Perl. Autoconf and the other build scripts
# can use the same interpreter without building libxcrypt or a second
# Perl. The final Nixpkgs package set keeps its usual options.
final: prev:
let
  buildPerl = prev.perl.override {
    self = final.perl;
    enableCrypt = false;
  };
in
{
  perl = buildPerl.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./perl-configure.patch ];
    # The strip hook starts a process for every file in lib.
    preFixup = (old.preFixup or "") + ''
      stripExclude+=('*.pm' '*.pl' '*.pod' '*.h')
    '';
  });

  # help2man asks the module set for its interpreter. Keep
  # Locale::gettext on the same Perl as the other tools.
  perlPackages = final.perl.pkgs;
}
