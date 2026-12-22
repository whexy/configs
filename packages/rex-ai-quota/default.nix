# Rex block plugin that draws the Claude and Codex quota dashboard. The Rex
# module links $out/share/rex-ai-quota beside init.lua as ai-quota and passes
# `settings` to rex.plugin.
{ pkgs, perSystem }:
let
  inherit (pkgs) lib;
  quota = perSystem.self.ai-quota-popup;
  providers = lib.filter (
    p:
    lib.elem p.name [
      "claude"
      "codex"
    ]
  ) quota.providers;
  python = pkgs.python3.withPackages (ps: [ ps.pillow ]);
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "rex-ai-quota";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./plugin
      ./gen-logos.py
      ./tests.lua
    ];
  };

  nativeBuildInputs = [ python ];
  nativeCheckInputs = [ pkgs.lua5_1 ];

  buildPhase = ''
    runHook preBuild
    python3 gen-logos.py plugin/lib/aiquota/logos.lua ${
      lib.concatMapStringsSep " " (p: lib.escapeShellArg "${p.name}=${p.logo}") providers
    }
    runHook postBuild
  '';

  # Rex runs plugins on Lua 5.1; the tests cover the model and the bar.
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    lua tests.lua ${../ai-quota-popup/fixture.json}
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share
    cp -r plugin $out/share/rex-ai-quota
    runHook postInstall
  '';

  passthru.settings = {
    api_url = quota.apiUrl;
    interval = quota.updateInterval;
    curl = lib.getExe pkgs.curl;
    providers = map (p: {
      id = p.name;
      inherit (p) title;
      accent = p.accent.hex;
    }) providers;
  };

  meta = {
    description = "Rex block showing Claude and Codex plan quotas";
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
  };
}
