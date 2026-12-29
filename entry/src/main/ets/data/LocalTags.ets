import { util } from '@kit.ArkTS';

/**
 * 从音频文件内嵌标签中解析出的完整元数据。
 * 纯 ArkTS 实现，HarmonyOS 与 Android（ArkUI-X）行为一致，不依赖系统媒体提取器。
 */
export class LocalMetadata {
  title: string = '';
  artist: string = '';
  album: string = '';
  albumArtist: string = '';
  year: string = '';
  genre: string = '';
  trackNumber: number = 0;
  durationMs: number = 0;
  lyrics: string = '';
  coverBytes: ArrayBuffer | null = null;
  coverMime: string = 'image/jpeg';
}

/** 用后一段解析结果补齐前一段缺失字段（例如 moov 落在文件尾部时）。 */
export function mergeLocalMetadata(target: LocalMetadata, extra: LocalMetadata): void {
  if (target.title.length === 0) {
    target.title = extra.title;
  }
  if (target.artist.length === 0) {
    target.artist = extra.artist;
  }
  if (target.album.length === 0) {
    target.album = extra.album;
  }
  if (target.albumArtist.length === 0) {
    target.albumArtist = extra.albumArtist;
  }
  if (target.year.length === 0) {
    target.year = extra.year;
  }
  if (target.genre.length === 0) {
    target.genre = extra.genre;
  }
  if (target.trackNumber <= 0) {
    target.trackNumber = extra.trackNumber;
  }
  if (target.durationMs <= 0) {
    target.durationMs = extra.durationMs;
  }
  if (target.lyrics.length === 0) {
    target.lyrics = extra.lyrics;
  }
  if (target.coverBytes === null && extra.coverBytes !== null) {
    target.coverBytes = extra.coverBytes;
    target.coverMime = extra.coverMime;
  }
}

/** 解析标题、艺人、专辑、专辑艺人、年份、流派、曲号、歌词、封面与时长。 */
export function parseLocalMetadata(bytes: Uint8Array): LocalMetadata {
  const out = new LocalMetadata();
  if (bytes.length === 0) {
    return out;
  }
  if (bytes.length >= 10 && ascii(bytes, 0, 3) === 'ID3') {
    mergeLocalMetadata(out, parseId3v2Metadata(bytes));
  }
  if (bytes.length >= 4 && ascii(bytes, 0, 4) === 'fLaC') {
    mergeLocalMetadata(out, parseFlacMetadata(bytes));
  }
  mergeLocalMetadata(out, parseMp4Metadata(bytes));
  if (out.lyrics.length === 0) {
    out.lyrics = scanLyricsAssignment(bytes).trim();
  }
  if (out.durationMs <= 0) {
    out.durationMs = estimateMp3Duration(bytes);
  }
  return out;
}

/** 兼容旧调用：只取内嵌歌词。 */
export function extractEmbeddedLyrics(bytes: Uint8Array): string {
  return parseLocalMetadata(bytes).lyrics;
}

function ascii(bytes: Uint8Array, start: number, length: number): string {
  let out = '';
  const end = Math.min(bytes.length, start + length);
  for (let i = start; i < end; i++) {
    out += String.fromCharCode(bytes[i]);
  }
  return out;
}

function be32(bytes: Uint8Array, pos: number): number {
  if (pos + 4 > bytes.length) {
    return 0;
  }
  return ((bytes[pos] << 24) | (bytes[pos + 1] << 16) | (bytes[pos + 2] << 8) | bytes[pos + 3]) >>> 0;
}

function le32(bytes: Uint8Array, pos: number): number {
  if (pos + 4 > bytes.length) {
    return 0;
  }
  return (bytes[pos] | (bytes[pos + 1] << 8) | (bytes[pos + 2] << 16) | (bytes[pos + 3] << 24)) >>> 0;
}

