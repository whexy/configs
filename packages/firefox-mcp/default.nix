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
  # `wait_for` finds what is still fading in, which snapshots leave out.
  # `saveTo: true` arrives as a string and names a file. The patch also adds
  # `filter` to snapshots, and a reload to `navigate_page`, which otherwise
  # takes `list_pages` and so shows the agent the user's other tabs.
  # Sites replace what they just showed, so waits, clicks and snapshots first
  # let the page come to rest, and replies name the page when it has changed.
  # A click on an item scrolled out of its panel went to what is behind it.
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
