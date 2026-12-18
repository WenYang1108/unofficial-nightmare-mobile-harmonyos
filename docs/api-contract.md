# Nightmare 1.6.369 — internal architecture & HTTP contract (reverse-engineered)

Target: `H:\nightmare-1.6.369.apk` (`com.abrah.nightmare`, versionName 1.6.369), single `classes.dex` (5,346,760 B, 5,149 class_defs), native libs under `lib/arm64-v8a`, plugins under `assets/plugins/`.
Method: no Java toolchain/androguard available on the host; analysis is a **hand-written DEX parser** (`H:\dsh-work\dex2.py`, `scan.py`, `disasm.py`) that reads the DEX string table, class/method tables, `const-string` operands, and disassembles selected methods. **R8 renamed all classes/methods** (`La/a;`, `Lx1/o;`, …); only string literals survive. Semantic names below are therefore evidence-derived: a literal + the obfuscated method that references it.
Evidence tags: **[L]** = exact string literal in `classes.dex`; **[M]** = literal referenced from method `<class>-><method>`; **[B]** = bytecode reading; **UNVERIFIED** = inference, not directly observed.

Obfuscated ↔ semantic map (established below)

| Obf class | Role | Key evidence |
|---|---|---|
| `Lx1/o;` | app HTTP API **router + auth** | `b(Lx1/k;Lx1/l;)V` contains `/info`, `models`, `flows`, `run`, `results`, `sdapi`, `v1`, `no such endpoint: ` |
| `Lx1/k;` | `MiniHttp$Request` (headers/method/path/body) | parser sibling `Lx1/n;` |
| `Lx1/l;` | `MiniHttp$Response` (status line, headers, body) | `c(I,String,[B)` with `HTTP/1.1 `, status reasons |
| `Lx1/n;` | HTTP request parser + accept thread | `a(BufferedInputStream,InetAddress)`; thread name `nm-api-accept` |
| `Lx1/m;` | SSE writer | `a(String,String)` → `event: ` lines |
| `Lx1/g;` | API token + CORS config | `nightmare_api`, `nightmare.prefs`, `Access-Control-Allow-*`, `^bearer\b\s*` |
| `Lx1/e;` | routes: flows / models / run / results | `a()`, `c()`, `j()`, `h(C/x;…)`, `i()`, `f()`, `g()`, `k()` |
| `Lx1/h;` | apply `knobs`/`params`/`images`/`videos` to a workflow, type-check widgets | `" must be a number"`, `" must be within "`, `aspect`, `loras` |
| `Lx1/p;` | `RunRequest` DTO | ctor 10 args: flow, graph, model, prompt, negative, knobs, params, images, videos, stream; clinit: width,height,seed,subseed,subseed_strength,steps,cfg,denoise,scheduler,aspect,loras |
| `Lx1/b;` | **A1111 `sdapi/v1` compatibility** | `sd-models`, `options`, `samplers`, `progress`, `txt2img` |
| `Lx1/f;` | `ApiError(code, message)` | `message` |
| `Ly1/X6;` | **flow document load/save (JSON)** | `format`, `nodes`, `version`, `requires`, `view`, `zoomLock`, `panLock` |
| `Lv1/Ea;` | **plugin host-op dispatcher** | `image.blend`, `image.resize`, `image.crop`, `latent.blend`, `unknown host op` |
| `Lv1/de;` | plugin `node.json` loader/validator | `api`, `nodes`, `inputs`, `outputs`, `widgets`, `permissions` |
| `Lv1/ie;` | node executor (type checks, host call guard) | `IMAGE`, `LATENT`, `declares no outputs`, `re-entrant host call` |
| `Lv1/u;` | client for the **engine** on `127.0.0.1:8189` | literal `http://127.0.0.1:8189`, `X-Nightmare-Token` |
| `Lv1/v;` | engine `/handles` client | literal `/handles` |
| `Lv1/r4;` | run orchestration, `job.txt` bench files | `job.txt`, `run`, `no backend`, `refused: ` |
| `Lv1/Aa;` | harness ViewModel (flow → nodes execution, progress/log) | `core.prompt`, `sd.clip_encode`, `dit_*`, log tags |
| `Lw1/r;` | **LLM agent tool schemas** (same JSON vocabulary as `/run`) | `new_flow`, `set_params`, `add_node`, `connect`, `run`, `params`, `input_images` |
| `Ly1/u6;` | result-store + built-in flow templates | `sd.clip_encode`,`prompt`,`size`,`seed`,`model`,`width`,`height`,`latent`,`denoise`,`nd.clip_encode`,`frames` |
| `Ly1/X6/b` | flow format reader (format==2) | `workflow format `, `; this app reads 2` |
| `Lx1/j;` | builds `{"error": …}` | `error` |

---

## 1. Backend HTTP API contract

There are **two** HTTP surfaces:

1. **The app's own "API" server** (`MiniHttp`, classes `Lx1/o/l/n/m/g`) — the third-party-facing contract, token-protected, SSE-capable. This is the one a third-party client must speak.
2. **The engine process** (the "DiT backend") on **`http://127.0.0.1:8189`** [M `Lv1/u;->a`: literal `http://127.0.0.1:8189`], authenticated with `X-Nightmare-Token` [L, same method]. The app itself is a client of it. The engine runs **out of process** (staged from a separate downloaded `dit-engine-*.zip`, `/health` probe 45 s, own env file — see §1.7). Do **not** build a third-party client against 8189: it is private, token-minted per launch, and only speaks the engine op protocol.

