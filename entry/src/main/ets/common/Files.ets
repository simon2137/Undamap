/**
 * Files.ets - opening links, picking a floor plan image, and saving a file
 * the user asked for (a CSV, a survey JSON, a heat map PNG).
 */
import { common, Want } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { getLogger } from './Log';

const logger = getLogger('files');

/** Open a web page in the browser. */
export function openUrl(context: common.UIAbilityContext, url: string): void {
  const want: Want = {
    action: 'ohos.want.action.viewData',
    entities: ['entity.system.browsable'],
    uri: url,
  };
  context.startAbility(want).catch((err: Error) => {
    logger.warn(`Opening ${url} failed: ${err.message}`);
  });
}

export interface PickedImage {
  name: string;
  bytes: Uint8Array;
  width: number;
  height: number;
}

/** Let the user pick one or more image files from the file system. */
export async function pickImages(context: common.UIAbilityContext): Promise<PickedImage[]> {
  const options = new picker.DocumentSelectOptions();
  options.maxSelectNumber = 8;
  options.fileSuffixFilters = ['Images (.png, .jpg, .jpeg, .webp)|.png,.jpg,.jpeg,.webp'];
  const viewPicker = new picker.DocumentViewPicker(context);
  const uris: string[] = await viewPicker.select(options);
  const out: PickedImage[] = [];
  for (const uri of uris) {
    const file = fs.openSync(uri, fs.OpenMode.READ_ONLY);
    try {
      const stat = fs.statSync(file.fd);
      const buffer = new ArrayBuffer(stat.size);
      fs.readSync(file.fd, buffer);
      const bytes = new Uint8Array(buffer);
      const name = decodeURIComponent(uri.substring(uri.lastIndexOf('/') + 1));
      const size = readImageSize(bytes);
      out.push({ name: name, bytes: bytes, width: size.width, height: size.height });
    } finally {
      fs.closeSync(file);
    }
  }
  return out;
}

export interface ImageSize {
  width: number;
  height: number;
}

/** The pixel size of an encoded image, or 0×0 when it can't be read. */
export function readImageSize(bytes: Uint8Array): ImageSize {
  try {
    const source = image.createImageSource(bytes.buffer as ArrayBuffer);
    const info = source.getImageInfoSync();
    const size: ImageSize = { width: info.size.width, height: info.size.height };
    source.release();
    return size;
  } catch (e) {
    return { width: 0, height: 0 };
  }
}

/** Save a text file (CSV, JSON) where the user chooses. Returns false on cancel. */
export async function saveTextFile(
  context: common.UIAbilityContext,
  fileName: string,
  content: string,
  mime: string,
): Promise<boolean> {
  const bytes = new Uint8Array(buffer_from_string(content));
  return saveBinaryFile(context, fileName, bytes, mime);
}

function buffer_from_string(text: string): ArrayBuffer {
  const encoder = new util.TextEncoder();
  const encoded = encoder.encodeInto(text);
  return encoded.buffer as ArrayBuffer;
}

/** Save binary content (a PNG) where the user chooses. */
export async function saveBinaryFile(
  context: common.UIAbilityContext,
  fileName: string,
  bytes: Uint8Array,
  mime: string,
): Promise<boolean> {
  const options = new picker.DocumentSaveOptions();
  options.newFileNames = [fileName];
  options.fileSuffixChoices = [`${mime}|${fileName.substring(fileName.lastIndexOf('.'))}`];
  const viewPicker = new picker.DocumentViewPicker(context);
  let uris: string[] = [];
  try {
    uris = await viewPicker.save(options);
  } catch (e) {
    return false;
  }
  if (uris.length === 0) {
    return false;
  }
  const file = fs.openSync(uris[0], fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    fs.writeSync(file.fd, bytes.buffer as ArrayBuffer);
  } finally {
    fs.closeSync(file);
  }
  return true;
}

