# API and provider metadata shared by the popup and the AI-quota bar pills.
let
  # A path literal sits inside the flake source, and `toString` on it embeds
  # that whole tree's store path without depending on it, so every repo edit
  # would rebuild the bars. The logos get a store path of their own instead.
  logos = builtins.path {
    path = ./logos;
    name = "ai-quota-logos";
  };

  # Brand accents. summary.jq tags each quota window with its provider's accent
  # name.
  accents = {
    gray = "#98989d";
    blue = "#007cff";
    green = "#10a37f";
    orange = "#d97757";
    cyan = "#22b8cf";
    white = "#ffffff";
  };
  accent = name: {
    inherit name;
    hex = accents.${name};
  };
in
{
  inherit accents;

  apiUrl = "https://ai-quota.clusters.work/api/quota";
  usageUrl = "https://ai-quota.clusters.work/api/usage";
  poolsUrl = "https://ai-quota.clusters.work/api/usage/quota";
  updateInterval = 30;

  # logoScale fits each logo into SketchyBar's icon slot; tmuxColor is the
  # catppuccin palette slot tmux draws the provider's name in.
  providers = [
    {
      name = "claude";
      title = "Claude";
      logo = "${logos}/claude.png";
      logoScale = 0.026;
      accent = accent "orange";
      tmuxColor = "peach";
    }
    {
      name = "kimi";
      title = "Kimi";
      logo = "${logos}/kimi.png";
      logoScale = 0.025;
      accent = accent "blue";
      tmuxColor = "blue";
    }
    {
      name = "codex";
      title = "Codex";
      logo = "${logos}/codex.png";
      logoScale = 0.027;
      accent = accent "green";
      tmuxColor = "green";
    }
    {
      name = "antigravity";
      title = "Gemini";
      logo = "${logos}/antigravity.png";
      logoScale = 0.026;
      accent = accent "gray";
      tmuxColor = "mauve";
    }
    {
      name = "grok";
      title = "Grok";
      logo = "${logos}/grok.png";
      logoScale = 0.026;
      accent = accent "white";
      tmuxColor = "fg";
    }
    {
      name = "opencode-go";
      title = "OpenCode";
      logo = "${logos}/opencode-go.png";
      logoScale = 0.025;
      accent = accent "gray";
      tmuxColor = "fg";
    }
    {
      name = "zed";
      title = "Zed";
      logo = "${logos}/zed.png";
      logoScale = 0.024;
      accent = accent "cyan";
      tmuxColor = "sky";
    }
  ];
}
