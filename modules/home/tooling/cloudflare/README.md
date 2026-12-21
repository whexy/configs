# Cloudflare CLI

The `dev` cap installs `cf`, Cloudflare's CLI
([`packages/cf`](../../../../packages/cf), also run as `cloudflare`), and gives
every agent Cloudflare's `cf-cli` skill. No host runs `cf auth login`: `cf`
signs in with one scoped API token, `secrets/cloudflare-api-token.age`
(`dotfiles.tooling.cloudflare.apiToken`). While that secret is not decrypted,
`cf` runs signed out and says so.

Inside a project that depends on `cf`, the global command hands off to the
project's npm-installed copy. On NixOS its prebuilt workerd (`cf dev`) runs
through nix-ld, which the `dev` cap enables.

## Account token names

Use `FAMILY-NN label`. Assign the next number in the family, starting at
`01`. Keep the number when rotating a key. Use the exact bucket name for
R2 and a short lowercase, hyphenated consumer name for other tokens.

| Family | Purpose         | Example                  |
| ------ | --------------- | ------------------------ |
| CI     | Deployment jobs | `CI-03 proxdesk-docs`    |
| OPS    | Shared tools    | `OPS-02 dotfiles-cli`    |
| R2     | Bucket access   | `R2-03 dotfiles-tfstate` |

## Provision the token

1. In the Cloudflare dashboard, under Manage Account → Account API Tokens,
   create `OPS-02 dotfiles-cli` for the account named in `default.nix`. Grant only
   what agents should do; reading is enough to start: Account Settings Read,
   Zone Read, DNS Read, and Workers Scripts Read, on all zones in the account.
   Editing the token's permissions later keeps its value, so the secret does
   not change.
2. On mudd or sheridan, from `secrets/`, paste the token into the editor that
   opens:

   ```sh
   agenix -e cloudflare-api-token.age -i ~/.config/age/key.txt
   ```

3. Commit the file and switch. `cf auth whoami` then reports
   `"tokenValid": true`.

To rotate, roll the token in the dashboard and repeat step 2.

## Terraform's token

clusters-work's Terraform and this repository's
[`terraform/tunnels`](../../../../terraform/tunnels) share `OPS-01 terraform`.
Its value lives in `secrets/cloudflare-terraform-token.age`, which
`dotfiles.tooling.cloudflare.terraformToken` decrypts to
`cloudflare-terraform-token` in the home's agenix directory. Only mudd's home
enables it.

The token can edit tunnels, Access, R2, DNS, certificates and API tokens;
clusters-work's `docs/cloudflare.md` lists its permissions and how to rotate
it. Cloudflare will not let a token create one that holds Account API Tokens,
so a replacement is made in the dashboard; rolling the token
(`cf accounts tokens roll`, signed in as itself) keeps its permissions.
