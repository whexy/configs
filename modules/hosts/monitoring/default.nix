# Monitoring group: Prometheus exporters and the Beszel agent.
{ config, lib, ... }:
{
  options.dotfiles.monitoring = {
    nodeExporter.enable = lib.mkEnableOption "the Prometheus node exporter (port 9100)";
    beszel.enable = lib.mkEnableOption "the Beszel monitoring agent (port 45876)";
  };

  config = lib.mkIf config.dotfiles.monitoring.beszel.enable {
    age.secrets.beszel-token.file = ../../../secrets/beszel-token.age;
  };
}