function syncsafe(bytes: Uint8Array, pos: number): number {
  if (pos + 4 > bytes.length) {
    return 0;
  }
  return ((bytes[pos] & 0x7f) << 21) | ((bytes[pos + 1] & 0x7f) << 14) |
    ((bytes[pos + 2] & 0x7f) << 7) | (bytes[pos + 3] & 0x7f);
}

function sliceBuffer(bytes: Uint8Array, start: number, length: number): ArrayBuffer {
  const size = Math.max(0, Math.min(length, bytes.length - start));
  const buffer = new ArrayBuffer(size);
  if (size > 0) {
    new Uint8Array(buffer).set(bytes.subarray(start, start + size));
  }
  return buffer;
}

function decodeText(bytes: Uint8Array, start: number, end: number, encoding: number): string {
  if (end <= start || start < 0 || end > bytes.length) {
    return '';
  }
  let sub = bytes.subarray(start, end);
  let decoderName = 'utf-8';
  if (encoding === 1) {
    // UTF-16 with BOM
    if (sub.length >= 2 && sub[0] === 0xFF && sub[1] === 0xFE) {
      sub = sub.subarray(2);
      decoderName = 'utf-16le';
    } else if (sub.length >= 2 && sub[0] === 0xFE && sub[1] === 0xFF) {
      sub = sub.subarray(2);
      decoderName = 'utf-16be';
    } else {
      decoderName = 'utf-16le';
    }
  } else if (encoding === 2) {
    decoderName = 'utf-16be';
  } else if (encoding === 3) {
    decoderName = 'utf-8';
  } else {
    decoderName = 'utf-8';
  }
  try {
    const decoder = util.TextDecoder.create(decoderName);
    return decoder.decodeToString(sub).replace(/\u0000/g, '').replace(/\uFEFF/g, '');
  } catch (err) {
    return '';
  }
}

function terminatorSize(encoding: number): number {
  return encoding === 1 || encoding === 2 ? 2 : 1;
}

function findNull(bytes: Uint8Array, start: number, end: number, encoding: number): number {
  const step = terminatorSize(encoding);
  let i = start;
  while (i + step <= end) {
    if (step === 1) {
      if (bytes[i] === 0) {
        return i;
      }
    } else if (bytes[i] === 0 && bytes[i + 1] === 0) {
      return i;
    }
    i += step;
  }
  return -1;
}

function cleanTag(value: string): string {
  // 部分标签以 null 分隔多值，取第一段并去除尾部空白。
  const first = value.split('\u0000')[0];
  return first.trim();
}

function id3FrameText(bytes: Uint8Array, start: number, end: number): string {
  if (end <= start) {
    return '';
  }
  const encoding = bytes[start];
  return cleanTag(decodeText(bytes, start + 1, end, encoding));
}

// ---------------------------------------------------------------------------
// ID3v2（MP3 / AIFF / WAV 等）
// ---------------------------------------------------------------------------

