// A stand-in for GitLab: queues jobs on request, and hands them to a runner that asks for one, as GitLab's own runner does.
type Job = { id: number; pipeline: number; name: string; status: string; tag: string; script: string; runner: number; token: string; trace: string; source: string; branch: string; made: number; started: number; ended: number };
type Runner = { id: number; token: string; name: string; paused: boolean };
const jobs: Job[] = [];
const runners = new Map<number, Runner>();
const seen: Record<string, number> = {};
let next = 100;
const port = Number(process.env.PORT ?? 4778), here = process.env.SERVER ?? `http://localhost:${port}`;
const open = process.env.VISIBILITY ?? "private";
const iso = (t: number) => (t ? new Date(t).toISOString() : null);
const project = { id: 7, path_with_namespace: "acme/tools/shop", visibility: open, default_branch: "main" };
const wire = (j: Job) => {
  const r = runners.get(j.runner);
  return { id: j.id, name: j.name, status: j.status, stage: "test", ref: j.branch, tag_list: [j.tag], web_url: `${here}/acme/tools/shop/-/jobs/${j.id}`, created_at: iso(j.made), started_at: iso(j.started), finished_at: iso(j.ended), queued_duration: ((j.started || Date.now()) - j.made) / 1000, duration: null, runner: r ? { id: r.id, description: r.name } : null, pipeline: { id: j.pipeline, source: j.source, web_url: `${here}/acme/tools/shop/-/pipelines/${j.pipeline}` } };
};
// What GitLab's runner needs to run a script without cloning anything.
const order = (j: Job) => ({
  id: j.id, token: j.token, allow_git_fetch: false, job_info: { id: j.id, name: j.name, stage: "test", project_id: 7, project_name: "shop" }, git_info: { repo_url: `${here}/acme/tools/shop.git`, ref: j.branch, sha: "0".repeat(40), before_sha: "0".repeat(40), ref_type: "branch", refspecs: [], depth: 1 }, runner_info: { timeout: 600, runner_session_url: null },
  variables: [["GIT_STRATEGY", "none"], ["CI_PROJECT_PATH", "acme/tools/shop"], ["CI_PROJECT_DIR", ""], ["CI_JOB_ID", `${j.id}`], ["CI_SERVER_URL", here]].map(([key, value]) => ({ key, value, public: true, file: false, masked: false })),
  steps: [{ name: "script", script: j.script.split("\n"), timeout: 600, when: "on_success", allow_failure: false }], image: null, services: [], artifacts: [], cache: [], credentials: [], dependencies: [], features: { trace_sections: true },
});
Bun.serve({
  port,
  async fetch(req) {
    const u = new URL(req.url), path = u.pathname.replace("/api/v4", "");
    const key = `${req.method} ${path.replace(/\d+/g, "N")}`; seen[key] = (seen[key] ?? 0) + 1;
    const send = (body: unknown, status = 200) => Response.json(body, { status });
    if (path === "/queue") {
      const pipeline = next++, script = req.method === "POST" ? await req.text() : "echo hello";
      for (const name of (u.searchParams.get("names") ?? "build").split(",")) jobs.push({ id: next++, pipeline, name, status: "pending", tag: u.searchParams.get("tag") ?? "stoker-macos", script, runner: 0, token: `job-${next}`, trace: "", source: u.searchParams.get("source") ?? "push", branch: u.searchParams.get("branch") ?? "main", made: Date.now(), started: 0, ended: 0 });
      return send("ok");
    }
    if (path === "/seen") return send({ seen, jobs, runners: [...runners.values()] });
    // What GitLab's runner asks.
    if (path === "/runners/verify") { const b = (await req.json()) as { token: string }; const r = [...runners.values()].find((r) => r.token === b.token); return r ? send({ id: r.id, token: r.token }) : send({}, 403); }
    if (path === "/jobs/request") {
      const b = (await req.json()) as { token: string }, r = [...runners.values()].find((r) => r.token === b.token);
      if (!r) return send({}, 403);
      const j = r.paused ? undefined : jobs.find((j) => j.status === "pending");
      if (!j) return new Response(null, { status: 204 });
      Object.assign(j, { status: "running", runner: r.id, started: Date.now() });
      return send(order(j), 201);
    }
    const mine = path.match(/^\/jobs\/(\d+)(\/trace)?$/), j = jobs.find((j) => j.id === Number(mine?.[1]));
    if (mine && j) {
      if (mine[2]) { j.trace += await req.text(); return new Response("0", { status: 202, headers: { "job-status": j.status, range: `0-${j.trace.length}`, "x-gitlab-trace-update-interval": "3" } }); }
      const b = (await req.json()) as { state: string };
      if (b.state === "success" || b.state === "failed") Object.assign(j, { status: b.state, ended: Date.now() });
      return new Response("200", { headers: { "job-status": j.status } });
    }
    // What Stoker asks.
    if (req.headers.get("private-token") !== "good") return send({}, 401);
    if (path === "/projects") return send(u.searchParams.get("page") === "1" ? [project] : []);
    if (path === "/personal_access_tokens/self") return send({ expires_at: "2027-03-01" });
    if (path === "/user/runners") {
      const b = (await req.json()) as { description: string; tag_list: string; run_untagged: boolean };
      const id = next++, r = { id, token: `glrt-${id}`, name: b.description, paused: false };
      runners.set(id, r);
      return send({ id, token: r.token }, 201);
    }
    const one = path.match(/^\/runners\/(\d+)$/), r = runners.get(Number(one?.[1]));
    if (one) {
      if (!r) return send({}, 404);
      if (req.method === "PUT") { r.paused = true; return send(r); }
      runners.delete(r.id);
      return new Response(null, { status: 204 });
    }
    if (path === "/projects/7") return send(project);
    if (path === "/projects/7/jobs") { const want = u.searchParams.getAll("scope[]"); return send(u.searchParams.get("page") === "2" ? [] : jobs.filter((j) => !want.length || want.includes(j.status)).map(wire).reverse()); }
    const ours = path.match(/^\/projects\/7\/jobs\/(\d+)(\/trace)?$/), k = jobs.find((j) => j.id === Number(ours?.[1]));
    if (ours && k) return ours[2] ? new Response(k.trace) : send(wire(k));
    return send({}, 404);
  },
});
console.log(`fake GitLab on ${port}`);
