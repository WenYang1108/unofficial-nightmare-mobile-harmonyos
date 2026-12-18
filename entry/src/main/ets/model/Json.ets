/**
 * Nightmare for HarmonyOS — a small JSON reader.
 *
 * ArkTS forbids `any` and indexed access on non-dictionary types, which makes
 * navigating foreign JSON (a Nightmare flow document, an SSE payload) awkward.
 * This parser turns text into a `JVal` tree with explicit typed accessors.
 */

export class JVal {
  kind: string = 'null'; // object | array | string | number | bool | null
  str: string = '';
  num: number = 0;
  boolean: boolean = false;
  arr: JVal[] = [];
  obj: Map<string, JVal> = new Map<string, JVal>();

  static ofObject(): JVal {
    const v: JVal = new JVal();
    v.kind = 'object';
    return v;
  }

  has(key: string): boolean {
    return this.obj.has(key);
  }

  get(key: string): JVal | undefined {
    return this.obj.get(key);
  }

  getString(key: string, def: string): string {
    const v: JVal | undefined = this.obj.get(key);
    if (v === undefined) {
      return def;
    }
    if (v.kind === 'string') {
      return v.str;
    }
    if (v.kind === 'number') {
      return `${v.num}`;
    }
    if (v.kind === 'bool') {
      return v.boolean ? 'true' : 'false';
    }
    return def;
  }

  getNumber(key: string, def: number): number {
    const v: JVal | undefined = this.obj.get(key);
    if (v === undefined) {
      return def;
    }
    if (v.kind === 'number') {
      return v.num;
    }
    if (v.kind === 'string') {
      const n: number = parseFloat(v.str);
      if (!isNaN(n)) {
        return n;
      }
    }
    return def;
  }

  getBool(key: string, def: boolean): boolean {
    const v: JVal | undefined = this.obj.get(key);
    if (v === undefined) {
      return def;
    }
    if (v.kind === 'bool') {
      return v.boolean;
    }
    if (v.kind === 'string') {
      return v.str === 'true';
    }
    return def;
  }

  getArray(key: string): JVal[] {
    const v: JVal | undefined = this.obj.get(key);
    if (v === undefined || v.kind !== 'array') {
      return [];
    }
    return v.arr;
  }

  getObject(key: string): JVal | undefined {
    const v: JVal | undefined = this.obj.get(key);
    if (v === undefined || v.kind !== 'object') {
      return undefined;
    }
    return v;
  }

  keys(): string[] {
    const out: string[] = [];
    this.obj.forEach((v: JVal, k: string) => {
      out.push(k);
    });
    return out;
  }
}

class JsonParser {
  private s: string = '';
  private i: number = 0;

  parse(text: string): JVal {
    this.s = text;
    this.i = 0;
    this.ws();
    const v: JVal = this.value();
    this.ws();
    return v;
  }

  private ws(): void {
    while (this.i < this.s.length) {
      const c: string = this.s.charAt(this.i);
      if (c === ' ' || c === '\n' || c === '\r' || c === '\t') {
        this.i++;
      } else {
        break;
      }
    }
  }

  private value(): JVal {
    this.ws();
    if (this.i >= this.s.length) {
      return new JVal();
    }
    const c: string = this.s.charAt(this.i);
    if (c === '{') {
      return this.object();
    }
    if (c === '[') {
      return this.array();
    }
    if (c === '"') {
      const v: JVal = new JVal();
      v.kind = 'string';
      v.str = this.string();
      return v;
    }
    if (c === 't' || c === 'f') {
      const v: JVal = new JVal();
      v.kind = 'bool';
      if (this.s.startsWith('true', this.i)) {
        this.i += 4;
        v.boolean = true;
      } else {
        this.i += 5;
        v.boolean = false;
      }
      return v;
    }
    if (c === 'n') {
      this.i += 4;
      return new JVal();
    }
    return this.number();
  }

  private number(): JVal {
    const start: number = this.i;
    while (this.i < this.s.length) {
      const c: string = this.s.charAt(this.i);
      if ((c >= '0' && c <= '9') || c === '-' || c === '+' || c === '.' || c === 'e' || c === 'E') {
        this.i++;
      } else {
        break;
      }
    }
    const v: JVal = new JVal();
    v.kind = 'number';
    const n: number = parseFloat(this.s.substring(start, this.i));
    v.num = isNaN(n) ? 0 : n;
    return v;
  }

  private string(): string {
    let out: string = '';
    this.i++; // opening quote
    while (this.i < this.s.length) {
      const c: string = this.s.charAt(this.i);
      this.i++;
      if (c === '"') {
        break;
      }
      if (c === '\\') {
        const e: string = this.s.charAt(this.i);
        this.i++;
        if (e === 'n') {
          out += '\n';
        } else if (e === 't') {
          out += '\t';
        } else if (e === 'r') {
          out += '\r';
        } else if (e === 'b') {
          out += '\b';
        } else if (e === 'f') {
          out += '\f';
        } else if (e === 'u') {
          const hex: string = this.s.substring(this.i, this.i + 4);
          this.i += 4;
          out += String.fromCharCode(parseInt(hex, 16));
        } else {
          out += e;
        }
      } else {
        out += c;
      }
    }
    return out;
  }

  private array(): JVal {
    const v: JVal = new JVal();
    v.kind = 'array';
    this.i++; // [
    this.ws();
    if (this.s.charAt(this.i) === ']') {
      this.i++;
      return v;
    }
    while (this.i < this.s.length) {
      v.arr.push(this.value());
      this.ws();
      const c: string = this.s.charAt(this.i);
      this.i++;
      if (c === ']') {
        break;
      }
      this.ws();
    }
    return v;
  }

  private object(): JVal {
    const v: JVal = JVal.ofObject();
    this.i++; // {
    this.ws();
    if (this.s.charAt(this.i) === '}') {
      this.i++;
      return v;
    }
    while (this.i < this.s.length) {
      this.ws();
      if (this.s.charAt(this.i) !== '"') {
        break;
      }
      const key: string = this.string();
      this.ws();
      if (this.s.charAt(this.i) === ':') {
        this.i++;
      }
      v.obj.set(key, this.value());
      this.ws();
      const c: string = this.s.charAt(this.i);
      this.i++;
      if (c === '}') {
        break;
      }
    }
    return v;
  }
}

export class Json {
  static parse(text: string): JVal {
    return new JsonParser().parse(text);
  }
}
