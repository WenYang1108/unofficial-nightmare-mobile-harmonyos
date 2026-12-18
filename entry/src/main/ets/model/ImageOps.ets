/**
 * Nightmare for HarmonyOS — on-device image engine.
 *
 * Everything here is plain ArkTS over RGBA8888 byte buffers (no native libs, no NDK),
 * so the tier-0 half of the catalogue really runs on the device. Images are decoded
 * with @ohos.multimedia.image and transformed pixel by pixel, then re-encoded.
 */
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';

/** A decoded image as tightly packed RGBA8888 bytes. */
export class Rgba {
  data: Uint8Array = new Uint8Array(0);
  width: number = 0;
  height: number = 0;

  constructor(data: Uint8Array, width: number, height: number) {
    this.data = data;
    this.width = width;
    this.height = height;
  }
}

export class ImageOps {
  /** Decode a sandbox file into an editable RGBA PixelMap. */
  static async decodeFile(path: string): Promise<image.PixelMap> {
    if (!fileIo.accessSync(path)) {
      throw new Error(`图片文件不存在：${path}`);
    }
    let src: image.ImageSource | undefined = undefined;
    try {
      src = image.createImageSource(path);
      const info: image.ImageInfo = src.getImageInfoSync();
      const opt: image.DecodingOptions = ImageOps.decodingOptions(info.size.width, info.size.height);
      return await src.createPixelMap(opt);
    } finally {
      if (src !== undefined) {
        try {
          await src.release();
        } catch (e) {
          // already released / failed to decode — ignore
        }
      }
    }
  }

  /** Decode an encoded image buffer (downloaded result / file bytes). */
  static async decodeBuffer(buf: ArrayBuffer): Promise<image.PixelMap> {
    let src: image.ImageSource | undefined = undefined;
    try {
      src = image.createImageSource(buf);
      const info: image.ImageInfo = src.getImageInfoSync();
      const opt: image.DecodingOptions = ImageOps.decodingOptions(info.size.width, info.size.height);
      return await src.createPixelMap(opt);
    } finally {
      if (src !== undefined) {
        try {
          await src.release();
        } catch (e) {
          // ignore
        }
      }
    }
  }

  /** Decode a picker URI (file://media/... or file://docs/...). */
  static async decodeUri(uri: string): Promise<image.PixelMap> {
    const file: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    try {
      let src: image.ImageSource | undefined = undefined;
      try {
        src = image.createImageSource(file.fd);
        const info: image.ImageInfo = src.getImageInfoSync();
        const opt: image.DecodingOptions = ImageOps.decodingOptions(info.size.width, info.size.height);
        return await src.createPixelMap(opt);
      } finally {
        if (src !== undefined) {
          try {
            await src.release();
          } catch (e) {
            // ignore
          }
        }
      }
    } finally {
      fileIo.closeSync(file);
    }
  }

  private static decodingOptions(w: number, h: number): image.DecodingOptions {
    const opt: image.DecodingOptions = {};
    opt.desiredPixelFormat = image.PixelMapFormat.RGBA_8888;
    opt.editable = true;
    const maxSide: number = Math.max(w, h);
    if (maxSide > 2048) {
      const scale: number = 2048 / maxSide;
      opt.desiredSize = { width: Math.round(w * scale), height: Math.round(h * scale) };
    }
    return opt;
  }

  /** Encode a PNG and write it to a sandbox path. */
  static async savePng(pm: image.PixelMap, path: string): Promise<string> {
    const packer: image.ImagePacker = image.createImagePacker();
    const opt: image.PackingOption = { format: 'image/png', quality: 100 };
    const mode: number = fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
    const file: fileIo.File = fileIo.openSync(path, mode);
    try {
      await packer.packToFile(pm, file.fd, opt);
      fileIo.fsyncSync(file.fd);
    } finally {
      fileIo.closeSync(file);
      await packer.release();
    }
    return path;
  }

  static async encodePng(pm: image.PixelMap): Promise<ArrayBuffer> {
    const packer: image.ImagePacker = image.createImagePacker();
    const opt: image.PackingOption = { format: 'image/png', quality: 100 };
    try {
      return await packer.packToData(pm, opt);
    } finally {
      await packer.release();
    }
  }

