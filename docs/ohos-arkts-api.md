# HarmonyOS 26 / ArkTS API cheat-sheet — verified against the installed SDK

Source of truth (no web docs, no guessing):

- OpenHarmony SDK: `C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\ets\` → `api/*.d.ts` (470), `kits/*.d.ts` (47), `component/*.d.ts` (121), plus ArkTS-specific declarations in `arkts/*.d.ets` (`@arkts.collections`, `@arkts.lang`, `@arkts.math.Decimal`, `@arkts.utils`)
- HMS SDK: `C:\Program Files\Huawei\DevEco Studio\sdk\default\hms\ets\` → `api/`, `kits/`
- Target project: `H:\DSH\deepseek\ig5phigros` — `build-profile.json5` has `targetSdkVersion` / `compatibleSdkVersion` = `26.0.0`, `runtimeOS: "HarmonyOS"`, stage model. House style: `import { x } from '@kit.X'`, `getContext(this).filesDir`, `hilog`.

How to read this file:

- Signatures are **copied verbatim** (including optional `?`), followed by `file:line` in the SDK and the `@since` / `@deprecated` tags from the doc block immediately above the declaration.
- API 26 uses **two version formats** in doc tags: old `@since 18` and new `@since 26.0.0`. Both are readable.
- `@kit.*` is preferred; every kit listed below was checked to actually re-export the module.
- Anything newer than API 26 is **not** in this SDK; anything marked deprecated still compiles but you get warnings.
- `Context`, `getContext(component?: Object)` and `px2vp(value: number)` are **global** ambient declarations in `component/common.d.ts` (`getContext` :1366, `px2vp` :6045) — no import needed in `.ets`.

Import map (all verified):

| Need | Import |
|---|---|
| image / PixelMap | `import { image } from '@kit.ImageKit';` |
| fileIo, picker | `import { fileIo, picker } from '@kit.CoreFileKit';` |
| photoAccessHelper | `import { photoAccessHelper } from '@kit.MediaLibraryKit';` |
| http, connection | `import { http, connection } from '@kit.NetworkKit';` |
| preferences | `import { preferences } from '@kit.ArkData';` |
| media (AVPlayer) | `import { media } from '@kit.MediaKit';` |
| TTS | `import { textToSpeech } from '@kit.CoreSpeechKit';` (HMS kit, see §9) |
| window, promptAction | `import { window, promptAction } from '@kit.ArkUI';` |
| SaveButton (security component) | global UI component, no import |
| Context / common types | `import { common } from '@kit.AbilityKit';` |
| hilog | `import { hilog } from '@kit.PerformanceAnalysisKit';` |

---

## 1. PixelMap / image decoding

```ts
import { image } from '@kit.ImageKit';
```

### Constructors (all `image.d.ts`, namespace `image`)

```ts
function createImageSource(uri: string): ImageSource;                                   // image.d.ts:4182  @since 6
function createImageSource(uri: string, options: SourceOptions): ImageSource;           // image.d.ts:4204  @since 9
function createImageSource(fd: number): ImageSource;                                    // image.d.ts:4220  @since 7
function createImageSource(fd: number, options: SourceOptions): ImageSource;            // image.d.ts:4239  @since 9
function createImageSource(buf: ArrayBuffer): ImageSource;                              // image.d.ts:4258  @since 9
function createImageSource(buf: ArrayBuffer, options: SourceOptions): ImageSource;      // image.d.ts:4279  @since 9
function createImageSource(rawfile: resourceManager.RawFileDescriptor, options?: SourceOptions): ImageSource; // image.d.ts:4296 @since 11

function createPixelMap(colors: ArrayBuffer, options: InitializationOptions): Promise<PixelMap>;      // image.d.ts:3884 @since 8
function createPixelMapSync(colors: ArrayBuffer, options: InitializationOptions): PixelMap;          // image.d.ts:3899 @since 12
function createPixelMapSync(options: InitializationOptions): PixelMap;                               // image.d.ts:3968 @since 12
function createPixelMapFromPixels(pixels: ArrayBuffer, param: InitializationOptions): Promise<PixelMap>; // image.d.ts:3809 **@since 26.0.0** (new in API 26: copies + converts existing pixel data)
function createPixelMapFromPixelsSync(pixels: ArrayBuffer, param: InitializationOptions): PixelMap;    // @since 26.0.0
function createPixelMapUsingAllocator(colors: ArrayBuffer, param: InitializationOptions, allocatorType?: AllocatorType): Promise<PixelMap>; // @since 13

function createImagePacker(): ImagePacker;                                              // image.d.ts:4374  @since 6
```

> **Docs claim `createImageSource(uri)` supports only the app sandbox path.** A `file://media/...` photo URI works reliably through `createImageSource(fd)` (§6).

### `ImageSource.createPixelMap`

```ts
createPixelMap(options?: DecodingOptions): Promise<PixelMap>;                  // image.d.ts:11816 @since 7
createPixelMap(callback: AsyncCallback<PixelMap>): void;                        // image.d.ts:11845 @since 7
createPixelMap(options: DecodingOptions, callback: AsyncCallback<PixelMap>): void; // image.d.ts:11875 @since 9
getImageInfoSync(index?: number): ImageInfo;                                   // image.d.ts:11787 @since 12
```

### `image.InitializationOptions` (image.d.ts:3412, `@since 8`)

```ts
interface InitializationOptions {
  size: Size;                        // @since 8   (required)
  srcPixelFormat?: PixelMapFormat;   // @since 12  default BGRA_8888
  pixelFormat?: PixelMapFormat;      // @since 8   default RGBA_8888
  editable?: boolean;                // @since 8   default false  <-- REQUIRED for scale/rotate/crop/flip/... in-place
  alphaType?: AlphaType;             // @since 9   default IMAGE_ALPHA_TYPE_PREMUL
  scaleMode?: ScaleMode;             // @since 9   default 0
}
```

### `image.DecodingOptions` (image.d.ts:3239, `@since 7`)

```ts
interface DecodingOptions {
  index?: number;                       // @since 7
  sampleSize?: number;                  // @since 7  currently only 1
  rotate?: number;                      // @since 7
  editable?: boolean;                   // @since 7  default false; false => writing pixels fails
  desiredSize?: Size;                   // @since 7  decode-time downscale/upscale (best for huge photos)
  desiredRegion?: Region;               // @since 7
  desiredPixelFormat?: PixelMapFormat;  // @since 7  only RGBA_8888, BGRA_8888, RGB_565
  fitDensity?: number;                  // @since 9
  desiredColorSpace?: colorSpaceManager.ColorSpaceManager; // @since 11
  desiredDynamicRange?: DecodingDynamicRange; // @since 12
  cropAndScaleStrategy?: CropAndScaleStrategy; // @since 18 (CROP_FIRST / SCALE_FIRST)
}
```

`interface Size { width: number; height: number; }` (the d.ts declares `Size` at image.d.ts:316; fields `width`/`height`).

### `ImageInfo` returned by `PixelMap.getImageInfo` (image.d.ts:2846)

```ts
interface ImageInfo {
  size: Size;                 // @since 6
  density: number;            // @since 9
  stride: number;             // @since 11  bytes per row; stride >= size.width * 4
  pixelFormat: PixelMapFormat; // @since 12
  alphaType: AlphaType;       // @since 12
  mimeType: string;           // @since 12
  isHdr: boolean;             // @since 12
}
```

### `PixelMap.getImageInfo` / buffer round-trip (all `PixelMap`, `@since` in comments)

```ts
getImageInfo(): Promise<ImageInfo>;                       // image.d.ts:4927  @since 7
getImageInfoSync(): ImageInfo;                            // image.d.ts:4952  @since 12
readPixelsToBuffer(dst: ArrayBuffer): Promise<void>;      // image.d.ts:4570  @since 7
readPixelsToBufferSync(dst: ArrayBuffer): void;           // image.d.ts:4605  @since 12
writeBufferToPixels(src: ArrayBuffer): Promise<void>;     // image.d.ts:4873  @since 7
writeBufferToPixelsSync(src: ArrayBuffer): void;          // image.d.ts:4907  @since 12
```

Minimal decode + raw RGBA round-trip:

```ts
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';

async function decodeAndTouch(path: string): Promise<image.PixelMap> {
  // 1) decode from a sandbox file, downscaled at decode time (cheap)
  const src: image.ImageSource = image.createImageSource(path);
  const opts: image.DecodingOptions = {
    desiredSize: { width: 512, height: 512 },
    desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
    editable: true
  };
  const pm: image.PixelMap = await src.createPixelMap(opts);
  await src.release();

  // 2) raw RGBA out, mutate, write back (buffer size = getPixelBytesNumber)
  const info: image.ImageInfo = pm.getImageInfoSync();
  const buf: ArrayBuffer = new ArrayBuffer(pm.getPixelBytesNumber());
  await pm.readPixelsToBuffer(buf);
  new Uint8Array(buf)[0] = 0;            // touch R of pixel 0
  await pm.writeBufferToPixels(buf);
  return pm;
}

// 3) build a PixelMap from a raw RGBA buffer you generated yourself
function fromRawRgba(rgba: ArrayBuffer, w: number, h: number): image.PixelMap {
  const init: image.InitializationOptions = {
    size: { width: w, height: h },
    srcPixelFormat: image.PixelMapFormat.RGBA_8888,
    pixelFormat: image.PixelMapFormat.RGBA_8888,
    editable: true
  };
  return image.createPixelMapSync(rgba, init);
}
```

Permission: **none**.

---

## 2. Image transforms and pixel-format enum

Exact API-26 state of `image.PixelMap` (image.d.ts:4502):

```ts
scale(x: number, y: number): Promise<void>;                                 // image.d.ts:5233  @since 9
scale(x: number, y: number, level: AntiAliasingLevel): Promise<void>;       // image.d.ts:5269  @since 12
scale(x: number, y: number, callback: AsyncCallback<void>): void;           // image.d.ts:5217  @since 9
applyScale(x: number, y: number, level?: AntiAliasingLevel): Promise<void>; // image.d.ts:5178  @since 26.0.0

rotate(angle: number): Promise<void>;                                       // image.d.ts:5487  @since 9
applyRotate(angle: number): Promise<void>;                                  // image.d.ts:5436  @since 26.0.0

flip(horizontal: boolean, vertical: boolean): Promise<void>;                // image.d.ts:5579  @since 9
applyFlip(horizontal: boolean, vertical: boolean): Promise<void>;           // image.d.ts:5523  @since 26.0.0

crop(region: Region): Promise<void>;                                        // image.d.ts:5669  @since 9
applyCrop(region: Region): Promise<void>;                                   // image.d.ts:5618  @since 26.0.0

translate(x: number, y: number): Promise<void>;                             // image.d.ts:5395  @since 9
applyTranslate(x: number, y: number): Promise<void>;                        // image.d.ts:5339  @since 26.0.0

opacity(rate: number): Promise<void>;                                       // image.d.ts:5056  @since 9
setOpacity(value: number): Promise<void>;                                   // image.d.ts:5006  @since 9 (name differs from `opacity`)

getBytesNumberPerRow(): number;                                             // image.d.ts:4963  @since 7
getPixelBytesNumber(): number;                                              // image.d.ts:4974  @since 7
release(): Promise<void>;                                                   // image.d.ts:5868  @since 7
createAlphaPixelmap(): Promise<PixelMap>;                                   // image.d.ts:5125  @since 9
readonly isEditable: boolean;                                               // @since 7
```

**`resize` does NOT exist in API 26** (nor did it in any earlier API). To resize use `scale()`/`applyScale()` or `DecodingOptions.desiredSize`, or re-encode with `PackingOption` after scaling. `scale`/`rotate`/`flip`/`crop`/`translate`/`opacity` mutate the PixelMap in place and need an **editable** PixelMap (`editable: true`); the new `apply*` family (API 26) is the recommended replacement and is documented as having better exception handling. Note `applyScale` takes **percentage** units, `scale` takes a **factor**.

`interface Region { size: Size; x: number; y: number; }` (image.d.ts:2751).

`enum AntiAliasingLevel` (image.d.ts:2495, `@since 18`): `NONE = 0`, `LOW = 1`, `MEDIUM = 2`, `HIGH = 3`.
`enum ScaleMode` (image.d.ts:2538): `FIT_TARGET_SIZE = 0`, `CENTER_CROP = 1`.

### `image.PixelMapFormat` (image.d.ts:124)

| value | constant | @since |
|---|---|---|
| 0 | `UNKNOWN` | 7 |
| 1 | `ARGB_8888` | 18 |
| 2 | `RGB_565` | 7 |
| 3 | `RGBA_8888` | 7 |
| 4 | `BGRA_8888` | 9 |
| 5 | `RGB_888` | 9 |
| 6 | `ALPHA_8` | 9 |
| 7 | `RGBA_F16` | 9 |
| 8 | `NV21` | 9 |
| 9 | `NV12` | 9 |
| 10 | `RGBA_1010102` | 12 |
| 11 | `YCBCR_P010` | 12 |
| 12 | `YCRCB_P010` | 12 |
| 14 | `Y8` | 26.0.0 |
| 15 | `ALPHA_U8` | 26.0.0 |
| 16 | `ALPHA_F16` | 26.0.0 |
| 102 | `ASTC_4x4` | 18 |

Also `enum AlphaType` (image.d.ts:2388): `UNKNOWN = 0`, `OPAQUE = 1`, `PREMUL = 2`, `UNPREMUL = 3`.

```ts
import { image } from '@kit.ImageKit';

async function editInPlace(pm: image.PixelMap): Promise<void> {
  // scale is a FACTOR (2 => 200%), applyScale is PERCENT
  await pm.applyScale(200, 200, image.AntiAliasingLevel.MEDIUM);
  await pm.applyRotate(90);
  await pm.applyFlip(true, false);                       // horizontal flip
  const r: image.Region = { size: { width: 100, height: 100 }, x: 10, y: 10 };
  await pm.applyCrop(r);
  await pm.setOpacity(0.8);
  // read-back sizing helpers:
  const perRow: number = pm.getBytesNumberPerRow();      // includes stride padding!
  const total: number = pm.getPixelBytesNumber();
  console.info(`${perRow} ${total} ${pm.isEditable}`);
}
```

Permission: **none**.

---

## 3. Encode / save files

```ts
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
```

### ImagePacker (image.d.ts:12800)

```ts
packToData(source: ImageSource, options: PackingOption): Promise<ArrayBuffer>;   // @since 13
packToData(source: PixelMap, options: PackingOption): Promise<ArrayBuffer>;     // @since 13
packToFile(source: ImageSource, fd: number, options: PackingOption): Promise<void>; // @since 11
packToFile(source: PixelMap, fd: number, options: PackingOption): Promise<void>;    // @since 11
release(): Promise<void>;                                                       // @since 6
// DEPRECATED since 13, @useinstead image.ImagePacker#packToData:
packing(source: ImageSource, option: PackingOption): Promise<ArrayBuffer>;      // @since 6  @deprecated 13
packing(source: PixelMap, option: PackingOption): Promise<ArrayBuffer>;         // @since 8  @deprecated 13
```

> **Signature change to remember:** `packing()` is deprecated since API 13; use `packToData()` (or `packToFile()` when you already have an fd).

### `image.PackingOption` (image.d.ts:3013, `@since 6`)

```ts
interface PackingOption {
  format: string;                 // 'image/jpeg' | 'image/png' | 'image/webp' | 'image/heic'|'image/heif' (12+) ...
  quality: number;                // 0..100; JPEG/HEIF only, PNG/WebP are lossless. REQUIRED.
  bufferSize?: number;            // @since 9  default 25 MB; irrelevant for packToFile
  desiredDynamicRange?: PackingDynamicRange; // @since 12
  needsPackProperties?: boolean;  // @since 12  pack EXIF etc.
  maxEmbedThumbnailDimension?: number; // @since 26.0.0
  tiffPackingOptions?: PackingOptionsForTiff; // @since 26.0.0
  backgroundColor?: number;       // @since 26.0.0  0xRRGGBB, used when JPEG target drops alpha
  sizeLimit?: PackingSizeLimit;   // @since 26.0.0
  needsPackGPS?: boolean;         // @since 26.0.0  default true
}
```

### `@ohos.file.fs` (`fileIo`) sync APIs (verified verbatim)

```ts
declare function openSync(path: string, mode?: number): File;                        // @ohos.file.fs.d.ts:2634 @since 9
declare function writeSync(fd: number, buffer: ArrayBuffer | string, options?: WriteOptions): number; // :3651 @since 9
declare function readSync(fd: number, buffer: ArrayBuffer, options?: ReadOptions): number;            // :2744 @since 9
declare function closeSync(file: number | File): void;                               // :416  @since 9
declare function statSync(file: string | number): Stat;                              // :3235 @since 9
declare function mkdirSync(path: string): void;                                      // :1890 @since 9
declare function mkdirSync(path: string, recursion: boolean): void;                  // :1918 @since 9
declare function copyFileSync(src: string | number, dest: string | number, mode?: number): void; // :855 @since 9
declare function accessSync(path: string, mode?: AccessModeType): boolean;           // :336  @since 9
```

`namespace OpenMode` (file.fs.d.ts:127) — **a namespace of consts, not an enum**, values are octal:

```ts
const READ_ONLY = 0o0;  const WRITE_ONLY = 0o1;  const READ_WRITE = 0o2;
const CREATE = 0o100;   const TRUNC = 0o1000;    const APPEND = 0o2000;  const NONBLOCK = 0o4000;
// DIR / NOFOLLOW / SYNC also exist; combine with bitwise |
```

`Stat` (file.fs.d.ts:4824) has `readonly size: number`, `readonly mode: number`, `readonly uid/gid`, `isDirectory(): boolean`.

Sandbox dirs: `getContext(this).filesDir`, `getContext(this).cacheDir` (exactly the house style in `entry/src/main/ets/pages/Index.ets:73-74`). Writable without any permission.

Encode + write to sandbox:

```ts
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';

async function saveJpeg(pm: image.PixelMap, filesDir: string): Promise<string> {
  const packer: image.ImagePacker = image.createImagePacker();
  const opt: image.PackingOption = { format: 'image/jpeg', quality: 92 };
  const outPath: string = `${filesDir}/out_${Date.now()}.jpg`;

  const mode: number = fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC;
  const file: fileIo.File = fileIo.openSync(outPath, mode);
  try {
    await packer.packToFile(pm, file.fd, opt);      // writes directly, no 25MB buffer limit
    fileIo.fsyncSync(file.fd);
  } finally {
    fileIo.closeSync(file);
    await packer.release();
  }
  const st: fileIo.Stat = fileIo.statSync(outPath);
  console.info(`wrote ${st.size} bytes to ${outPath}`);
  return outPath;
}

// or encode into memory:
async function toPngBytes(pm: image.PixelMap): Promise<ArrayBuffer> {
  const packer: image.ImagePacker = image.createImagePacker();
  const opt: image.PackingOption = { format: 'image/png', quality: 100 };
  const data: ArrayBuffer = await packer.packToData(pm, opt);
  await packer.release();
  return data;
}
```

Permission: **none** (sandbox only).

---

## 4. User-visible file pickers

```ts
import { picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
```

**Important API-26 deprecation:** `picker.PhotoViewPicker`, `picker.PhotoSelectOptions`, `picker.PhotoSelectResult`, `picker.PhotoSaveOptions`, `picker.PhotoViewMIMETypes` are **all deprecated since API 12/18** with `@useinstead @ohos.file.photoAccessHelper:photoAccessHelper.PhotoViewPicker` etc. So for photo selection use `photoAccessHelper.PhotoViewPicker`; `picker.DocumentViewPicker` is **not** deprecated and is the right tool for "save to Downloads/Documents".

### Photo selection — `photoAccessHelper.PhotoViewPicker` (non-deprecated)

```ts
class PhotoViewPicker {                                       // @ohos.file.photoAccessHelper.d.ts:4443 @since 10
  select(option?: PhotoSelectOptions): Promise<PhotoSelectResult>;   // :4474 @since 10
  select(option: PhotoSelectOptions, callback: AsyncCallback<PhotoSelectResult>): void;
  select(callback: AsyncCallback<PhotoSelectResult>): void;
  // no explicit constructor declared -> `new photoAccessHelper.PhotoViewPicker()` is valid
}

class PhotoSelectOptions extends BaseSelectOptions {          // :4219 @since 11
  // inherited from BaseSelectOptions (:3701):
  MIMEType?: PhotoViewMIMETypes;        // default IMAGE_VIDEO_TYPE
  maxSelectNumber?: number;             // default 50, max 500
  isSearchSupported?: boolean;
  isPhotoTakingSupported?: boolean;
  preselectedUris?: Array<string>;
  // own fields:
  isEditSupported?: boolean;            // @since 11
  isOriginalSupported?: boolean;        // @since 12
  completeButtonText?: CompleteButtonText; // @since 14
  maxPhotoSelectNumber?: number;        // @since 23
}

class PhotoSelectResult {                                     // :4387 @since 10
  photoUris: Array<string>;
  isOriginalPhoto: boolean;
  contextRecoveryInfo: ContextRecoveryInfo;                   // @since 21
}

export enum PhotoViewMIMETypes { IMAGE_TYPE = 'image/*', VIDEO_TYPE = 'video/*', IMAGE_VIDEO_TYPE = '*/*' } // :3555
```

### Document picker — `picker.DocumentViewPicker` (not deprecated)

```ts
class DocumentViewPicker {                                    // @ohos.file.picker.d.ts:628 @since 9
  constructor();                                              // @since 12 (deprecated since 18)
  constructor(context: Context);                              // @since 12 (recommended)
  select(option?: DocumentSelectOptions): Promise<Array<string>>;   // :679 @since 9
  save(option?: DocumentSaveOptions): Promise<Array<string>>;       // :721 @since 9
}