### 1.1 Listen address / port

- Engine: `127.0.0.1:8189` (hard-coded literal, `Lv1/u;->a`).
- App API (`MiniHttp`): the port is **not a string literal** in the dex ⇒ a numeric constant set in code / preference. **[UNVERIFIED] exact value.** The binary string `a token is needed. Settings → API on the phone` [M `Lx1/o;->b`] shows the app has a *Settings → API* screen that displays/enables it; that screen is the authoritative source. `8189` is **not** the app API port (it is the engine; the app prints `no backend on :8189. Stage and launch one first.` [L] when the engine is down).
- Server thread is named `nm-api-accept` [M `Lx1/n;->c`]; it validates the peer with `isLocalPeer(InetAddress)` [M `Lx1/n;-><init>`], i.e. **binding/access is restricted to loopback/LAN peers by that check (UNVERIFIED whether it binds 127.0.0.1 or 0.0.0.0)**.

### 1.2 Auth

- Header: `Authorization` (read case-insensitively: literal `authorization` [M `Lx1/o;->a`]).
- Accepted forms: `Bearer <token>` (regex `^bearer\b\s*` [M `Lx1/g;-><clinit>`] strips the scheme) and `Basic <base64>` (literals `Basic `, `decode`, `getBytes` [M `Lx1/o;->a`]) — the basic form is for A1111-style clients; the decoded value is compared to the stored token [M `Lx1/o;->a`: `token`, `expected`]. **[UNVERIFIED]** whether Basic decodes `user:token` or the token alone.
- Token storage: SharedPreferences file `nightmare.prefs` [L] key **`nightmare_api`** [M `Lx1/g;->b(Landroid/content/Context;)String`]; enable flag key `on` [M `Lx1/g;->a/c`] (API on/off); token (re)mint action `regenerateApiToken()` [L]. Settings UI exposes it under **Settings → API**.
- Missing/invalid token ⇒ **401 Unauthorized**, JSON body `{"error":"a token is needed. Settings → API on the phone"}` [M `Lx1/o;->b`, `Lx1/l;->c`].
- Engine token is unrelated: `NM_BACKEND_TOKEN` env var [L] passed to the engine process, sent as `X-Nightmare-Token` [M `Lv1/u;->a`].
- CORS [M `Lx1/g;-><clinit>`, `Lx1/l;->b`]: `Access-Control-Allow-Origin: *`, `Access-Control-Allow-Methods: GET, POST, OPTIONS`, `Access-Control-Allow-Headers: Authorization, Content-Type`; `OPTIONS` handled as preflight (**204 No Content** available in status table).

### 1.3 Routes (app API)

Router: `Lx1/o;->b(Lx1/k;,Lx1/l;)V`. Path literals present in that method: `/info`, `GET`, `sdapi`, `v1`, `text`, `POST`, `models`, `flows`, `id`, `run`, `error`, `results`, plus the SSE header constant. Unknown paths ⇒ `no such endpoint: <path>` [M]; method mismatch ⇒ `"<method> is not allowed on <path>"` [L ` is not allowed on `]. All JSON unless noted; key names are exact literals.

| # | Method | Path | Handler | Request | Response JSON (field literals) |
|---|---|---|---|---|---|
| 1 | GET | `/info` | `Lx1/o;->b` (inline) | — | **verified by bytecode** [B `Lx1/o;->b`]: `{"app":"nightmare","version":"1.6.369","api":1,"busy":<bool>}` (200); keys `app`,`nightmare`,`version`,`1.6.369`,`api`,`busy` |
| 2 | GET | `/models` | `Lx1/e;->c()Lorg/json/JSONObject;` | — | model list, each `{ "id", "label", "dit":<bool>, "native":<bool>, "steps":<int>, "cfg":<num>, "scheduler":"<name>" }` [M `Lx1/e;->c`]. Wrapper key **[UNVERIFIED]** (`items`/`models`) |
| 3 | GET | `/flows` | `Lx1/e;->a()Lorg/json/JSONObject;` | — | `{ "current":…, "recipes":[{ "id","label","about","uses_checkpoint","families":[…],"runs_here":<bool> }], "saved":[{ "id":"saved:<name>", … }] }` [M]. Recipe ids include `txt2img,img2img,inpaint,upscale,swap_t2i,swap_i2i,flux_edit,t2v,i2v` [M `Lw1/r`]; saved ids are `saved:<name>` [L `saved:`] |
| 4 | GET | `/flows/<id>` | `Lx1/e;->k(id)` → `Lx1/e;->j(id, flow, typesMap)` | — | Router dispatches when `parts.size()==2`, `parts[0]=="flows"` [B `Lx1/o;->b`]: `Lx1/e;->k` loads flow (`current`/`saved:<name>`/recipe; error `no flow "<id>". List_flows / GET /flows names them`), `Lx1/e;->j` serializes `{ "wf":<flow doc>, "types":{ "<widgetType>": {"default","min","max","options"} }, "nodes":[ {"id","type", …widget values…} ] }` [M] |
| 5 | POST | `/run` | `Lx1/e;->e(this, RunRequest)` → `Lx1/e;->h(LC/x;,LW1/e;)`; request DTO `Lx1/p;` | see §1.4 | Router: `parts[0]=="run"`, body bytes → `String(bytes, charset)` → `RunRequest` parse; failure ⇒ `{"error":…}`; success ⇒ coroutine + SSE header [B `Lx1/o;->b`] (**SSE**, §1.6); events `start`,`error`,`warnings`,`results`,`failed`,`done`,`cancelled` [M `Lx1/e;->h`]; second run while busy: `already rendering (<id>)` [M] |
| 6 | GET | `/results/<runId>/<file>` | `Lx1/e;->i` (produce url) / `f` (resolve file) | — | File bytes; `Content-Type` `image/png` or `video/mp4` [M `Lx1/o;->b`]; url built as `"/results/" + runId + "/" + name` [M `Lx1/e;->i`]; runId validated `[a-z0-9]+`, file name `[A-Za-z0-9_.-]+`, `..` rejected ⇒ `bad result name` / `no such result` [M `Lx1/e;->f`] |
| 7 | OPTIONS | `*` | `Lx1/o;->b` | — | CORS preflight, 204 |
| 8 | * | `/sdapi/v1/*` | `Lx1/b;` | A1111 JSON | see §1.5; unknown sub-path ⇒ 404 `{"error":"no such endpoint: /sdapi/v1/<x>. This app answers txt2img, sd-models, options, samplers, progress"}` [M] |

