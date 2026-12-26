# Shared client settings; daemon trust determines whether cache overrides apply.
{
  inherit ((import ../flake.nix).nixConfig) extra-substituters extra-trusted-public-keys;
  experimental-features = [
    "nix-command"
    "flakes"
  ];
  accept-flake-config = true;
  warn-dirty = false;

  # Never serve an unlocked ref like `github:whexy/x` from the fetcher
  # cache: anything worth fetching unlocked is worth fetching fresh.
  # Locked flake inputs are content-addressed and unaffected.
  tarball-ttl = 0;

  # Nix waits 300 s by default before it retries a download that has stopped
  # moving, and a switch waits with it.
  stalled-download-timeout = 30;

  # Nix loads the global registry for every indirect reference, even one the
  # user or system registry resolves, so under tarball-ttl = 0 a URL here
  # costs a download per call and a multi-second stall offline. A store copy
  # is never fetched; refresh it from
  # https://channels.nixos.org/flake-registry.json.
  flake-registry = "${./flake-registry.json}";
}
