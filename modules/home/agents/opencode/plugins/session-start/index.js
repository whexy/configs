// OpenCode plugin: adds what `command` prints to each session's system prompt.
//
// The context hook runs before every request, so the output is kept per
// session: a prompt that changes halfway loses the provider's cache.
import { execFile } from "node:child_process";
import { promisify } from "node:util";

const TIMEOUT_MS = 5000;

export default {
  id: "dotfiles.session-start",
  setup: async (ctx) => {
    const sessions = new Map();
    const start = async () => {
      try {
        const { stdout } = await promisify(execFile)(
          "/bin/sh",
          ["-c", `${ctx.options.command} </dev/null`],
          { timeout: TIMEOUT_MS },
        );
        return stdout.trim();
      } catch {
        return "";
      }
    };
    for (const name of ["context", "compaction"]) {
      await ctx.session.hook(name, async (event) => {
        if (!sessions.has(event.sessionID)) {
          sessions.set(event.sessionID, start());
        }
        const text = await sessions.get(event.sessionID);
        if (text) event.system.push({ type: "text", text });
      });
    }
  },
};