function parseId3v2Metadata(bytes: Uint8Array): LocalMetadata {
  const out = new LocalMetadata();
  const version = bytes[3];
  const flags = bytes[5];
  const tagSize = syncsafe(bytes, 6);
  const tagEnd = Math.min(bytes.length, 10 + tagSize);
  let pos = 10;
  if ((flags & 0x40) !== 0 && pos + 4 <= tagEnd) {
    const extSize = version === 4 ? syncsafe(bytes, pos) : be32(bytes, pos);
    pos += extSize;
  }
  const shortIds: Map<string, string> = new Map<string, string>();
  shortIds.set('TT2', 'TIT2');
  shortIds.set('TP1', 'TPE1');
  shortIds.set('TAL', 'TALB');
  shortIds.set('TP2', 'TPE2');
  shortIds.set('TYE', 'TYER');
  shortIds.set('TCO', 'TCON');
  shortIds.set('TRK', 'TRCK');
  shortIds.set('ULT', 'USLT');
  while (pos + 10 <= tagEnd) {
    let id = ascii(bytes, pos, 4);
    const frameSize = version === 4 ? syncsafe(bytes, pos + 4) :
      version === 2 ? ((bytes[pos + 4] << 16) | (bytes[pos + 5] << 8) | bytes[pos + 6]) : be32(bytes, pos + 4);
    const headerSize = version === 2 ? 6 : 10;
    if (id.charCodeAt(0) === 0) {
      break;
    }
    if (frameSize <= 0 || pos + headerSize + frameSize > tagEnd) {
      break;
    }
    const dataStart = pos + headerSize;
    const dataEnd = dataStart + frameSize;
    if (version === 2 && shortIds.has(id)) {
      id = shortIds.get(id) as string;
    }
    if (id === 'TIT2') {
      out.title = id3FrameText(bytes, dataStart, dataEnd);
    } else if (id === 'TPE1') {
      out.artist = id3FrameText(bytes, dataStart, dataEnd);
    } else if (id === 'TALB') {
      out.album = id3FrameText(bytes, dataStart, dataEnd);
    } else if (id === 'TPE2') {
      out.albumArtist = id3FrameText(bytes, dataStart, dataEnd);
    } else if (id === 'TYER' || id === 'TDRC') {
      out.year = id3FrameText(bytes, dataStart, dataEnd);
    } else if (id === 'TCON') {
      out.genre = id3FrameText(bytes, dataStart, dataEnd);
    } else if (id === 'TRCK') {
      const raw = id3FrameText(bytes, dataStart, dataEnd);
      const slash = raw.indexOf('/');
      const num = Number(slash > 0 ? raw.substring(0, slash) : raw);
      if (!isNaN(num) && num > 0) {
        out.trackNumber = Math.floor(num);
      }
    } else if (id === 'USLT') {
      const text = parseId3Uslt(bytes, dataStart, dataEnd);
      if (text.length > 0) {
        out.lyrics = text;
      }
    } else if (id === 'TXXX') {
      const text = parseId3Txxx(bytes, dataStart, dataEnd);
      if (text.length > 0) {
        out.lyrics = text;
      }
    } else if (id === 'SYLT') {
      const text = parseSylt(bytes, dataStart, dataEnd);
      if (text.length > 0) {
        out.lyrics = text;
      }
    } else if (id === 'APIC' || id === 'PIC') {
      const cover = parseId3Cover(bytes, dataStart, dataEnd, id === 'PIC');
      if (cover !== null) {
        out.coverBytes = cover;
        out.coverMime = parseId3CoverMime(bytes, dataStart, dataEnd, id === 'PIC');
      }
    }
    pos = dataStart + frameSize;
  }
  return out;
}

function parseId3Uslt(bytes: Uint8Array, start: number, end: number): string {
  if (end <= start + 4) {
    return '';
  }
  const encoding = bytes[start];
  let textStart = start + 4;
  const term = findNull(bytes, textStart, end, encoding);
  if (term >= 0) {
    textStart = term + terminatorSize(encoding);
  }
  return decodeText(bytes, textStart, end, encoding).trim();
}

function parseId3Txxx(bytes: Uint8Array, start: number, end: number): string {
  if (end <= start + 1) {
    return '';
  }
  const encoding = bytes[start];
  let p = start + 1;
  const term = findNull(bytes, p, end, encoding);
  if (term < 0) {
    return '';
  }
  const desc = decodeText(bytes, p, term, encoding).toLowerCase();
  p = term + terminatorSize(encoding);
  if (desc.includes('lyric')) {
    return decodeText(bytes, p, end, encoding).trim();
  }
  return '';
}

function parseId3CoverMime(bytes: Uint8Array, start: number, end: number, v22: boolean): string {
  if (end <= start + 1) {
    return 'image/jpeg';
  }
  const encoding = v22 ? 0 : bytes[start];
  let p = start + 1;
  const mimeEnd = findNull(bytes, p, end, 0);
  if (mimeEnd < 0) {
    return 'image/jpeg';
  }
  const mime = ascii(bytes, p, mimeEnd - p).trim().toLowerCase();
  return mime.length > 0 ? mime : 'image/jpeg';
}

