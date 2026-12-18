/**
 * Nightmare for HarmonyOS — client for the Nightmare app's own HTTP API.
 *
 * The Android app serves a small JSON/SSE API (MiniHttp, reconstructed from the
 * 1.6.369 dex): GET /info, /models, /flows, /flows/<id>; POST /run (text/event-stream
 * with start/warnings/results/failed events); GET /results/<runId>/<file>. Auth is
 * `Authorization: Bearer <token>` where the token is minted by the app under
 * Settings → API. This client lets the HarmonyOS canvas drive the real NPU engine
 * on a Snapdragon device that runs Nightmare on the same network.
 */
import { http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { Catalog } from './Catalog';
import { Flow, GraphEdge, GraphNode, NodeDef, ResultItem, Settings, WidgetDef } from './Types';
import { ImageOps } from './ImageOps';
import { Json, JVal } from './Json';

export class Backend {
  static base(s: Settings): string {
    let host: string = s.backendHost.trim();
    if (host.startsWith('http://')) {
      host = host.substring(7);
    }
    if (host.startsWith('https://')) {
      host = host.substring(8);
    }
    while (host.endsWith('/')) {
      host = host.substring(0, host.length - 1);
    }
    const port: number = s.backendPort > 0 ? s.backendPort : 8080;
    return `http://${host}:${port}`;
  }

  private static headers(s: Settings): Record<string, string> {
    const h: Record<string, string> = { 'Content-Type': 'application/json' };
    if (s.backendToken.length > 0) {
      h['Authorization'] = `Bearer ${s.backendToken}`;
    }
    return h;
  }

  private static async getText(url: string, s: Settings, timeout: number): Promise<string> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        header: Backend.headers(s),
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 5000,
        readTimeout: timeout
      });
      const body: string = resp.result as string;
      if (resp.responseCode !== 200) {
        throw new Error(`HTTP ${resp.responseCode}: ${Backend.errorOf(body)}`);
      }
      return body;
    } finally {
      req.destroy();
    }
  }

  private static async getBytes(url: string, s: Settings): Promise<ArrayBuffer> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        header: Backend.headers(s),
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 5000,
        readTimeout: 60000
      });
      if (resp.responseCode !== 200) {
        throw new Error(`HTTP ${resp.responseCode}`);
      }
      return resp.result as ArrayBuffer;
    } finally {
      req.destroy();
    }
  }

  private static errorOf(body: string): string {
    try {
      const v: JVal = Json.parse(body);
      return v.getString('error', body.substring(0, 120));
    } catch (e) {
      return body.substring(0, 120);
    }
  }

  /** GET /info — returns a human readable status line. */
  static async info(s: Settings): Promise<string> {
    const body: string = await Backend.getText(`${Backend.base(s)}/info`, s, 5000);
    const v: JVal = Json.parse(body);
    const app: string = v.getString('app', '?');
    const ver: string = v.getString('version', '?');
    const busy: boolean = v.getBool('busy', false);
    return `${app} ${ver}${busy ? ' · 渲染中 / Busy' : ' · 空闲 / Idle'}`;
  }

  /** GET /flows — ids of recipes and saved flows. */
  static async flows(s: Settings): Promise<string[]> {
    const body: string = await Backend.getText(`${Backend.base(s)}/flows`, s, 8000);
    const v: JVal = Json.parse(body);
    const out: string[] = [];
    const cur: string = v.getString('current', '');
    if (cur.length > 0) {
      out.push('current');
    }
    const recipes: JVal[] = v.getArray('recipes');
    for (let i = 0; i < recipes.length; i++) {
      const id: string = recipes[i].getString('id', '');
      if (id.length > 0) {
        out.push(id);
      }
    }
    const saved: JVal[] = v.getArray('saved');
    for (let i = 0; i < saved.length; i++) {
      const id: string = saved[i].getString('id', '');
      if (id.length > 0) {
        out.push(id);
      }
    }
    return out;
  }

  /** GET /flows/<id> — pull a flow document and import it into our canvas. */
  static async loadFlow(s: Settings, id: string): Promise<Flow> {
    const body: string = await Backend.getText(`${Backend.base(s)}/flows/${encodeURIComponent(id)}`, s, 15000);
    const v: JVal = Json.parse(body);
    const wf: JVal | undefined = v.getObject('wf');
    if (wf === undefined) {
      throw new Error('后端返回的 flow 没有 wf 字段');
    }
    return Backend.importFlow(wf);
  }

  /** Import a Nightmare format-2 flow document into our model. */
  static importFlow(wf: JVal): Flow {
    const flow: Flow = new Flow();
    flow.format = wf.getNumber('format', 2);
    flow.version = wf.getNumber('version', 1);
    const view: JVal | undefined = wf.getObject('view');
    if (view !== undefined) {
      flow.scale = view.getNumber('scale', 1);
    }
    const nodes: JVal[] = wf.getArray('nodes');
    for (let i = 0; i < nodes.length; i++) {
      const jn: JVal = nodes[i];
      const id: string = jn.getString('id', '');
      const type: string = jn.getString('type', '');
      if (id.length === 0 || type.length === 0) {
        continue;
      }
      const n: GraphNode = new GraphNode(id, type, jn.getNumber('x', 40 + i * 40), jn.getNumber('y', 60 + i * 30));
      n.w = jn.getNumber('w', 210);
      const keys: string[] = jn.keys();
      for (let k = 0; k < keys.length; k++) {
        const key: string = keys[k];
        if (key === 'id' || key === 'type' || key === 'x' || key === 'y' || key === 'w' || key === 'lines') {
          continue;
        }
        n.set(key, jn.getString(key, ''));
      }
      flow.nodes.push(n);
      const lines: JVal | undefined = jn.getObject('lines');
      if (lines !== undefined) {
        const ports: string[] = lines.keys();
        for (let k = 0; k < ports.length; k++) {
          const from: string = lines.getString(ports[k], '');
          if (from.length > 0) {
            const fromId: string = from.indexOf(':') >= 0 ? from.substring(0, from.indexOf(':')) : from;
            flow.edges.push(new GraphEdge(fromId, 'image', id, ports[k]));
          }
        }
      }
    }
    return flow;
  }

  private static esc(text: string): string {
    let out: string = '';
    for (let i = 0; i < text.length; i++) {
      const c: string = text.charAt(i);
      if (c === '"') {
        out += '\\"';
      } else if (c === '\\') {
        out += '\\\\';
      } else if (c === '\n') {
        out += '\\n';
      } else if (c === '\r') {
        out += '\\r';
      } else if (c === '\t') {
        out += '\\t';
      } else {
        out += c;
      }
    }
    return out;
  }

  /** Serialize our canvas into the original app's format-2 flow document. */
  static exportFlow(flow: Flow): string {
    let out: string = '{"format":2,"version":10369,"nodes":[';
    for (let i = 0; i < flow.nodes.length; i++) {
      const n: GraphNode = flow.nodes[i];
      if (i > 0) {
        out += ',';
      }
      const def: NodeDef | undefined = Catalog.get(n.type);
      out += `{"id":"${Backend.esc(n.id)}","type":"${Backend.esc(n.type)}","x":${Math.round(n.x)},"y":${Math.round(n.y)},"w":${Math.round(n.w)}`;
      if (def !== undefined) {
        for (let k = 0; k < def.widgets.length; k++) {
          const w: WidgetDef = def.widgets[k];
          const value: string = n.get(def, w.name);
          out += `,"${Backend.esc(w.name)}":"${Backend.esc(value)}"`;
        }
      }
      out += ',"lines":{';
      let first: boolean = true;
      for (let k = 0; k < flow.edges.length; k++) {
        const e: GraphEdge = flow.edges[k];
        if (e.to !== n.id) {
          continue;
        }
        if (!first) {
          out += ',';
        }
        first = false;
        out += `"${Backend.esc(e.toPort)}":"${Backend.esc(e.from)}"`;
      }
      out += '}}';
    }
    out += '],"requires":[],"view":{"scale":1,"zoomLock":false,"panLock":false}}';
    return out;
  }

  /** POST /run and collect the SSE stream; downloads every image result. */
  static async run(s: Settings, flow: Flow, prompt: string, negative: string,
    onLog: (msg: string) => void, onResult: (item: ResultItem) => void): Promise<void> {
    const graph: string = Backend.exportFlow(flow);
    const body: string = `{"flow":"","graph":"${Backend.esc(graph)}","prompt":"${Backend.esc(prompt)}",` +
      `"negative":"${Backend.esc(negative)}","stream":false}`;
    onLog(`→ POST /run (${graph.length} B graph)`);
    const req: http.HttpRequest = http.createHttp();
    let text: string = '';
    try {
      const resp: http.HttpResponse = await req.request(`${Backend.base(s)}/run`, {
        method: http.RequestMethod.POST,
        header: Backend.headers(s),
        extraData: body,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 8000,
        readTimeout: 600000
      });
      text = resp.result as string;
      if (resp.responseCode !== 200 && resp.responseCode !== 204) {
        throw new Error(`HTTP ${resp.responseCode}: ${Backend.errorOf(text)}`);
      }
    } finally {
      req.destroy();
    }

    const lines: string[] = text.split('\n');
    let event: string = '';
    let data: string = '';
    let got: number = 0;
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i];
      if (line.startsWith('event:')) {
        event = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        data += line.substring(5).trim();
      } else if (line.length === 0) {
        if (data.length > 0) {
          got += await Backend.dispatch(s, event, data, onLog, onResult);
        }
        event = '';
        data = '';
      }
    }
    if (data.length > 0) {
      got += await Backend.dispatch(s, event, data, onLog, onResult);
    }
    if (got === 0) {
      onLog('后端没有返回图片结果（可能 flow 里没有 output 节点）');
    }
  }

  private static async dispatch(s: Settings, event: string, data: string,
    onLog: (msg: string) => void, onResult: (item: ResultItem) => void): Promise<number> {
    let v: JVal;
    try {
      v = Json.parse(data);
    } catch (e) {
      return 0;
    }
    if (event === 'error' || event === 'failed') {
      onLog(`后端错误: ${v.getString('error', v.getString('message', data.substring(0, 160)))}`);
      return 0;
    }
    if (event === 'warnings') {
      onLog('后端警告: ' + data.substring(0, 160));
      return 0;
    }
    if (event === 'start') {
      onLog('后端开始渲染…');
      return 0;
    }
    if (event !== 'results' && event !== 'done') {
      return 0;
    }
    let items: JVal[] = [];
    if (v.kind === 'array') {
      items = v.arr;
    } else {
      const inner: JVal[] = v.getArray('items');
      if (inner.length > 0) {
        items = inner;
      } else {
        items = v.getArray('results');
      }
    }
    let count: number = 0;
    for (let i = 0; i < items.length; i++) {
      const it: JVal = items[i];
      const url: string = it.getString('url', '');
      if (url.length === 0) {
        continue;
      }
      const full: string = url.startsWith('http') ? url : `${Backend.base(s)}${url}`;
      try {
        onLog(`← 下载结果 ${url}`);
        const bytes: ArrayBuffer = await Backend.getBytes(full, s);
        const pm: image.PixelMap = await ImageOps.decodeBuffer(bytes);
        const info: image.ImageInfo = pm.getImageInfoSync();
        const item: ResultItem = new ResultItem();
        item.id = `be-${Date.now()}-${i}`;
        item.title = it.getString('node', 'backend');
        item.nodeId = it.getString('node', '');
        item.pm = pm;
        item.w = info.size.width;
        item.h = info.size.height;
        item.at = 'backend';
        onResult(item);
        count++;
      } catch (e) {
        onLog(`下载失败 ${url}: ${(e as Error).message}`);
      }
    }
    return count;
  }
}
