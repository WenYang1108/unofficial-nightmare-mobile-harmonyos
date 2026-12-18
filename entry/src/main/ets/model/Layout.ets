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