function parseId3Cover(bytes: Uint8Array, start: number, end: number, v22: boolean): ArrayBuffer | null {
  if (end <= start + 1) {
    return null;
  }
  const encoding = v22 ? 0 : bytes[start];
  let p = start + 1;
  if (v22) {
    const fmtEnd = findNull(bytes, p, end, 0);
    if (fmtEnd < 0) {
      return null;
    }
    p = fmtEnd + 1;
  } else {
    const mimeEnd = findNull(bytes, p, end, 0);
    if (mimeEnd < 0) {
      return null;
    }
    p = mimeEnd + 1;
    if (p >= end) {
      return null;
    }
    p += 1; // picture type
  }
  const descEnd = findNull(bytes, p, end, encoding);
  if (descEnd < 0) {
    return null;
  }
  p = v22 ? descEnd + 1 : descEnd + terminatorSize(encoding);
  if (p >= end) {
    return null;
  }
  return sliceBuffer(bytes, p, end - p);
}

function parseSylt(bytes: Uint8Array, start: number, end: number): string {
  if (start + 6 >= end) {
    return '';
  }
  const encoding = bytes[start];
  let p = start + 6; // encoding(1) + lang(3) + timestampFormat(1) + contentType(1)
  const term = findNull(bytes, p, end, encoding);
  if (term < 0) {
    return '';
  }
  p = term + terminatorSize(encoding);
  const lines: string[] = [];
  while (p < end) {
    const textStart = p;
    const textEnd = findNull(bytes, p, end, encoding);
    if (textEnd < 0) {
      break;
    }
    const text = decodeText(bytes, textStart, textEnd, encoding).trim();
    p = textEnd + terminatorSize(encoding);
    if (p + 4 > end) {
      break;
    }
    const timeMs = be32(bytes, p);
    p += 4;
    if (text.length > 0) {
      lines.push(`[${formatTimestamp(timeMs)}]${text}`);
    }
  }
  return lines.join('\n');
}

function formatTimestamp(ms: number): string {
  const total = Math.max(0, Math.round(ms));
  const minutes = Math.floor(total / 60000);
  const seconds = Math.floor((total % 60000) / 1000);
  const fraction = Math.floor((total % 1000) / 10);
  return `${minutes < 10 ? '0' : ''}${minutes}:${seconds < 10 ? '0' : ''}${seconds}.${fraction < 10 ? '0' : ''}${fraction}`;
}

// ---------------------------------------------------------------------------
// FLAC（Vorbis Comment + PICTURE + STREAMINFO）
// ---------------------------------------------------------------------------

function parseFlacMetadata(bytes: Uint8Array): LocalMetadata {
  const out = new LocalMetadata();
  let p = 4;
  while (p + 4 <= bytes.length) {
    const header = bytes[p];
    const type = header & 0x7f;
    const last = (header & 0x80) !== 0;
    const length = (bytes[p + 1] << 16) | (bytes[p + 2] << 8) | bytes[p + 3];
    const blockStart = p + 4;
    const blockEnd = Math.min(bytes.length, blockStart + length);
    if (type === 0) {
      parseFlacStreamInfo(bytes, blockStart, blockEnd, out);
    } else if (type === 4) {
      parseVorbisComment(bytes, blockStart, blockEnd, out);
    } else if (type === 6) {
      const cover = parseFlacPicture(bytes, blockStart, blockEnd);
      if (cover !== null) {
        out.coverBytes = cover.bytes;
        out.coverMime = cover.mime;
      }
    }
    if (last) {
      break;
    }
    p = blockStart + length;
  }
  return out;
}

function parseFlacStreamInfo(bytes: Uint8Array, start: number, end: number, out: LocalMetadata): void {
  if (end - start < 18) {
    return;
  }
  const sampleRate = (bytes[start + 10] << 12) | (bytes[start + 11] << 4) | (bytes[start + 12] >> 4);
  const totalSamples = (bytes[start + 13] & 0x0f) * 4294967296 + be32(bytes, start + 14);
  if (sampleRate > 0 && totalSamples > 0) {
    out.durationMs = Math.round(totalSamples * 1000 / sampleRate);
  }
}