class DocumentSelectOptions {                                 // :420 @since 10
  defaultFilePathUri?: string;
  fileSuffixFilters?: Array<string>;   // ['Images (.png, .jpg)|.png,.jpg', ...]
  maxSelectNumber?: number;            // default 500
}
class DocumentSaveOptions {                                   // :564 @since 9
  newFileNames?: Array<string>;
  defaultFilePathUri?: string;
  fileSuffixChoices?: Array<string>;
  pickerMode?: DocumentPickerMode;     // @since 12: DocumentPickerMode.DEFAULT=0, DOWNLOAD=1
  autoCreateEmptyFile?: boolean;       // @since 23, default true
}
```

Pick one image and then read it (combined §4+§6 pattern):

```ts
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';

async function pickPhoto(): Promise<image.PixelMap> {
  const opt: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
  opt.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
  opt.maxSelectNumber = 1;

  const pickerInst = new photoAccessHelper.PhotoViewPicker();
  const res: photoAccessHelper.PhotoSelectResult = await pickerInst.select(opt);
  const uri: string = res.photoUris[0];

  const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
  try {
    const src: image.ImageSource = image.createImageSource(file.fd);
    const pm: image.PixelMap = await src.createPixelMap();
    await src.release();
    return pm;
  } finally {
    fileIo.closeSync(file);
  }
}
```

Save a generated file to Documents/Downloads (user chooses the target; URI returned is writable by your app):

```ts
import { picker } from '@kit.CoreFileKit';
import { fileIo } from '@kit.CoreFileKit';

