{
  config,
  options,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.platform.wsl;
in
{
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = options ? wsl;
            message = "dotfiles.platform.wsl needs the NixOS-WSL module; set wsl = true in flake.lib.nixosHost.";
          }
        ];

        # WSL has no Wi-Fi hardware (Windows owns networking), so
        # NetworkManager/wpa_supplicant are unnecessary and wpa_supplicant
        # fails on every activation switch.
        dotfiles.network.networkmanager.enable = false;
      }

      # The option exists only where nixosHost imports NixOS-WSL.
      (lib.optionalAttrs (options ? wsl) {
        wsl = {
          enable = true;
          defaultUser = config.dotfiles.host.username;
          startMenuLaunchers = true;
          interop.register = true;
        };
      })

      # https://yomaq.github.io/posts/nvidia-on-nixos-wsl-ollama-up-24-7-on-your-gaming-pc/
      (lib.mkIf cfg.nvidia.enable {
        dotfiles.hardware.gpu.vendor = lib.mkDefault "nvidia";

        environment.sessionVariables = {
          CUDA_PATH = "${pkgs.cudatoolkit}";
          LD_LIBRARY_PATH = [
            "/usr/lib/wsl/lib"
          ];
          MESA_D3D12_DEFAULT_ADAPTER_NAME = "Nvidia";
        };

        # nixpkgs' hardware.nvidia-container-toolkit cannot find the driver on
        # WSL, where Windows mounts it in /usr/lib/wsl/lib.
        systemd.services.nvidia-cdi-generator = {
          description = "Generate nvidia cdi";
          wantedBy = [ "docker.service" ];
          before = [ "docker.service" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.nvidia-container-toolkit}/bin/nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml --nvidia-ctk-path=${pkgs.nvidia-container-toolkit}/bin/nvidia-ctk";
          };
        };

        virtualisation.docker.daemon.settings.features.cdi = true;
      })
    ]
  );
}
