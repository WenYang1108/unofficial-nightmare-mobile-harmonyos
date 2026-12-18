/**
 * Nightmare for HarmonyOS — node catalog (bilingual: 中文 / English).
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
  let d: NodeDef = new NodeDef('core.image', '输入图片 / Image', '输入 / Input', '从相册选一张图片作为输入。 / Pick a photo as input.');
  d.outputs = [img('image')];
  d.widgets = [wImage('path', '点「选择图片 / Pick」从相册导入')];
  defs.push(d);

  d = new NodeDef('core.prompt', 'AI 提示词 / Prompt', '输入 / Input', '写你想让 AI 画什么；只有后端模型节点会读它。 / What the AI should draw; backend nodes only.');
  d.outputs = [txt('text')];
  d.widgets = [
    wText('prompt', '', '例如：一只橘猫举着写有 Nightmare 的牌子\n(e.g. a ginger cat holding a sign that says Nightmare)'),
    wText('negative', '', '不想出现的内容，可留空 / What to avoid (optional)')
  ];
  defs.push(d);

  // ---- image ops -----------------------------------------------------------
  d = new NodeDef('image.info', '图像信息 / Info', '图像 / Image', '读出图片尺寸。 / Read image size.');
  d.inputs = [img('image')];
  d.outputs = [txt('info')];
  defs.push(d);

  d = new NodeDef('image.resize', '缩放 / Resize', '图像 / Image', '缩放到指定尺寸。 / Resize to target size.');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [
    wInt('width', 512, 16, 2048, '目标宽度 / Target width'),
    wInt('height', 512, 16, 2048, '目标高度 / Target height'),
    wOptions('mode', '拉伸', ['拉伸', '等比'], '拉伸或等比裁切 / Stretch or cover-crop')
  ];
  defs.push(d);

  d = new NodeDef('image.crop', '裁剪 / Crop', '图像 / Image', '按像素矩形裁剪。 / Crop a pixel rectangle.');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [
    wInt('x', 0, 0, 4096, '左边距 / Left offset'),
    wInt('y', 0, 0, 4096, '上边距 / Top offset'),
    wInt('width', 256, 1, 4096, '宽度 / Width'),
    wInt('height', 256, 1, 4096, '高度 / Height')
  ];
  defs.push(d);

  d = new NodeDef('image.fit', '适配画布 / Fit', '图像 / Image', '等比放进画布，空白填色。 / Letterbox with pad colour.');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [
    wInt('width', 512, 16, 2048, '画布宽度 / Canvas width'),
    wInt('height', 512, 16, 2048, '画布高度 / Canvas height'),
    wStr('pad', '#101426', '填充色 / Pad colour #rrggbb')
  ];
  defs.push(d);

  d = new NodeDef('image.rotate', '旋转 / Rotate', '图像 / Image', '顺时针旋转 90/180/270°。 / Rotate 90/180/270°.');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [wOptions('angle', '90', ['90', '180', '270'], '旋转角度 / Angle')];
  defs.push(d);

  d = new NodeDef('image.flip', '翻转 / Flip', '图像 / Image', '水平或垂直镜像。 / Mirror H/V.');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [wOptions('axis', '水平', ['水平', '垂直', '双向'], '翻转轴 / Axis')];
  defs.push(d);

  d = new NodeDef('image.grayscale', '灰度 / Grayscale', '图像 / Image', '按亮度加权转灰度。 / Luminance grayscale.');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  defs.push(d);

  d = new NodeDef('image.invert', '反相 / Invert', '图像 / Image', 'RGB 取反。 / Invert RGB.');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  defs.push(d);

  d = new NodeDef('image.adjust', '调色 / Adjust', '图像 / Image', '亮度/对比度/饱和度。 / Brightness / Contrast / Saturation.');
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [
    wFloat('brightness', 0, -1, 1, 0.05, '亮度 / Brightness'),
    wFloat('contrast', 0, -1, 1, 0.05, '对比度 / Contrast'),
    wFloat('saturation', 0, -1, 1, 0.05, '饱和度 / Saturation')
  ];
  defs.push(d);

  d = new NodeDef('image.blend', '混合 / Blend', '图像 / Image', '按 alpha 混合两张图。 / Alpha-blend two images.');
  d.inputs = [img('a'), img('b')];
  d.outputs = [img('image')];
  d.widgets = [wFloat('alpha', 0.5, 0, 1, 0.01, 'b 的权重 / Weight of b')];
  defs.push(d);

  // ---- backend nodes -------------------------------------------------------
  d = new NodeDef('sd.clip_encode', '文本编码 / Text Encode', '模型 / Model', '提示词 → latent（需要后端）。 / Prompt → latent (needs backend).');
  d.tier = 1;
  d.inputs = [txt('text')];
  d.outputs = [lat('latent')];
  d.widgets = [wStr('model', '', '留空用当前模型 / Empty = current model')];
  defs.push(d);

  d = new NodeDef('sd.sample', '扩散采样 / Sampler', '模型 / Model', '在 NPU 上采样出图（需要后端）。 / Sample on NPU (needs backend).');
  d.tier = 1;
  d.inputs = [lat('latent')];
  d.outputs = [img('image')];
  d.widgets = [
    wStr('model', '', '模型 id，留空用当前模型 / Model id (empty = current)'),
    wInt('steps', 20, 1, 60, '采样步数 / Steps'),
    wFloat('cfg', 7, 0, 20, 0.1, 'CFG'),
    wInt('seed', 0, 0, 2147483647, '0 = 每次随机 / 0 = random each run'),
    wOptions('scheduler', 'euler', ['euler', 'dpm++', 'ddim', 'lcm'], '调度器 / Scheduler'),
    wInt('width', 512, 64, 2048, '宽度 / Width'),
    wInt('height', 512, 64, 2048, '高度 / Height'),
    wFloat('denoise', 1, 0, 1, 0.01, '图生图强度 / Denoise strength')
  ];
  defs.push(d);

  d = new NodeDef('image.upscale', '超分 / Upscale', '模型 / Model', '用后端超分模型放大（需要后端）。 / Upscale with backend (needs backend).');
  d.tier = 1;
  d.inputs = [img('image')];
  d.outputs = [img('image')];
  d.widgets = [wFloat('scale', 2, 1.5, 4, 0.5, '放大倍数 / Scale factor')];
  defs.push(d);

  d = new NodeDef('vl.describe', '图像描述 / Describe', '模型 / Model', '让后端视觉模型描述图片（需要后端）。 / Describe image (needs backend).');
  d.tier = 1;
  d.inputs = [img('image')];
  d.outputs = [txt('text')];
  d.widgets = [wText('prompt', '描述这张图片', '给视觉模型的指令 / Instruction for the VLM')];
  defs.push(d);

  // ---- local tools ---------------------------------------------------------
  d = new NodeDef('ai.tts', '语音朗读 / Speak', '工具 / Tools', '用系统离线语音朗读文本。 / Read text with offline TTS.');
  d.inputs = [txt('text')];
  d.widgets = [
    wOptions('language', '中文', ['中文', 'English'], '发音语言 / Language'),
    wInt('rate', 0, -4, 4, '语速微调 / Rate')
  ];
  defs.push(d);

  // ---- output --------------------------------------------------------------
  d = new NodeDef('core.output', '输出 / Output', '输出 / Output', '图片进入结果栏。 / Send image to results.');
  d.inputs = [img('image')];
  d.widgets = [wStr('name', '', '结果名称，可留空 / Result name (optional)')];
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