async function saveViaPicker(context: Context, srcPath: string, name: string): Promise<void> {
  const saveOpt: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
  saveOpt.newFileNames = [name];                       // e.g. 'result.png'
  saveOpt.fileSuffixChoices = ['Image|.png'];

  const dvp = new picker.DocumentViewPicker(context);
  const uris: Array<string> = await dvp.save(saveOpt); // user picks folder; file is created
  if (uris.length === 0) return;

  const dst = fileIo.openSync(uris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
  const srcFile = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
  try {
    const st = fileIo.statSync(srcPath);
    const buf: ArrayBuffer = new ArrayBuffer(st.size);
    fileIo.readSync(srcFile.fd, buf);
    fileIo.writeSync(dst.fd, buf);
  } finally {
    fileIo.closeSync(srcFile);
    fileIo.closeSync(dst);
  }
}
```

Permission for both pickers: **none** (the picker UI runs in another process and returns a URI your app may open).

---

## 5. Saving into the system Gallery

```ts
import { photoAccessHelper } from '@kit.MediaLibraryKit';
```

Facts from the d.ts you must not miss:

- `getPhotoAccessHelper(context: Context): PhotoAccessHelper` — photoAccessHelper.d.ts:48, `@since 10`, no permission.
- `PhotoAccessHelper.createAsset(photoType: PhotoType, extension: string, options?: CreateOptions): Promise<string>` — :2316, `@permission ohos.permission.WRITE_IMAGEVIDEO`, `@since 10`.
- `PhotoAccessHelper.applyChanges(mediaChangeRequest: MediaChangeRequest): Promise<void>` — :2778, `@permission ohos.permission.WRITE_IMAGEVIDEO`, `@since 11`.
- `MediaAssetChangeRequest.createAssetRequest(context: Context, photoType: PhotoType, extension: string, options?: CreateOptions): MediaAssetChangeRequest` — :4849, `@since 11` (static; no permission tag on the static itself).
- `MediaAssetChangeRequest.createImageAssetRequest(context: Context, fileUri: string): MediaAssetChangeRequest` — :4790, `@since 11` (fileUri must be an **app-sandbox** URI).

**Which path works for a normal (non-system) app on HarmonyOS 26?**

`ohos.permission.WRITE_IMAGEVIDEO` (and `READ_IMAGEVIDEO`) are restricted media-library permissions: they are **not grantable to an ordinary third-party app** through `requestPermissions`. So `createAsset` / `applyChanges` alone will fail with `201 Permission denied`. The two supported normal-app paths are:

1. **Security component `SaveButton`** — the user tap on `SaveButton` grants a temporary `WRITE_IMAGEVIDEO`-equivalent authorization; inside its `onClick` callback you may then call `photoAccessHelper.createAsset(...)` and `fileIo` to write, or use `MediaAssetChangeRequest`. This is the documented "security component" approach referenced by the createAsset docs ("If you do not have the ohos.permission.WRITE_IMAGEVIDEO permission, you can create a media asset by using a security component or an authorization pop-up").
2. **`PhotoAccessHelper.showAssetsCreationDialog`** (a.k.a. authorization pop-up) — `showAssetsCreationDialog(srcFileUris: Array<string>, photoCreationConfigs: Array<PhotoCreationConfig>): Promise<Array<string>>`, photoAccessHelper.d.ts:2548, `@since 12`, **no `@permission` tag**. The src URIs must be media-file URIs obtained from the picker; the returned URIs are already granted write permission, so you can open them with `fileIo` and `writeSync` — no media-library permission needed.

`PhotoCreationConfig` (:1412): `{ title?: string; fileNameExtension: string; photoType: PhotoType; subtype?: PhotoSubtype; }`.

`SaveButton` (component/save_button.d.ts): `SaveButton()` or `SaveButton(options: SaveButtonOptions)`, `onClick(event: SaveButtonCallback)` where `type SaveButtonCallback = (event: ClickEvent, result: SaveButtonOnClickResult, error?: BusinessError<void>) => void;` (:355), `SaveButtonOptions { text?: SaveDescription; icon?: SaveIconStyle; buttonType?: ButtonType; }`, `SaveButtonOnClickResult { SUCCESS = 0, TEMPORARY_AUTHORIZATION_FAILED = 1, CANCELED_BY_USER = 2 }`.

Recommended minimal normal-app flow (security component, no manifest permission):

```ts
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';

@Entry
@Component
struct SaveDemo {
  @State savedUri: string = '';

  build() {
    Column({ space: 12 }) {
      // 1) the ONLY thing a normal app needs for gallery save: the security component
      SaveButton({ text: SaveDescription.DOWNLOAD })
        .onClick((event: ClickEvent, result: SaveButtonOnClickResult) => {
          if (result === SaveButtonOnClickResult.SUCCESS) {
            this.saveToGallery();
          }
        })
      Text(this.savedUri)
    }.width('100%')
  }

  // 2) temporary WRITE_IMAGEVIDEO authorization is active during this tap
  private async saveToGallery(): Promise<void> {
    const helper: photoAccessHelper.PhotoAccessHelper =
      photoAccessHelper.getPhotoAccessHelper(getContext(this));
    const uri: string = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
    const dst: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    // ... write your JPEG/PNG bytes into dst.fd with fileIo.writeSync(dst.fd, buf) ...
    fileIo.closeSync(dst);
    this.savedUri = uri;
  }
}
```

Notes: a security component must be fully visible, not obscured and not inside a scroll-jumping position at tap time — otherwise the temporary authorization is not granted. Also `PhotoAccessHelper.createAsset()` still needs the temporary grant; calling it without a `SaveButton` tap fails with `201`.

Manifest if you are a system/ACL app only (module.json5 `requestPermissions`): `ohos.permission.WRITE_IMAGEVIDEO`, `ohos.permission.READ_IMAGEVIDEO` — these need ACL/system privilege; do not plan on them for a normal app.

---

## 6. Read a user-picked URI → PixelMap

Supported `image.createImageSource` input forms in API 26: `uri` (the doc says **app sandbox path only**), `fd` (works for `file://media/...` and `file://docs/...`), `ArrayBuffer` (encoded image bytes, not raw pixels), `resourceManager.RawFileDescriptor` (rawfile), plus `CreateIncrementalSource(buf)` for streams. The `uri` overload exists but is documented as sandbox-only, so the reliable route for a picker URI is fd.

```ts
import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';

// uri = 'file://media/Photo/12/IMG_0001/IMG_0001.jpg' (from PhotoViewPicker) or
//       'file://docs/storage/Users/currentUser/Download/x.png' (from DocumentViewPicker)
async function uriToPixelMap(uri: string): Promise<image.PixelMap> {
  const file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);   // works for media/docs URIs
  try {
    const src: image.ImageSource = image.createImageSource(file.fd);
    const opt: image.DecodingOptions = { desiredPixelFormat: image.PixelMapFormat.RGBA_8888, editable: true };
    return await src.createPixelMap(opt);
  } finally {
    fileIo.closeSync(file);   // closing after decode is safe; keep it open if you decode lazily
  }
}
```

Do **not** close the fd before `createPixelMap()` resolves. No permission required for a URI returned by the pickers (temporary grant is attached to it).

---

## 7. HTTP client + network state

```ts
import { http, connection } from '@kit.NetworkKit';
```

```ts
function createHttp(): HttpRequest;                                             // @ohos.net.http.d.ts:66  @since 6
request(url: string, options?: HttpRequestOptions): Promise<HttpResponse>;      // :1500  @permission ohos.permission.INTERNET @since 6
request(url: string, options: HttpRequestOptions, callback: AsyncCallback<HttpResponse>): void; // :1436
request(url: string, callback: AsyncCallback<HttpResponse>): void;              // :1370
destroy(): void;                                                                // :1722
```

`HttpRequestOptions` (http.d.ts:75):

```ts
method?: RequestMethod;                                   // @since 6   default GET
extraData?: string | Object | ArrayBuffer;                // @since 6   POST body
expectDataType?: HttpDataType;                            // @since 9   STRING / OBJECT / ARRAY_BUFFER
usingCache?: boolean;                                     // @since 6
priority?: number;                                        // @since 6
header?: Object;                                          // @since 6   pass a Record<string,string>
readTimeout?: number;                                     // @since 6   ms
connectTimeout?: number;                                  // @since 6   ms
usingProtocol?: HttpProtocol;                             // @since 6
resumeFrom?: number;                                      // @since 11  download resume
maxLimit?: number;                                        // @since 11
multiFormDataList?: Array<MultiFormData>;                 // @since 11  multipart
certificatePinning?: CertificatePinning | CertificatePinning[]; // @since 12
maxRedirects?: number;                                    // @since 20
```

`HttpResponse` (http.d.ts:2446):

```ts
result: string | Object | ArrayBuffer;   // narrow with resultType / expectDataType
resultType: HttpDataType;
responseCode: ResponseCode | number;
header: Object;
cookies: string;
performanceTiming: PerformanceTiming;
```

`enum RequestMethod` (`@since 6`): GET, HEAD, OPTIONS, TRACE, DELETE, POST, PUT, CONNECT, PATCH. `enum HttpDataType` (`@since 9`): STRING, OBJECT, ARRAY_BUFFER.

Required manifest permission: `ohos.permission.INTERNET` (normal permission, declare in `module.json5`).

Network state: `connection.getDefaultNetSync(): NetHandle` (:182), `connection.hasDefaultNetSync(): boolean` (:524), `connection.getNetCapabilitiesSync(netHandle: NetHandle): NetCapabilities` (:349). `NetCapabilities` (:1808) contains `networkCap?: Array<NetCap>`; `enum NetCap` (:1939) — the meaningful one for "is there internet" is `NetCap.NET_CAPABILITY_INTERNET` (plus `NET_CAPABILITY_VALIDATED`). No permission for connection-state queries.

```ts
import { http, connection } from '@kit.NetworkKit';

async function postJson(url: string, body: string): Promise<string> {
  const headers: Record<string, string> = { 'Content-Type': 'application/json' };
  const req = http.createHttp();
  try {
    const resp: http.HttpResponse = await req.request(url, {
      method: http.RequestMethod.POST,
      header: headers,
      extraData: body,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 10000,
      readTimeout: 60000
    });
    if (resp.responseCode !== http.ResponseCode.OK) {
      throw new Error(`HTTP ${resp.responseCode}`);
    }
    return resp.result as string;
  } finally {
    req.destroy();          // MUST destroy, otherwise socket/memory leak
  }
}

function online(): boolean {
  if (!connection.hasDefaultNetSync()) return false;
  const caps: connection.NetCapabilities = connection.getNetCapabilitiesSync(connection.getDefaultNetSync());
  const list: Array<connection.NetCap> = caps.networkCap ?? [];
  return list.indexOf(connection.NetCap.NET_CAPABILITY_INTERNET) >= 0;
}
```

Permission: `ohos.permission.INTERNET`; network-state APIs: none.

---

## 8. Preferences (key-value storage)

```ts
import { preferences } from '@kit.ArkData';
```

```ts
type ValueType = number | string | boolean | Array<number> | Array<string> | Array<boolean> | Uint8Array | object | bigint; // @ohos.data.preferences.d.ts:62 @since 9

const MAX_KEY_LENGTH: number;    // :71  == 1,024 bytes   (@since 9)
const MAX_VALUE_LENGTH: number;  // :80  == 16 MB        (@since 9)

function getPreferences(context: Context, name: string, callback: AsyncCallback<Preferences>): void;  // :197 @since 9
function getPreferences(context: Context, name: string): Promise<Preferences>;                        // :240 @since 9
function getPreferences(context: Context, options: Options): Promise<Preferences>;                    // :262 @since 10
function getPreferencesSync(context: Context, options: Options): Preferences;                         // :284 @since 10

interface Options {                       // :134 @since 10
  name: string;                           // >0 and <=255 bytes, no slashes
  dataGroupId?: string | null | undefined;
  storageType?: StorageType | null | undefined;  // @since 18
}

interface Preferences {                   // :625 @since 9
  get(key: string, defValue: ValueType): Promise<ValueType>;
  getSync(key: string, defValue: ValueType): ValueType;
  put(key: string, value: ValueType): Promise<void>;
  has(key: string): Promise<boolean>;
  hasSync(key: string): boolean;
  delete(key: string): Promise<void>;
  clear(): Promise<void>;
  flush(): Promise<void>;                 // writes are in-memory until flush()
  on(type: 'change', callback: Callback<{ key: string }>): void;   // @since 10
  off(type: 'change', callback?: Callback<{ key: string }>): void; // @since 10
}
```

Context: use `getContext(this)` in a page/component (returns `Context`, which is exactly the parameter type), or `this.context` inside a `UIAbility`. Do not cache a Context across ability destruction.

```ts
import { preferences } from '@kit.ArkData';

async function prefsDemo(context: Context): Promise<void> {
  const store: preferences.Preferences =
    await preferences.getPreferences(context, 'ig5_settings');
  await store.put('nickname', 'ig5');                     // ValueType, <=16MB
  await store.put('best', 123456);
  await store.flush();                                    // persist to disk

  const v: preferences.ValueType = await store.get('best', 0);
  const n: number = v as number;                          // ValueType is a union -> cast
  const exists: boolean = await store.has('nickname');
  await store.delete('nickname');
  console.info(`${n} ${exists} ${preferences.MAX_VALUE_LENGTH}`);
}
// call from a component:  prefsDemo(getContext(this));   // `Context` is global (common.d.ts:1366)
```

Limits: key ≤ **1024 bytes**, value ≤ **16 MB**, `Options.name` 1–255 bytes without slashes. Permission: **none**.

---

## 9. TTS (system speech) — HMS-only kit

**Surprise:** `@kit.CoreSpeechKit` does **not** exist in the OpenHarmony SDK (`openharmony\ets\kits\` has no `@kit.CoreSpeechKit.d.ts`). It lives only in the HMS SDK: `C:\...\hms\ets\kits\@kit.CoreSpeechKit.d.ts` → `import textToSpeech from '@hms.ai.textToSpeech';`. This works because the project sets `runtimeOS: "HarmonyOS"` and DevEco compiles against the HMS SDK as well. `@since 4.1.0(11)` (HMS versioning), new event callbacks since `5.1.1(19)`.

```ts
import { textToSpeech } from '@kit.CoreSpeechKit';

function createEngine(createEngineParams: CreateEngineParams, callback: AsyncCallback<TextToSpeechEngine>): void;
function createEngine(createEngineParams: CreateEngineParams): Promise<TextToSpeechEngine>;

export interface TextToSpeechEngine {
  setListener(listener: SpeakListener): void;      // MUST be called before speak()
  speak(text: string, speakParams: SpeakParams): void;   // text <= 10,000 chars
  listVoices(params: VoiceQuery): Promise<Array<VoiceInfo>>;
  stop(): void;
  isBusy(): boolean;
  shutdown(): void;
}

export interface SpeakListener {
  onStart(requestId: string, response: StartResponse): void;
  onComplete(requestId: string, response: CompleteResponse): void;
  onStop(requestId: string, response: StopResponse): void;
  onError(requestId: string, errorCode: number, errorMessage: string): void;
}

export interface CreateEngineParams {
  language: string;    // 'zh-CN' recommended (zh_CN ok); 'en-US' recommended (en_US ok)
  person: number;      // zh-CN: 13 = Ling Xiaoshan female (0 also works), 21 = Ling Feizhe male (download)
  online: number;      // 0 = online (NOT supported currently); 1 = offline (supported)
  extraParams?: Record<string, Object>; // {'style','locate','name','isBackStage'}
}

export interface SpeakParams {
  requestId: string;   // letters/digits/Chinese
  extraParams?: Record<string, Object>;
}
```

No `@permission` tag anywhere in `@hms.ai.textToSpeech.d.ts` — TTS playback needs **no runtime permission** (it is not recording). It needs `SystemCapability.AI.TextToSpeech`. Offline voices: `online: 1`; the default Chinese timbre 13 works out of the box, other timbres ("download required" in the doc) need to be downloaded on-device first; on-device offline synthesis may also fail on devices without the speech engine → handle `1002300005 Create engine failed` / `1002300002 language not supported`.

```ts
import { textToSpeech } from '@kit.CoreSpeechKit';

async function speakDemo(): Promise<void> {
  const engine: textToSpeech.TextToSpeechEngine = await textToSpeech.createEngine({
    language: 'zh-CN',
    person: 13,
    online: 1
  });
  engine.setListener({
    onStart: (requestId: string): void => { console.info('tts start ' + requestId); },
    onComplete: (requestId: string): void => { console.info('tts done ' + requestId); },
    onStop: (requestId: string): void => {},
    onError: (requestId: string, code: number, msg: string): void => {
      console.error(`tts ${requestId} ${code} ${msg}`);
    }
  });
  const p: textToSpeech.SpeakParams = { requestId: 'req-1' };
  engine.speak('你好，这是离线语音合成。', p);
  engine.stop();
  engine.shutdown();   // free engine resources when leaving the page
}
```

---

## 10. Audio playback — `AVPlayer`

```ts
import { media } from '@kit.MediaKit';
```

```ts
function createAVPlayer(): Promise<AVPlayer>;                       // @ohos.multimedia.media.d.ts:86  @since 9
function createAVPlayer(callback: AsyncCallback<AVPlayer>): void;   // :61

interface AVPlayer {                                                // :2174
  url?: string;                    // :2865  @since 9  set source by URI/path
  fdSrc?: AVFileDescriptor;        // :2899  @since 9  set source by fd {fd, offset?, length?}
  dataSrc?: AVDataSrcDescriptor;   // :2934  @since 10 stream source
  loop: boolean;                   // :2948
  audioRendererInfo?: audio.AudioRendererInfo;  // :2987
  readonly currentTime: number;    // :3011
  readonly duration: number;       // :3025
  readonly state: AVPlayerState;   // :3034
  prepare(): Promise<void>;        // :2208
  play(): Promise<void>;           // :2232
  pause(): Promise<void>;          // :2256
  stop(): Promise<void>;           // :2280
  reset(): Promise<void>;          // @since 9
  release(): Promise<void>;        // :2328
  seek(timeMs: number, mode?: SeekMode): void;  // :2350
  on(type: 'stateChange', callback: OnAVPlayerStateChangeHandle): void;  // :3244
  off(type: 'stateChange', callback?: OnAVPlayerStateChangeHandle): void;
}
type AVPlayerState = 'idle' | 'initialized' | 'prepared' | 'playing'
                    | 'paused' | 'completed' | 'stopped' | 'released' | 'error';   // :1935
```

**Surprise: `AVPlayer` has NO `setSource()` method in API 26.** You set the source with a property assignment (`player.url = ...` or `player.fdSrc = { fd, offset, length }`); that assignment moves the player from `idle` to `initialized`, and only then may you call `prepare()`. (The old `AVPlayer.setSource`-style API does not exist in the OpenHarmony `@ohos.multimedia.media` at all; the state machine is driven by properties.)

State flow: `idle` → (set `url`/`fdSrc`/`dataSrc`) → `initialized` → `prepare()` → `prepared` → `play()` → `playing` ⇄ `paused` → `completed` → `stop()` → `stopped`; `reset()` → `idle`; `release()` → `released`. Play only when state is `prepared`/`paused`/`completed`.

```ts
import { media } from '@kit.MediaKit';
import { fileIo } from '@kit.CoreFileKit';

async function playFile(path: string): Promise<media.AVPlayer> {
  const player: media.AVPlayer = await media.createAVPlayer();
  player.on('stateChange', (state: string) => {
    if (state === 'initialized') {
      player.prepare();
    } else if (state === 'prepared') {
      player.play();
    } else if (state === 'error') {
      console.error('player error');
    }
  });
  player.on('error', (err: BusinessError) => {
    console.error(`avplayer ${err.code} ${err.message}`);
  });

  const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);   // keep fd until release()
  const fdSrc: media.AVFileDescriptor = {
    fd: file.fd,
    offset: 0,
    length: fileIo.statSync(path).size
  };
  player.fdSrc = fdSrc;      // -> initialized (stateChange fires)
  return player;
}

async function stopAndFree(player: media.AVPlayer, fd: number): Promise<void> {
  await player.release();
  fileIo.closeSync(fd);
}
```

Permission: **none** for local files. (For a network `url` you need `ohos.permission.INTERNET`.) Also add `ohos.permission.KEEP_BACKGROUND_RUNNING` only if you keep playing in the background — not needed for foreground playback.

---

## 11. UI / gestures / layout essentials (component/*.d.ts)

### Layout containers

- `Column({ space?: string | number })`, `Row({ space?: string | number })`, `Stack({ alignContent?: Alignment })`
- `Scroll(scroller?: Scroller)` + `.scrollable(ScrollDirection.Vertical)` + `.scrollBar(BarState.Auto)`
- `List({ space?: string | number, initialIndex?: number, scroller?: Scroller })` + `ListItem() { ... }`
- `Image(src: PixelMap | ResourceStr | DrawableDescriptor | ImageContent)` — image.d.ts:526 (`@since 12` variant adds `ImageContent`); `.objectFit(ImageFit.Contain)`, `.interpolation(ImageInterpolation.Medium)`
- `Navigation` + `NavPathStack` exist (navigation.d.ts); for an overlay/curve editor `Stack` is enough.

### Gestures (component/gesture.d.ts)

```ts
PanGesture(value?: { fingers?: number; direction?: PanDirection; distance?: number }): PanGestureInterface;  // :1631
PinchGesture(value?: { fingers?: number; distance?: number }): PinchGestureInterface;                        // :1803
GestureGroup(mode: GestureMode, ...gesture: GestureInterface[]): GestureGroupInterface;                      // :1998
declare enum GestureMode { Sequence, Parallel, Exclusive }                                                  // :157
// GestureEvent (:1012) fields: offsetX, offsetY, velocityX, scale, angle, fingerList, ...
```

`PanGestureInterface`/`PinchGestureInterface` are decorated with `.onActionStart((event: GestureEvent) => {})`, `.onActionUpdate(...)`, `.onActionEnd(...)`. For a 2D canvas: use `PanGesture({ fingers: 1 })` and read `event.offsetX/offsetY`; for zoom use `PinchGesture` and read `event.scale` (reset cumulative scale on `onActionEnd`).

```ts
@Entry
@Component
struct GestureDemo {
  @State scaleVal: number = 1;
  @State dx: number = 0;
  @State dy: number = 0;

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Image($r('app.media.startIcon'))
        .width(200)
        .height(200)
        .scale({ x: this.scaleVal, y: this.scaleVal })
        .translate({ x: this.dx, y: this.dy })
    }
    .width('100%')
    .height(300)
    .gesture(
      GestureGroup(GestureMode.Parallel,
        PanGesture({ fingers: 1, distance: 5 })
          .onActionUpdate((e: GestureEvent) => {
            this.dx += e.offsetX;
            this.dy += e.offsetY;
          }),
        PinchGesture({ fingers: 2 })
          .onActionUpdate((e: GestureEvent) => {
            this.scaleVal = e.scale;
          })
      )
    )
  }
}
```

### Canvas + `CanvasRenderingContext2D` (component/canvas.d.ts)

```ts
Canvas(context?: CanvasRenderingContext2D | DrawingRenderingContext): CanvasAttribute;   // canvas.d.ts:3472
CanvasAttribute.onReady(event: VoidCallback): CanvasAttribute;                          // :3559
// CanvasRenderingContext2D:
beginPath(): void;                                                                    // :1513
moveTo(x: number, y: number): void;                                                   // :489
lineTo(x: number, y: number): void;                                                   // :460
bezierCurveTo(cp1x: number, cp1y: number, cp2x: number, cp2y: number, x: number, y: number): void; // :377
closePath(): void;                                                                    // :390
stroke(): void;                                                                       // :1584
stroke(path: Path2D): void;                                                           // :1596
arc(x: number, y: number, radius: number, startAngle: number, endAngle: number, counterclockwise?: boolean): void; // :300
fillRect(x: number, y: number, w: number, h: number): void;                           // :2156
clearRect(x: number, y: number, w: number, h: number): void;                          // :2135
fillText(text: string, x: number, y: number, maxWidth?: number): void;                // :2316
lineWidth: number;                                                                    // :2063
strokeStyle: string | number | CanvasGradient | CanvasPattern;                        // :1663
fillStyle: string | number | CanvasGradient | CanvasPattern;                          // :1629
globalAlpha: number;                                                                  // :1374
lineCap: CanvasLineCap;  lineJoin: CanvasLineJoin;  font: string;  setLineDash(segments: number[]): void;
```

Bezier connection curve drawing:

```ts
import { hilog } from '@kit.PerformanceAnalysisKit';

