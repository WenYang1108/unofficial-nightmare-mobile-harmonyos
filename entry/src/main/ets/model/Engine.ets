/**
 * Nightmare for HarmonyOS — local flow executor.
 *
 * Walks the node graph in topological order, pulls values along the wires and runs
 * tier-0 nodes with the on-device `ImageOps` engine. Tier-1 nodes (diffusion / VLM /
 * upscale) belong to the original app's NPU engine and are refused here unless the
 * whole flow is executed through a Nightmare backend instead (see Backend.ets).
 */
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { Catalog } from './Catalog';
import { Flow, GraphEdge, GraphNode, NodeDef, ResultItem, RtVal } from './Types';
import { ImageOps } from './ImageOps';
import { Tts } from './Tts';

export class Engine {
  /** Topological order (Kahn). Throws on a cycle. */
  static order(flow: Flow): string[] {
    const indeg: Map<string, number> = new Map<string, number>();
    const ids: string[] = [];
    for (let i = 0; i < flow.nodes.length; i++) {
      const id: string = flow.nodes[i].id;
      ids.push(id);
      indeg.set(id, 0);
    }
    for (let i = 0; i < flow.edges.length; i++) {
      const e: GraphEdge = flow.edges[i];
      if (!indeg.has(e.to) || !indeg.has(e.from)) {
        continue;
      }
      const cur: number = indeg.get(e.to) as number;
      indeg.set(e.to, cur + 1);
    }
    const queue: string[] = [];
    indeg.forEach((n: number, id: string) => {
      if (n === 0) {
        queue.push(id);
      }
    });
    const out: string[] = [];
    while (queue.length > 0) {
      const id: string = queue.shift() as string;
      out.push(id);
      for (let i = 0; i < flow.edges.length; i++) {
        const e: GraphEdge = flow.edges[i];
        if (e.from !== id || !indeg.has(e.to)) {
          continue;
        }
        const cur: number = indeg.get(e.to) as number;
        const next: number = cur - 1;
        indeg.set(e.to, next);
        if (next === 0) {
          queue.push(e.to);
        }
      }
    }
    if (out.length !== flow.nodes.length) {
      throw new Error('画布里有环：请检查连线');
    }
    return out;
  }

  static async run(flow: Flow, cacheDir: string,
    onLog: (msg: string) => void,
    onResult: (item: ResultItem) => void,
    onState: (nodeId: string, state: string) => void): Promise<void> {
    const order: string[] = Engine.order(flow);
    const values: Map<string, RtVal> = new Map<string, RtVal>();
    const resultsDir: string = `${cacheDir}/nightmare-results`;
    try {
      if (!fileIo.accessSync(resultsDir)) {
        fileIo.mkdirSync(resultsDir, true);
      }
    } catch (e) {
      onLog(`创建结果目录失败: ${JSON.stringify(e)}`);
    }

    for (let i = 0; i < order.length; i++) {
      const id: string = order[i];
      const node: GraphNode | undefined = flow.node(id);
      if (node === undefined) {
        continue;
      }
      const def: NodeDef | undefined = Catalog.get(node.type);
      if (def === undefined) {
        throw new Error(`未知节点类型 ${node.type}`);
      }
      if (def.tier !== 0) {
        throw new Error(`节点「${def.title}」需要 Nightmare 后端：当前是「本地渲染」，请在 设置 → 渲染方式 选「后端渲染」（需骁龙设备上的原版 Nightmare）`);
      }
      onState(id, 'run');
      onLog(`▶ ${def.title} (${id})`);
      try {
        const out: Map<string, RtVal> = await Engine.exec(flow, node, def, values, resultsDir, onLog, onResult);
        out.forEach((v: RtVal, port: string) => {
          values.set(`${id}:${port}`, v);
        });
        onState(id, 'ok');
        onLog(`✓ ${def.title}`);
      } catch (e) {
        onState(id, 'err');
        const msg: string = (e as Error).message;
        onLog(`✗ ${def.title}: ${msg}`);
        throw new Error(`${def.title}: ${msg}`);
      }
    }
  }

  private static input(flow: Flow, node: GraphNode, def: NodeDef, port: string, values: Map<string, RtVal>): RtVal {
    const e: GraphEdge | undefined = flow.edgeInto(node.id, port);
    if (e === undefined) {
      throw new Error(`缺少输入「${port}」——请先连线`);
    }
    const key: string = `${e.from}:${e.fromPort}`;
    const v: RtVal | undefined = values.get(key);
    if (v === undefined) {
      throw new Error(`上游 ${e.from}:${e.fromPort} 没有产出`);
    }
    return v;
  }

  private static imageInput(flow: Flow, node: GraphNode, def: NodeDef, port: string,
    values: Map<string, RtVal>): image.PixelMap {
    const v: RtVal = Engine.input(flow, node, def, port, values);
    if (v.pm === undefined) {
      throw new Error(`输入「${port}」不是图片`);
    }
    return v.pm;
  }

  private static textInput(flow: Flow, node: GraphNode, def: NodeDef, port: string,
    values: Map<string, RtVal>): string {
    return Engine.input(flow, node, def, port, values).text;
  }