Status codes available (`Lx1/l;->c` reason table): `200 OK`, `204 No Content`, `400 Bad Request`, `401 Unauthorized`, `404 Not Found`, `405 Method Not Allowed`, `409 Conflict`, `411 Length Required`, `413 Payload Too Large`, `431 Request Header Fields Too Large`, `500 Internal Server Error`.
Parser-level errors [M `Lx1/n;->a`] → 400/411/413/431: `no request line`, `bad request line`, `headers too large`, `headers too slow`, `bad Content-Length`, `body cut short`, `send a Content-Length, not a chunked body` (chunked uploads rejected), `bad percent-encoding in the address`.
Application errors are `{"error": "<message>"}` built by `Lx1/j;->a` / `Lx1/f`. Message examples: `model "<id>" is not installed. List_models / GET /models lists what is installed.` [M `Lx1/e;->e`], `already rendering (<id>)`, `the backend did not start for this flow` [M `Lx1/e;->h`], `host op refused` [L] (plugin permission denial — see §3.4).

### 1.4 `POST /run` body — `RunRequest`

DTO ctor `Lx1/p;-><init>(String flow, String graph, String model, String prompt, String negative, Map knobs, Map params, Map images, Map videos, boolean stream)` — field names from `toString()`: `RunRequest(flow=, graph=, model=, prompt=, negative=, knobs=, params=, images=, videos=, stream=)` [M].

`knobs` shortcut keys (const table of `Lx1/p;-><clinit>`): `width, height, seed, subseed, subseed_strength, steps, cfg, denoise, scheduler, aspect, loras` [M]. Semantics documented by the agent tool schema [M `Lw1/r;-><init>`]: `aspect`…, `denoise` = "img2img strength, 0..1", `seed` "0 = random every run", `loras` list of `{name, weight?}` (**[UNVERIFIED]** element shape).
`params`: `{nodeId: {widget: value}}` — "shortcuts apply to every sampler that has the setting; params sets any widget of a node by id" [M `Lw1/r`].
`images`: `{imageNodeId: resultUrl | "attachment:N"}` [M, `Lw1/r`: "Put an earlier result, or a picture the person attached, into an image node"]; `videos` analogous [M `Lx1/p` toString].
`graph` = an inline flow document (same schema as §2) — [UNVERIFIED] when used vs `flow` id.
Widget application/validation lives in `Lx1/h;->b/c/d`: `"<nodeId>" ("<type>") has no "<widget>". It has <list>`; `"<w>" must be a number|a whole number|within <min>..<max>|one of <options>|a <type>` [M]. `params`/`images` node-type errors: `params: node "<id>" has an unknown type`, `images: "<id>" is a <type>, not an image node`, `videos: … not a video node`, `this flow has no prompt node` [M `Lx1/h;->b`].

### 1.5 A1111 `sdapi/v1` compatibility (`Lx1/b;`)

| Method | Path | Behaviour / fields |
|---|---|---|
| GET | `/sdapi/v1/sd-models` | installed checkpoints: `{ "model_name", "hash", "sha256", "filename", "config"? }` [M `Lx1/b;->d`] |
| GET | `/sdapi/v1/options` | options object (key `sd_model_checkpoint` is read/written) [M] |
| GET | `/sdapi/v1/samplers` | sampler list [M] |
| GET | `/sdapi/v1/progress` | `{ "progress", "eta_relative", "state", "current_image" }` [M] |
| POST | `/sdapi/v1/txt2img` | accepts A1111 keys `prompt`, `negative_prompt`, `seed`, `subseed`, `subseed_strength`, `steps`, `cfg_scale`(«cfg»), `width`, `height`, `sampler_index`, `batch_size`, `n_iter`, `sd_model_checkpoint` [M]; response `{ "error"? }` or `{ "results":[{"kind":"image","url":…}], "images"?, "info":{…}, "parameters":{…}, "all_seeds":[…], "sd_model_name":… }` — keys `results`,`kind`,`image`,`url`,`info`,`parameters`,`all_seeds`,`sd_model_name` [M]. Exact nesting **[UNVERIFIED]** |
| * | other `/sdapi/v1/...` | 404 with the "answers txt2img, sd-models, options, samplers, progress" message |

