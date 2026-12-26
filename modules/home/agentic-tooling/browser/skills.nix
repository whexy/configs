_: {
  local.agent-browser = {
    source = ./skills/agent-browser;
    reason = ''
      Upstream's skill claims every browser task, including the ones that
      belong to T3 Code's browser or the user's own Firefox, and installs the
      CLI from npm.
    '';
  };
}
