{ perSystem, ... }:
{
  packages = [ perSystem.self.cf ];
  override = {
    cf-cli = {
      patches = [ ./cf-cli-skill.patch ];
      reason = ''
        Cloudflare's install and sign-in steps would have agents run
        `npm install --global cf` and `cf auth login`; here Nix installs
        cf and it signs in with the agenix token. The patch also gives
        agents the account's token naming convention.
      '';
    };
  };
}