Route dispatch shape (`sdapi`, `v1`, `text2img` alias of `txt2img`) [M `Lx1/b;-><clinit>/d`].

### 1.6 Streaming (SSE)

SSE is used by `/run`. Exact bytes prefixed by the router [M `Lx1/o;->b`]:

```
HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-store\r\n
```

Frame writer `Lx1/m;->a(String event, String data)`: `event: <event>\n` + `data: <json>\n\n` (literals `event: `, `event:` [L]). Event names emitted by the run pipeline [M `Lx1/e;->h`]: `start`, `error`, `warnings`, `results`, `failed`, `cancelled` (also `done`, `cancel` [M `Lx1/o;->b`]). `results` payload items: `{"url","h","w","kind":"image"|"video","node":"<nodeId>"}` [M `Lx1/e;->i`] (`kind` `image`/`video`, ext `.png`/`.mp4`). Client cancel: `run`/`cancel`/`cancelled` [M], app-side `com.abrah.nightmare.api.STOP` action/`stopService` [L]. No WebSocket: only `text/event-stream` appears in the dex.

### 1.7 Engine launch / staging (in-process ≠ engine)

- Engine is a **separate process/binary** shipped as `dit-engine-abi111-*.zip` (GitHub releases `dit-engine-abi111-flux103-gpu`, `…-gpu-v82`, `dit-engine-abi111-lora108`) [L URLs]; requires download before DiT models run: `"<model>" needs the DiT engine. Download it in the app first` [M `Lx1/e;->d`].
- Staging files handed to the engine (all literals [L]): `nightmare-dit-backend.txt`, `nightmare-dit-env.txt`, `nightmare-dit-lora-mode.txt`, `nightmare-dit-max-vram.txt`, `nightmare-dit-params.txt`, `nightmare-dit-sigmas.txt`; token/env `NM_BACKEND_TOKEN`; resume token `RESUME_TOKEN` (`run_resume`, "carrying on the run that was stopped, with its seeds" [M `Lv1/r4`]).
- Health protocol [M/L]: poll `GET /health`; `"/health 200 in <ms>"`; failure messages `no /health after 45s. Backend output follows`, `no backend on :8189. Stage and launch one first.`, `the running backend was not started by this app. Relaunching`, `stopping the backend. It was launched at <t>`, `backend still answering /health after stop(). Not restarted`, `the backend did not start for this flow`, `the NPU process stopped`, `DspTransport.getHandle failed`.
- Engine endpoints observed as client-call literals: `/health`, `/handles` (live image/latent handles; `GET /handles unreachable. Backend down, nothing can run` [L]), `/encode_text`, `/vae_encode`, `/latent_blend`, `/upscale`, `/video`, `/models`, `/results`, `/out.png`, `/pause`. Engine worker kinds appear as op names [L]: `t2i`, `hires`, `inpaint`, `upscale`, `ultrafix`, `dit_bench`, `dit_edit`, `dit_lora`, `graph`, `save_upscaled`, `vae_roundtrip` (+ per-op error `"<op>: no backend"`). Engine auth header `X-Nightmare-Token` (token from `NM_BACKEND_TOKEN`).

### 1.8 Headless driving: `HarnessEntry` / `OpService` (adb)

- `OpService` is an Android **Service** (`Landroid/app/Service;` in manifest/dex; `stopService` [L]) that "runs a backend op with no UI". Extra name: **`op`** [L `OpService started with no "op" extra. Nothing to run`]. Launch:
  ```powershell
  adb shell am startservice -n com.abrah.nightmare/.OpService --es op t2i --es ...   # extra names UNVERIFIED
  adb shell am startservice -a com.abrah.nightmare.api.STOP -n com.abrah.nightmare/.OpService   # stop
  ```
- `HarnessEntry` [L `.HarnessEntry`] is the headless entry class (a second launcher/Activity-alias, per `AndroidManifest.xml` — verify there); `Harness`, `Harness ops`, `HarnessOps`, `Nightmare harness` [L] are its log/tool names. Ops accepted are the engine op names in §1.7 (`t2i`, `hires`, `inpaint`, `upscale`, `ultrafix`, `dit_edit`, `dit_lora`, `graph`, `save_upscaled`) — **[UNVERIFIED]** which subset `OpService` maps, and the extra names for prompt/model/seed (candidate: the same `RunRequest`/tool-schema names `prompt`,`seed`,`steps`,`cfg`,`model`,`flow`,`graph`,`width`,`height`,`loras`).
- Companion services/classes for headless operation: `BackendKeepAliveService` [L], `com.abrah.nightmare.FREE_MEMORY` [L] broadcast, `RESUME_TOKEN` restart.

---

## 2. Flow / canvas document format

Reader `Ly1/X6;->b(String)L…`; writer `Ly1/X6;->c(Workflow, Map, …)String`; nested value reader `Ly1/X6;->d(JSONObject)Map`. Parsing is `org.json` (not kotlinx.serialization) [M: `Lorg/json/JSONObject;->optInt/optString/optJSONArray/optJSONObject`, `JSONArray`, `put`].

**Envelope** (writer order = `format`, `version`, `nodes`, `requires`, `view`; view = `zoomLock`,`panLock`,`scale`):

