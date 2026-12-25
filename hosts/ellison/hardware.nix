{
  config,
  lib,
  modulesPath,
  ...
}:

{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  dotfiles.hardware.gpu.vendor = "amd";

  dotfiles.hardware.monitors = [
    {
      connector = "DP-3";
      resolution = {
        width = 3840;
        height = 2160;
      };
      refreshRate = 165.000;
      scale = 1.5;
    }
  ];

  hardware = {
    graphics = {
      enable = true;
      enable32Bit = true;
    };

    cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

    logitech.wireless.enable = true;

    bluetooth = {
      enable = true;
      settings.General = {
        Experimental = true;
        FastConnectable = true;
      };
    };
  };

  networking.interfaces.enp5s0.wakeOnLan.enable = true;

  powerManagement.cpuFreqGovernor = "powersave";

  boot = {
    # With the amd-pstate-epp driver, the governor only selects the mechanism;
    # actual performance scaling is controlled by the EPP hint.
    kernel.sysfs.devices.system.cpu."cpu[0-9]*".cpufreq.energy_performance_preference = "balance_power";

    initrd.availableKernelModules = [
      "nvme"
      "xhci_pci"
      "ahci"
      "usbhid"
      "usb_storage"
      "sd_mod"
    ];
    initrd.kernelModules = [ "dm-snapshot" ];
    kernelModules = [ "kvm-amd" ];
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
  };

  services = {
    # Suspend the system after 20 minutes of logind-detected idleness.
    logind.settings.Login = {
      IdleAction = "suspend";
      IdleActionSec = "20min";
    };
  };
}
