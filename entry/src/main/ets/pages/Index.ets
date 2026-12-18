/**
 * Nightmare for HarmonyOS — canvas page (v2: smooth interaction + usability pass).
 *
 * Interaction model
 *  - Nodes are @Observed; each is a NodeCard (@ObjectLink). Dragging a node re-renders
 *    only that card; wires are redrawn imperatively on the Canvas. Pan / pinch change
 *    only the page-level view transform and redraw the Canvas — no graph rebuild.
 *  - Wires: tap an output port then tap an input port, OR drag from an output port
 *    directly onto an input port. Tap a connected input to disconnect. Tap empty
 *    canvas to cancel / deselect.
 *  - The canvas has + / − / fit controls; the inspector only appears while a node is
 *    selected.
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import { promptAction } from '@kit.ArkUI';
import { common, Want } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { image } from '@kit.ImageKit';
import { Backend } from '../model/Backend';
import { Catalog } from '../model/Catalog';
import { Engine } from '../model/Engine';
import { ImageOps } from '../model/ImageOps';
import { Store } from '../model/Store';
import { Tts } from '../model/Tts';
import {
  CARD_W, PORT_INSET, cardHeight, optionLabel, portLabel, portOffset, typeColor, widgetLabel
} from '../model/Layout';
import { NodeCard } from '../view/NodeCard';
import {
  Flow, GraphEdge, GraphNode, NodeDef, PortDef, ResultItem, Settings, WidgetDef
} from '../model/Types';

const TAG: string = 'NightmareHM';
const DOMAIN: number = 0x004E4D;

@Entry
@Component
struct Index {
  // ---- graph ---------------------------------------------------------------
  @State nodes: GraphNode[] = [];
  @State edges: GraphEdge[] = [];
  @State flowName: string = '未命名画布';
  @State selId: string = '';
  @State pendingPort: string = '';
  @State editSeq: number = 0;
  @State rev: number = 0;

  // ---- viewport ------------------------------------------------------------
  @State zoom: number = 0.95;
  @State panX: number = 40;
  @State panY: number = 46;
  @State canvasW: number = 900;
  @State canvasH: number = 560;
  private dragX: number = 0;
  private dragY: number = 0;
  private panStartX: number = 0;
  private panStartY: number = 0;
  private zoomStart: number = 1;
  private pinchPanX: number = 0;
  private pinchPanY: number = 0;
  private pinchCx: number = 0;
  private pinchCy: number = 0;
  // drag-a-wire state
  private wireStartX: number = 0;
  private wireStartY: number = 0;
  private wireX: number = 0;
  private wireY: number = 0;
  private wireActive: boolean = false;
  private layoutReady: boolean = false;
  private wantFit: boolean = true;

  // ---- panels --------------------------------------------------------------
  @State showPalette: boolean = true;
  @State showSettings: boolean = false;
  @State showFlows: boolean = false;
  @State showViewer: boolean = false;
  @State showBackendHelp: boolean = false;
  @State viewerIdx: number = 0;
  @State showBackendFlows: boolean = false;
  @State backendFlowIds: string[] = [];

  // ---- run -----------------------------------------------------------------
  @State running: boolean = false;
  @State logs: string[] = [];
  @State results: ResultItem[] = [];
  @State status: string = '就绪';
  /** Human readable backend info once /info succeeds, e.g. "nightmare 1.6.369 · 空闲". */
  @State backend: string = '';
  /** 'idle' | 'probing' | 'ok' | 'fail' — drives the top-bar mode chip and settings status. */
  @State backendState: string = 'idle';
  @State backendError: string = '';

  // ---- settings ------------------------------------------------------------
  @State settings: Settings = new Settings();
  @State hostDraft: string = '';
  @State portDraft: string = '8080';
  @State tokenDraft: string = '';
  @State saveNameDraft: string = '';

  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private ctxReady: boolean = false;
  private saveTimer: number = -1;
  private lastPortTouch: number = 0;

  // =======================================================================
  // lifecycle
  // =======================================================================

  aboutToAppear(): void {
    Store.init(getContext(this).filesDir);
    this.settings = Store.loadSettings();
    this.hostDraft = this.settings.backendHost;
    this.portDraft = `${this.settings.backendPort}`;
    this.tokenDraft = this.settings.backendToken;
    const last: Flow | undefined = Store.loadLast();
    if (last !== undefined && last.nodes.length > 0) {
      this.applyFlow(last, false);
      this.flowName = '上次的画布';
      this.status = `已恢复 / Restored ${last.nodes.length} 个节点`;
      this.repairImages();
    } else {
      this.applyFlow(this.demoFlow(), false);
      this.status = '示例画布：点 ▶ 运行试试（已内置示例图）';
      for (let i = 0; i < this.nodes.length; i++) {
        if (this.nodes[i].type === 'core.image') {
          this.useDemoImage(this.nodes[i]);
          break;
        }
      }
    }
    if (this.settings.useBackend && this.settings.backendHost.length > 0) {
      this.probeBackend();
    }
    this.hilog('page appear');
  }

  aboutToDisappear(): void {
    if (this.saveTimer >= 0) {
      clearTimeout(this.saveTimer);
      this.saveTimer = -1;
    }
    Store.saveLast(this.currentFlow());
    Tts.shutdown();
  }

  private hilog(msg: string): void {
    hilog.info(DOMAIN, TAG, '%{public}s', msg);
  }

  private accent(): string {
    const list: string[] = Settings.accents;
    const i: number = this.settings.accent;
    return list[(i >= 0 && i < list.length) ? i : 0];
  }

  // =======================================================================
  // graph model helpers
  // =======================================================================

  private demoFlow(): Flow {
    const f: Flow = new Flow();
    f.nodes.push(new GraphNode('n1', 'core.image', 40, 90));
    f.nodes.push(new GraphNode('n2', 'image.resize', 330, 90));
    f.nodes.push(new GraphNode('n3', 'image.adjust', 620, 90));
    f.nodes.push(new GraphNode('n4', 'core.output', 910, 90));
    f.edges.push(new GraphEdge('n1', 'image', 'n2', 'image'));
    f.edges.push(new GraphEdge('n2', 'image', 'n3', 'image'));
    f.edges.push(new GraphEdge('n3', 'image', 'n4', 'image'));
    return f;
  }

  private currentFlow(): Flow {
    const f: Flow = new Flow();
    f.nodes = this.nodes;
    f.edges = this.edges;
    f.name = this.flowName;
    return f;
  }

  private applyFlow(f: Flow, fit: boolean): void {
    const ns: GraphNode[] = f.nodes.slice();
    for (let i = 0; i < ns.length; i++) {
      ns[i].runState = '';
      // Migration (hm6): the old demo flow shipped with an English sample prompt prefilled
      // ("a lovely cat holding a sign that says Nightmare"). Clear it so the box shows the
      // Chinese example placeholder instead of a mysterious English sentence.
      if (ns[i].type === 'core.prompt') {
        const pdef: NodeDef | undefined = Catalog.get(ns[i].type);
        if (pdef !== undefined && ns[i].get(pdef, 'prompt') === 'a lovely cat holding a sign that says Nightmare') {
          ns[i].set('prompt', '');
        }
      }
    }
    this.nodes = ns;
    this.edges = f.edges.slice();
    this.selId = '';
    this.pendingPort = '';
    this.wireActive = false;
    this.results = [];
    this.zoom = 0.95;
    this.panX = 42;
    this.panY = 52;
    if (fit && this.layoutReady) {
      this.wantFit = false;
      this.fitView();
    } else if (fit) {
      this.wantFit = true;
    }
    this.drawGraph();
  }

  private nodeById(id: string): GraphNode | undefined {
    for (let i = 0; i < this.nodes.length; i++) {
      if (this.nodes[i].id === id) {
        return this.nodes[i];
      }
    }
    return undefined;
  }

  private hasNode(id: string): boolean {
    return this.nodeById(id) !== undefined;
  }

  /** After restoring a saved canvas, make sure image inputs still exist on disk. */
  private repairImages(): void {
    for (let i = 0; i < this.nodes.length; i++) {
      const n: GraphNode = this.nodes[i];
      if (n.type !== 'core.image') {
        continue;
      }
      const def: NodeDef | undefined = Catalog.get(n.type);
      if (def === undefined) {
        continue;
      }
      const p: string = n.get(def, 'path');
      if (p.length === 0) {
        continue;
      }
      let exists: boolean = false;
      try {
        exists = fileIo.accessSync(p);
      } catch (e) {
        exists = false;
      }
      if (!exists) {
        if (p.endsWith('demo.png')) {
          // the bundled demo picture lives in rawfile — copy it back into the sandbox
          this.useDemoImage(n);
        } else {
          n.set('path', '');
        }
      }
    }
  }

  private selectedNode(): GraphNode | undefined {
    return this.nodeById(this.selId);
  }

  private nextId(): string {
    let max: number = 0;
    for (let i = 0; i < this.nodes.length; i++) {
      const id: string = this.nodes[i].id;
      if (id.startsWith('n')) {
        const n: number = parseInt(id.substring(1));
        if (!isNaN(n) && n > max) {
          max = n;
        }
      }
    }
    return `n${max + 1}`;
  }

  private touch(): void {
    this.editSeq++;
    this.rev++;
  }

  private saveSoon(): void {
    if (this.saveTimer >= 0) {
      clearTimeout(this.saveTimer);
    }
    this.saveTimer = setTimeout(() => {
      this.saveTimer = -1;
      Store.saveLast(this.currentFlow());
    }, 700);
  }

  // =======================================================================
  // mutations
  // =======================================================================

  private addNode(def: NodeDef): void {
    const id: string = this.nextId();
    const cx: number = (this.canvasW / 2 - this.panX) / this.zoom - CARD_W / 2;
    const cy: number = (this.canvasH / 2 - this.panY) / this.zoom - 70;
    let x: number = Math.round(cx);
    let y: number = Math.round(cy);
    const h: number = cardHeight(def);
    for (let attempt = 0; attempt < 10; attempt++) {
      let clash: boolean = false;
      for (let i = 0; i < this.nodes.length; i++) {
        const n: GraphNode = this.nodes[i];
        if (Math.abs(n.x - x) < CARD_W - 20 && Math.abs(n.y - y) < h + 6) {
          clash = true;
          break;
        }
      }
      if (!clash) {
        break;
      }
      x += 34;
      y += 30;
    }
    const node: GraphNode = new GraphNode(id, def.type, x, y);
    const next: GraphNode[] = this.nodes.slice();
    next.push(node);
    this.nodes = next;
    this.selId = id;
    this.pendingPort = '';
    this.touch();
    this.drawGraph();
    this.saveSoon();
    this.status = `已添加「${def.title}」——在右侧调参数`;
  }

  private deleteNode(id: string): void {
    const kept: GraphNode[] = [];
    for (let i = 0; i < this.nodes.length; i++) {
      if (this.nodes[i].id !== id) {
        kept.push(this.nodes[i]);
      }
    }
    const kel: GraphEdge[] = [];
    for (let i = 0; i < this.edges.length; i++) {
      const e: GraphEdge = this.edges[i];
      if (e.from !== id && e.to !== id) {
        kel.push(e);
      }
    }
    this.nodes = kept;
    this.edges = kel;
    if (this.selId === id) {
      this.selId = '';
    }
    if (this.pendingPort.startsWith(`${id}:`)) {
      this.pendingPort = '';
      this.wireActive = false;
    }
    this.touch();
    this.drawGraph();
    this.saveSoon();
    this.status = '已删除节点';
  }

  private connect(fromId: string, fromPort: string, toId: string, toPort: string): void {
    if (fromId === toId) {
      this.status = '不能把节点连到自己';
      return;
    }
    const next: GraphEdge[] = [];
    for (let i = 0; i < this.edges.length; i++) {
      const e: GraphEdge = this.edges[i];
      if (e.to === toId && e.toPort === toPort) {
        continue;
      }
      next.push(e);
    }
    next.push(new GraphEdge(fromId, fromPort, toId, toPort));
    this.edges = next;
    this.pendingPort = '';
    this.wireActive = false;
    this.touch();
    this.drawGraph();
    this.saveSoon();
      this.status = `已连接 / Linked ${fromId}·${portLabel(fromPort)} → ${toId}·${portLabel(toPort)}`;
  }

  private disconnect(toId: string, toPort: string): void {
    const kept: GraphEdge[] = [];
    for (let i = 0; i < this.edges.length; i++) {
      const e: GraphEdge = this.edges[i];
      if (!(e.to === toId && e.toPort === toPort)) {
        kept.push(e);
      }
    }
    this.edges = kept;
    this.touch();
    this.drawGraph();
    this.saveSoon();
      this.status = '已断开连线 / Disconnected';
  }

  private cancelPending(): void {
    this.pendingPort = '';
    this.wireActive = false;
      this.status = '已取消连线 / Cancelled';
    this.drawGraph();
  }

  private onCanvasTap(): void {
    if (this.pendingPort.length > 0) {
      this.cancelPending();
      return;
    }
    if (this.selId.length > 0) {
      this.selId = '';
      this.drawGraph();
    }
  }

  private portTap(id: string, port: string, isInput: boolean): void {
    const key: string = `${id}:${port}`;
    if (this.lastPortTouch > 0 && Date.now() - this.lastPortTouch < 50) {
      return;
    }
    if (!isInput) {
      if (this.pendingPort === key) {
        this.cancelPending();
      } else {
        this.pendingPort = key;
        this.wireActive = false;
        this.status = `已选输出 / Output ${id}·${portLabel(port)}：点一个输入端口，或直接拖到输入端口`;
        this.drawGraph();
      }
      return;
    }
    if (this.pendingPort.length > 0) {
      const idx: number = this.pendingPort.indexOf(':');
      const fromId: string = this.pendingPort.substring(0, idx);
      const fromPort: string = this.pendingPort.substring(idx + 1);
      if (fromId === id) {
        this.status = '不能把节点连到自己';
        return;
      }
      this.connect(fromId, fromPort, id, port);
      return;
    }
    let connected: boolean = false;
    for (let i = 0; i < this.edges.length; i++) {
      const e: GraphEdge = this.edges[i];
      if (e.to === id && e.toPort === port) {
        connected = true;
        break;
      }
    }
    if (connected) {
      this.disconnect(id, port);
    } else {
      this.status = '先点一个输出端口（右侧 ●），或直接从输出端口拖到这里 / Pick an output first';
    }
  }

  private portDragStart(id: string, port: string): void {
    const node: GraphNode | undefined = this.nodeById(id);
    if (node === undefined) {
      return;
    }
    this.pendingPort = `${id}:${port}`;
    const p: number[] = this.portPoint(node, port, false);
    this.wireStartX = p[0];
    this.wireStartY = p[1];
    this.wireX = p[0];
    this.wireY = p[1];
    this.wireActive = true;
    this.status = `从 ${id}·${portLabel(port)} 拖到目标输入端口…`;
    this.drawGraph();
  }

  private portDragMove(dx: number, dy: number): void {
    if (!this.wireActive) {
      return;
    }
    this.wireX = this.wireStartX + dx;
    this.wireY = this.wireStartY + dy;
    this.drawGraph();
  }

  private portDragEnd(dx: number, dy: number): void {
    if (!this.wireActive) {
      return;
    }
    const x: number = this.wireStartX + dx;
    const y: number = this.wireStartY + dy;
    this.wireActive = false;
    const targetId: string = this.hitInput(x, y);
    if (targetId.length > 0 && this.pendingPort.length > 0) {
      const idx: number = this.pendingPort.indexOf(':');
      const fromId: string = this.pendingPort.substring(0, idx);
      const fromPort: string = this.pendingPort.substring(idx + 1);
      const tIdx: number = targetId.indexOf(':');
      const toId: string = targetId.substring(0, tIdx);
      const toPort: string = targetId.substring(tIdx + 1);
      this.connect(fromId, fromPort, toId, toPort);
      return;
    }
    this.pendingPort = '';
    this.status = '松手位置没有输入端口，连线已取消';
    this.drawGraph();
  }

  private portDragCancel(): void {
    this.wireActive = false;
    this.pendingPort = '';
    this.drawGraph();
  }

  private hitInput(x: number, y: number): string {
    let best: string = '';
    let bestD: number = 90 * 90;
    for (let i = 0; i < this.nodes.length; i++) {
      const n: GraphNode = this.nodes[i];
      const def: NodeDef | undefined = Catalog.get(n.type);
      if (def === undefined || def.inputs.length === 0) {
        continue;
      }
      for (let k = 0; k < def.inputs.length; k++) {
        const p: PortDef = def.inputs[k];
        const ax: number = this.panX + this.zoom * (n.x + PORT_INSET);
        const ay: number = this.panY + this.zoom * (n.y + portOffset(def, p.name, true));
        const d: number = (ax - x) * (ax - x) + (ay - y) * (ay - y);
        if (d < bestD) {
          bestD = d;
          best = `${n.id}:${p.name}`;
        }
      }
    }
    return best;
  }

  // =======================================================================
  // viewport
  // =======================================================================

  private zoomBy(factor: number): void {
    const z: number = Math.max(0.35, Math.min(2.2, this.zoom * factor));
    const r: number = z / this.zoom;
    const cx: number = this.canvasW / 2;
    const cy: number = this.canvasH / 2;
    this.panX = cx - (cx - this.panX) * r;
    this.panY = cy - (cy - this.panY) * r;
    this.zoom = z;
    this.drawGraph();
    this.saveSoon();
  }

  private fitView(): void {
    if (this.nodes.length === 0) {
      this.zoom = 0.95;
      this.panX = 42;
      this.panY = 52;
      this.drawGraph();
      return;
    }
    let minX: number = 100000;
    let minY: number = 100000;
    let maxX: number = -100000;
    let maxY: number = -100000;
    for (let i = 0; i < this.nodes.length; i++) {
      const n: GraphNode = this.nodes[i];
      const def: NodeDef | undefined = Catalog.get(n.type);
      const h: number = def === undefined ? 120 : cardHeight(def);
      minX = Math.min(minX, n.x);
      minY = Math.min(minY, n.y);
      maxX = Math.max(maxX, n.x + CARD_W);
      maxY = Math.max(maxY, n.y + h);
    }
    const pad: number = 64;
    const bw: number = Math.max(120, maxX - minX);
    const bh: number = Math.max(80, maxY - minY);
    const availW: number = Math.max(200, this.canvasW - pad * 2);
    const availH: number = Math.max(150, this.canvasH - pad * 2 - 30);
    let z: number = Math.min(availW / bw, availH / bh);
    z = Math.max(0.4, Math.min(1.3, z));
    this.zoom = z;
    this.panX = (this.canvasW - bw * z) / 2 - minX * z;
    this.panY = (this.canvasH - 30 - bh * z) / 2 - minY * z;
    this.drawGraph();
    this.saveSoon();
  }

  private portPoint(node: GraphNode, port: string, isInput: boolean): number[] {
    const def: NodeDef | undefined = Catalog.get(node.type);
    if (def === undefined) {
      return [0, 0];
    }
    const off: number = portOffset(def, port, isInput);
    const sx: number = this.panX + this.zoom * node.x;
    const sy: number = this.panY + this.zoom * node.y;
    if (isInput) {
      return [sx + this.zoom * PORT_INSET, sy + this.zoom * off];
    }
    return [sx + this.zoom * (CARD_W - PORT_INSET), sy + this.zoom * off];
  }

  // =======================================================================
  // canvas painting
  // =======================================================================

  private drawGraph(): void {
    if (!this.ctxReady) {
      return;
    }
    const c: CanvasRenderingContext2D = this.ctx;
    const w: number = this.canvasW;
    const h: number = this.canvasH;
    c.clearRect(0, 0, w, h);

    // sparse grid — a handful of lines, much cheaper than a dot field
    const grid: number = 48 * this.zoom;
    if (grid > 12) {
      c.strokeStyle = '#141B31';
      c.lineWidth = 1;
      const ox: number = ((this.panX % grid) + grid) % grid;
      const oy: number = ((this.panY % grid) + grid) % grid;
      c.beginPath();
      for (let x = ox; x < w; x += grid) {
        c.moveTo(x, 0);
        c.lineTo(x, h);
      }
      for (let y = oy; y < h; y += grid) {
        c.moveTo(0, y);
        c.lineTo(w, y);
      }
      c.stroke();
    }

    // wires
    for (let i = 0; i < this.edges.length; i++) {
      const e: GraphEdge = this.edges[i];
      const from: GraphNode | undefined = this.nodeById(e.from);
      const to: GraphNode | undefined = this.nodeById(e.to);
      if (from === undefined || to === undefined) {
        continue;
      }
      const fromDef: NodeDef | undefined = Catalog.get(from.type);
      const toDef: NodeDef | undefined = Catalog.get(to.type);
      if (fromDef === undefined || toDef === undefined) {
        continue;
      }
      const p0: number[] = this.portPoint(from, e.fromPort, false);
      const p1: number[] = this.portPoint(to, e.toPort, true);
      const dx: number = Math.max(36, Math.abs(p1[0] - p0[0]) * 0.5);
      let color: string = '#5A6790';
      for (let k = 0; k < fromDef.outputs.length; k++) {
        if (fromDef.outputs[k].name === e.fromPort) {
          color = typeColor(fromDef.outputs[k].type);
        }
      }
      const hi: boolean = this.selId.length > 0 && (e.from === this.selId || e.to === this.selId);
      c.strokeStyle = hi ? this.accent() : color;
      c.lineWidth = hi ? 3 : 2;
      c.beginPath();
      c.moveTo(p0[0], p0[1]);
      c.bezierCurveTo(p0[0] + dx, p0[1], p1[0] - dx, p1[1], p1[0], p1[1]);
      c.stroke();
      c.fillStyle = hi ? this.accent() : color;
      c.beginPath();
      c.arc(p0[0], p0[1], 4, 0, Math.PI * 2);
      c.fill();
      c.beginPath();
      c.arc(p1[0], p1[1], 4, 0, Math.PI * 2);
      c.fill();
    }

    // wire being dragged
    if (this.wireActive && this.pendingPort.length > 0) {
      const idx: number = this.pendingPort.indexOf(':');
      const fromId: string = this.pendingPort.substring(0, idx);
      const fromPort: string = this.pendingPort.substring(idx + 1);
      const from: GraphNode | undefined = this.nodeById(fromId);
      if (from !== undefined) {
        const p0: number[] = this.portPoint(from, fromPort, false);
        const dx: number = Math.max(36, Math.abs(this.wireX - p0[0]) * 0.5);
        c.strokeStyle = this.accent();
        c.lineWidth = 2.5;
        c.setLineDash([7, 6]);
        c.beginPath();
        c.moveTo(p0[0], p0[1]);
        c.bezierCurveTo(p0[0] + dx, p0[1], this.wireX - dx, this.wireY, this.wireX, this.wireY);
        c.stroke();
        c.setLineDash([]);
        c.fillStyle = this.accent();
        c.beginPath();
        c.arc(this.wireX, this.wireY, 5, 0, Math.PI * 2);
        c.fill();
      }
    }
  }

  // =======================================================================
  // pick / save / backend
  // =======================================================================

  private async pickImage(node: GraphNode): Promise<void> {
    try {
      const opt: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opt.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opt.maxSelectNumber = 1;
      const pickerInst: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const res: photoAccessHelper.PhotoSelectResult = await pickerInst.select(opt);
      if (res.photoUris.length === 0) {
        return;
      }
      const uri: string = res.photoUris[0];
      const inputsDir: string = `${getContext(this).filesDir}/inputs`;
      if (!fileIo.accessSync(inputsDir)) {
        fileIo.mkdirSync(inputsDir, true);
      }
      const dst: string = `${inputsDir}/${Date.now()}.img`;
      const srcFile: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const st: fileIo.Stat = fileIo.statSync(srcFile.fd);
      const buf: ArrayBuffer = new ArrayBuffer(st.size);
      fileIo.readSync(srcFile.fd, buf);
      fileIo.closeSync(srcFile);
      const out: fileIo.File = fileIo.openSync(dst,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(out.fd, buf);
      fileIo.closeSync(out);
      node.set('path', dst);
      this.selId = node.id;
      this.touch();
      this.saveSoon();
      this.status = '图片已导入，点 ▶ 运行';
    } catch (e) {
      this.status = `选图失败: ${(e as Error).message}`;
    }
  }

  private async useDemoImage(node: GraphNode): Promise<void> {
    try {
      const dir: string = `${getContext(this).filesDir}/inputs`;
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir, true);
      }
      const dst: string = `${dir}/demo.png`;
      if (!fileIo.accessSync(dst)) {
        const bytes: Uint8Array = getContext(this).resourceManager.getRawFileContentSync('demo.png');
        const f: fileIo.File = fileIo.openSync(dst,
          fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
        fileIo.writeSync(f.fd, bytes.buffer as ArrayBuffer);
        fileIo.closeSync(f);
      }
      node.set('path', dst);
      this.touch();
      this.saveSoon();
      this.status = '已载入示例图片';
    } catch (e) {
      this.status = `示例图载入失败: ${(e as Error).message}`;
    }
  }

  private async saveToGallery(): Promise<void> {
    if (this.viewerIdx < 0 || this.viewerIdx >= this.results.length) {
      return;
    }
    const item: ResultItem = this.results[this.viewerIdx];
    if (item.path.length === 0) {
      promptAction.showToast({ message: '这张结果还没落盘，先重新运行一次' });
      return;
    }
    try {
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(getContext(this));
      const uri: string = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'png');
      const srcFile: fileIo.File = fileIo.openSync(item.path, fileIo.OpenMode.READ_ONLY);
      const dstFile: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      const st: fileIo.Stat = fileIo.statSync(srcFile.fd);
      const buf: ArrayBuffer = new ArrayBuffer(st.size);
      fileIo.readSync(srcFile.fd, buf);
      fileIo.writeSync(dstFile.fd, buf);
      fileIo.closeSync(srcFile);
      fileIo.closeSync(dstFile);
      promptAction.showToast({ message: '已保存到相册' });
    } catch (e) {
      promptAction.showToast({ message: `保存失败: ${(e as Error).message}` });
    }
  }

  private openUpstream(): void {
    try {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const want: Want = {
        action: 'ohos.want.action.viewData',
        uri: 'https://github.com/AbrahamPaulJ/nightmare-mobile',
        entities: ['entity.system.browsable']
      };
      ctx.startAbility(want).catch((err: Error) => {
        promptAction.showToast({ message: `无法打开浏览器: ${err.message}` });
      });
    } catch (e) {
      promptAction.showToast({ message: `无法打开浏览器: ${(e as Error).message}` });
    }
  }

  private openPortRepo(): void {
    try {
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
      const want: Want = {
        action: 'ohos.want.action.viewData',
        uri: 'https://github.com/WenYang1108/unofficial-nightmare-mobile-harmonyos',
        entities: ['entity.system.browsable']
      };
      ctx.startAbility(want).catch((err: Error) => {
        promptAction.showToast({ message: `无法打开浏览器: ${err.message}` });
      });
    } catch (e) {
      promptAction.showToast({ message: `无法打开浏览器: ${(e as Error).message}` });
    }
  }

  private async probeBackend(): Promise<void> {
    // Be forgiving: accept "http://ip:port/", "ip:port", or a bare host in the address box,
    // and strip an accidental "Bearer " prefix from the token.
    let h: string = this.hostDraft.trim();
    if (h.startsWith('http://')) {
      h = h.substring(7);
    }
    if (h.startsWith('https://')) {
      h = h.substring(8);
    }
    while (h.endsWith('/')) {
      h = h.substring(0, h.length - 1);
    }
    let p: number = parseInt(this.portDraft.trim());
    if (isNaN(p) || p <= 0) {
      p = 8080;
    }
    const colon: number = h.indexOf(':');
    if (colon > 0) {
      const p2: number = parseInt(h.substring(colon + 1));
      if (!isNaN(p2) && p2 > 0) {
        p = p2;
        h = h.substring(0, colon);
      }
    }
    let tok: string = this.tokenDraft.trim();
    if (tok.toLowerCase().startsWith('bearer ')) {
      tok = tok.substring(7).trim();
    }
    this.hostDraft = h;
    this.portDraft = `${p}`;
    this.tokenDraft = tok;
    this.settings.backendHost = h;
    this.settings.backendPort = p;
    this.settings.backendToken = tok;
    this.backendState = 'idle';
    this.backendError = '';
    if (this.settings.backendHost.length === 0) {
      this.backendError = '还没填后端地址';
      this.log('测试连接：还没填后端地址（地址 = 骁龙设备的局域网 IP，可粘贴 ip:端口）');
      return;
    }
    this.backendState = 'probing';
    try {
      const info: string = await Backend.info(this.settings);
      this.backend = info;
      this.backendState = 'ok';
      this.backendError = '';
      this.log(`后端在线: ${info}`);
      Store.saveSettings(this.settings);
    } catch (e) {
      const raw: string = (e as Error).message;
      const low: string = raw.toLowerCase();
      let hint: string = '';
      if (low.indexOf('401') >= 0 || low.indexOf('token') >= 0) {
        hint = 'Token 不对，或原版 App 的 API 开关没开（原版：设置 → API）';
      } else if (low.indexOf('404') >= 0) {
        hint = '端口通了但路径不对——确认这是原版 App「设置 → API」显示的端口，不是 8189';
      } else if (low.indexOf('timeout') >= 0 || low.indexOf('超时') >= 0 || low.indexOf('connect') >= 0 ||
        low.indexOf('econn') >= 0 || low.indexOf('ehost') >= 0 || low.indexOf('unreach') >= 0 ||
        low.indexOf('refused') >= 0) {
        hint = '连不上：确认同一 Wi-Fi、IP/端口正确、原版 App 没被后台杀掉（点「后端接入说明」看步骤）';
      }
      this.backendState = 'fail';
      this.backendError = hint.length > 0 ? hint : raw;
      this.log(`后端连接失败: ${raw}${hint.length > 0 ? ' | ' + hint : ''}`);
    }
  }

  /** Switch between local rendering (offline image nodes) and backend rendering. */
  private setMode(useBackend: boolean): void {
    if (this.settings.useBackend === useBackend) {
      return;
    }
    this.settings.useBackend = useBackend;
    Store.saveSettings(this.settings);
    this.backendState = 'idle';
    this.backendError = '';
    if (useBackend) {
      if (this.settings.backendHost.length > 0) {
        this.probeBackend();
      }
    } else {
      this.status = '已切到本地渲染（离线图像节点，不需要后端）';
    }
  }

  /**
   * Top-bar mode chip. It always tells the truth about the current mode:
   *   local mode        -> "本地模式" (not an error: the app works offline)
   *   backend, no host  -> "后端未配置"
   *   backend, probing  -> "后端检测中…"
   *   backend, online   -> "后端在线 · nightmare 1.6.369 · 空闲"
   *   backend, offline  -> "后端未连接"
   */
  private chipText(): string {
    if (!this.settings.useBackend) {
      return '本地模式 / Local';
    }
    if (this.settings.backendHost.length === 0) {
      return '后端未配置 / Not set';
    }
    if (this.backendState === 'probing') {
      return '后端检测中… / Checking';
    }
    if (this.backendState === 'ok') {
      return `后端在线 / Online · ${this.backend}`;
    }
    if (this.backendState === 'fail') {
      return '后端未连接 / Offline';
    }
    return '后端未检测 / Untested';
  }

  private chipColor(): string {
    if (!this.settings.useBackend) {
      return '#8A94B8';
    }
    if (this.backendState === 'ok') {
      return '#2BD9A8';
    }
    if (this.backendState === 'fail' || this.settings.backendHost.length === 0) {
      return '#FF7A5C';
    }
    return '#8A94B8';
  }

  private backendStatusText(): string {
    if (!this.settings.useBackend) {
      return '当前：本地渲染 / Current: Local · 离线可用（扩散/超分/图像描述等模型节点需要「后端渲染 / Backend」）';
    }
    if (this.settings.backendHost.length === 0) {
      return '当前：后端渲染 / Current: Backend · 还没填后端地址（填骁龙设备 IP + 端口 + Token，再点「测试连接 / Test」）';
    }
    if (this.backendState === 'probing') {
      return '正在检测后端… / Checking backend…';
    }
    if (this.backendState === 'ok') {
      return `后端在线 / Online：${this.backend}`;
    }
    if (this.backendState === 'fail') {
      return `后端未连接 / Offline：${this.backendError}`;
    }
    return '当前：后端渲染 / Current: Backend · 尚未检测（点「测试连接 / Test」）';
  }

  private async loadBackendFlows(): Promise<void> {
    try {
      this.backendFlowIds = await Backend.flows(this.settings);
      this.showBackendFlows = true;
    } catch (e) {
      promptAction.showToast({ message: `拉取失败: ${(e as Error).message}` });
    }
  }

  private async importBackendFlow(id: string): Promise<void> {
    try {
      const f: Flow = await Backend.loadFlow(this.settings, id);
      this.flowName = id;
      this.showBackendFlows = false;
      this.showFlows = false;
      this.applyFlow(f, true);
      this.status = `已载入后端画布 ${id}（${f.nodes.length} 节点）`;
    } catch (e) {
      promptAction.showToast({ message: `载入失败: ${(e as Error).message}` });
    }
  }

  private saveCurrentFlow(): void {
    const name: string = this.saveNameDraft.trim().length > 0 ? this.saveNameDraft.trim() : this.flowName;
    if (Store.saveFlow(this.currentFlow(), name)) {
      this.flowName = name;
      this.status = `已保存画布「${name}」`;
    } else {
      this.status = '保存失败';
    }
  }

  private loadFlowByName(name: string): void {
    const f: Flow | undefined = Store.loadFlow(name);
    if (f !== undefined) {
      this.flowName = name;
      this.showFlows = false;
      this.applyFlow(f, true);
      this.status = `已打开画布「${name}」`;
    } else {
      this.status = '打开失败';
    }
  }

  // =======================================================================
  // run
  // =======================================================================

  private log(msg: string): void {
    const line: string = `${Engine.timeString()}  ${msg}`;
    const next: string[] = this.logs.slice();
    next.push(line);
    while (next.length > 120) {
      next.shift();
    }
    this.logs = next;
    this.status = msg;
    this.hilog(msg);
  }

  private promptText(): string {
    for (let i = 0; i < this.nodes.length; i++) {
      const n: GraphNode = this.nodes[i];
      if (n.type === 'core.prompt') {
        const def: NodeDef | undefined = Catalog.get(n.type);
        if (def !== undefined) {
          return n.get(def, 'prompt');
        }
      }
    }
    return '';
  }

  private negativeText(): string {
    for (let i = 0; i < this.nodes.length; i++) {
      const n: GraphNode = this.nodes[i];
      if (n.type === 'core.prompt') {
        const def: NodeDef | undefined = Catalog.get(n.type);
        if (def !== undefined) {
          return n.get(def, 'negative');
        }
      }
    }
    return '';
  }

  /**
   * Backend mode sends the whole canvas to the original app, which only understands its own
   * node types. Return a warning when the canvas contains local-only or custom-typed nodes.
   */
  private backendWarning(): string {
    const localNames: string[] = [];
    let custom: boolean = false;
    for (let i = 0; i < this.nodes.length; i++) {
      const n: GraphNode = this.nodes[i];
      if (n.type === 'core.prompt' || n.type === 'core.image' || n.type === 'core.output') {
        continue;
      }
      const def: NodeDef | undefined = Catalog.get(n.type);
      if (def === undefined) {
        continue;
      }
      if (def.tier === 0) {
        localNames.push(def.title);
      } else if (n.type === 'sd.sample' || n.type === 'vl.describe') {
        custom = true;
      }
    }
    let msg: string = '';
    if (localNames.length > 0) {
      msg += `提示：画布里有本地节点（${localNames.join('、')}），原版后端不认识这些类型，可能报错；后端模式建议先「从后端载入画布」。`;
    }
    if (custom) {
      msg += (msg.length > 0 ? ' ' : '') + '提示：sd.sample / vl.describe 是本移植自定义类型，原版是否接受未验证，建议从后端载入画布后运行。';
    }
    return msg;
  }

  private markAll(state: string): void {
    for (let i = 0; i < this.nodes.length; i++) {
      this.nodes[i].runState = state;
    }
  }

  private async runFlow(): Promise<void> {
    if (this.running) {
      return;
    }
    if (this.nodes.length === 0) {
      promptAction.showToast({ message: '画布是空的，先从左侧加个节点' });
      return;
    }
    this.running = true;
    this.results = [];
    this.logs = [];
    this.showViewer = false;
    this.markAll('');
    this.rev++;
    this.status = '开始运行… / Running…';
    try {
      if (this.settings.useBackend) {
        if (this.settings.backendHost.length === 0) {
          throw new Error('当前是「后端渲染」但还没填后端地址：设置 → 后端连接，或看「后端接入说明」');
        }
        const warn: string = this.backendWarning();
        if (warn.length > 0) {
          this.log(warn);
          promptAction.showToast({ message: '后端模式：画布里有本地/自定义节点，原版可能不识别（详见日志）', duration: 3500 });
        }
        this.log('后端渲染 / Backend（原版 Nightmare）…');
        await Backend.run(this.settings, this.currentFlow(), this.promptText(), this.negativeText(),
          (m: string) => {
            this.log(m);
          },
          (item: ResultItem) => {
            this.pushResult(item);
          });
      } else {
        this.log('本地渲染 / Local（设备端像素管线）…');
        await Engine.run(this.currentFlow(), getContext(this).filesDir,
          (m: string) => {
            this.log(m);
          },
          (item: ResultItem) => {
            this.pushResult(item);
          },
          (nodeId: string, st: string) => {
            const n: GraphNode | undefined = this.nodeById(nodeId);
            if (n !== undefined) {
              n.runState = st;
            }
          });
      }
      this.log(this.results.length > 0 ? `完成 / Done · 共 ${this.results.length} 张结果` : '完成 / Done，但没有输出节点');
      if (this.results.length > 0) {
        promptAction.showToast({ message: `完成 / Done，共 ${this.results.length} 张结果` });
      }
    } catch (e) {
      this.log(`失败: ${(e as Error).message}`);
      promptAction.showToast({ message: `运行失败：${(e as Error).message}` });
    } finally {
      this.running = false;
      Store.saveLast(this.currentFlow());
      this.rev++;
    }
  }

  private pushResult(item: ResultItem): void {
    const next: ResultItem[] = this.results.slice();
    next.push(item);
    this.results = next;
  }

  // =======================================================================
  // builders: top bar + palette
  // =======================================================================

  @Builder
  topBar() {
    Row({ space: 10 }) {
      Column({ space: 0 }) {
        Text('Nightmare')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
        Text(`非官方鸿蒙移植 / Unofficial port · ${this.nodes.length} 节点`)
          .fontSize(11)
          .fontColor('#7E8AB8')
      }
      .alignItems(HorizontalAlign.Start)

      Text(this.chipText())
        .fontSize(12)
        .fontColor(this.chipColor())
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor('#141A31')
        .borderRadius(10)
        .onClick(() => {
          this.showSettings = true;
        })

      Blank()

      Button(this.running ? '运行中… / Running' : (this.settings.useBackend ? '▶ 后端运行 / Run' : '▶ 运行 / Run'))
        .fontSize(14)
        .height(40)
        .padding({ left: 18, right: 18 })
        .fontColor('#0B0F1E')
        .backgroundColor(this.accent())
        .enabled(!this.running)
        .onClick(() => {
          this.runFlow();
        })
      Button('适应 / Fit')
        .fontSize(13)
        .height(40)
        .backgroundColor('#1C2440')
        .onClick(() => {
          this.fitView();
        })
      Button('保存 / Save')
        .fontSize(13)
        .height(40)
        .backgroundColor('#1C2440')
        .onClick(() => {
          this.showFlows = true;
        })
      Button(this.showPalette ? '收起 / Hide' : '节点库 / Nodes')
        .fontSize(13)
        .height(40)
        .backgroundColor('#1C2440')
        .onClick(() => {
          this.showPalette = !this.showPalette;
          setTimeout(() => {
            this.panY = this.panY;
            this.drawGraph();
          }, 80);
        })
      Button('设置 / Settings')
        .fontSize(13)
        .height(40)
        .backgroundColor('#1C2440')
        .onClick(() => {
          this.showSettings = true;
        })
    }
    .width('100%')
    .height(62)
    .padding({ left: 18, right: 18 })
    .backgroundColor('#0B0F1E')
    .border({ width: { bottom: 1 }, color: '#161D35' })
  }

  @Builder
  palettePanel() {
    Column({ space: 8 }) {
      Text('节点库 / Nodes')
        .fontSize(13)
        .fontColor('#8A94B8')
        .width('100%')
        .padding({ left: 6, top: 2 })
      Scroll() {
        Column({ space: 12 }) {
          ForEach(Catalog.categories(), (cat: string) => {
            Column({ space: 5 }) {
              Text(cat)
                .fontSize(11)
                .fontColor('#66739C')
                .width('100%')
                .padding({ left: 6 })
              ForEach(Catalog.of(cat), (def: NodeDef) => {
                Row({ space: 8 }) {
                  Text(def.tier === 1 ? '◆' : '●')
                    .fontSize(11)
                    .fontColor(def.tier === 1 ? '#FF7A5C' : '#2BD9A8')
                  Column({ space: 1 }) {
                    Text(def.title)
                      .fontSize(14)
                      .fontColor('#E2E7F8')
                    Text(def.desc)
                      .fontSize(10)
                      .fontColor('#5F6B92')
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 10, right: 10, top: 9, bottom: 9 })
                .backgroundColor('#141A31')
                .borderRadius(10)
                .onClick(() => {
                  this.addNode(def);
                })
              }, (def: NodeDef) => def.type)
            }
          }, (cat: string) => cat)
        }
        .width('100%')
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
          Text('◆ 需要「后端渲染 / Backend」（骁龙设备上的原版 Nightmare）')
        .fontSize(10)
        .fontColor('#4E5878')
        .width('100%')
        .padding({ left: 6 })
    }
    .width(214)
    .height('100%')
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .backgroundColor('#0E1327')
    .border({ width: { right: 1 }, color: '#161D35' })
  }

  // =======================================================================
  // builders: canvas
  // =======================================================================

  @Builder
  canvasLayer() {
    Stack({ alignContent: Alignment.TopStart }) {
      Canvas(this.ctx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.ctxReady = true;
          this.drawGraph();
        })
        .onAreaChange((oldArea: Area, newArea: Area) => {
          this.canvasW = newArea.width as number;
          this.canvasH = newArea.height as number;
          this.layoutReady = true;
          if (this.wantFit) {
            this.wantFit = false;
            this.fitView();
          } else {
            this.drawGraph();
          }
        })
        .onClick(() => {
          this.onCanvasTap();
        })
        .gesture(
          GestureGroup(GestureMode.Parallel,
            PanGesture({ fingers: 1, distance: 2 })
              .onActionStart(() => {
                this.panStartX = this.panX;
                this.panStartY = this.panY;
              })
              .onActionUpdate((e: GestureEvent) => {
                this.panX = this.panStartX + e.offsetX;
                this.panY = this.panStartY + e.offsetY;
                this.drawGraph();
              })
              .onActionEnd(() => {
                this.saveSoon();
              }),
            PinchGesture({ fingers: 2 })
              .onActionStart(() => {
                this.zoomStart = this.zoom;
                this.pinchPanX = this.panX;
                this.pinchPanY = this.panY;
                this.pinchCx = this.canvasW / 2;
                this.pinchCy = this.canvasH / 2;
              })
              .onActionUpdate((e: GestureEvent) => {
                const z: number = Math.max(0.35, Math.min(2.2, this.zoomStart * e.scale));
                const r: number = z / this.zoomStart;
                this.zoom = z;
                this.panX = this.pinchCx - (this.pinchCx - this.pinchPanX) * r;
                this.panY = this.pinchCy - (this.pinchCy - this.pinchPanY) * r;
                this.drawGraph();
              })
              .onActionEnd(() => {
                this.saveSoon();
              })
          )
        )

      ForEach(this.nodes, (node: GraphNode) => {
        NodeCard({
          node: node,
          zoom: this.zoom,
          panX: this.panX,
          panY: this.panY,
          selected: this.selId === node.id,
          accent: this.accent(),
          pending: this.pendingPort,
          editSeq: this.editSeq,
          onMoved: () => {
            this.drawGraph();
          },
          onMovedEnd: () => {
            this.drawGraph();
            this.saveSoon();
          },
          onSelect: (id: string) => {
            if (this.hasNode(id)) {
              this.selId = id;
              this.pendingPort = '';
              this.wireActive = false;
              this.drawGraph();
            }
          },
          onPortTap: (id: string, port: string, isInput: boolean) => {
            this.portTap(id, port, isInput);
          },
          onPortDragStart: (id: string, port: string) => {
            this.portDragStart(id, port);
          },
          onPortDragMove: (dx: number, dy: number) => {
            this.portDragMove(dx, dy);
          },
          onPortDragEnd: (dx: number, dy: number) => {
            this.portDragEnd(dx, dy);
          },
          onPortDragCancel: () => {
            this.portDragCancel();
          },
          onDelete: (id: string) => {
            this.deleteNode(id);
          }
        })
      }, (node: GraphNode) => node.id)

      if (this.nodes.length === 0) {
        Column({ space: 10 }) {
          Text('空画布')
            .fontSize(20)
            .fontColor('#4E5878')
          Text('从左侧「节点库」点一个节点开始')
            .fontSize(14)
            .fontColor('#3C4563')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .hitTestBehavior(HitTestMode.None)
      }

      // zoom controls (bottom-right)
      Column({ space: 8 }) {
        Button('＋')
          .fontSize(22)
          .fontColor('#D8DDF0')
          .width(46)
          .height(46)
          .padding(0)
          .backgroundColor('#E61B2340')
          .borderRadius(12)
          .onClick(() => {
            this.zoomBy(1.25);
          })
        Button('－')
          .fontSize(22)
          .fontColor('#D8DDF0')
          .width(46)
          .height(46)
          .padding(0)
          .backgroundColor('#E61B2340')
          .borderRadius(12)
          .onClick(() => {
            this.zoomBy(0.8);
          })
        Button('⤢')
          .fontSize(18)
          .fontColor('#D8DDF0')
          .width(46)
          .height(46)
          .padding(0)
          .backgroundColor('#E61B2340')
          .borderRadius(12)
          .onClick(() => {
            this.fitView();
          })
      }
      .position({
        x: Math.max(8, this.canvasW - 60),
        y: Math.max(8, this.canvasH - 190)
      })

      // contextual hint (bottom-left)
      Row({ space: 6 }) {
        Text(this.hintText())
          .fontSize(12)
          .fontColor(this.pendingPort.length > 0 ? '#0B0F1E' : '#8A96BE')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .backgroundColor(this.pendingPort.length > 0 ? this.accent() : '#CC141B31')
      .borderRadius(10)
      .position({ x: 14, y: Math.max(8, this.canvasH - 46) })
      .onClick(() => {
        if (this.pendingPort.length > 0) {
          this.cancelPending();
        }
      })
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .backgroundColor('#0A0E1C')
  }

  private hintText(): string {
    if (this.pendingPort.length > 0) {
      return `连线中 / Linking ${this.pendingPort} → 点/拖到目标输入端口 · 点此处取消`;
    }
    if (this.running) {
      return '正在运行… / Running…';
    }
    return '拖空白 平移 / Pan · 双指 缩放 / Zoom · 点或拖端口 连线 / Link · 点空白 取消 / Close';
  }

  // =======================================================================
  // builders: inspector
  // =======================================================================

  @Builder
  inspectorPanel() {
    if (this.selectedNode() !== undefined) {
      this.inspectorBody(this.selectedNode() as GraphNode);
    }
  }

  @Builder
  inspectorBody(node: GraphNode) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text((Catalog.get(node.type) as NodeDef).title)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
          Text((Catalog.get(node.type) as NodeDef).desc)
            .fontSize(10)
            .fontColor('#66739C')
            .maxLines(3)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Button('删除 / Delete')
          .fontSize(11)
          .height(30)
          .backgroundColor('#2A1730')
          .fontColor('#FF8A8A')
          .onClick(() => {
            this.deleteNode(node.id);
          })
      }
      .width('100%')
      .padding({ top: 2, bottom: 6 })

      if ((Catalog.get(node.type) as NodeDef).tier === 1 && !this.settings.useBackend) {
        Column({ space: 5 }) {
          Text('◆ 需要后端 / Needs backend — 当前是「本地渲染 / Local」')
            .fontSize(11)
            .fontColor('#FFC15C')
            .width('100%')
          Text('扩散 / 超分 / 图像描述在平板上算不了：需要另一台骁龙设备跑原版 Nightmare，并在 设置 → 渲染方式 选「后端渲染」。\n' +
            'Diffusion, upscale and describe need Nightmare Mobile on a Snapdragon device (Backend mode).')
            .fontSize(10)
            .fontColor('#93A0C8')
            .lineHeight(15)
            .width('100%')
          Button('去设置 / Open Settings')
            .fontSize(11)
            .height(30)
            .backgroundColor('#1B2340')
            .fontColor('#9FB3F5')
            .onClick(() => {
              this.showSettings = true;
            })
        }
        .width('100%')
        .padding(8)
        .backgroundColor('#181C33')
        .borderRadius(8)
      }

      if (node.type === 'core.prompt' && !this.settings.useBackend) {
        Column({ space: 5 }) {
          Text('这是给 AI 的文字描述（提示词），本地渲染用不到 / Not used in Local mode')
            .fontSize(11)
            .fontColor('#93A0C8')
            .width('100%')
          Text('「AI 提示词」就是你想让 AI 画什么，用一句话写下来（中文英文都行）。本地图像节点（缩放/裁剪/调色…）不需要它；' +
            '只有切到「后端渲染」、画布里有扩散采样等模型节点时才会读取这里的内容。')
            .fontSize(10)
            .fontColor('#7C88B4')
            .lineHeight(15)
            .width('100%')
          Text('A prompt is simply a plain-text description of the image you want. Only backend model nodes read it.')
            .fontSize(10)
            .fontColor('#66739C')
            .lineHeight(15)
            .width('100%')
        }
        .width('100%')
        .padding(8)
        .backgroundColor('#181C33')
        .borderRadius(8)
      }

      Scroll() {
        Column({ space: 2 }) {
          ForEach((Catalog.get(node.type) as NodeDef).widgets, (w: WidgetDef) => {
            this.widgetEditor(node, Catalog.get(node.type) as NodeDef, w);
          }, (w: WidgetDef) => `${node.id}-${w.name}`)
          if ((Catalog.get(node.type) as NodeDef).widgets.length === 0) {
            Text('这个节点没有可调参数 / No parameters')
              .fontSize(12)
              .fontColor('#5F6B92')
              .width('100%')
              .padding({ top: 10 })
          }
        }
        .width('100%')
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)

      Row({ space: 8 }) {
        Text(`节点 / Node ${node.id}`)
          .fontSize(10)
          .fontColor('#4E5878')
          .layoutWeight(1)
        if (node.runState === 'ok') {
          Text('✓ 上次运行成功 / OK')
            .fontSize(10)
            .fontColor('#2BD9A8')
        } else if (node.runState === 'err') {
          Text('✗ 上次运行失败 / Failed')
            .fontSize(10)
            .fontColor('#FF7A5C')
        } else if (node.runState === 'run') {
          Text('运行中…')
            .fontSize(10)
            .fontColor('#FFD166')
        }
      }
      .width('100%')
    }
    .width(290)
    .height('100%')
    .padding(14)
    .backgroundColor('#0E1327')
    .border({ width: { left: 1 }, color: '#161D35' })
  }

  @Builder
  sliderEditor(node: GraphNode, def: NodeDef, w: WidgetDef) {
    Column({ space: 2 }) {
      Row() {
        Text(widgetLabel(w.name))
          .fontSize(13)
          .fontColor('#AEB9DA')
        Blank()
        Text(node.get(def, w.name))
          .fontSize(13)
          .fontColor(this.accent())
      }
      .width('100%')
      Slider({
        value: node.getNum(def, w.name),
        min: w.min,
        max: w.max,
        step: w.type === 'int' ? 1 : w.step,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(this.accent())
        .blockColor('#FFFFFF')
        .trackColor('#232B45')
        .onChange((v: number, mode: SliderChangeMode) => {
          const val: string = w.type === 'int' ? `${Math.round(v)}` : `${Math.round(v * 100) / 100}`;
          if (node.get(def, w.name) !== val) {
            node.set(w.name, val);
            this.touch();
            this.saveSoon();
          }
        })
      if (w.hint.length > 0) {
        Text(w.hint)
          .fontSize(10)
          .fontColor('#4E5878')
      }
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }

  @Builder
  widgetEditor(node: GraphNode, def: NodeDef, w: WidgetDef) {
    if (w.type === 'int' || w.type === 'float') {
      this.sliderEditor(node, def, w);
    } else if (w.type === 'text') {
      Column({ space: 4 }) {
        Text(widgetLabel(w.name))
          .fontSize(13)
          .fontColor('#AEB9DA')
        TextArea({ text: node.get(def, w.name), placeholder: w.hint })
          .width('100%')
          .height(96)
          .fontSize(13)
          .placeholderFont({ size: 12 })
          .placeholderColor('#5F6B92')
          .borderRadius(8)
          .border({ width: 1, color: '#232B45' })
          .backgroundColor('#0E1428')
          .fontColor('#E2E7F8')
          .onChange((v: string) => {
            node.set(w.name, v);
            this.saveSoon();
          })
      }
      .width('100%')
      .padding({ top: 6, bottom: 6 })
    } else if (w.type === 'string') {
      Column({ space: 4 }) {
        Text(widgetLabel(w.name))
          .fontSize(13)
          .fontColor('#AEB9DA')
        TextInput({ text: node.get(def, w.name), placeholder: w.hint })
          .width('100%')
          .height(40)
          .fontSize(13)
          .placeholderFont({ size: 12 })
          .placeholderColor('#5F6B92')
          .borderRadius(8)
          .border({ width: 1, color: '#232B45' })
          .backgroundColor('#0E1428')
          .fontColor('#E2E7F8')
          .onChange((v: string) => {
            node.set(w.name, v);
            this.saveSoon();
          })
      }
      .width('100%')
      .padding({ top: 6, bottom: 6 })
    } else if (w.type === 'options') {
      Column({ space: 6 }) {
        Text(widgetLabel(w.name))
          .fontSize(13)
          .fontColor('#AEB9DA')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(w.options, (opt: string) => {
            Text(optionLabel(w.name, opt))
              .fontSize(12)
              .fontColor(node.get(def, w.name) === opt ? '#0B0F1E' : '#B9C2DE')
              .backgroundColor(node.get(def, w.name) === opt ? this.accent() : '#1B2340')
              .borderRadius(9)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 6, bottom: 6 })
              .onClick(() => {
                node.set(w.name, opt);
                this.touch();
                this.saveSoon();
              })
          }, (opt: string) => `${w.name}-${opt}`)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ top: 6, bottom: 6 })
    } else if (w.type === 'image') {
      Column({ space: 6 }) {
        Text(widgetLabel(w.name))
          .fontSize(13)
          .fontColor('#AEB9DA')
        Row({ space: 8 }) {
          Button(node.get(def, w.name).length > 0 ? '重新选图 / Pick' : '从相册选图 / Pick')
            .fontSize(12)
            .height(38)
            .layoutWeight(1)
            .backgroundColor('#1B2340')
            .onClick(() => {
              this.pickImage(node);
            })
          Button('示例图 / Demo')
            .fontSize(12)
            .height(38)
            .width(82)
            .backgroundColor('#161D35')
            .fontColor('#93A0C8')
            .onClick(() => {
              this.useDemoImage(node);
            })
        }
        .width('100%')
        Text(node.get(def, w.name).length > 0 ? '✓ 已导入沙箱 / Imported' : (w.hint.length > 0 ? w.hint : '未选择 / Not selected'))
          .fontSize(10)
          .fontColor('#4E5878')
          .width('100%')
      }
      .width('100%')
      .padding({ top: 6, bottom: 6 })
    }
  }

  // =======================================================================
  // builders: results strip
  // =======================================================================

  @Builder
  resultsStrip() {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        Text('结果 / Results')
          .fontSize(13)
          .fontColor('#8A94B8')
        Text(`${this.results.length}`)
          .fontSize(12)
          .fontColor('#66739C')
        Blank()
        Text(this.status)
          .fontSize(11)
          .fontColor('#8FA0CC')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .textAlign(TextAlign.End)
      }
      .width('100%')

      Row({ space: 12 }) {
        if (this.results.length === 0) {
          Text('运行之后，输出节点的图片会出现在这里（点缩略图可放大 / 存相册） / Results appear here after a run')
            .fontSize(12)
            .fontColor('#3C4563')
            .layoutWeight(1)
        } else {
          Scroll() {
            Row({ space: 10 }) {
              ForEach(this.results, (item: ResultItem, idx: number) => {
                Column({ space: 3 }) {
                  if (item.pm !== undefined) {
                    Image(item.pm)
                      .width(84)
                      .height(84)
                      .objectFit(ImageFit.Cover)
                      .borderRadius(10)
                      .border({ width: 1, color: '#2A3558' })
                  }
                  Text(`${item.w}×${item.h}`)
                    .fontSize(9)
                    .fontColor('#6B779E')
                }
                .onClick(() => {
                  this.viewerIdx = idx;
                  this.showViewer = true;
                })
              }, (item: ResultItem) => item.id)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .layoutWeight(1)
          .height(102)
        }
        Column({ space: 2 }) {
          ForEach(this.logs.slice(Math.max(0, this.logs.length - 3)), (line: string, i: number) => {
            Text(line)
              .fontSize(10)
              .fontColor('#5F6B92')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }, (line: string, i: number) => `${i}-${line}`)
        }
        .width(300)
        .alignItems(HorizontalAlign.Start)
        .justifyContent(FlexAlign.Center)
      }
      .width('100%')
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(146)
    .padding({ left: 18, right: 18, top: 8, bottom: 6 })
    .backgroundColor('#0B0F1E')
    .border({ width: { top: 1 }, color: '#161D35' })
  }

  // =======================================================================
  // builders: sheets
  // =======================================================================

  @Builder
  settingsSheet() {
    Column() {
      Scroll() {
        Column({ space: 8 }) {
          Row() {
            Text('设置 / Settings')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
            Blank()
            Text('关闭 / Close')
              .fontSize(13)
              .fontColor('#8A94B8')
              .padding({ left: 12, right: 4, top: 6, bottom: 6 })
              .onClick(() => {
                this.showSettings = false;
              })
          }
          .width('100%')

          Text('渲染方式 / Render Mode').fontSize(12).fontColor('#8A94B8').width('100%')
          Row({ space: 8 }) {
            Column({ space: 3 }) {
              Text('本地渲染 / Local')
                .fontSize(13)
                .fontWeight(this.settings.useBackend ? FontWeight.Normal : FontWeight.Medium)
                .fontColor(this.settings.useBackend ? '#B9C2DE' : '#FFFFFF')
              Text('离线可用 / Offline · 图像节点本地算')
                .fontSize(10)
                .fontColor('#7C88B4')
                .maxLines(2)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .padding({ left: 12, right: 10, top: 10, bottom: 10 })
            .backgroundColor(this.settings.useBackend ? '#141A31' : '#1A2242')
            .borderRadius(10)
            .border({ width: this.settings.useBackend ? 1 : 2, color: this.settings.useBackend ? '#26304F' : this.accent() })
            .onClick(() => {
              this.setMode(false);
            })
            Column({ space: 3 }) {
              Text('后端渲染 / Backend')
                .fontSize(13)
                .fontWeight(this.settings.useBackend ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.settings.useBackend ? '#FFFFFF' : '#B9C2DE')
              Text('需骁龙设备上的原版 Nightmare / Needs Nightmare on Snapdragon')
                .fontSize(10)
                .fontColor('#7C88B4')
                .maxLines(2)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            .padding({ left: 12, right: 10, top: 10, bottom: 10 })
            .backgroundColor(this.settings.useBackend ? '#1A2242' : '#141A31')
            .borderRadius(10)
            .border({ width: this.settings.useBackend ? 2 : 1, color: this.settings.useBackend ? this.accent() : '#26304F' })
            .onClick(() => {
              this.setMode(true);
            })
          }
          .width('100%')

          Text(this.backendStatusText())
            .fontSize(11)
            .fontColor(!this.settings.useBackend ? '#7C88B4' : (this.backendState === 'ok' ? '#2BD9A8' : (this.backendState === 'fail' ? '#FF9A9A' : '#8A94B8')))
            .lineHeight(17)
            .width('100%')

          Text('后端连接 / Backend（只有「后端渲染 / Backend」需要填；本地渲染不用管）')
            .fontSize(11)
            .fontColor('#66739C')
            .width('100%')
            .padding({ top: 4 })
          Text('地址 / Host（骁龙设备 IP；也可直接粘贴 http://ip:端口，会自动拆分）').fontSize(10).fontColor('#66739C').width('100%')
          TextInput({ text: this.hostDraft, placeholder: '192.168.3.10' })
            .width('100%')
            .height(40)
            .fontSize(13)
            .backgroundColor('#0E1428')
            .onChange((v: string) => {
              this.hostDraft = v;
            })
          Text('端口 / Port（原版 App：设置 → API 显示的端口；不是 8189）').fontSize(10).fontColor('#66739C').width('100%')
          TextInput({ text: this.portDraft, placeholder: '8080' })
            .width('100%')
            .height(40)
            .fontSize(13)
            .backgroundColor('#0E1428')
            .onChange((v: string) => {
              this.portDraft = v;
            })
          Text('API Token（原版 App：设置 → API；不要带 "Bearer "）').fontSize(10).fontColor('#66739C').width('100%')
          TextInput({ text: this.tokenDraft, placeholder: 'Bearer token' })
            .width('100%')
            .height(40)
            .fontSize(13)
            .backgroundColor('#0E1428')
            .onChange((v: string) => {
              this.tokenDraft = v;
            })

          Row({ space: 8 }) {
            Button('测试连接 / Test')
              .fontSize(12)
              .height(38)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.probeBackend();
              })
            Button('从后端载入画布 / Load flow')
              .fontSize(12)
              .height(38)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.loadBackendFlows();
              })
          }
          .width('100%')

          Row({ space: 8 }) {
            Button('后端接入说明 / Backend Guide →')
              .fontSize(12)
              .height(38)
              .layoutWeight(1)
              .backgroundColor('#161D35')
              .fontColor('#9FB3F5')
              .onClick(() => {
                this.showBackendHelp = true;
              })
            Button('清空 / Clear')
              .fontSize(12)
              .height(38)
              .width(78)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.hostDraft = '';
                this.portDraft = '8080';
                this.tokenDraft = '';
                this.settings.backendHost = '';
                this.settings.backendPort = 8080;
                this.settings.backendToken = '';
                this.settings.useBackend = false;
                this.backendState = 'idle';
                this.backendError = '';
                this.backend = '';
                Store.saveSettings(this.settings);
                this.status = '已清空后端配置，切回本地渲染';
              })
          }
          .width('100%')

          Text('主题色 / Accent').fontSize(12).fontColor('#8A94B8').width('100%')
          Row({ space: 10 }) {
            ForEach(Settings.accents, (c: string, i: number) => {
              Circle({ width: 30, height: 30 })
                .fill(c)
                .stroke(this.settings.accent === i ? '#FFFFFF' : '#00000000')
                .strokeWidth(2)
                .onClick(() => {
                  this.settings.accent = i;
                  Store.saveSettings(this.settings);
                  this.drawGraph();
                  this.touch();
                })
            }, (c: string, i: number) => `accent-${i}`)
          }
          .width('100%')

          Divider().color('#1C2440')

          Text('画布 / Canvas').fontSize(12).fontColor('#8A94B8').width('100%')
          Row({ space: 8 }) {
            Button('清空画布 / Clear')
              .fontSize(12)
              .height(38)
              .backgroundColor('#2A1730')
              .fontColor('#FF8A8A')
              .onClick(() => {
                this.applyFlow(new Flow(), false);
                this.flowName = '未命名画布';
                this.status = '画布已清空';
                this.saveSoon();
              })
            Button('示例画布 / Demo')
              .fontSize(12)
              .height(38)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.applyFlow(this.demoFlow(), true);
                this.flowName = '示例画布';
                for (let i = 0; i < this.nodes.length; i++) {
                  if (this.nodes[i].type === 'core.image') {
                    this.useDemoImage(this.nodes[i]);
                    break;
                  }
                }
                this.status = '已载入示例画布';
                this.saveSoon();
              })
          }
          .width('100%')

          Text('本地渲染（默认）/ Local (default)：缩放/裁剪/调色等图像节点在平板本地用纯 ArkTS 像素管线跑，离线可用；扩散/超分/图像描述等模型节点不可用。\n' +
            '后端渲染（可选）/ Backend (optional)：把画布 POST 到骁龙设备上原版 Nightmare 的 /run，由它的 NPU 引擎出图。')
            .fontSize(10)
            .fontColor('#4E5878')
            .width('100%')

          Divider().color('#1C2440')

          Text('关于 / 许可 · About / License')
            .fontSize(12)
            .fontColor('#8A94B8')
            .width('100%')
          Text('Nightmare 鸿蒙版 · 非官方移植（unofficial modified port）\n' +
            '基于 Nightmare Mobile 1.6.369（作者 Abraham Paul Jaison）重写的 HarmonyOS 版本。\n' +
            '沿用上游 CC BY-NC 4.0 许可：可自由使用/修改/再分发，不得商用，再分发须保留署名与相同许可。\n' +
            '本移植不包含原版 APK、原生库或任何模型；后端模式使用的模型遵循各自许可。\n' +
            '与上游作者无关、未经其审核；问题反馈请找本移植仓库（下方按钮），不要打扰上游作者。\n' +
            'Unofficial modified port of Nightmare Mobile 1.6.369 by Abraham Paul Jaison, licensed CC BY-NC 4.0 ' +
            '(non-commercial; keep attribution and the same licence). Not affiliated with or endorsed by the upstream author. ' +
            'No upstream APK, native libraries or models are included. Please report issues to this port, not upstream.')
            .fontSize(10)
            .fontColor('#7C88B4')
            .lineHeight(16)
            .width('100%')
          Row({ space: 8 }) {
            Button('上游仓库 / Upstream')
              .fontSize(12)
              .height(34)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.openUpstream();
              })
            Button('本移植仓库 / This port')
              .fontSize(12)
              .height(34)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.openPortRepo();
              })
          }
          .width('100%')
          Text('上游: github.com/AbrahamPaulJ/nightmare-mobile\n本移植: github.com/WenYang1108/unofficial-nightmare-mobile-harmonyos')
            .fontSize(10)
            .fontColor('#4E5878')
            .width('100%')
          Text('')
            .height(8)
        }
        .width('100%')
        .padding(16)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
    }
    .width(380)
    .height('100%')
    .backgroundColor('#0E1327')
    .position({ x: '100%', y: 0 })
    .translate({ x: -380 })
    .border({ width: { left: 1 }, color: '#1C2440' })
  }

  @Builder
  backendHelpSheet() {
    Column() {
      Scroll() {
        Column({ space: 10 }) {
          Row() {
            Text('后端接入说明 / Backend Guide')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
            Blank()
            Text('关闭 / Close')
              .fontSize(13)
              .fontColor('#8A94B8')
              .padding({ left: 12, right: 4, top: 6, bottom: 6 })
              .onClick(() => {
                this.showBackendHelp = false;
              })
          }
          .width('100%')

          Text('默认是「本地渲染」：不用任何设置，纯离线跑缩放/裁剪/调色等图像节点（左上角显示「本地模式」）。\n' +
            '「后端渲染」是可选的进阶模式：把画布 POST 到另一台骁龙设备上运行的原版 Nightmare 的 HTTP API，' +
            '这样才能用扩散/超分/图像描述等模型节点。不接后端时 App 仍可正常用本地节点。\n' +
            'Local rendering is the default and works offline. Backend rendering is optional: it posts the canvas to the ' +
            'original Nightmare app on a Snapdragon device, which is only needed for diffusion/upscale/describe nodes.')
            .fontSize(12)
            .fontColor('#C7D0EC')
            .lineHeight(19)
            .width('100%')

          Text('① 在原版 App 里拿 Token 和端口 / Get token & port')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accent())
            .width('100%')
          Text('原版 Nightmare → 设置 → API → 打开 API 开关 → 复制 Token（可重新生成，旧的会失效）。\n' +
            '同一页面会显示 API 端口/地址，记下它。⚠ 不要把 8189 填进来：8189 是原版内部 DiT 引擎的端口，不是这个 API。')
            .fontSize(12)
            .fontColor('#AEB9DA')
            .lineHeight(19)
            .width('100%')

          Text('② 查后端设备的局域网 IP / Find the backend LAN IP')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accent())
            .width('100%')
          Text('骁龙设备：设置 → 关于手机 → 状态 → IP 地址（或 WLAN 当前网络详情）。\n' +
            '两台设备必须在同一个 Wi-Fi/局域网（不能是访客网络或开了 AP 隔离）。先在原版 App 里成功出过一张图，确保它的引擎能启动。')
            .fontSize(12)
            .fontColor('#AEB9DA')
            .lineHeight(19)
            .width('100%')

          Text('③ 回到本页填写并测试 / Fill in & test')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accent())
            .width('100%')
          Text('地址：只填 IP（粘贴 http://ip:端口 也行，会自动拆开）；\n' +
            '端口：原版 App 显示的数字；\n' +
            'Token：只填 token 本身，不要带 "Bearer "（带也会自动去掉）。\n' +
            '点「测试连接」→ 显示 nightmare 1.6.369 · 空闲 即成功；然后在「渲染方式」里选「后端渲染」，' +
            '顶栏按钮变成「▶ 后端运行」、左上角显示「后端在线 · …」。')
            .fontSize(12)
            .fontColor('#AEB9DA')
            .lineHeight(19)
            .width('100%')

          Text('④ 运行 / Run（重要）')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accent())
            .width('100%')
          Text('推荐先点「从后端载入画布」，把手机上的画布拉过来，再点「▶ 后端运行」——原版只认识它自己的节点类型。\n' +
            '本移植的本地节点（缩放/裁剪/调色…）以及自定义的 sd.sample / vl.describe 原版不认识，混合画布不能一次跑完；\n' +
            '遇到这种情况运行日志会提示。AI 提示词取自画布上的「AI 提示词 / Prompt」节点（后台节点用；本地节点不用）。')
            .fontSize(12)
            .fontColor('#AEB9DA')
            .lineHeight(19)
            .width('100%')

          Text('⑤ 排错 / Troubleshooting')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accent())
            .width('100%')
          Text('401 / a token is needed → Token 不对，或原版 App 的 API 开关没开。\n' +
            '连接超时 → 端口错、不在同一 Wi-Fi、AP 隔离，或原版 App 被后台杀掉（先把它切前台/保活）。\n' +
            '404 no such endpoint → 端口通但不是 API 端口（确认「设置 → API」显示的数字，不是 8189）。\n' +
            '/info 通但 /run 报 no backend on :8189 → 原版内部引擎没起，先在手机上成功出一张图。')
            .fontSize(12)
            .fontColor('#AEB9DA')
            .lineHeight(19)
            .width('100%')

          Text('⑥ 没有骁龙设备？先验证链路 / No Snapdragon? Use the mock')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accent())
            .width('100%')
          Text('在电脑上运行：python tools\\mock_backend.py --port 33018 --token testtoken\n' +
            '然后本页填 地址=电脑IP、端口=33018、Token=testtoken → 测试连接 → 渲染方式选「后端渲染」→ 运行。\n' +
            'mock 会按契约返回 /info、/flows 和两张占位图，只验证链路、不出真图。Windows 防火墙需放行该端口。')
            .fontSize(12)
            .fontColor('#AEB9DA')
            .lineHeight(19)
            .width('100%')

          Text('完整版（含 curl 验证、API 契约、未验证点）：仓库 docs/后端接入指南.md')
            .fontSize(11)
            .fontColor('#7C88B4')
            .width('100%')

          Row({ space: 8 }) {
            Button('测试连接 / Test')
              .fontSize(12)
              .height(36)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.showBackendHelp = false;
                this.showSettings = true;
                this.probeBackend();
              })
            Button('本移植仓库 / This port')
              .fontSize(12)
              .height(36)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.openPortRepo();
              })
            Button('关闭 / Close')
              .fontSize(12)
              .height(36)
              .backgroundColor('#1B2340')
              .onClick(() => {
                this.showBackendHelp = false;
              })
          }
          .width('100%')
          Text('')
            .height(8)
        }
        .width('100%')
        .padding(16)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
    }
    .width(520)
    .height('100%')
    .backgroundColor('#0E1327')
    .position({ x: '100%', y: 0 })
    .translate({ x: -520 })
    .border({ width: { left: 1 }, color: '#1C2440' })
  }

  @Builder
  flowsSheet() {
    Column() {
      Scroll() {
        Column({ space: 8 }) {
          Row() {
            Text('画布 / Flows')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
            Blank()
            Text('关闭 / Close')
              .fontSize(13)
              .fontColor('#8A94B8')
              .padding({ left: 12, right: 4, top: 6, bottom: 6 })
              .onClick(() => {
                this.showFlows = false;
                this.showBackendFlows = false;
              })
          }
          .width('100%')

          Row({ space: 8 }) {
            TextInput({ text: this.saveNameDraft, placeholder: this.flowName })
              .layoutWeight(1)
              .height(38)
              .fontSize(13)
              .backgroundColor('#0E1428')
              .onChange((v: string) => {
                this.saveNameDraft = v;
              })
            Button('保存 / Save')
              .fontSize(12)
              .height(38)
              .backgroundColor(this.accent())
              .fontColor('#0B0F1E')
              .onClick(() => {
                this.saveCurrentFlow();
                this.rev++;
              })
          }
          .width('100%')

          Text('本地画布 / Local flows').fontSize(11).fontColor('#66739C').width('100%')
          ForEach(Store.listFlows(), (name: string) => {
            Row({ space: 8 }) {
              Text(name)
                .fontSize(13)
                .fontColor('#E2E7F8')
                .layoutWeight(1)
              Text('打开 / Open')
                .fontSize(12)
                .fontColor(this.accent())
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .onClick(() => {
                  this.loadFlowByName(name);
                })
              Text('删除 / Delete')
                .fontSize(12)
                .fontColor('#FF8A8A')
                .padding({ left: 10, right: 4, top: 8, bottom: 8 })
                .onClick(() => {
                  Store.deleteFlow(name);
                  this.rev++;
                })
            }
            .width('100%')
            .padding({ left: 12, right: 10, top: 9, bottom: 9 })
            .backgroundColor('#141A31')
            .borderRadius(10)
          }, (name: string) => `${name}-${this.rev}`)

          if (this.showBackendFlows) {
            Text('后端画布 / Backend flows').fontSize(11).fontColor('#66739C').width('100%')
          }
          ForEach(this.showBackendFlows ? this.backendFlowIds : [], (id: string) => {
            Row() {
              Text(id)
                .fontSize(13)
                .fontColor('#E2E7F8')
                .layoutWeight(1)
              Text('载入 / Load')
                .fontSize(12)
                .fontColor('#2BD9A8')
                .padding({ left: 10, right: 4, top: 8, bottom: 8 })
                .onClick(() => {
                  this.importBackendFlow(id);
                })
            }
            .width('100%')
            .padding({ left: 12, right: 10, top: 9, bottom: 9 })
            .backgroundColor('#141A31')
            .borderRadius(10)
          }, (id: string) => id)

          Text('提示：画布会自动保存（last-flow.json）；这里「保存」是另存一份命名画布。 / Flows autosave; Save stores a named copy.')
            .fontSize(10)
            .fontColor('#4E5878')
            .width('100%')
            .padding({ top: 6 })
        }
        .width('100%')
        .padding(16)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
    }
    .width(340)
    .height('100%')
    .backgroundColor('#0E1327')
    .position({ x: '100%', y: 0 })
    .translate({ x: -340 })
    .border({ width: { left: 1 }, color: '#1C2440' })
  }

  @Builder
  viewerOverlay() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Text(this.viewerIdx >= 0 && this.viewerIdx < this.results.length ?
          this.results[this.viewerIdx].title : '结果 / Result')
          .fontSize(16)
          .fontColor('#FFFFFF')
        Text(this.viewerIdx >= 0 && this.viewerIdx < this.results.length ?
          `${this.results[this.viewerIdx].w}×${this.results[this.viewerIdx].h} · ${this.results[this.viewerIdx].at}` : '')
          .fontSize(11)
          .fontColor('#7C88B4')
        Blank()
        SaveButton({ text: SaveDescription.SAVE_IMAGE })
          .fontSize(13)
          .height(40)
          .onClick((event: ClickEvent, result: SaveButtonOnClickResult) => {
            if (result === SaveButtonOnClickResult.SUCCESS) {
              this.saveToGallery();
            } else {
              promptAction.showToast({ message: '保存授权未成功' });
            }
          })
        Button('关闭 / Close')
          .fontSize(13)
          .height(40)
          .backgroundColor('#1C2440')
          .onClick(() => {
            this.showViewer = false;
          })
      }
      .width('100%')
      .padding({ left: 18, right: 18 })

      if (this.viewerIdx >= 0 && this.viewerIdx < this.results.length &&
        this.results[this.viewerIdx].pm !== undefined) {
        Image(this.results[this.viewerIdx].pm)
          .objectFit(ImageFit.Contain)
          .layoutWeight(1)
          .width('100%')
          .borderRadius(14)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: 16, bottom: 16 })
    .backgroundColor('#F20A0E1C')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        this.topBar()

        Row() {
          if (this.showPalette) {
            this.palettePanel()
          }
          Column() {
            this.canvasLayer()
          }
          .layoutWeight(1)
          .height('100%')
          if (this.selectedNode() !== undefined) {
            this.inspectorPanel()
          }
        }
        .width('100%')
        .layoutWeight(1)

        this.resultsStrip()
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#0A0E1C')

      if (this.showSettings) {
        this.settingsSheet()
      }
      if (this.showFlows) {
        this.flowsSheet()
      }
      if (this.showBackendHelp) {
        this.backendHelpSheet()
      }
      if (this.showViewer) {
        this.viewerOverlay()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0A0E1C')
  }
}
