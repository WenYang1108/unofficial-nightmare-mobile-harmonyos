/**
 * Shared canvas geometry + palette helpers used by both the page and the node cards.
 */
import { NodeDef, PortDef } from './Types';

// Node card geometry (flow units = vp at zoom 1).
export const CARD_W: number = 236;
export const HEADER_H: number = 40;
export const PORT_TOP: number = 44;
export const PORT_ROW: number = 28;
export const SUMMARY_H: number = 28;
/** Distance of the port dots from the left/right card edges (flow units). */
export const PORT_INSET: number = 13;

export function typeColor(type: string): string {
  if (type === 'TEXT') {
    return '#2BD9A8';
  }
  if (type === 'LATENT') {
    return '#FF7A5C';
  }
  if (type === 'AUDIO') {
    return '#FFC15C';
  }
  return '#4FA3FF';
}

/** Vertical offset of a port's centre inside the node card. */
export function portOffset(def: NodeDef, port: string, isInput: boolean): number {
  const list: PortDef[] = isInput ? def.inputs : def.outputs;
  for (let i = 0; i < list.length; i++) {
    if (list[i].name === port) {
      return PORT_TOP + i * PORT_ROW + PORT_ROW / 2;
    }
  }
  return PORT_TOP + PORT_ROW / 2;
}

/** Approximate card height (used for fitting the view). */
export function cardHeight(def: NodeDef): number {
  const rows: number = Math.max(def.inputs.length, def.outputs.length);
  let extra: number = 0;
  if (def.widgets.length > 0) {
    extra = SUMMARY_H;
  }
  return HEADER_H + rows * PORT_ROW + 10 + extra;
}

/** Bilingual label for a widget (Chinese / English) shown in the inspector. */
export function widgetLabel(name: string): string {
  switch (name) {
    case 'prompt': return '描述文字 / Prompt';
    case 'negative': return '不想要的内容 / Negative';
    case 'path': return '图片 / Image';
    case 'width': return '宽度 / Width';
    case 'height': return '高度 / Height';
    case 'mode': return '模式 / Mode';
    case 'x': return '左边距 / X';
    case 'y': return '上边距 / Y';
    case 'pad': return '填充色 / Pad';
    case 'angle': return '角度 / Angle';
    case 'axis': return '轴向 / Axis';
    case 'brightness': return '亮度 / Brightness';
    case 'contrast': return '对比度 / Contrast';
    case 'saturation': return '饱和度 / Saturation';
    case 'alpha': return '混合度 / Alpha';
    case 'model': return '模型 / Model';
    case 'steps': return '步数 / Steps';
    case 'cfg': return '引导系数 / CFG';
    case 'seed': return '种子 / Seed';
    case 'scheduler': return '调度器 / Scheduler';
    case 'denoise': return '重绘幅度 / Denoise';
    case 'scale': return '缩放倍率 / Scale';
    case 'name': return '名称 / Name';
    case 'language': return '语言 / Language';
    case 'rate': return '语速 / Rate';
    default: return name;
  }
}

/** Short Chinese-only widget label used on the node card summary line. */
export function widgetShort(name: string): string {
  switch (name) {
    case 'prompt': return '描述';
    case 'negative': return '负向';
    case 'path': return '图片';
    case 'width': return '宽';
    case 'height': return '高';
    case 'mode': return '模式';
    case 'x': return 'X';
    case 'y': return 'Y';
    case 'pad': return '填充';
    case 'angle': return '角度';
    case 'axis': return '轴向';
    case 'brightness': return '亮度';
    case 'contrast': return '对比度';
    case 'saturation': return '饱和度';
    case 'alpha': return '混合度';
    case 'model': return '模型';
    case 'steps': return '步数';
    case 'cfg': return 'CFG';
    case 'seed': return '种子';
    case 'scheduler': return '调度';
    case 'denoise': return '重绘';
    case 'scale': return '倍率';
    case 'name': return '名称';
    case 'language': return '语言';
    case 'rate': return '语速';
    default: return name;
  }
}

/** Bilingual label for an enum option (value stays as stored; only the label changes). */
export function optionLabel(widget: string, value: string): string {
  if (widget === 'mode') {
    if (value === '拉伸') return '拉伸 / Stretch';
    if (value === '等比') return '等比 / Cover';
  } else if (widget === 'axis') {
    if (value === '水平') return '水平 / Horizontal';
    if (value === '垂直') return '垂直 / Vertical';
    if (value === '双向') return '双向 / Both';
  } else if (widget === 'language') {
    if (value === '中文') return '中文 / Chinese';
    if (value === 'English') return '英文 / English';
  } else if (widget === 'angle') {
    return `${value}°`;
  } else if (widget === 'scheduler') {
    if (value === 'euler') return '欧拉 / Euler';
    if (value === 'dpm++') return 'DPM++';
    if (value === 'ddim') return 'DDIM';
    if (value === 'lcm') return 'LCM';
  }
  return value;
}

/** Bilingual label for a port (the port id stays as stored in the flow). */
export function portLabel(name: string): string {
  switch (name) {
    case 'image': return '图像 / Image';
    case 'text': return '文本 / Text';
    case 'latent': return '潜变量 / Latent';
    case 'info': return '信息 / Info';
    case 'a': return '图像 A / Image A';
    case 'b': return '图像 B / Image B';
    default: return name;
  }
}