```
{
  "format": 2,                 // optInt("format", -1); anything else => error
  "version": <int>,            // app build version that wrote it
  "nodes": [ <Node>, … ],
  "requires": [ … ],           // node types/plugins the flow needs (used by "could not check this workflow's plugins")
  "view": { "scale": <float>, "zoomLock": <bool>, "panLock": <bool> },
  "types": {…}                 // reader-side: widget-type table passed to the loader (write side also emits it)
}
```

- Format guard [B `Ly1/X6;->b`]: `format` must `== 2`; otherwise throw `workflow format <n>; this app reads 2` [L]; missing nodes ⇒ `workflow has no "nodes"`; bad JSON ⇒ `not a workflow file: <detail>`; missing node id/type ⇒ `node "<x>" has no type` / ` has no id`; duplicate ⇒ `duplicate node id: <id>`; node ids may not contain `:` ("separates a node from its output port") and must not contain ISO control chars, `/`, `\` or be `.`/`..` [B].
- `<Node>` record keys [B `Ly1/X6;->c` + `b`]: `"id"` (String), `"type"` (String), `"x"` (float), `"y"` (float), `"w"` (float, node width on canvas), and node **widgets** + **wires**. Node model ctor `Lv1/sd;-><init>(String id, String type, Map widgets, Map lines)` [B] ⇒ wires are a per-node map (input port → source node id). On save the writer emits a `"lines"` entry per node; **[UNVERIFIED]** whether wires are `"lines": {"<inputPort>": "<fromNodeId>"}` or an array of `{from,to,port}` (the tool schema "connect" uses `from`,`to`,`port` [M `Lw1/r`], and ports are separated as `<nodeId>:<port>` [L `" contains ':', which separates a node from its output port"`]).
- Loader migrations (evidence of older schema, all [B/L]): old output node (`"core.output"` with image/video), old inpaint `mask` wire, old video `size`/`shape`, old video prompt (`"nd.sample"`, `prompt`); when the stored `version` is too old it throws `this flow was made by an older version of Nightmare, which this one no longer opens (<version>): build it again` [L]. Migrations are recorded (returns "removed/replaced" notes: `removed <…>`, `a node`, `a wire`).
- Widget/value typing [B `Ly1/X6;->b`]: numeric widget values accept `optDouble/getDouble` (→ Float) and `getInt` (→ Int); unknown widget types are ignored with `<…>`, and canvas view gives `CanvasState(workflow=…)`, `LoadedWorkflow(workflow=…)`, `SavedWorkflow(name=…)` [L].
- Storage: saved flows are `*.json` files (result store files `.json`, `.json.tmp` [L `Ly1/u6`]); flow **ids** are `current`, `saved:<name>` or a built-in recipe id. Recipe ids (agent prompt [L]): `txt2img, img2img, inpaint, upscale, swap_t2i, swap_i2i, flux_edit, t2v, i2v`; built-in flow factory methods exist for `defaultWorkflow, img2imgWorkflow, inpaintWorkflow, upscaleWorkflow, removeBgWorkflow, musicWorkflow, faceEditWorkflow, fluxEditWorkflow, h3ReferenceWorkflow, motionTransferWorkflow, wan14TextToVideoWorkflow, animatePortraitWorkflow` — names preserved as *strings* only (`defaultWorkflow()Lcom/abrah/nightmare/canvas/Workflow;` etc. are literals in the harness op table, class bodies are renamed), so their node lists could not be extracted directly; **reconstructed template skeleton** from `Ly1/u6;->c(String)List` [M/B] is:

```
recipe graph (txt2img / img2img / inpaint style):
  sd.clip_encode   { prompt, negative }
  size             (or width/height pair)   e.g. "512x320", "1024x640"
  seed
  model
  x / latent (img2img, inpaint: + image + image.mask + denoise)
  sampler node: steps, cfg, scheduler, width, height, seed, denoise, loras, model
  core.output
