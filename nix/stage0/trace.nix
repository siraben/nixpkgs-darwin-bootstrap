# Observe one Intel builder at a time. Its parents keep their original
# derivations, so no measured package can inherit a tracing wrapper.
{
  seedTag ? "",
}:
let
  stages = import ./. { inherit seedTag; };
  observe =
    _: stage:
    let
      recipe = stage.drvAttrs;
      script = builtins.readFile (builtins.head recipe.args);
      traced = builtins.replaceStrings [ ":/usr/bin:/bin" ] [ ":$trace:/usr/bin:/bin" ] script;
    in
    assert recipe.builder == "/bin/sh" && builtins.length recipe.args == 1;
    assert traced != script;
    derivation (
      recipe
      // {
        name = recipe.name + "-trace";
        hostPaths = recipe.__impureHostDeps;
        args = [
          ./trace.sh
          (builtins.toFile "observed-builder.sh" traced)
        ];
      }
    );
in
builtins.mapAttrs observe (removeAttrs stages [ "raw" ])