function parseVorbisComment(bytes: Uint8Array, start: number, end: number, out: LocalMetadata): void {
  let p = start;
  if (p + 4 > end) {
    return;
  }
  const vendorLen = le32(bytes, p);
  p += 4 + vendorLen;
  if (p + 4 > end) {
    return;
  }
  const count = le32(bytes, p);
  p += 4;
  for (let i = 0; i < count && p + 4 <= end; i++) {
    const len = le32(bytes, p);
    p += 4;
    if (p + len > end) {
      break;
    }
    const entry = decodeText(bytes, p, p + len, 3);
    p += len;
    const eq = entry.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    const key = entry.substring(0, eq).toUpperCase();
    const value = entry.substring(eq + 1).trim();
    if (value.length === 0) {
      continue;
    }
    if (key === 'TITLE') {
      out.title = value;
    } else if (key === 'ARTIST') {
      out.artist = value;
    } else if (key === 'ALBUM') {
      out.album = value;
    } else if (key === 'ALBUMARTIST') {
      out.albumArtist = value;
    } else if (key === 'DATE' || key === 'YEAR') {
      out.year = value;
    } else if (key === 'GENRE') {
      out.genre = value;
    } else if (key === 'TRACKNUMBER') {
      const num = Number(value.split('/')[0]);
      if (!isNaN(num) && num > 0) {
        out.trackNumber = Math.floor(num);
      }
    } else if (key === 'LYRICS' || key === 'UNSYNCEDLYRICS' || key === 'UNSYNCED LYRICS') {
      out.lyrics = value;
    }
  }
}

interface FlacPicture {
  bytes: ArrayBuffer;
  mime: string;
}

function parseFlacPicture(bytes: Uint8Array, start: number, end: number): FlacPicture | null {
  let p = start + 4; // picture type
  if (p + 4 > end) {
    return null;
  }
  const mimeLen = be32(bytes, p);
  p += 4;
  if (p + mimeLen + 4 > end) {
    return null;
  }
  const mime = ascii(bytes, p, mimeLen).trim().toLowerCase();
  p += mimeLen;
  const descLen = be32(bytes, p);
  p += 4 + descLen + 16; // desc + width/height/depth/colors
  if (p + 4 > end) {
    return null;
  }
  const dataLen = be32(bytes, p);
  p += 4;
  if (p + dataLen > end || dataLen <= 0) {
    return null;
  }
  return { bytes: sliceBuffer(bytes, p, dataLen), mime: mime.length > 0 ? mime : 'image/jpeg' };
}

// ---------------------------------------------------------------------------
// MP4 / M4A（moov -> mvhd / udta / meta -> ilst）
// ---------------------------------------------------------------------------

function mp4AtomSize(bytes: Uint8Array, pos: number, end: number): number {
  let size = be32(bytes, pos);
  let header = 8;
  if (size === 1) {
    if (pos + 16 > end) {
      return -1;
    }
    const high = be32(bytes, pos + 8);
    const low = be32(bytes, pos + 12);
    size = high * 4294967296 + low;
    header = 16;
  } else if (size === 0) {
    size = end - pos;
  }
  if (size < header || pos + size > end) {
    return -1;
  }
  return size;
}

function parseMp4Metadata(bytes: Uint8Array): LocalMetadata {
  const out = new LocalMetadata();
  walkMp4Atoms(bytes, 0, bytes.length, out, 0);
  return out;
}

