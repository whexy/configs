{ pkgs, flake, ... }:

# Mozilla's Firefox MCP server. nixpkgs has it as `firefox-devtools-mcp`, its
# name before 0.11, from before `wait_for` and shadow roots.
let
  inherit (pkgs) lib;
in
pkgs.buildNpmPackage (finalAttrs: {
  pname = "firefox-mcp";
  version = "0.11.2";

  src = pkgs.fetchFromGitHub {
    owner = "mozilla";
    repo = "firefox-mcp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-47ZWiY9mB+KhP2gpR94yHrey/zm0boXwbN+wuxHtdds=";
  };

  npmDepsHash = "sha256-eEsatjsovS77l00qdDsW/SmL0+MDEBE5dA0PoqsHTvE=";

  # Snapshots end 10 elements deep, where sites such as Google Flights have
  # only wrappers, and those crowd out the content. Two snapshots at once give
  # the same uid to different elements. `includeAll` fails on a list item.
  patches = [ ./snapshot.patch ];

  nativeBuildInputs = [ pkgs.makeWrapper ];

  # geckodriver's install script downloads a binary; the server takes the one
  # on PATH first.
  npmFlags = [ "--ignore-scripts" ];

  postInstall = ''
    wrapProgram $out/bin/firefox-mcp \
      --prefix PATH : ${lib.makeBinPath [ pkgs.geckodriver ]}
  '';

  passthru.updater = flake.lib.updater { kind = "nix-update"; };

  meta = {
    description = "Mozilla's MCP server for Firefox";
    homepage = "https://github.com/mozilla/firefox-mcp";
    changelog = "https://github.com/mozilla/firefox-mcp/blob/v${finalAttrs.version}/CHANGELOG.md";
    license = with lib.licenses; [
      mit
      asl20
    ];
    mainProgram = "firefox-mcp";
    platforms = lib.platforms.unix;
  };
})
