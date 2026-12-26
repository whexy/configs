# Agent screens group: what a private X display for each agent session needs
# from the system. The home half is modules/home/agentic-tooling/screen.
{ lib, ... }:
{
  options.dotfiles.agentScreens.enable = lib.mkEnableOption ''
    a private screen for each agent session, which agents see and use through
    tools and the user can watch over VNC on the tailnet (NixOS)'';
}