  static async toRgba(pm: image.PixelMap): Promise<Rgba> {
    const info: image.ImageInfo = pm.getImageInfoSync();
    const w: number = info.size.width;
    const h: number = info.size.height;
    const stride: number = pm.getBytesNumberPerRow();
    const buf: ArrayBuffer = new ArrayBuffer(pm.getPixelBytesNumber());
    await pm.readPixelsToBuffer(buf);
    const src: Uint8Array = new Uint8Array(buf);
    const rowBytes: number = w * 4;
    if (stride === rowBytes) {
      return new Rgba(src, w, h);
    }
    const out: Uint8Array = new Uint8Array(rowBytes * h);
    for (let y = 0; y < h; y++) {
      out.set(src.subarray(y * stride, y * stride + rowBytes), y * rowBytes);
    }
    return new Rgba(out, w, h);
  }

  static toPixelMap(rgba: Rgba): image.PixelMap {
    const opt: image.InitializationOptions = {
      size: { width: rgba.width, height: rgba.height },
      srcPixelFormat: image.PixelMapFormat.RGBA_8888,
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: true
    };
    return image.createPixelMapSync(rgba.data.buffer as ArrayBuffer, opt);
  }

  static of(pm: image.PixelMap): Promise<image.PixelMap> {
    return ImageOps.toRgba(pm).then((rgba: Rgba) => {
      return ImageOps.toPixelMap(rgba);
    });
  }

  // ---- pixel operations ----------------------------------------------------

  /** Bilinear resize. */
  static async resize(pm: image.PixelMap, width: number, height: number, mode: string): Promise<image.PixelMap> {
    const r: Rgba = await ImageOps.toRgba(pm);
    const tw: number = Math.max(1, Math.round(width));
    const th: number = Math.max(1, Math.round(height));
    if (mode === '等比') {
      return ImageOps.toPixelMap(ImageOps.resizeCover(r, tw, th));
    }
    return ImageOps.toPixelMap(ImageOps.resizeStretch(r, tw, th));
  }

  private static resizeStretch(src: Rgba, tw: number, th: number): Rgba {
    const sw: number = src.width;
    const sh: number = src.height;
    const dst: Uint8Array = new Uint8Array(tw * th * 4);
    const sxRatio: number = sw / tw;
    const syRatio: number = sh / th;
    for (let y = 0; y < th; y++) {
      const fy: number = (y + 0.5) * syRatio - 0.5;
      const y0: number = Math.max(0, Math.min(sh - 1, Math.floor(fy)));
      const y1: number = Math.max(0, Math.min(sh - 1, y0 + 1));
      const wy: number = Math.max(0, Math.min(1, fy - y0));
      for (let x = 0; x < tw; x++) {
        const fx: number = (x + 0.5) * sxRatio - 0.5;
        const x0: number = Math.max(0, Math.min(sw - 1, Math.floor(fx)));
        const x1: number = Math.max(0, Math.min(sw - 1, x0 + 1));
        const wx: number = Math.max(0, Math.min(1, fx - x0));
        const i00: number = (y0 * sw + x0) * 4;
        const i01: number = (y0 * sw + x1) * 4;
        const i10: number = (y1 * sw + x0) * 4;
        const i11: number = (y1 * sw + x1) * 4;
        const o: number = (y * tw + x) * 4;
        for (let c = 0; c < 4; c++) {
          const top: number = src.data[i00 + c] * (1 - wx) + src.data[i01 + c] * wx;
          const bot: number = src.data[i10 + c] * (1 - wx) + src.data[i11 + c] * wx;
          dst[o + c] = Math.round(top * (1 - wy) + bot * wy);
        }
      }
    }
    return new Rgba(dst, tw, th);
  }

  /** Center-crop to target aspect, then resize to exactly tw x th. */
  private static resizeCover(src: Rgba, tw: number, th: number): Rgba {
    const sw: number = src.width;
    const sh: number = src.height;
    const targetAspect: number = tw / th;
    const srcAspect: number = sw / sh;
    let cw: number = sw;
    let ch: number = sh;
    if (srcAspect > targetAspect) {
      cw = Math.max(1, Math.round(sh * targetAspect));
    } else {
      ch = Math.max(1, Math.round(sw / targetAspect));
    }
    const cx: number = Math.floor((sw - cw) / 2);
    const cy: number = Math.floor((sh - ch) / 2);
    const cropped: Rgba = ImageOps.cropRgba(src, cx, cy, cw, ch);
    return ImageOps.resizeStretch(cropped, tw, th);
  }