function walkMp4Atoms(bytes: Uint8Array, start: number, end: number, out: LocalMetadata, depth: number): void {
  if (depth > 6) {
    return;
  }
  let p = start;
  while (p + 8 <= end) {
    const size = mp4AtomSize(bytes, p, end);
    if (size < 0) {
      break;
    }
    const header = be32(bytes, p) === 1 ? 16 : 8;
    const type = ascii(bytes, p + 4, 4);
    const bodyStart = p + header;
    const bodyEnd = p + size;
    if (type === 'moov' || type === 'udta') {
      walkMp4Atoms(bytes, bodyStart, bodyEnd, out, depth + 1);
    } else if (type === 'meta') {
      // meta 盒子前 4 字节是 version/flags。
      walkMp4Atoms(bytes, bodyStart + 4, bodyEnd, out, depth + 1);
    } else if (type === 'ilst') {
      parseMp4Ilst(bytes, bodyStart, bodyEnd, out);
    } else if (type === 'mvhd') {
      parseMp4Mvhd(bytes, bodyStart, bodyEnd, out);
    }
    p += size;
  }
}

function parseMp4Mvhd(bytes: Uint8Array, start: number, end: number, out: LocalMetadata): void {
  if (end - start < 20) {
    return;
  }
  const version = bytes[start];
  if (version === 1) {
    if (end - start < 32) {
      return;
    }
    const timescale = be32(bytes, start + 20);
    const duration = be32(bytes, start + 24) * 4294967296 + be32(bytes, start + 28);
    if (timescale > 0 && duration > 0) {
      out.durationMs = Math.round(duration * 1000 / timescale);
    }
  } else {
    const timescale = be32(bytes, start + 12);
    const duration = be32(bytes, start + 16);
    if (timescale > 0 && duration > 0) {
      out.durationMs = Math.round(duration * 1000 / timescale);
    }
  }
}

function mp4DataPayload(bytes: Uint8Array, start: number, end: number): Uint8Array | null {
  let p = start;
  while (p + 8 <= end) {
    const size = mp4AtomSize(bytes, p, end);
    if (size < 0) {
      break;
    }
    const header = be32(bytes, p) === 1 ? 16 : 8;
    if (ascii(bytes, p + 4, 4) === 'data') {
      const payloadStart = p + header + 8; // data 头内还有 4 字节 type + 4 字节 locale
      if (payloadStart < p + size && payloadStart <= end) {
        return bytes.subarray(payloadStart, Math.min(end, p + size));
      }
    }
    p += size;
  }
  return null;
}

function parseMp4Ilst(bytes: Uint8Array, start: number, end: number, out: LocalMetadata): void {
  let p = start;
  while (p + 8 <= end) {
    const size = mp4AtomSize(bytes, p, end);
    if (size < 0) {
      break;
    }
    const header = be32(bytes, p) === 1 ? 16 : 8;
    const type = ascii(bytes, p + 4, 4);
    const bodyStart = p + header;
    const bodyEnd = p + size;
    const payload = mp4DataPayload(bytes, bodyStart, bodyEnd);
    if (payload !== null && payload.length > 0) {
      if (type === '\u00A9nam') {
        out.title = decodeText(payload, 0, payload.length, 3).trim();
      } else if (type === '\u00A9ART') {
        out.artist = decodeText(payload, 0, payload.length, 3).trim();
      } else if (type === '\u00A9alb') {
        out.album = decodeText(payload, 0, payload.length, 3).trim();
      } else if (type === 'aART') {
        out.albumArtist = decodeText(payload, 0, payload.length, 3).trim();
      } else if (type === '\u00A9day') {
        out.year = decodeText(payload, 0, payload.length, 3).trim();
      } else if (type === '\u00A9gen') {
        out.genre = decodeText(payload, 0, payload.length, 3).trim();
      } else if (type === 'trkn' && payload.length >= 4) {
        const num = (payload[2] << 8) | payload[3];
        if (num > 0) {
          out.trackNumber = num;
        }
      } else if (type === '\u00A9lyr') {
        out.lyrics = decodeText(payload, 0, payload.length, 3).trim();
      } else if (type === 'covr') {
        out.coverBytes = sliceBuffer(payload, 0, payload.length);
        out.coverMime = detectImageMime(payload);
      }
    }
    p += size;
  }
}

