args@{
  config,
  lib,
  ...
}:
let
  # Alfred reads workflows from here unless Preferences → Advanced sets a sync
  # folder; with one set, these links go unread.
  workflowsDir = "Library/Application Support/Alfred/Alfred.alfredpreferences/workflows";
in
{
  config = lib.mkIf (args.osConfig.dotfiles.launcher.alfred.enable or false) {
    # Each workflow is linked whole, so Alfred Preferences cannot edit it:
    # change it here instead.
    home.file = lib.mapAttrs' (
      name: source: lib.nameValuePair "${workflowsDir}/user.workflow.dotfiles-${name}" { inherit source; }
    ) config.dotfiles.launcher.alfred.workflows;
  };
}
