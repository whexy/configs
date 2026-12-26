# Agentic tooling: programs that coding agents drive, each with the skills
# and MCP servers it adds to every agent. Agents themselves are configured in
# the `agents` group, which never names these tools.
args@{
  config,
  lib,
  ...
}:
{
  imports = [
    ./rea/default.nix
    ./video/editing/default.nix
    ./video/making/default.nix
    ./formal-verification/default.nix
    ./iphone/default.nix
    ./spark/default.nix
    ./transcribe/default.nix
    ./wechat/default.nix
    ./web-guidance/default.nix
    ./tldraw/default.nix
    ./screen/default.nix
  ];

  options.dotfiles.agenticTooling = {
    rea.enable = lib.mkEnableOption ''
      the REA reverse-engineering MCP server and CLI, with Ghidra and engines
      for ELF, Android, .NET, firmware, JavaScript, network captures and
      websites. Several engines run only on Linux x64
    '';

    video = {
      editing.enable = lib.mkEnableOption "video editing: cutting a DaVinci Resolve Studio timeline, on macOS or from WSL";
      making.enable = lib.mkEnableOption "video making: rendering B-roll with HyperFrames and ManimGX on this machine's GPU";
      studio.enable = lib.mkEnableOption ''
        SimpleStudio's MCP server, which generates video on the studio's GPU
        Workers for B-roll slots. Each agent signs in to it once per machine,
        through Cloudflare Access
      '';
    };

    iphoneUse.enable = lib.mkEnableOption ''
      iPhone Use for every agent: its tools drive one of the phones in
      iphone/phones.nix, chosen by the user per session, through the
      WebDriverAgent each phone runs on its Tailscale address
    '';

    spark.enable = lib.mkEnableOption "the Spark skill, which searches and reads mail through the `spark` CLI that Spark Desktop installs";

    formalVerification.enable = lib.mkEnableOption "formal verification with TLA+, and the skills that choose a verifier and keep its checks in step with the code";
    transcribe.enable = lib.mkEnableOption "transcribe, which turns recordings into WeType or word-timed whisper-1 transcripts, with its skill";
    wechat.enable = lib.mkEnableOption "wechat, which messages the user on WeChat, with its skill";
    webGuidance.enable = lib.mkEnableOption "Modern Web Guidance, Chrome's web platform best practices that agents search offline, with its skill";

    screen.enable = lib.mkOption {
      type = lib.types.bool;
      default = args.osConfig.dotfiles.agentScreens.enable or false;
      defaultText = lib.literalExpression "osConfig.dotfiles.agentScreens.enable or false";
      description = "Whether each agent session gets a private screen, with tools to see and use it.";
    };

    tldraw.enable = lib.mkOption {
      type = lib.types.bool;
      # The server only resolves on the tailnet, so registering it elsewhere
      # leaves every agent with a permanently failing MCP server. Standalone
      # homes have no osConfig to say whether this machine is on the tailnet,
      # but a home with a tailnet relay reaches it through that.
      default = args.osConfig.dotfiles.network.tailscale.enable or config.dotfiles.tailnetRelay.enable;
      defaultText = lib.literalExpression "osConfig.dotfiles.network.tailscale.enable or config.dotfiles.tailnetRelay.enable";
      description = "Whether to give agents the tailnet tldraw whiteboard's MCP server and the draw skill.";
    };
  };
}