function detectImageMime(bytes: Uint8Array): string {
  if (bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 3 && bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
    return 'image/jpeg';
  }
  if (bytes.length >= 12 && ascii(bytes, 0, 4) === 'RIFF' && ascii(bytes, 8, 4) === 'WEBP') {
    return 'image/webp';
  }
  return 'image/jpeg';
}

// ---------------------------------------------------------------------------
// MP3 帧头时长粗估（仅当容器未给出时长时兜底）
// ---------------------------------------------------------------------------

const MP3_BITRATES: number[] = [
  0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0,
];
const MP3_SAMPLE_RATES: number[] = [44100, 48000, 32000, 0];

function estimateMp3Duration(bytes: Uint8Array): number {
  for (let i = 0; i + 4 < Math.min(bytes.length, 65536); i++) {
    if (bytes[i] !== 0xFF || (bytes[i + 1] & 0xE0) !== 0xE0) {
      continue;
    }
    const versionBits = (bytes[i + 1] >> 3) & 0x03;
    const layerBits = (bytes[i + 1] >> 1) & 0x03;
    const bitrateIndex = (bytes[i + 2] >> 4) & 0x0f;
    const sampleIndex = (bytes[i + 2] >> 2) & 0x03;
    const padding = (bytes[i + 2] >> 1) & 0x01;
    if (versionBits === 1 || layerBits === 0 || bitrateIndex === 0 || bitrateIndex === 15 || sampleIndex === 3) {
      continue;
    }
    const bitrateKbps = MP3_BITRATES[bitrateIndex];
    const sampleRate = MP3_SAMPLE_RATES[sampleIndex] / (versionBits === 3 ? 1 : versionBits === 2 ? 2 : 4);
    const samplesPerFrame = layerBits === 3 ? 1152 : 576;
    if (bitrateKbps <= 0 || sampleRate <= 0) {
      continue;
    }
    const frameBytes = Math.floor(samplesPerFrame / 8 * bitrateKbps * 1000 / sampleRate) + padding;
    if (frameBytes <= 0 || i + frameBytes + 2 >= bytes.length) {
      continue;
    }
    // 要求下一帧同步头存在，避免把音频数据里的随机字节误判为帧头。
    if (bytes[i + frameBytes] !== 0xFF || (bytes[i + frameBytes + 1] & 0xE0) !== 0xE0) {
      continue;
    }
    // 仅用文件总长度粗估，误差在数秒内；有容器时长或系统提取器时优先采用精确值。
    return Math.round((bytes.length - i) * 8 / (bitrateKbps * 1000) * 1000);
  }
  return 0;
}

// ---------------------------------------------------------------------------
// 通用 LYRICS= 文本扫描
// ---------------------------------------------------------------------------

function scanLyricsAssignment(bytes: Uint8Array): string {
  const keys: string[] = ['LYRICS=', 'UNSYNCEDLYRICS=', 'UNSYNCED LYRICS='];
  const limit = Math.min(bytes.length, 2 * 1024 * 1024);
  for (let i = 0; i < limit; i++) {
    if (bytes[i] < 0x20 || bytes[i] > 0x7e) {
      continue;
    }
    for (const key of keys) {
      if (i + key.length >= limit) {
        continue;
      }
      let matched = true;
      for (let j = 0; j < key.length; j++) {
        const c = bytes[i + j];
        const upper = c >= 0x61 && c <= 0x7a ? c - 0x20 : c;
        if (upper !== key.charCodeAt(j)) {
          matched = false;
          break;
        }
      }
      if (!matched) {
        continue;
      }
      let start = i + key.length;
      if (bytes[start] === 0x20) {
        start++;
      }
      let end = start;
      while (end < bytes.length && end < start + 8192 && bytes[end] !== 0) {
        end++;
      }
      const text = decodeText(bytes, start, end, 3).trim();
      if (text.length > 0) {
        return text;
      }
    }
  }
  return '';
}