@Entry
@Component
struct CurveDemo {
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(360)
      .backgroundColor('#0E1224')
      .onReady(() => {
        const c = this.ctx;
        c.clearRect(0, 0, 400, 360);
        c.lineWidth = 3;
        c.strokeStyle = '#7E8AB8';
        c.beginPath();
        c.moveTo(40, 300);
        c.bezierCurveTo(120, 300, 160, 60, 300, 60);   // cp1, cp2, end — connection curve
        c.stroke();
        c.fillStyle = '#8EF0C8';
        c.arc(40, 300, 5, 0, Math.PI * 2);
        c.fill();
        hilog.info(0x0000, 'curve', 'canvas ready');
      })
  }
}
```

Drawing is immediate-mode; re-issue the path in a method and call it from state-change handlers (there is no retained scene graph). `Canvas` has an `onResize`-style API via `.onSizeChange`, but for this app redraw from `onReady` + explicit `redraw()` calls is enough.

### `Image` with a PixelMap source

```ts
@State pm: image.PixelMap | undefined = undefined;

build() {
  Column() {
    if (this.pm !== undefined) {
      Image(this.pm)                 // ImageSource accepts PixelMap directly
        .width(200)
        .height(200)
        .objectFit(ImageFit.Contain)
    }
  }
}
```

The PixelMap is not copied; do not `release()` it while the `Image` is mounted.

### State decorators (compiler features, no d.ts)

- `@State v: T = init;` — component-owned, drives re-render.
- `@Prop v: T;` — one-way copy from parent.
- `@Link v: T;` — two-way, parent must pass `$v` and the parent property must be `@State` (or `@Link`).
- `@Observed class C { ... }` + `@ObjectLink c: C;` — observe property changes of a class instance nested in state; `@ObjectLink` must NOT be initialized locally and must be passed from the parent (the parent holds `@State c: C`). Works for one level of object; arrays of `@Observed` objects with `@ObjectLink` inside `ForEach`.
- `@Provide/@Consume` for deep trees; `AppStorageV2`/`PersistenceV2` (`@kit.ArkUI`) for global state.
- Class fields must be initialized at declaration or in the constructor (see gotchas), so `@State pm: image.PixelMap | undefined = undefined;`.

### Toast

```ts
import { promptAction } from '@kit.ArkUI';

