/**
 * Nightmare for HarmonyOS — node catalog.
 *
 * Tier 0 nodes are implemented on device by `ImageOps` (pure ArkTS pixel work on
 * RGBA buffers, no native dependencies). Tier 1 nodes exist in the original app
 * only through its on-device engine (QNN/diffusion stacks) and are therefore routed
 * to a Nightmare backend over HTTP — their widget set mirrors the samplers of the
 * original flow format (`model`, `seed`, `steps`, `cfg`, `scheduler`, `denoise`).
 */
import { NodeDef, PortDef, WidgetDef } from './Types';

const IMAGE: string = 'IMAGE';
const TEXT: string = 'TEXT';
const LATENT: string = 'LATENT';

function img(name: string): PortDef {
  return new PortDef(name, IMAGE);
}

function txt(name: string): PortDef {
  return new PortDef(name, TEXT);
}

function lat(name: string): PortDef {
  return new PortDef(name, LATENT);
}

function wInt(name: string, def: number, min: number, max: number, hint: string): WidgetDef {
  const w: WidgetDef = new WidgetDef(name, 'int', `${def}`);
  w.withRange(min, max, 1).withHint(hint);
  return w;
}

function wFloat(name: string, def: number, min: number, max: number, step: number, hint: string): WidgetDef {
  const w: WidgetDef = new WidgetDef(name, 'float', `${def}`);
  w.withRange(min, max, step).withHint(hint);
  return w;
}

function wStr(name: string, def: string, hint: string): WidgetDef {
  const w: WidgetDef = new WidgetDef(name, 'string', def);
  w.withHint(hint);
  return w;
}

function wText(name: string, def: string, hint: string): WidgetDef {
  const w: WidgetDef = new WidgetDef(name, 'text', def);
  w.withHint(hint);
  return w;
}

function wOptions(name: string, def: string, options: string[], hint: string): WidgetDef {
  const w: WidgetDef = new WidgetDef(name, 'options', def);
  w.withOptions(options).withHint(hint);
  return w;
}

function wImage(name: string, hint: string): WidgetDef {
  const w: WidgetDef = new WidgetDef(name, 'image', '');
  w.withHint(hint);
  return w;
}