video:   nd.clip_encode { prompt } → nd.sample { frames: 49, size: "512x320"|"1024x640" } → core.video
```

### 2.1 Canvas/tool JSON vocabulary (same as `/run`)

`get_canvas` returns for each node `id`, `type`, widget values and `options` for enum widgets; add/connect/remove operations are `add_node({type, params})`, `connect({from, to, port})`, `remove_node({id})`, `set_params({params:{nodeId:{widget:value}}, input_images:{nodeId: url|attachment:N}})`, `new_flow({flow, model})`, `save_flow({name})`, `run()` [M `Lw1/r;-><init>/c`]. These are the exact JSON shapes the HTTP `/run` handler reuses (both are driven by `Lx1/p`/`Lx1/h`).

---

## 3. Node catalog

### 3.1 Built-in node types observed (string literals in node `<clinit>`/registry tables)

| type | category | inputs | outputs | widgets (name : type, default, range) | evidence |
|---|---|---|---|---|---|
| `core.prompt` | text/core | — | TEXT/prompt | `prompt` (multiline), `negative` | [M `Lx1/h;->b`, `Lw1/r`, `Lv1/Aa`] |
| `core.image` | core | — | IMAGE | `uri` (local/content uri) | [M `Lx1/h;->b`, `Lv1/Aa`] |
| `core.video` | core | — | VIDEO | `uri` | [M `Lx1/e;->d`, `Lx1/h`] |
| `core.output` | core | IMAGE or VIDEO | — | `kind` (`image`/`video`, legacy: old output node without kind) | [M `Ly1/X6;->b`, `Lx1/e;->i`, `Lw1/r`] |
| `image.mask` | image | IMAGE | IMAGE (mask) | — (legacy inpaint mask wire migrated) | [M `Lv1/A1;-><clinit>`, `Ly1/X6;->b`] |
| `image.upscale` | image | IMAGE | IMAGE | upscaler model, `stitch`(bool)/tile controls [UNVERIFIED exact widget list] | [M `Lv1/Mf;->v/y`, `Lv1/Aa;->F/m2`] |
| `general.alignment` | image | IMAGE | IMAGE | `x`,`y`,`w`,`h` (int), `pad` (`black`), `grow`, `feather` | [M `Lv1/Aa;->u`] |
| `sd.clip_encode` | text→latent | TEXT (prompt) | LATENT | `prompt`, `negative` | [M `Ly1/u6;->c`] |
| `nd.clip_encode` | text→latent (DiT) | TEXT | LATENT | `prompt` | [M `Ly1/u6;->c`] |
| `wan.sample`, `wan13.sample`, `wan14.sample`, `wanfun.sample` | video sampler (Wan) | LATENT + reference/control | LATENT | sampler widgets (below); `wanfun.sample` has `motion_mode` (`follow`/`as_is`), `follow` bool, `align` bool (`pose`/`dwpose` when posed) | [M `Lv1/A1;-><clinit>`, `Lx1/e;->d`] |
| `h3.sample` | video sampler (MiniMax H3, with sound) | LATENT/LATENT+audio | LATENT | sampler widgets; reference inputs `H3_REFERENCE`, `H3_FIRST_FRAME`, `H3_TEXT`, `H3IMAGE` | [M `Lv1/A1`, L type tokens] |
| `nd.sample` | DiT video sampler (generic) | LATENT | LATENT/video | sampler widgets; `frames` | [M `Ly1/X6;->b`, `Ly1/u6`] |
| SD sampler type(s) (txt2img/img2img) | sampler (`sd.*`) | LATENT + optional image/mask/control/reference | LATENT | `model`, `seed`, `steps`, `cfg`, `scheduler`, `denoise`, `width`, `height`, `aspect`, `loras` | [M `Lv1/Aa;->r`, `Lx1/p;-><clinit>`, `Lx1/h`] |
| `face.animate` ("Animate portrait", tier LivePortrait) | video/face | `image`: IMAGE, `driver`: VIDEO | VIDEO/IMAGE | `seconds` : int, default `10`; also `motion_mode`? [UNVERIFIED] | [M `LC1/c;-><clinit>`: `image`,`IMAGE`,`driver`,`VIDEO`,`Animate portrait`,`animate`,`seconds`,`int`,`10`; `LC1/c;->c` errors] |
| `face.edit` ("Face edit", LivePortrait) | image/face | `image`: IMAGE | IMAGE | `smile` : float, default `0.0` (facial controls: smile, eyes, gaze, mouth, head turn — one float widget each or a composite [UNVERIFIED]) | [M `LC1/f;-><clinit>`: `Face edit`,`face`,`float`,`0.0`; `LC1/f;->c`] |
| Portrait/motion nodes (`AnimatePortrait`) | video | image + video | video | — | [L `AnimatePortrait`] |
| Music nodes (`music-tool`, `music-xl-tool`, `music-yue-tool`) | audio | text | audio | — | [M `Lv1/Aa;-><init>` tool tags] |

Sampler widget semantics [M `Lw1/r`, `Lx1/p`, `Lv1/Aa;->r`]: `model` (id), `seed` (int, 0 = random), `steps` (int), `cfg` (float, shown `%.2f`), `scheduler`/`sampler` (enum string), `denoise` (float 0..1, img2img strength), `width`/`height` (int, or `aspect` shortcut), `loras` (list). Type tokens seen: `IMAGE`, `VIDEO`, `LATENT`, `TEXT` (executor error `which this app does not know (IMAGE, LATENT)` proves the type set) [M `Lv1/ie;->c`].
Tool/dit tags [L `Lv1/Aa;-><init>`]: `video`, `move`, `segmenter`, `parser-tool`, `pose-tool`, `interp-tool`, `wholebody-tool`, `music-tool`, `music-xl-tool`, `music-yue-tool`, `liveportrait-tool`, `detailer-tool`, `filter-tool`, `depth-tool`, `cn-tool-<model>`, `lora-<name>`, and dit variants `dit_bench`, `dit_edit`, `dit_lora`.

### 3.2 Plugin manifest (`node.json`) — verified from shipped plugins + loader `Lv1/de;->U(String,String)`

`assets/plugins/resize-pack/node.json` and `nosy-pack/node.json` (verbatim in APK):

```json
{
  "id": "com.nightmare.resize-pack", "version": "0.1.0", "api": 1,
  "nodes": [{
    "type": "Resize", "category": "image", "tier": 0,
    "inputs":  [{ "name": "image", "type": "IMAGE" }],
    "outputs": [{ "name": "image", "type": "IMAGE" }],
    "widgets": [{ "name": "scale", "type": "float", "default": 0.5, "min": 0.05, "max": 4.0 }]
  }],
  "permissions": ["image"]
}
```

Loader-validated keys [M `Lv1/de;->U`]: `id`, `api` (must be `1`; `"plugin <id> declares … api 1 supports exactly one output"`, outputs exactly one: `api 1 can return <n> outputs; api 1 supports exactly one`), `nodes[]` with `type`,`category`,`tier`, `inputs[{name,type}]`, `outputs[{name,type}]`, `widgets[{name,type,default,min,max,options,hint}]`, `permissions[]` (`declares no nodes`, `plugin <id> node <type> declares …`). Widget `type` tokens seen: `int`, `float`, `bool`, `string`, enum via `options`; `hint` = help text.
Node full name is `<plugin id>:<type>` (e.g. `com.nightmare.resize-pack:Resize`) [L in plugin JS].

### 3.3 Plugin JS API (`libnmjs.so`)

Runtime shim (exact text, literal [L], 718 B) — `__nm.register`, `__nm.host`, `__nm.invoke`:
`register(name, impl)`; `host(op, args)` = JSON in/out through native `host.call(op, JSON.stringify(args))`, null on `""`; `invoke(name, argsJson)` calls `impl.run({host}, args.inputs, args.widgets)` and JSON-stringifies the result. Errors: `no node registered as "<name>"`, `host op refused` (permission), `unknown host op "<op>"`, `host op "<op>" called with no plugin running`, `re-entrant host call: <op> is already running`, `JsException`, `JsRuntime` [L]. Plugins are loaded from `assets/plugins/<pack>/` (`index.js`, `node.json`) and imported packs; trust/permission list is `permissions` in node.json; `nosy-pack` exists specifically to prove the refusal path (unpermitted `ctx.host` must throw and fail the node).

### 3.4 Host ops available to plugins (`Lv1/Ea;->a`, args JSON [M])

| op | args | returns |
|---|---|---|
| `image.info` | `{image}` | `{width,height,…}` (plugin JS reads `info.width`) |
| `image.resize` | `{image,width,height}` | image handle |
| `image.crop` | `{image,x,y,w,h}` (positive size else `image.crop needs a positive size, got <n>`) | image handle |
| `image.blend` | `{a,b,alpha}` (alpha 0..1; sizes must match: `image.blend needs matching sizes, got <w>x<h> and …`) | image handle |
| `image.composite` | `{base,overlay,mask}` (`image.composite mask is <..> but the overlay is <..>`) | image handle |
| `image.invert` / `image.grayscale` | `{image}` | image handle |
| `image.new` | `{width,height,color:"#rrggbb"\|"#aarrggbb"}` (`not a colour: "…" (use #rrggbb or #aarrggbb)`) | image handle |
| `latent.blend` | `{latent,mask}` (`latent.blend needs a "mask" image handle`) | latent handle |
| `image.upscale` | `{image, upscaler?, stitch?}` [UNVERIFIED args] | image handle |
| unknown | → `unknown host op "<op>"` | throws |

Handles are opaque strings (e.g. `image` handle ids); executor reports `"<node>" returned image handle "<id>", which the store does not hold` and `PNG bytes … "no longer in memory"` for evicted handles [M `Lv1/ie`, L].

### 3.5 Catalog size

Directly observed type/op names: **~12 built-in node types** (`core.prompt`, `core.image`, `core.video`, `core.output`, `image.mask`, `image.upscale`, `general.alignment`, `sd.clip_encode`, `nd.clip_encode`, `face.animate`, `face.edit`, plus 6 sampler types `sd.*`/`wan*`/`h3`/`nd` and node families for portrait/motion/music that are registered but whose manifests weren't recovered), **~40 host ops/engine ops**, and **2 shipped plugin packs / 2 plugin nodes**. A *complete* node manifest is **not present as one JSON blob**; each node's schema is compiled into its own `Data`-class `<clinit>` (widget names/defaults/ranges as literals) and into the plugin JSON only for plugins. The `types` map returned by `get_canvas` (widget type → default/min/max/options) is the runtime manifest a client should use. Precise per-node min/max for built-ins: **partial** (see table); samplers' ranges come from `types` at runtime.

---

## 4. What a HarmonyOS port must reproduce

Screens / UI surface (names preserved as string literals only; `MainView`, `Prefs$Theme`, `Prefs$Accent`, `LibraryTab` are obfuscated in bytecode, so values are **[UNVERIFIED]**):

- `MainView` enum — default/destination view (`chooseDefaultView(MainView)`, `openDestination(MainView)` [L]); views: Model manager (`Models`), Library (results/canvas gallery), Canvas/flow editor, Chat/assistant, Settings (themes, API, storage) — inferred from log tags and prefs.
- `Prefs$Theme` / `Prefs$Accent` — theme + accent pickers (`chooseTheme`, `chooseAccent` [L]).
- `LibraryTab` — library tabs (`switchLibraryTab(LibraryTab)` [L]); result groups (`ResultGroup`, `Result`, `ResultFilterOptions(models,samplers,schedules,sizes,steps,cfg,seconds,hasClips)` [L `LF1/Y3`]), favourites, batch labels, keep-result toggles (`toggleKeepResult(flowId, workflow, …)`), missing-model diagnostics (`diagnoseFor(Result)`).
- Model manager: `ModelStorage$Place`, `MrjCatalog$Entry`, `UpscalerSpec`, `DescribeModel`, `LoraSources$Version`, model packs (Downloads/Movies/Music/Nightmare dirs [L]).
- Headless: `HarnessEntry`, `OpService`, `BackendKeepAliveService`, `MainActivity`, `api/ApiService` (token/API settings), `api/MiniHttp`.
- Native/inference stack to port/replace: `npu/NativeQnn` (Qualcomm QNN HTP; per-SoC graphs), `portrait/NativePortrait` (LivePortrait), `vlm/VlmNative$Sink`, `vlm/VlmService`, `JsRuntime` (QuickJS-class JS plugin host), `onnxruntime` Java API wrappers.

Model families (`Family` enum values preserved as literals [L]) and the native library each needs:

| Family (literal) | Example models | Engine / native dependency |
|---|---|---|
| `SD 1.5 Swap` | `AbsoluteReality Swap`, `Anything V5 Swap`, `CuteYukiMix Swap`, `Lustify Apex V8 Swap` | `libstable_diffusion_core.so` + `libnmqnn.so` (QNN HTP, Unet QNN graphs from `nightmare-sd15-swap-models`, ControlNet `nightmare-sd15-controlnet-qnn`, IP-Adapter `nightmare-ip-adapter`) |
| `SDXL Swap` | `Illustrious XL Swap`, `Juggernaut XL Swap`, `Animagine v4` | same core + `libnmqnn.so`; `nightmare-sdxl-swap-models`, `nightmare-sdxl-controlnet-qnn` |
| `Anima` | `Anima 2.9B`, `Anima DiT`, `Anima Turbo 1.1`, `WAI Anima v1 Turbo`, `SAM Anima…` | **DiT engine** (ggml/HTP `libggml-htp-v69..v85` from `dit-engine-*.zip`), LoRA `nightmare-anima-turbo-lora` |
| `FLUX.2` | `FLUX.2 Klein 4B`, `FLUX.2 Klein 9B` | DiT engine (`dit-engine-abi111-flux103-gpu`, FLUX.2 / Z-Image engine) |
| `Z-Image` | `Z-Image-Turbo` (`Tongyi-MAI/Z-Image-Turbo`) | DiT engine (FLUX.2 / Z-Image engine) |
| `Qwen` | `Qwen Image 2.1`, `Qwen Image 2.1 Turbo`, `Qwen3-VL 4B` | DiT engine + Qwen tokenizer/VLM (Qwen3-VL GGUF) |
| `Krea 2` | `Krea 2 Turbo` | DiT engine |
| `Wan` | `Wan 2.2 T2V A14B`, `Wan 2.1`, `NSFW Wan 1.3B`, `Wan2.2-Fun-5B-Control` | DiT engine (`wan*` sampler nodes, `libggml-htp-*`, wan VAE safetensors) |
| `MiniMax H3` | `MiniMax H3 Image`, `MiniMax H3 Reference` | DiT engine, `h3.sample`, H3 text/ref encoders, H3 audio+video VAEs |
| `MOSS` | `MOSS-Image Base/SFT/Turbo` | DiT engine (MOSS `nd.sample`/`nd.clip_encode` path) |
| (face) `/` LivePortrait | `face.animate`, `face.edit` | `libportrait`/`NativePortrait`, `npu/liveportrait` assets |
| (video tools) | DWPose, MoveNet, SAM2, Segformer, DepthAnything, IFRNet, NSFW filter, Florence-2, WD tagger | `libonnxruntime.so` (+ `libonnxruntime4j_jni.so`) ONNX models |
| (audio) | ACE-Step 1.5, YuE2 | `libace_ggml-htp-v*.so`, `libace_lm.so`, `libace_synth.so`, `libyue_synth.so` |
| (translation) | FoxletTranslate | `libfoxlet.so` |
| (JS plugins) | plugin packs | `libnmjs.so` |
| (LLM/VLM assistant) | Qwen3-VL 4B, DeepSeek/xAI/Groq/OpenAI providers | `vlm/VlmService` + remote `…/v1/chat/completions` providers (`https://api.deepseek.com/v1`, `https://api.groq.com/openai/v1`, `https://api.x.ai/v1`, `https://api.openai.com/v1`, local `http://192.168.0.10:8080/v1`) |

Also to reproduce: settings/prefs file `nightmare.prefs` (API token/on, theme/accent/default view, model storage place, SDXL low-RAM mode), result filesystem layout (`api/results`, `api/uploads`, `<runId>` dirs; results as `.png`/`.mp4`), benchmark/harness log (`job.txt`, `NmPerf`, `NmPreview`, `NmLog`), and the NPU fallback ladder (NPU → GPU/CPU with "press Run again", `hex_fallback`, `no_fusion`, learned NPU memory budgets).

---

## Gaps / UNVERIFIED summary

1. App-API listen port (numeric constant; not a literal) and bind address (loopback-only vs LAN) — see Settings → API.
2. Exact `GET /models`, `GET /flows` wrapper keys and value types; exact `/sdapi/v1/txt2img` response nesting (`GET /info` and `GET /flows/<id>` dispatch are verified).
3. Wires ("lines") exact JSON shape inside a flow node.
4. `Authorization: Basic` base64 payload convention.
5. `OpService` extra names / accepted `op` values / `HarnessEntry` manifest alias (read `AndroidManifest.xml` for the alias + exported flags).
6. Full per-node widget min/max tables for built-ins (compiled into per-node `<clinit>`; only the subset in §3.1 was decoded).
7. Engine wire protocol on `:8189` (only client-side literals observed: `/health`, `/handles`, `/encode_text`, `/vae_encode`, `/latent_blend`, `/upscale`, `/video`, `/pause`, `X-Nightmare-Token`).
