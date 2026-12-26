# Publishable screenshots

These rules cover images that go into a README, docs, or anywhere public.
Capture them with `agent-browser`.

- Use real data from a real run, not mock data, unless he says otherwise.
- Capture at pixel density 2: `agent-browser set viewport <w> <h> 2`.
- No scrollbars or cut-off content in the frame. Size the viewport to the
  content, scroll inner panels to the meaningful part with `agent-browser eval`,
  and hide scrollbars for the capture only
  (`* { scrollbar-width: none } ::-webkit-scrollbar { display: none }`).
- Crop to the subject; keep the app's own design.
- Compress losslessly with `oxipng`; `pngquant` leaves artifacts on
  transparent edges.
- Edit images with `nix run nixpkgs#imagemagick -- …` when Python imaging is
  not installed.
- Read every final image yourself before committing it.
