_: {
  dotfiles.hardware = {
    headless = true;
    keyboards = [
      # VGN V98Pro V3
      {
        vendorId = 12815;
        productId = 20565;
        isPointingDevice = true;
      }
      # VGN V98Pro V3 over Bluetooth
      {
        vendorId = 1118;
        productId = 64;
        isPointingDevice = true;
      }
    ];
  };

  # Turn off an attached display after 1 hour idle.
  power.sleep.display = 60;
}
