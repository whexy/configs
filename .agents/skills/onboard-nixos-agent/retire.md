# Retire a machine, or shut out a lost one

Whoever holds a lost machine holds every login on it. Work from the top: the
first four steps cut its access, and they are worth doing within the hour. A
machine you retire on purpose goes through the same list, after you have moved
its work and before you erase its disk.

The owner does the steps in a browser. Ask before each one that deletes
something.

1. **Tailnet.** Remove the machine in the Tailscale admin console. If it
   joined with an auth key that can be used again, revoke the key as well.
2. **GitHub.** All machines share one token. Create a new classic one with every
   scope and no expiry, take the machine out of the recipients (step 5), put the
   new token in `secrets/github-token.age`, and push. For a lost machine, delete
   the old token first (Settings → Developer settings → Personal access tokens);
   the others are without GitHub until they switch.
   Otherwise delete it once they have switched. A machine that also has a
   `gh auth login` keeps that one until GitHub CLI is revoked under Settings →
   Applications → Authorized OAuth Apps, which logs out every such login.
3. **Agents.** Log the machine out of the Claude and ChatGPT accounts it used,
   under each account's active sessions.
4. **T3 Code.** On each server in `mesh` (`lib/t3.nix`), revoke the sessions
   the machine holds: `t3 auth session list`, then `t3 auth session revoke`.
5. **Secrets.** Take `<name>` and `whexy@<name>` out of `secrets/secrets.nix`,
   delete their files in `secrets/keys/`, and rekey (`secrets/README.md`).
   That only stops it from reading new versions. It has already decrypted the
   old ones, so replace each value it was a recipient of. This lists them; run
   it in the commit before the removal:

   ```sh
   cd secrets && nix eval --json --file ./secrets.nix --apply \
     'files: let key = name: builtins.replaceStrings [ "\n" ] [ "" ] (builtins.readFile (./keys + "/${name}.pub")); in
      builtins.filter (f: builtins.any (k: k == key "<name>" || k == key "whexy@<name>") files.${f}.publicKeys) (builtins.attrNames files)'
   ```

6. **Tunnel.** Delete `secrets/cloudflared/t3-<name>.age` and its line in
   `secrets.nix`. The plan then wants to destroy the tunnel, which
   `prevent_destroy` refuses until you follow
   [the tunnels' README](../../../modules/home/tunnels/README.md#the-tunnels-in-cloudflare).
7. **Keys for logging in elsewhere.** If the private key of anything in
   `lib/ssh-keys.nix` was on the machine, which is so for mudd, replace it
   there and push, so that every host drops it.
8. **The repository.** Delete `hosts/<name>` and every other mention:
   `git grep -n <name>`.
9. **The disk.** For a machine you still have, erase it only after the owner
   has confirmed that nothing on it is needed. Unpushed work and
   `~/.t3/userdata` exist nowhere else.
