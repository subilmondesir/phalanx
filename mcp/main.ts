// SPDX-License-Identifier: Apache-2.0
// Point d'entrée : `deno run --allow-run --allow-read --allow-write --allow-env mcp/main.ts`
// stdout = JSON-RPC pur ; la marque va sur stderr, et seulement si c'est un terminal.
import { PhalanxMcp } from "./server.ts";

const here = new URL(".", import.meta.url).pathname;
const stateDir = Deno.env.get("PHALANX_STATE_DIR") ??
  (Deno.uid() === 0 ? "/var/lib/phalanx" : `${Deno.env.get("XDG_STATE_HOME") ?? `${Deno.env.get("HOME")}/.local/state`}/phalanx`);
const sudo = (Deno.env.get("PHALANX_MCP_SUDO") ?? "").split(" ").filter(Boolean);
const server = new PhalanxMcp({
  phalanxBin: Deno.env.get("PHALANX_BIN") ?? `${here}../phalanx`,
  sudo,
  plansDir: `${stateDir}/plans`,
  journalPath: Deno.env.get("PHALANX_MCP_JOURNAL") ?? `${stateDir}/mcp-calls.jsonl`,
  version: "0.1.0",
});
if (Deno.stderr.isTerminal() && !Deno.env.get("NO_COLOR") && Deno.env.get("TERM") !== "dumb") {
  console.error("🛡️  PHALANX MCP · voir et proposer ; appliquer exige un jeton humain · stdout = JSON-RPC pur");
}
await server.serve(Deno.stdin.readable, Deno.stdout.writable);
