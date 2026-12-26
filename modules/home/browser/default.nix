# Browser group: the user's own desktop browser, which follows the system
# browser group. The browser agents check pages in is agentic-tooling/browser.
{
  imports = [
    ./agent-access.nix
    ./firefox.nix
  ];
}