function build(): NodeDef[] {
  const defs: NodeDef[] = [];

  // ---- sources -------------------------------------------------------------
  let d: NodeDef = new NodeDef('core.image', '输入图片', '输入', '从相册读取一张图片，作为画布输入。');
  d.outputs = [img('image')];
  d.widgets = [wImage('path', '点「选择图片」从相册导入')];
  defs.push(d);

  d = new NodeDef('core.prompt', '提示词', '输入', '正向/负向提示词，供后端采样节点使用。');
  d.outputs = [txt('text')];
  d.widgets = [
    wText('prompt', 'a lovely cat holding a sign that says Nightmare', '正向提示词'),
    wText('negative', '', '负向提示词')
  ];
  defs.push(d);

  // ---- image ops -----------------------------------------------------------
  d = new NodeDef('image.info', '图像信息', '图像', '读出图片尺寸与像素格式。');
  d.inputs = [img('image')];
  d.outputs = [txt('info')];
  defs.push(d);

  d = new NodeDef('image.resize', '缩放', '图像', '把图片缩放到指定尺寸。');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [
    wInt('width', 512, 16, 2048, '目标宽度'),
    wInt('height', 512, 16, 2048, '目标高度'),
    wOptions('mode', '拉伸', ['拉伸', '等比'], '等比时按宽高框裁剪后缩放')
  ];
  defs.push(d);

  d = new NodeDef('image.crop', '裁剪', '图像', '按像素矩形裁剪。');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [
    wInt('x', 0, 0, 4096, '左边距'),
    wInt('y', 0, 0, 4096, '上边距'),
    wInt('width', 256, 1, 4096, '宽度'),
    wInt('height', 256, 1, 4096, '高度')
  ];
  defs.push(d);

  d = new NodeDef('image.fit', '适配画布', '图像', '等比放进指定画布，空白处填充颜色。');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [
    wInt('width', 512, 16, 2048, '画布宽度'),
    wInt('height', 512, 16, 2048, '画布高度'),
    wStr('pad', '#101426', '填充色 #rrggbb')
  ];
  defs.push(d);

  d = new NodeDef('image.rotate', '旋转', '图像', '顺时针旋转 90/180/270 度。');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [wOptions('angle', '90', ['90', '180', '270'], '旋转角度')];
  defs.push(d);

  d = new NodeDef('image.flip', '翻转', '图像', '水平或垂直镜像。');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [wOptions('axis', '水平', ['水平', '垂直', '双向'], '翻转轴')];
  defs.push(d);

  d = new NodeDef('image.grayscale', '灰度', '图像', '按亮度加权转灰度。');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  defs.push(d);

  d = new NodeDef('image.invert', '反相', '图像', 'RGB 取反。');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  defs.push(d);

  d = new NodeDef('image.adjust', '调色', '图像', '亮度 / 对比度 / 饱和度。');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [
    wFloat('brightness', 0, -1, 1, 0.05, '亮度'),
    wFloat('contrast', 0, -1, 1, 0.05, '对比度'),
    wFloat('saturation', 0, -1, 1, 0.05, '饱和度')
  ];
  defs.push(d);

  d = new NodeDef('image.blend', '混合', '图像', '按 alpha 混合两张同尺寸图片。');
  d.inputs = [img('a'), img('b')];
  d.outputs = [img('image')];
  d.widgets = [wFloat('alpha', 0.5, 0, 1, 0.01, 'b 的权重')];
  defs.push(d);

  // ---- backend nodes -------------------------------------------------------
  d = new NodeDef('sd.clip_encode', '文本编码', '模型', '把提示词编码成 latent（需要 Nightmare 后端）。');
  d.tier = 1;
  d.inputs = [txt('text')];
  d.outputs = [lat('latent')];
  d.widgets = [wStr('model', '', '留空使用后端当前模型')];
  defs.push(d);

  d = new NodeDef('sd.sample', '扩散采样', '模型', '在 NPU 上采样出图（需要 Nightmare 后端）。');
  d.tier = 1;
  d.inputs = [lat('latent')];
  d.outputs = [img('image')];
  d.widgets = [
    wStr('model', '', '模型 id，留空使用当前模型'),
    wInt('steps', 20, 1, 60, '采样步数'),
    wFloat('cfg', 7, 0, 20, 0.1, 'CFG'),
    wInt('seed', 0, 0, 2147483647, '0 = 每次随机'),
    wOptions('scheduler', 'euler', ['euler', 'dpm++', 'ddim', 'lcm'], '调度器'),
    wInt('width', 512, 64, 2048, '宽度'),
    wInt('height', 512, 64, 2048, '高度'),
    wFloat('denoise', 1, 0, 1, 0.01, '图生图强度')
  ];
  defs.push(d);

  d = new NodeDef('image.upscale', '超分', '模型', '用后端的超分模型放大图片（需要 Nightmare 后端）。');
  d.tier = 1;
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [wFloat('scale', 2, 1.5, 4, 0.5, '放大倍数')];
  defs.push(d);

  d = new NodeDef('vl.describe', '图像描述', '模型', '让后端的视觉模型描述图片（需要 Nightmare 后端）。');
  d.tier = 1;
  d.inputs = [img('image')];
  d.outputs = [txt('text')];
  d.widgets = [wText('prompt', '描述这张图片', '给视觉模型的指令')];
  defs.push(d);

  // ---- local tools ---------------------------------------------------------
  d = new NodeDef('ai.tts', '语音朗读', '工具', '调用系统离线语音合成朗读文本（设备端，无网络）。');
  d.inputs = [txt('text')];
  d.widgets = [
    wOptions('language', '中文', ['中文', 'English'], '发音语言'),
    wInt('rate', 0, -4, 4, '语速微调（部分音色支持）')
  ];
  defs.push(d);

  // ---- output --------------------------------------------------------------
  d = new NodeDef('core.output', '输出', '输出', '把图片放进取景框，运行结束后进入结果栏。');
  d.inputs = [img('image')];
  d.widgets = [wStr('name', '', '结果名称（可留空）')];
  defs.push(d);

  return defs;
}

export class Catalog {
  private static defs: NodeDef[] = build();
  private static index: Map<string, NodeDef> = Catalog.buildIndex();

  private static buildIndex(): Map<string, NodeDef> {
    const m: Map<string, NodeDef> = new Map<string, NodeDef>();
    for (let i = 0; i < Catalog.defs.length; i++) {
      m.set(Catalog.defs[i].type, Catalog.defs[i]);
    }
    return m;
  }

  static all(): NodeDef[] {
    return Catalog.defs;
  }

  static get(type: string): NodeDef | undefined {
    return Catalog.index.get(type);
  }

  static categories(): string[] {
    const out: string[] = [];
    for (let i = 0; i < Catalog.defs.length; i++) {
      const c: string = Catalog.defs[i].category;
      if (out.indexOf(c) < 0) {
        out.push(c);
      }
    }
    return out;
  }

  static of(category: string): NodeDef[] {
    const out: NodeDef[] = [];
    for (let i = 0; i < Catalog.defs.length; i++) {
      if (Catalog.defs[i].category === category) {
        out.push(Catalog.defs[i]);
      }
    }
    return out;
  }
}
