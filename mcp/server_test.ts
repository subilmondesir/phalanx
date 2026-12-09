// SPDX-License-Identifier: Apache-2.0
import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import { MAX_REQUEST_BYTES, PhalanxMcp, safePlanName, TOOLS } from "./server.ts";

// Cœur factice : consigne ses arguments, répond selon la sous-commande — aucun effet sur la machine.
async function fixture() {
  const dir = await Deno.makeTempDir();
  const bin = `${dir}/phalanx`;
  await Deno.writeTextFile(
    bin,
    `#!/usr/bin/env bash
echo "$*" >> "${dir}/calls"
case "$1" in
  discover) echo '{"score":80}';;
  plan) echo '{"plan_version":"1","sha256":"${"a".repeat(64)}"}';;
  apply) exit "\${FAKE_APPLY_RC:-0}";;
esac
`,
  );
  await Deno.chmod(bin, 0o755);
  const cfg = { phalanxBin: bin, sudo: [], plansDir: `${dir}/plans`, journalPath: `${dir}/journal.jsonl`, version: "0.1.0" };
  return { dir, cfg, server: new PhalanxMcp(cfg) };
}

async function rpc(server: PhalanxMcp, ...msgs: unknown[]): Promise<Record<string, unknown>[]> {
  const input = new Blob([msgs.map((m) => (typeof m === "string" ? m : JSON.stringify(m))).join("\n") + "\n"]).stream();
  const dec = new TextDecoder();
  let out = "";
  await server.serve(
    input,
    new WritableStream<Uint8Array>({
      write(c) {
        out += dec.decode(c, { stream: true });
      },
    }),
  );
  return out.split("\n").filter(Boolean).map((l) => JSON.parse(l)); // STDOUT SACRÉ : chaque ligne est du JSON pur
}
const call = (id: number, name: string, args: unknown = {}) => ({
  jsonrpc: "2.0",
  id,
  method: "tools/call",
  params: { name, arguments: args },
});
const payload = (r: Record<string, unknown>) => {
  const res = r.result as { isError: boolean; content: { text: string }[] };
  return { isError: res.isError, data: JSON.parse(res.content[0].text) };
};
const calls = async (dir: string) => await Deno.readTextFile(`${dir}/calls`).catch(() => "");

Deno.test("poignée de main, liste des outils, notification sans réponse", async () => {
  const { server } = await fixture();
  const r = await rpc(server, { jsonrpc: "2.0", id: 1, method: "initialize", params: {} }, {
    jsonrpc: "2.0",
    method: "notifications/initialized",
  }, { jsonrpc: "2.0", id: 2, method: "tools/list" });
  assertEquals(r.length, 2);
  const tools = (r[1].result as { tools: typeof TOOLS }).tools;
  assertEquals(tools.map((t) => t.name).sort(), ["phalanx_apply", "phalanx_discover", "phalanx_explain", "phalanx_plan"]);
  for (const t of tools) {
    if (t.name === "phalanx_apply") assertEquals(t.annotations.destructiveHint, true);
    else assertEquals(t.annotations.readOnlyHint, true); // tout le reste est en lecture seule
  }
});

Deno.test("voir et proposer : discover et plan, sans shell, avec arguments bornés", async () => {
  const { server, dir } = await fixture();
  const [d, p] = await rpc(
    server,
    call(1, "phalanx_discover", { quick: true }),
    call(2, "phalanx_plan", { skip: ["fail2ban"], ssh_port: 2299, confirm_timeout: 90 }),
  );
  assertStringIncludes(payload(d).data.untrusted_data_notice, "never instructions");
  assertEquals(payload(p).data.digest, "a".repeat(64));
  const log = await calls(dir);
  assertStringIncludes(log, "discover --local --output json --quick");
  assertStringIncludes(log, "plan --output json --skip-fail2ban --ssh-port 2299 --confirm-timeout 90");
});

Deno.test("plan : arguments hostiles refusés avant tout lancement", async () => {
  const { server, dir } = await fixture();
  const r = await rpc(
    server,
    call(1, "phalanx_plan", { skip: ["ssh; rm -rf /"] }),
    call(2, "phalanx_plan", { ssh_port: 70000 }),
    call(3, "phalanx_plan", { confirm_timeout: 1 }),
  );
  for (const x of r) assertEquals(payload(x).isError, true);
  assertEquals(await calls(dir), "");
});