function toast(msg: string): void {
  promptAction.showToast({ message: msg, duration: 2000, bottom: 120 });   // ShowToastOptions
}
// signature: function showToast(options: ShowToastOptions): void;  @ohos.promptAction.d.ts:1831
// ShowToastOptions { message: string | Resource; duration?: number; bottom?: string | number;
//                    showMode?: ToastShowMode; alignment?: Alignment; offset?: Offset;
//                    backgroundColor?: ResourceColor; textColor?: ResourceColor; enableHoverMode?: boolean }
```

---

## 12. Window / full-screen / orientation

```ts
import { window } from '@kit.ArkUI';
```

```ts
function getLastWindow(ctx: BaseContext): Promise<Window>;               // @ohos.window.d.ts:2097  @since 9
function getLastWindow(ctx: BaseContext, callback: AsyncCallback<Window>): void;

setWindowLayoutFullScreen(isLayoutFullScreen: boolean): Promise<void>;   // :4546  @since 9
setPreferredOrientation(orientation: Orientation): Promise<void>;        // :4877  @since 9  (promise only? callback variant :5076 also exists)
getWindowAvoidArea(type: AvoidAreaType): AvoidArea;                     // :4323  @since 9
getMainWindowSync(): Window;                                            // :9291  @since 11 (on WindowStage)

