/**
 * Nightmare for HarmonyOS — flow + settings persistence.
 *
 * Flows are stored in the original app's format-2 JSON (see Backend.exportFlow), so a
 * flow exported here can be opened by the Android app and vice versa. Settings live
 * in a small JSON file in the app sandbox (no permissions required).
 */
import { fileIo } from '@kit.CoreFileKit';
import { Backend } from './Backend';
import { Flow, Settings } from './Types';
import { Json, JVal } from './Json';

export class Store {
  private static flowsDir: string = '';
  private static settingsPath: string = '';
  private static lastPath: string = '';

  static init(filesDir: string): void {
    Store.flowsDir = `${filesDir}/flows`;
    Store.settingsPath = `${filesDir}/settings.json`;
    Store.lastPath = `${filesDir}/last-flow.json`;
    try {
      if (!fileIo.accessSync(Store.flowsDir)) {
        fileIo.mkdirSync(Store.flowsDir, true);
      }
    } catch (e) {
      console.error(`[store] mkdir failed ${JSON.stringify(e)}`);
    }
  }

  private static write(path: string, text: string): boolean {
    try {
      const mode: number = fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
      const f: fileIo.File = fileIo.openSync(path, mode);
      try {
        fileIo.writeSync(f.fd, text);
      } finally {
        fileIo.closeSync(f);
      }
      return true;
    } catch (e) {
      console.error(`[store] write ${path} failed ${JSON.stringify(e)}`);
      return false;
    }
  }

  private static read(path: string): string {
    try {
      if (!fileIo.accessSync(path)) {
        return '';
      }
      const st: fileIo.Stat = fileIo.statSync(path);
      if (st.size <= 0) {
        return '';
      }
      return fileIo.readTextSync(path);
    } catch (e) {
      console.error(`[store] read ${path} failed ${JSON.stringify(e)}`);
      return '';
    }
  }

  // ---- flows ---------------------------------------------------------------

  static saveFlow(flow: Flow, name: string): boolean {
    const safe: string = Store.safeName(name);
    const ok: boolean = Store.write(`${Store.flowsDir}/${safe}.json`, Backend.exportFlow(flow));
    if (ok) {
      Store.saveLast(flow);
    }
    return ok;
  }

  static saveLast(flow: Flow): void {
    Store.write(Store.lastPath, Backend.exportFlow(flow));
  }

  static loadLast(): Flow | undefined {
    const text: string = Store.read(Store.lastPath);
    if (text.length === 0) {
      return undefined;
    }
    return Store.parse(text);
  }

  static listFlows(): string[] {
    const out: string[] = [];
    try {
      if (!fileIo.accessSync(Store.flowsDir)) {
        return out;
      }
      const names: string[] = fileIo.listFileSync(Store.flowsDir);
      for (let i = 0; i < names.length; i++) {
        const n: string = names[i];
        if (n.endsWith('.json')) {
          out.push(n.substring(0, n.length - 5));
        }
      }
    } catch (e) {
      console.error(`[store] list failed ${JSON.stringify(e)}`);
    }
    out.sort();
    return out;
  }

  static loadFlow(name: string): Flow | undefined {
    const text: string = Store.read(`${Store.flowsDir}/${Store.safeName(name)}.json`);
    if (text.length === 0) {
      return undefined;
    }
    return Store.parse(text);
  }

  static deleteFlow(name: string): void {
    try {
      const p: string = `${Store.flowsDir}/${Store.safeName(name)}.json`;
      if (fileIo.accessSync(p)) {
        fileIo.unlinkSync(p);
      }
    } catch (e) {
      console.error(`[store] delete failed ${JSON.stringify(e)}`);
    }
  }

  private static parse(text: string): Flow | undefined {
    try {
      const v: JVal = Json.parse(text);
      if (v.kind !== 'object') {
        return undefined;
      }
      return Backend.importFlow(v);
    } catch (e) {
      console.error(`[store] parse failed ${JSON.stringify(e)}`);
      return undefined;
    }
  }

  private static safeName(name: string): string {
    let out: string = '';
    for (let i = 0; i < name.length; i++) {
      const c: string = name.charAt(i);
      if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c === '-' || c === '_') {
        out += c;
      } else {
        out += '_';
      }
    }
    if (out.length === 0) {
      out = 'flow';
    }
    return out;
  }

  // ---- settings ------------------------------------------------------------

  static saveSettings(s: Settings): void {
    const text: string = `{"backendHost":"${Store.esc(s.backendHost)}","backendPort":${s.backendPort},` +
      `"backendToken":"${Store.esc(s.backendToken)}","useBackend":${s.useBackend},"accent":${s.accent}}`;
    Store.write(Store.settingsPath, text);
  }

  static loadSettings(): Settings {
    const s: Settings = new Settings();
    const text: string = Store.read(Store.settingsPath);
    if (text.length === 0) {
      return s;
    }
    try {
      const v: JVal = Json.parse(text);
      s.backendHost = v.getString('backendHost', '');
      s.backendPort = Math.round(v.getNumber('backendPort', 8080));
      s.backendToken = v.getString('backendToken', '');
      s.useBackend = v.getBool('useBackend', false);
      s.accent = Math.round(v.getNumber('accent', 0));
    } catch (e) {
      console.error(`[store] settings parse failed ${JSON.stringify(e)}`);
    }
    return s;
  }

  private static esc(text: string): string {
    let out: string = '';
    for (let i = 0; i < text.length; i++) {
      const c: string = text.charAt(i);
      if (c === '"' || c === '\\') {
        out += '\\' + c;
      } else if (c === '\n') {
        out += '\\n';
      } else {
        out += c;
      }
    }
    return out;
  }
}