  private static cropRgba(src: Rgba, x: number, y: number, w: number, h: number): Rgba {
    const sw: number = src.width;
    const sh: number = src.height;
    const cx: number = Math.max(0, Math.min(sw - 1, Math.round(x)));
    const cy: number = Math.max(0, Math.min(sh - 1, Math.round(y)));
    const cw: number = Math.max(1, Math.min(sw - cx, Math.round(w)));
    const ch: number = Math.max(1, Math.min(sh - cy, Math.round(h)));
    const dst: Uint8Array = new Uint8Array(cw * ch * 4);
    for (let row = 0; row < ch; row++) {
      const so: number = ((cy + row) * sw + cx) * 4;
      dst.set(src.data.subarray(so, so + cw * 4), row * cw * 4);
    }
    return new Rgba(dst, cw, ch);
  }

  static async crop(pm: image.PixelMap, x: number, y: number, w: number, h: number): Promise<image.PixelMap> {
    const r: Rgba = await ImageOps.toRgba(pm);
    return ImageOps.toPixelMap(ImageOps.cropRgba(r, x, y, w, h));
  }

  /** Letterbox into w x h with a solid pad colour. */
  static async fit(pm: image.PixelMap, width: number, height: number, pad: string): Promise<image.PixelMap> {
    const r: Rgba = await ImageOps.toRgba(pm);
    const tw: number = Math.max(1, Math.round(width));
    const th: number = Math.max(1, Math.round(height));
    const scale: number = Math.min(tw / r.width, th / r.height);
    const iw: number = Math.max(1, Math.round(r.width * scale));
    const ih: number = Math.max(1, Math.round(r.height * scale));
    const scaled: Rgba = ImageOps.resizeStretch(r, iw, ih);
    const dst: Uint8Array = new Uint8Array(tw * th * 4);
    const rgb: number[] = ImageOps.parseColor(pad);
    for (let i = 0; i < tw * th; i++) {
      dst[i * 4] = rgb[0];
      dst[i * 4 + 1] = rgb[1];
      dst[i * 4 + 2] = rgb[2];
      dst[i * 4 + 3] = 255;
    }
    const ox: number = Math.floor((tw - iw) / 2);
    const oy: number = Math.floor((th - ih) / 2);
    for (let y = 0; y < ih; y++) {
      const srcOff: number = y * iw * 4;
      const dstOff: number = ((oy + y) * tw + ox) * 4;
      dst.set(scaled.data.subarray(srcOff, srcOff + iw * 4), dstOff);
    }
    return ImageOps.toPixelMap(new Rgba(dst, tw, th));
  }

  private static parseColor(hex: string): number[] {
    let s: string = hex.trim();
    if (s.startsWith('#')) {
      s = s.substring(1);
    }
    if (s.length !== 6) {
      return [16, 20, 38];
    }
    const r: number = parseInt(s.substring(0, 2), 16);
    const g: number = parseInt(s.substring(2, 4), 16);
    const b: number = parseInt(s.substring(4, 6), 16);
    if (isNaN(r) || isNaN(g) || isNaN(b)) {
      return [16, 20, 38];
    }
    return [r, g, b];
  }

