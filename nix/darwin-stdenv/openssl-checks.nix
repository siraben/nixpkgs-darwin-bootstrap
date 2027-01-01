# The Arm pin already runs OpenSSL's tests this way. Replace the
# default check flag VERBOSE=y so the Perl harness uses HARNESS_JOBS.
old: {
  checkTarget = "test";
  checkFlags = [ "VERBOSE_FAILURE_PROGRESS=1" ];
  preCheck = old.preCheck + ''
    export HARNESS_JOBS=''${enableParallelChecking:+$NIX_BUILD_CORES}
  '';
}
