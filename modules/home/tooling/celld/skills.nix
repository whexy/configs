_: {
  override = {
    celld = {
      patches = [ ./celld-skill.patch ];
      reason = ''
        The skill asks the user for a bucket and credentials and has agents
        download the CLI; here Nix installs celld, and clusters-work's
        recipes reach the user's fleets with keys from the cluster.
      '';
    };
  };
}
