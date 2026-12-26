// A stand-in for GitHub: queues jobs on request, hands them to registered runners and finishes them.
import { networkInterfaces } from "node:os";
type Job = { id: number; run: number; name: string; status: string; conclusion: string | null; runner: string | null; event: string; branch: string; created: number; started: number; ended: number };
const jobs: Job[] = [];
const runners = new Map<number, { name: string; at: number; done: boolean }>();
const seen: Record<string, number> = {};
let next = 100;
const JOB_SECONDS = Number(process.env.JOB_SECONDS ?? 12);
// The seconds a runner stays, then places that no job may reach: this Mac's addresses, and the router.
const router = (await Bun.$`route -n get default`.nothrow().text()).match(/gateway: (.+)/)?.[1];
const near = Object.values(networkInterfaces()).flatMap((all) => all!.filter((a) => a.family === "IPv4").map((a) => `${a.address}:${process.env.PORT ?? 4777}`));
const ticket = btoa([process.env.RUNNER_SECONDS ?? "20", ...near, ...(router ? [`${router}:53`, `${router}:80`] : [])].join(" "));
const iso = (t: number) => (t ? new Date(t).toISOString().replace(/\.\d+/, "") : null);
const step = (name: string, j: Job, from: number, to: number) => {
  const at = j.started + from * 1000, end = j.ended || j.started + to * 1000, now = Date.now();
  const status = !j.started || now < at ? "queued" : j.status === "completed" || now >= end ? "completed" : "in_progress";
  return { name, status, conclusion: status === "completed" ? (to > 5 ? j.conclusion ?? "success" : "success") : null, started_at: iso(status === "queued" ? 0 : at), completed_at: iso(status === "completed" ? end : 0) };
};
const steps = (j: Job) => [step("Set up job", j, 0, 2), step("Check out the code", j, 2, 5), step("Run the checks", j, 5, JOB_SECONDS)];
const wire = (j: Job) => ({ steps: steps(j), id: j.id, run_id: j.run, name: j.name, status: j.status, conclusion: j.conclusion, runner_name: j.runner, workflow_name: "CI", head_branch: j.branch, labels: ["stoker"], created_at: iso(j.created), started_at: iso(j.started), completed_at: iso(j.ended), html_url: `https://github.com/test/demo/actions/runs/${j.run}`, later: { nested: [1] } });
function turn() {
  const now = Date.now();
  for (const j of jobs) if (j.status === "in_progress" && now - j.started > JOB_SECONDS * 1000) Object.assign(j, { status: "completed", conclusion: j.name === "lint" ? "failure" : "success", ended: now });
  for (const [, r] of runners) {
    if (r.done || now - r.at < 2000) continue;
    const j = jobs.find((x) => x.status === "queued");
    if (j) { r.done = true; Object.assign(j, { status: "in_progress", runner: r.name, started: now }); }
  }
}
// Another host in real life, so a token must not come along.
const blob = (req: Request) => new Response(req.headers.get("authorization") ? "the token leaked" : "2026-12-26T10:00:00.0000000Z ##[group]Run bun test\n2026-12-26T10:00:01.0000000Z 1 failed\n2026-12-26T10:00:02.0000000Z ##[error]Process completed with exit code 1.\n");
const server = Bun.serve({
  port: Number(process.env.PORT ?? 4777),
  async fetch(req) {
    const u = new URL(req.url); turn();
    const key = `${req.method} ${u.pathname.replace(/\d+/g, "N")}`; seen[key] = (seen[key] ?? 0) + 1;
    const send = (body: unknown) => {
      const text = JSON.stringify(body), tag = `"${Bun.hash(text)}"`;
      return req.headers.get("if-none-match") === tag ? new Response(null, { status: 304 }) : new Response(text, { headers: { etag: tag } });
    };
    if (u.pathname === "/queue") { const run = next++; for (const name of (u.searchParams.get("names") ?? "test").split(",")) jobs.push({ id: next++, run, name, status: "queued", conclusion: null, runner: null, event: u.searchParams.get("event") ?? "push", branch: u.searchParams.get("branch") ?? "main", created: Date.now(), started: 0, ended: 0 }); return send("ok"); }
    if (u.pathname === "/seen") return Response.json({ seen, jobs, runners: [...runners.values()] });
    if (u.pathname === "/blob") return blob(req);
    if (u.pathname.includes("/releases/") && process.env.RELEASE_DIR) {
      const zip = await Bun.file(`${process.env.RELEASE_DIR}/Stoker.zip`).bytes();
      if (u.pathname.endsWith("/assets/1")) return new Response(zip);
      const version = (await Bun.file(`${process.env.RELEASE_DIR}/version`).text()).trim();
      return send({ tag_name: `v${version}`, html_url: "https://github.com", assets: [{ name: "Stoker.zip", url: `http://localhost:${server.port}/releases/assets/1`, digest: `sha256:${new Bun.CryptoHasher("sha256").update(zip).digest("hex")}` }] });
    }
    if (req.headers.get("authorization") !== "Bearer good") return new Response("{}", { status: 401 });
    if (u.pathname.startsWith("/repos/test/broken/")) return new Response("{}", { status: 404 });
    if (u.pathname === "/rate_limit") return new Response("{}", { headers: { "github-authentication-token-expiration": iso(Date.now() + 80 * 86400e3)!.replace("T", " ").replace("Z", " UTC") } });
    if (u.pathname.endsWith("/logs")) return Response.redirect(`http://localhost:${server.port}/blob`, 302);
    if (u.pathname.endsWith("/actions/workflows")) return send({ workflows: [{ name: "CI", path: ".github/workflows/ci.yml", state: "active" }, { name: "Old", path: ".github/workflows/old.yml", state: "disabled_manually" }] });
    if (u.pathname === "/user/repos") return send([{ full_name: "test/demo", archived: false }, { full_name: "test/other", archived: false }]);
    if (u.pathname.endsWith("/generate-jitconfig")) { const b = (await req.json()) as { name: string }; const id = next++; runners.set(id, { name: b.name, at: Date.now(), done: false }); return Response.json({ runner: { id }, encoded_jit_config: ticket }, { status: 201 }); }
    if (req.method === "DELETE") { const r = runners.get(Number(u.pathname.split("/").pop())); if (r?.done && jobs.some((j) => j.runner === r.name && j.status === "in_progress")) return new Response("{}", { status: 422 }); if (r) r.done = true; return new Response(null, { status: 204 }); }
    if (/^\/repos\/[^/]+\/[^/]+$/.test(u.pathname)) return send({ default_branch: "main" });
    const alone = u.pathname.match(/actions\/runs\/(\d+)$/);
    if (alone) { const j = jobs.find((x) => x.run === Number(alone[1]))!; return send({ id: j.run, event: j.event, head_branch: j.branch }); }
    const run = u.pathname.match(/runs\/(\d+)\/jobs/);
    if (run) return send({ jobs: jobs.filter((j) => j.run === Number(run[1])).map(wire) });
    const one = u.pathname.match(/actions\/jobs\/(\d+)/);
    if (one) return send(wire(jobs.find((j) => j.id === Number(one[1]))!));
    if (u.pathname.endsWith("/actions/runs")) {
      const want = u.searchParams.get("status"); const ids = [...new Set(jobs.map((j) => j.run))];
      const of = (id: number) => { const m = jobs.filter((j) => j.run === id); return m.every((j) => j.status === "completed") ? "completed" : m.every((j) => j.status === "queued") ? "queued" : "in_progress"; };
      return send({ workflow_runs: ids.filter((id) => of(id) === want).map((id) => ({ id })) });
    }
    return new Response("{}", { status: 404 });
  },
});
console.log(`fake GitHub on ${server.port}`);