enum Orientation {                                                      // :2428
  UNSPECIFIED = 0,  PORTRAIT = 1,  LANDSCAPE = 2,
  PORTRAIT_INVERTED = 3,  LANDSCAPE_INVERTED = 4,
  AUTO_ROTATION = 5,  AUTO_ROTATION_PORTRAIT = 6,  AUTO_ROTATION_LANDSCAPE = 7,
  AUTO_ROTATION_RESTRICTED = 8,  AUTO_ROTATION_PORTRAIT_RESTRICTED = 9,  AUTO_ROTATION_LANDSCAPE_RESTRICTED = 10,
  LOCKED = 11,
  AUTO_ROTATION_UNSPECIFIED = 12,  USER_ROTATION_PORTRAIT = 13,  USER_ROTATION_LANDSCAPE = 14,
  USER_ROTATION_PORTRAIT_INVERTED = 15,  USER_ROTATION_LANDSCAPE_INVERTED = 16,  FOLLOW_DESKTOP = 17
}

enum AvoidAreaType {                                                    // :153
  TYPE_SYSTEM = 0,        // status bar
  TYPE_CUTOUT = 1,        // notch
  TYPE_SYSTEM_GESTURE = 2,
  TYPE_KEYBOARD = 3,
  TYPE_NAVIGATION_INDICATOR = 4,  // @since 12
  TYPE_FLOAT_NAVIGATION = 5       // @since 20
}

