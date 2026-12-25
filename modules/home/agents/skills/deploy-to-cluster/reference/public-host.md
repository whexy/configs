# Public host (only when Wenxuan asks)

All paths are in clusters-work; [cluster.md](cluster.md) says how to find it.
Its `docs/network-exposure.md` is binding: read it before publishing anything.

- **Which surfaces:** publish exactly the paths that callers off the tailnet
  use: webhooks, CLIs and agents with a token, devices, public visitors.
  Browser administration stays on the tailnet.
- **Routing:** copy `templates/cluster/gitops/apps/NAME/httproute.yaml` to
  `gitops/apps/<name>/httproute.yaml`, list only the public paths, and add it
  to the kustomization. There is no Ingress for public traffic; the API server
  rejects any Ingress class but `tailscale`.
- **Hostname:** a host resolves only once Terraform has created its CNAME and
  tunnel rule. Add it to `terraform/cloudflare/public-hostnames.json`, with
  the app that serves it, in the same commit as the HTTPRoute; `just validate`
  fails when the two differ. When the route merges, run `just cf-tf plan`,
  read all of it, then `just cf-tf apply`. `docs/cloudflare.md` has the rest,
  such as a host in a new zone.
- **NetworkPolicy:** add the public Gateway to the app's allow policy in
  `networkpolicy.yaml`; the block is in `docs/network-exposure.md`.
- **Authentication:** a public host is reachable from the whole internet.
  Either the app authenticates every public path itself, or, if Wenxuan
  chooses it, a Cloudflare Access application stands in front. An owner-login
  application blocks webhooks and machine clients. Terraform owns the
  cluster's applications: add the hostname to an application's `domains` in
  `terraform/cloudflare/access.tf`, never in the dashboard, where the next
  apply removes it and leaves the host public without its gate. Plan and
  apply as `docs/cloudflare.md` says before the HTTPRoute merges.