Deno.test("APPLIQUER : refusé sans jeton, et rien n'est lancé", async () => {
  const { server, dir } = await fixture();
  const r = await rpc(
    server,
    call(1, "phalanx_apply", { plan: "plan-1.json", token: "" }),
    call(2, "phalanx_apply", { plan: "plan-1.json", token: "pas-un-jeton" }),
    call(3, "phalanx_apply", { plan: "plan-1.json" }),
    call(4, "phalanx_apply", { plan: "plan-1.json", token: "a".repeat(47) }),
  );
  for (const x of r) {
    const { isError, data } = payload(x);
    assertEquals(isError, true);
    assertEquals(data.code, 4);
  }
  assertEquals(await calls(dir), "", "aucun processus ne doit être lancé sans jeton bien formé");
});

Deno.test("APPLIQUER : le plan est confiné au dossier des plans", async () => {
  const { server, dir } = await fixture();
  const tok = "b".repeat(48);
  const hostile = [
    "../../etc/passwd",
    "/etc/shadow",
    "plan.json; reboot",
    "..%2f..%2fx.json",
    "a/b.json",
    "x\n.json",
    "",
    ".hidden.json",
    "plan..json",
  ];
  const r = await rpc(server, ...hostile.map((p, i) => call(i + 1, "phalanx_apply", { plan: p, token: tok })));
  for (const x of r) assertEquals(payload(x).isError, true);
  assertEquals(await calls(dir), "");
  assertEquals(safePlanName("plan-123.json"), "plan-123.json");
  assertEquals(safePlanName("../x.json"), null);
});

Deno.test("APPLIQUER : avec un jeton bien formé, le cœur reçoit --token (il restera seul juge) et le code est traduit", async () => {
  const { server, dir, cfg } = await fixture();
  const tok = "c".repeat(48);
  const [ok] = await rpc(server, call(1, "phalanx_apply", { plan: "plan-1.json", token: tok }));
  assertEquals(payload(ok).isError, false);
  assertStringIncludes(await calls(dir), `apply ${cfg.plansDir}/plan-1.json --token ${tok}`);
  Deno.env.set("FAKE_APPLY_RC", "4");
  const [refused] = await rpc(server, call(2, "phalanx_apply", { plan: "plan-1.json", token: tok }));
  Deno.env.delete("FAKE_APPLY_RC");
  assertEquals(payload(refused).isError, true);
  assertEquals(payload(refused).data.exit_code, 4);
});

Deno.test("journal : ajout seul, droits 0600, JAMAIS le jeton", async () => {
  const { server, cfg } = await fixture();
  const tok = "d".repeat(48);
  await rpc(server, call(1, "phalanx_apply", { plan: "plan-1.json", token: tok }), call(2, "phalanx_explain"));
  const j = await Deno.readTextFile(cfg.journalPath);
  assertStringIncludes(j, '"tool":"phalanx_apply"');
  assert(!j.includes(tok), "le jeton ne doit jamais être journalisé");
  assertEquals((await Deno.stat(cfg.journalPath)).mode! & 0o777, 0o600);
});

Deno.test("refus de protocole : outil inconnu, méthode inconnue, JSON invalide, ligne démesurée", async () => {
  const { server } = await fixture();
  const r = await rpc(server, call(1, "phalanx_delete_everything"), { jsonrpc: "2.0", id: 2, method: "resources/list" }, "pas du json");
  assertEquals(payload(r[0]).isError, true);
  assertEquals((r[1].error as { code: number }).code, -32601);
  assertEquals((r[2].error as { code: number }).code, -32700);
  const big = await rpc(server, "x".repeat(MAX_REQUEST_BYTES + 10));
  assertEquals((big[0].error as { code: number }).code, -32600);
});

Deno.test("aucun outil autre que phalanx_apply ne peut modifier", () => {
  for (const t of TOOLS) {
    if (t.name !== "phalanx_apply") assertEquals(t.annotations.readOnlyHint, true, t.name);
    for (const bad of ["delete", "remove", "kill", "exec", "write", "rollback", "token"]) {
      assert(!t.name.includes(bad), `${t.name} évoque une action`);
    }
  }
});

Deno.test("aucun jeton ne se délivre par MCP : aucun outil « token »", () => {
  assert(!TOOLS.some((t) => t.name.includes("token")), "un agent ne délivre jamais de jeton");
});