  private static async exec(flow: Flow, node: GraphNode, def: NodeDef, values: Map<string, RtVal>,
    resultsDir: string, onLog: (msg: string) => void,
    onResult: (item: ResultItem) => void): Promise<Map<string, RtVal>> {
    const out: Map<string, RtVal> = new Map<string, RtVal>();
    switch (node.type) {
      case 'core.image': {
        const path: string = node.get(def, 'path');
        if (path.length === 0) {
          throw new Error('还没有选图片');
        }
        if (!fileIo.accessSync(path)) {
          node.set('path', '');
          throw new Error('图片文件已丢失：请在右侧重新选图（或点「示例图」）');
        }
        const pm: image.PixelMap = await ImageOps.decodeFile(path);
        out.set('image', RtVal.imageValue(pm));
        break;
      }
      case 'core.prompt': {
        const p: string = node.get(def, 'prompt');
        const n: string = node.get(def, 'negative');
        out.set('text', RtVal.textValue(p.length > 0 ? p : n));
        break;
      }
      case 'image.info': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        const info: image.ImageInfo = pm.getImageInfoSync();
        const s: string = `${info.size.width}×${info.size.height}`;
        out.set('info', RtVal.textValue(s));
        break;
      }
      case 'image.resize': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        const w: number = node.getNum(def, 'width');
        const h: number = node.getNum(def, 'height');
        out.set('image', RtVal.imageValue(await ImageOps.resize(pm, w, h, node.get(def, 'mode'))));
        break;
      }
      case 'image.crop': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        const pm2: image.PixelMap = await ImageOps.crop(pm, node.getNum(def, 'x'), node.getNum(def, 'y'),
          node.getNum(def, 'width'), node.getNum(def, 'height'));
        out.set('image', RtVal.imageValue(pm2));
        break;
      }
      case 'image.fit': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        const pm2: image.PixelMap = await ImageOps.fit(pm, node.getNum(def, 'width'),
          node.getNum(def, 'height'), node.get(def, 'pad'));
        out.set('image', RtVal.imageValue(pm2));
        break;
      }
      case 'image.rotate': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        const angle: number = parseFloat(node.get(def, 'angle'));
        out.set('image', RtVal.imageValue(await ImageOps.rotate(pm, angle)));
        break;
      }
      case 'image.flip': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        out.set('image', RtVal.imageValue(await ImageOps.flip(pm, node.get(def, 'axis'))));
        break;
      }
      case 'image.grayscale': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        out.set('image', RtVal.imageValue(await ImageOps.grayscale(pm)));
        break;
      }
      case 'image.invert': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        out.set('image', RtVal.imageValue(await ImageOps.invert(pm)));
        break;
      }
      case 'image.adjust': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        const pm2: image.PixelMap = await ImageOps.adjust(pm, node.getNum(def, 'brightness'),
          node.getNum(def, 'contrast'), node.getNum(def, 'saturation'));
        out.set('image', RtVal.imageValue(pm2));
        break;
      }
      case 'image.blend': {
        const a: image.PixelMap = Engine.imageInput(flow, node, def, 'a', values);
        const b: image.PixelMap = Engine.imageInput(flow, node, def, 'b', values);
        const pm2: image.PixelMap = await ImageOps.blend(a, b, node.getNum(def, 'alpha'));
        out.set('image', RtVal.imageValue(pm2));
        break;
      }
      case 'ai.tts': {
        const text: string = Engine.textInput(flow, node, def, 'text', values);
        try {
          await Tts.speak(text, node.get(def, 'language'));
          onLog('🔊 已朗读');
        } catch (e) {
          throw new Error(`语音合成失败: ${(e as Error).message}`);
        }
        break;
      }
      case 'core.output': {
        const pm: image.PixelMap = Engine.imageInput(flow, node, def, 'image', values);
        const info: image.ImageInfo = pm.getImageInfoSync();
        const item: ResultItem = new ResultItem();
        const stamp: number = Date.now();
        item.id = `${node.id}-${stamp}`;
        item.nodeId = node.id;
        const givenName: string = node.get(def, 'name');
        item.title = givenName.length > 0 ? givenName : `${info.size.width}×${info.size.height}`;
        item.pm = pm;
        item.w = info.size.width;
        item.h = info.size.height;
        item.at = Engine.timeString();
        try {
          const path: string = `${resultsDir}/${item.id}.png`;
          await ImageOps.savePng(pm, path);
          item.path = path;
        } catch (e) {
          onLog(`保存结果文件失败: ${JSON.stringify(e)}`);
        }
        onResult(item);
        break;
      }
      default:
        throw new Error(`节点类型 ${node.type} 还没有实现`);
    }
    return out;
  }

  static timeString(): string {
    const d: Date = new Date();
    const hh: string = Engine.pad(d.getHours());
    const mm: string = Engine.pad(d.getMinutes());
    return `${hh}:${mm}`;
  }

  private static pad(n: number): string {
    return n < 10 ? `0${n}` : `${n}`;
  }
}
