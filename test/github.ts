// A stand-in for GitHub: queues jobs on request, hands them to registered runners and finishes them.
type Job = { id: number; run: number; name: string; status: string; conclusion: string | null; runner: string | null; created: number; started: number; ended: number };
const jobs: Job[] = [];
const runners = new Map<number, { name: string; at: number; done: boolean }>();
const seen: Record<string, number> = {};
let next = 100;
const JOB_SECONDS = Number(process.env.JOB_SECONDS ?? 12);
const iso = (t: number) => (t ? new Date(t).toISOString().replace(/\.\d+/, "") : null);
const wire = (j: Job) => ({ id: j.id, name: j.name, status: j.status, conclusion: j.conclusion, runner_name: j.runner, workflow_name: "CI", head_branch: "main", labels: ["stoker"], created_at: iso(j.created), started_at: iso(j.started), completed_at: iso(j.ended), html_url: `https://github.com/test/demo/actions/runs/${j.run}`, later: { nested: [1] } });
function turn() {
  const now = Date.now();
  for (const j of jobs) if (j.status === "in_progress" && now - j.started > JOB_SECONDS * 1000) Object.assign(j, { status: "completed", conclusion: j.name === "lint" ? "failure" : "success", ended: now });
  for (const [, r] of runners) {
    if (r.done || now - r.at < 2000) continue;
    const j = jobs.find((x) => x.status === "queued");
    if (j) { r.done = true; Object.assign(j, { status: "in_progress", runner: r.name, started: now }); }
  }
}
const server = Bun.serve({
  port: Number(process.env.PORT ?? 4777),
  async fetch(req) {
    const u = new URL(req.url); turn();
    const key = `${req.method} ${u.pathname.replace(/\d+/g, "N")}`; seen[key] = (seen[key] ?? 0) + 1;
    const send = (body: unknown) => {
      const text = JSON.stringify(body), tag = `"${Bun.hash(text)}"`;
      return req.headers.get("if-none-match") === tag ? new Response(null, { status: 304 }) : new Response(text, { headers: { etag: tag } });
    };
    if (u.pathname === "/queue") { const run = next++; for (const name of (u.searchParams.get("names") ?? "test").split(",")) jobs.push({ id: next++, run, name, status: "queued", conclusion: null, runner: null, created: Date.now(), started: 0, ended: 0 }); return send("ok"); }
    if (u.pathname === "/seen") return Response.json({ seen, jobs, runners: [...runners.values()] });
    if (req.headers.get("authorization") !== "Bearer good") return new Response("{}", { status: 401 });
    if (u.pathname === "/user/repos") return send([{ full_name: "test/demo", archived: false }, { full_name: "test/other", archived: false }]);
    if (u.pathname.endsWith("/generate-jitconfig")) { const b = (await req.json()) as { name: string }; const id = next++; runners.set(id, { name: b.name, at: Date.now(), done: false }); return Response.json({ runner: { id }, encoded_jit_config: btoa(process.env.RUNNER_SECONDS ?? "20") }, { status: 201 }); }
    if (req.method === "DELETE") { const r = runners.get(Number(u.pathname.split("/").pop())); if (r?.done && jobs.some((j) => j.runner === r.name && j.status === "in_progress")) return new Response("{}", { status: 422 }); if (r) r.done = true; return new Response(null, { status: 204 }); }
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
