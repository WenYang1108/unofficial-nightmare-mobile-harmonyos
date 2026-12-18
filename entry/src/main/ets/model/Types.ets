/**
 * Nightmare for HarmonyOS — data model.
 *
 * The shapes mirror the original Android app's canvas model as reconstructed from
 * its 1.6.369 dex: a flow is `format: 2` JSON with nodes that carry a type, a canvas
 * position, a width, widget values and per-node input wires ("lines").
 */

import { image } from '@kit.ImageKit';

/** A typed port on a node. Types: IMAGE, TEXT, LATENT, AUDIO. */
export class PortDef {
  name: string = '';
  type: string = 'IMAGE';

  constructor(name: string, type: string) {
    this.name = name;
    this.type = type;
  }
}

/** One editable parameter of a node (the original calls these "widgets"). */
export class WidgetDef {
  name: string = '';
  /** 'int' | 'float' | 'bool' | 'string' | 'text' | 'options' | 'image' */
  type: string = 'float';
  def: string = '';
  min: number = 0;
  max: number = 1;
  step: number = 0.01;
  options: string[] = [];
  hint: string = '';

  constructor(name: string, type: string, def: string) {
    this.name = name;
    this.type = type;
    this.def = def;
  }

  withRange(min: number, max: number, step: number): WidgetDef {
    this.min = min;
    this.max = max;
    this.step = step;
    return this;
  }

  withOptions(options: string[]): WidgetDef {
    this.options = options;
    return this;
  }

  withHint(hint: string): WidgetDef {
    this.hint = hint;
    return this;
  }
}

/** A node type in the catalog. */
export class NodeDef {
  type: string = '';
  title: string = '';
  /** Localised category shown in the palette. */
  category: string = '';
  /** 0 = runs fully on device, 1 = needs the Nightmare backend. */
  tier: number = 0;
  desc: string = '';
  inputs: PortDef[] = [];
  outputs: PortDef[] = [];
  widgets: WidgetDef[] = [];

  constructor(type: string, title: string, category: string, desc: string) {
    this.type = type;
    this.title = title;
    this.category = category;
    this.desc = desc;
  }
}

/**
 * A node instance on the canvas.
 * `@Observed` + `@ObjectLink` in NodeCard is what keeps dragging cheap: only the
 * card being dragged re-renders, the rest of the page is untouched.
 */
@Observed
export class GraphNode {
  id: string = '';
  type: string = '';
  x: number = 0;
  y: number = 0;
  w: number = 210;
  values: Map<string, string> = new Map<string, string>();
  /** '' | 'run' | 'ok' | 'err' — last execution state, shown on the card. */
  runState: string = '';

  constructor(id: string, type: string, x: number, y: number) {
    this.id = id;
    this.type = type;
    this.x = x;
    this.y = y;
  }

  get(def: NodeDef, widget: string): string {
    const v: string | undefined = this.values.get(widget);
    if (v !== undefined) {
      return v;
    }
    for (let i = 0; i < def.widgets.length; i++) {
      if (def.widgets[i].name === widget) {
        return def.widgets[i].def;
      }
    }
    return '';
  }

  getNum(def: NodeDef, widget: string): number {
    const raw: string = this.get(def, widget);
    const n: number = parseFloat(raw);
    if (isNaN(n)) {
      return 0;
    }
    return n;
  }

  getBool(def: NodeDef, widget: string): boolean {
    return this.get(def, widget) === 'true';
  }

  set(widget: string, value: string): void {
    this.values.set(widget, value);
  }
}

/** A wire: one output port of `from` feeding an input port of `to`. */
export class GraphEdge {
  from: string = '';
  fromPort: string = '';
  to: string = '';
  toPort: string = '';

  constructor(from: string, fromPort: string, to: string, toPort: string) {
    this.from = from;
    this.fromPort = fromPort;
    this.to = to;
    this.toPort = toPort;
  }
}

/** A whole canvas: nodes + wires + view state. */
export class Flow {
  format: number = 2;
  version: number = 1;
  nodes: GraphNode[] = [];
  edges: GraphEdge[] = [];
  scale: number = 1;
  name: string = 'untitled';

  node(id: string): GraphNode | undefined {
    for (let i = 0; i < this.nodes.length; i++) {
      if (this.nodes[i].id === id) {
        return this.nodes[i];
      }
    }
    return undefined;
  }

  edgeInto(id: string, port: string): GraphEdge | undefined {
    for (let i = 0; i < this.edges.length; i++) {
      const e: GraphEdge = this.edges[i];
      if (e.to === id && e.toPort === port) {
        return e;
      }
    }
    return undefined;
  }

  clone(): Flow {
    const f: Flow = new Flow();
    f.format = this.format;
    f.version = this.version;
    f.scale = this.scale;
    f.name = this.name;
    for (let i = 0; i < this.nodes.length; i++) {
      const n: GraphNode = this.nodes[i];
      const c: GraphNode = new GraphNode(n.id, n.type, n.x, n.y);
      c.w = n.w;
      n.values.forEach((v: string, k: string) => {
        c.values.set(k, v);
      });
      f.nodes.push(c);
    }
    for (let i = 0; i < this.edges.length; i++) {
      const e: GraphEdge = this.edges[i];
      f.edges.push(new GraphEdge(e.from, e.fromPort, e.to, e.toPort));
    }
    return f;
  }
}

/** A runtime value flowing through the graph. */
export class RtVal {
  kind: string = '';
  text: string = '';
  num: number = 0;
  pm: image.PixelMap | undefined = undefined;

  static textValue(t: string): RtVal {
    const v: RtVal = new RtVal();
    v.kind = 'TEXT';
    v.text = t;
    return v;
  }

  static imageValue(pm: image.PixelMap): RtVal {
    const v: RtVal = new RtVal();
    v.kind = 'IMAGE';
    v.pm = pm;
    return v;
  }
}

/** One rendered result (a picture produced by an output node). */
export class ResultItem {
  id: string = '';
  title: string = '';
  nodeId: string = '';
  path: string = '';
  w: number = 0;
  h: number = 0;
  pm: image.PixelMap | undefined = undefined;
  at: string = '';
}

/** Settings persisted in preferences. */
export class Settings {
  backendHost: string = '';
  backendPort: number = 8080;
  backendToken: string = '';
  useBackend: boolean = false;
  accent: number = 0;

  static accents: string[] = ['#7C5CFF', '#2BD9A8', '#FF7A5C', '#4FA3FF'];
}