  static async rotate(pm: image.PixelMap, angle: number): Promise<image.PixelMap> {
    const r: Rgba = await ImageOps.toRgba(pm);
    let a: number = Math.round(angle / 90) * 90;
    a = ((a % 360) + 360) % 360;
    if (a === 0) {
      return ImageOps.toPixelMap(r);
    }
    const w: number = r.width;
    const h: number = r.height;
    const dst: Uint8Array = new Uint8Array(w * h * 4);
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const si: number = (y * w + x) * 4;
        let dx: number = x;
        let dy: number = y;
        if (a === 90) {
          dx = h - 1 - y;
          dy = x;
        } else if (a === 180) {
          dx = w - 1 - x;
          dy = h - 1 - y;
        } else {
          dx = y;
          dy = w - 1 - x;
        }
        const di: number = (dy * (a === 180 ? w : h) + dx) * 4;
        dst[di] = r.data[si];
        dst[di + 1] = r.data[si + 1];
        dst[di + 2] = r.data[si + 2];
        dst[di + 3] = r.data[si + 3];
      }
    }
    const nw: number = a === 180 ? w : h;
    const nh: number = a === 180 ? h : w;
    return ImageOps.toPixelMap(new Rgba(dst, nw, nh));
  }

  static async flip(pm: image.PixelMap, axis: string): Promise<image.PixelMap> {
    const r: Rgba = await ImageOps.toRgba(pm);
    const w: number = r.width;
    const h: number = r.height;
    const dst: Uint8Array = new Uint8Array(w * h * 4);
    const doH: boolean = axis === '水平' || axis === '双向';
    const doV: boolean = axis === '垂直' || axis === '双向';
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        const sx: number = doH ? w - 1 - x : x;
        const sy: number = doV ? h - 1 - y : y;
        const si: number = (sy * w + sx) * 4;
        const di: number = (y * w + x) * 4;
        dst[di] = r.data[si];
        dst[di + 1] = r.data[si + 1];
        dst[di + 2] = r.data[si + 2];
        dst[di + 3] = r.data[si + 3];
      }
    }
    return ImageOps.toPixelMap(new Rgba(dst, w, h));
  }

  static async grayscale(pm: image.PixelMap): Promise<image.PixelMap> {
    const r: Rgba = await ImageOps.toRgba(pm);
    const n: number = r.width * r.height;
    for (let i = 0; i < n; i++) {
      const o: number = i * 4;
      const g: number = Math.round(r.data[o] * 0.299 + r.data[o + 1] * 0.587 + r.data[o + 2] * 0.114);
      r.data[o] = g;
      r.data[o + 1] = g;
      r.data[o + 2] = g;
    }
    return ImageOps.toPixelMap(r);
  }

  static async invert(pm: image.PixelMap): Promise<image.PixelMap> {
    const r: Rgba = await ImageOps.toRgba(pm);
    const n: number = r.width * r.height;
    for (let i = 0; i < n; i++) {
      const o: number = i * 4;
      r.data[o] = 255 - r.data[o];
      r.data[o + 1] = 255 - r.data[o + 1];
      r.data[o + 2] = 255 - r.data[o + 2];
    }
    return ImageOps.toPixelMap(r);
  }

  static async adjust(pm: image.PixelMap, brightness: number, contrast: number, saturation: number): Promise<image.PixelMap> {
    const r: Rgba = await ImageOps.toRgba(pm);
    const n: number = r.width * r.height;
    const cb: number = brightness * 255;
    const cc: number = 1 + contrast;
    const cs: number = 1 + saturation;
    for (let i = 0; i < n; i++) {
      const o: number = i * 4;
      let rr: number = r.data[o] + cb;
      let gg: number = r.data[o + 1] + cb;
      let bb: number = r.data[o + 2] + cb;
      rr = (rr - 128) * cc + 128;
      gg = (gg - 128) * cc + 128;
      bb = (bb - 128) * cc + 128;
      const luma: number = rr * 0.299 + gg * 0.587 + bb * 0.114;
      rr = luma + (rr - luma) * cs;
      gg = luma + (gg - luma) * cs;
      bb = luma + (bb - luma) * cs;
      r.data[o] = ImageOps.clamp8(rr);
      r.data[o + 1] = ImageOps.clamp8(gg);
      r.data[o + 2] = ImageOps.clamp8(bb);
    }
    return ImageOps.toPixelMap(r);
  }

  private static clamp8(v: number): number {
    if (v < 0) {
      return 0;
    }
    if (v > 255) {
      return 255;
    }
    return Math.round(v);
  }

  static async blend(a: image.PixelMap, b: image.PixelMap, alpha: number): Promise<image.PixelMap> {
    const ra: Rgba = await ImageOps.toRgba(a);
    let rb: Rgba = await ImageOps.toRgba(b);
    if (rb.width !== ra.width || rb.height !== ra.height) {
      rb = ImageOps.resizeStretch(rb, ra.width, ra.height);
    }
    const t: number = Math.max(0, Math.min(1, alpha));
    const n: number = ra.width * ra.height;
    for (let i = 0; i < n; i++) {
      const o: number = i * 4;
      for (let c = 0; c < 4; c++) {
        ra.data[o + c] = Math.round(ra.data[o + c] * (1 - t) + rb.data[o + c] * t);
      }
    }
    return ImageOps.toPixelMap(ra);
  }

  /** Compose a thumbnail PixelMap (used by the results strip). */
  static async thumbnail(pm: image.PixelMap, side: number): Promise<image.PixelMap> {
    const info: image.ImageInfo = pm.getImageInfoSync();
    const w: number = info.size.width;
    const h: number = info.size.height;
    const scale: number = Math.min(side / w, side / h);
    return ImageOps.resize(pm, Math.max(1, Math.round(w * scale)), Math.max(1, Math.round(h * scale)), '拉伸');
  }
}