interface AvoidArea {                                                   // :797
  visible: boolean; topRect: Rect; bottomRect: Rect; leftRect: Rect; rightRect: Rect;
}
```

Safe-area avoidance: either read `win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height` and pad your root container, or use the layout-level `expandSafeArea`/`SafeAreaType`/`SafeAreaEdge` on a container (ArkUI). Full-screen + landscape:

```ts
import { window } from '@kit.ArkUI';

async function enterLandscapeFullScreen(context: Context): Promise<window.Window> {
  // `Context` extends BaseContext, so it is accepted directly by getLastWindow
  const win: window.Window = await window.getLastWindow(context);
  await win.setWindowLayoutFullScreen(true);
  await win.setPreferredOrientation(window.Orientation.LANDSCAPE);

  const avoid: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
  const topPx: number = avoid.topRect.height;   // px, convert with px2vp(topPx)
  console.info(`safe top = ${px2vp(topPx)}vp`);
  return win;
}
// from a page: enterLandscapeFullScreen(getContext(this));
```

Also available and useful: `win.setWindowSystemBarEnable([])` / `win.setWindowSystemBarProperties({...})` to hide the status bar; `win.on('avoidAreaChange', ...)` to react to cutouts/keyboards. Permission: **none**.

---

## ArkTS language gotchas that break compilation (vs TypeScript)

These are compiler-enforced by the ArkTS (ets2panda) front-end used for API 26 `.ets` files — they are *hard errors*, not lint suggestions. The constraint ids in backticks are the names DevEco/ets2panda report where the id is stable across builds; for a few rules the exact id differs per IDE/compiler build, so the error text itself is the authoritative signal. The house repo already works around `arkts-no-method-reassignment` in `entry/src/main/ets/pages/Index.ets:10-12`.

1. **No `any` / `unknown`** — `arkts-no-any-unknown`.
   ```ts
   let x: any = 1;                    // ERROR
   let x: number = 1;                 // OK
   function f(a: any): void {}        // ERROR
   function f(a: Object): void {}     // OK (encode JSON-ish data as Object/Record)
   ```

2. **No untyped object literals** — `arkts-no-untyped-obj-literals`. Every literal needs a declared type in scope. Target type may be a class/interface or `Record<K,V>`.
   ```ts
   const o = { a: 1 };                             // ERROR (no type)
   const o: Record<string, number> = { a: 1 };     // OK
   const opts: image.DecodingOptions = { editable: true };   // OK (declared interface)
   // and: `header: { 'Content-Type': 'application/json' }` passed to `header?: Object`
   //      is a common failure -> declare `const h: Record<string,string> = {...}` first.
   ```

3. **No destructuring (declarations or assignments)** — `arkts-no-destruct-decls`, `arkts-no-destruct-assignment`.
   ```ts
   const { w, h } = size;            // ERROR
   const w = size.width; const h = size.height;   // OK
   let [a, b] = arr;                 // ERROR
   let a = arr[0];                   // OK
   ```

4. **No spread operator** — `arkts-no-spread`.
   ```ts
   const all = [...a, ...b];         // ERROR
   const copy = a.concat(b);         // OK (arrays)
   // for Map/Set-like containers use the ArkTS replacement library:
   // import { collections } from '@arkts.collections';   // ets/arkts/@arkts.collections.d.ets
   const merged = Object.assign(x, y);// ERROR (Object.assign not allowed) -> write a copy method
   ```

5. **No `Function` type / no `apply`/`bind`/`call`** — "Use explicit types instead of 'Function'", `arkts-no-func-apply-bind-call`.
   ```ts
   let cb: Function = () => {};      // ERROR
   let cb: () => void = () => {};    // OK
   cb.apply(null);                   // ERROR
   ```

6. **No structural typing across declarations** — `arkts-no-structural-typing`. To be assignable to a class/interface you must `implements`/`extends` it explicitly; no duck typing between two same-shaped interfaces.
   ```ts
   interface A { x: number }
   interface B { x: number }
   let b: B = { x: 1 };
   let a: A = b;                     // ERROR (nominal typing)
   class C implements A { x: number = 1 }
   let a: A = new C();               // OK
   ```

7. **`instanceof` only on classes, never interfaces** (interfaces are erased; the compiler rejects the check).
   ```ts
   if (obj instanceof MyInterface) {} // ERROR
   if (obj instanceof MyClass) {}     // OK
   // interface checks: use a type-guard function `function isFoo(o: Object): o is Foo`
   ```

8. **Class fields must be initialized** — `arkts-no-definite-assignment` + always-on `strictPropertyInitialization`.
   ```ts
   class A { private x: number; }               // ERROR: no initializer + not assigned in every ctor
   class A { private x: number = 0; }           // OK
   class A { private x!: number; }              // ERROR (no definite-assignment assertions)
   class A { private x: number; constructor() { this.x = 0; } }   // OK
   ```

9. **No method reassignment / no dynamic property add** — `arkts-no-method-reassignment`, `arkts-no-props-by-index`.
   ```ts
   obj.run = () => {};               // ERROR (also breaks XComponentController override pattern)
   obj['name'] = 'x';                // ERROR  (indexed access of a non-dictionary object)
   // house pattern: subclass and override the method:
   class Ctrl extends XComponentController { onSurfaceCreated(id: string): void { ... } }
   ```

10. **No `for...in`, no index signatures, no `delete`** — `arkts-no-for-in`, `arkts-no-indexed-signatures`, `arkts-no-delete`.
    ```ts
    for (const k in obj) {}           // ERROR
    delete obj.k;                     // ERROR  -> set to a sentinel / rebuild object
    interface M { [k: string]: string } // ERROR
    type M = Record<string, string>;    // OK
    ```

11. **No `globalThis`, no top-level side-effect statements at module scope expecting `this`** — `arkts-no-globalthis`, `arkts-no-standalone-this`. Put state in a class/AppStorage instead.

12. **Limited standard library / utility types** — `arkts-limited-stdlib`, `arkts-no-utility-types` (partial). No `Partial<T>`, `Required<T>`, `Pick<T,K>`; use explicit interfaces. `Object.assign`, `JSON.parse` returning any-ish values must be cast:
    ```ts
    const v: MyDto = JSON.parse(s) as MyDto;   // JSON.parse is allowed; result needs an explicit type
    ```

13. **No `function` declarations inside `struct`/`build()`** — use methods, `@Builder`, or arrow-function fields instead.

14. **`build()` is special**: a single root component; `if`/`ForEach` are allowed, but no local variable declarations in the middle of the builder chain is safest (declare in methods/fields). Statements like `let x = ...` inside `build()` are rejected by some versions — compute in a getter/method instead.

15. **Catch clause**: `catch (e)` — the variable is `any`-like; do not annotate the catch parameter type. Convert with `(e as BusinessError).code`.

16. **No `as const`, no angle-bracket casts (`<T>x`), no non-null `!`** (constraint `arkts-no-as-const`; angle-bracket assertions are rejected by the parser). Use `as T`, and only between related types — a cast from `Object` to an unrelated class can be rejected. Never use `!` for initialization; see #8.

17. **Enums are nominal and cannot hold object values**; string enums are fine (`enum E { A = 'a' }`), but enum members cannot be used as `const` type guards in the TS sense.

18. **`@State`/`@Link`/`@ObjectLink` typing restrictions**: `@State` property types must be simple or class/array/Map/Set of declared types; an untyped object literal is rejected; `@ObjectLink` must be initialized by the parent, never by a local initializer.

---

## Quick permission summary (what this app actually needs)

| Feature | Permission | Notes |
|---|---|---|
| image decode/encode/transform, fileIo sandbox | none | sandbox only |
| `picker.PhotoViewPicker` / `photoAccessHelper.PhotoViewPicker` / `DocumentViewPicker` | none | user-visible picker grants URI access |
| Gallery save via `SaveButton` (security component) | none (temporary authorization on tap) | recommended for normal apps |
| Gallery save via `showAssetsCreationDialog` | none | `@since 12`, returns writable URIs |
| Gallery save via `createAsset` / `applyChanges` directly | `ohos.permission.WRITE_IMAGEVIDEO` | restricted; effectively system/ACL apps only |
| Reading media by URI from picker | none | temporary grant attached to the URI |
| HTTP | `ohos.permission.INTERNET` | normal permission, add to `module.json5` |
| network state (`connection.*`) | none | |
| preferences | none | sandbox |
| TTS (`@kit.CoreSpeechKit`) | none | HMS-only kit, `SystemCapability.AI.TextToSpeech` |
| AVPlayer local file | none | network URL additionally needs INTERNET |
| window / orientation / full screen | none | |

`module.json5` shape (only if needed):

```json5
"requestPermissions": [
  { "name": "ohos.permission.INTERNET" }
]
```

---

## Most surprising / breaking findings (read this first)

1. `AVPlayer` has **no `setSource()`**; set `player.url` / `player.fdSrc` / `player.dataSrc` and wait for `stateChange` → `'initialized'`, then `prepare()`.
2. `ImagePacker.packing()` is **deprecated since API 13** → `packToData()`; `packToFile(pixelMap, fd, options)` is the cheapest save path.
3. `PixelMap` has **no `resize()`**; `scale`/`translate`/`rotate`/`flip`/`crop` are in-place and need `editable: true`; API 26 adds the recommended `apply*` family (percentage units for `applyScale`).
4. `picker.Photo*` classes are deprecated since 12/18; use `photoAccessHelper.PhotoViewPicker` (`photoAccessHelper.PhotoSelectOptions`, `PhotoSelectResult`). `picker.DocumentViewPicker` is still current.
5. Gallery `createAsset`/`applyChanges` need `ohos.permission.WRITE_IMAGEVIDEO`, which a normal app cannot request → use `SaveButton` (security component) or `showAssetsCreationDialog` (since 12, no permission).
6. `image.createImageSource(uri)` is sandbox-only; for `file://media/...` use `createImageSource(fd)` after `fileIo.openSync(uri, READ_ONLY)`.
7. `@kit.CoreSpeechKit` exists **only in the HMS SDK**; TTS needs no permission but offline voices/timbres may require on-device download.
8. `preferences.MAX_KEY_LENGTH` = 1024 bytes, `MAX_VALUE_LENGTH` = 16 MB; writes need `flush()`.
9. HTTP: always `destroy()` the `HttpRequest`; `result` is a union, cast it; `header` is typed `Object` → use a `Record<string, string>`.
10. ArkTS: no `any`, no untyped object literals, no destructuring, no spread, no `Function`, nominal typing only, fields must be initialized — these are the errors that will actually bite you.
