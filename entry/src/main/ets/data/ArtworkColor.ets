import { http } from '@kit.NetworkKit';
import { image } from '@kit.ImageKit';
import { AppDns } from './AppDns';
import { Session } from './Session';
import { ImageCache } from './ImageCache';

/** 取色样本边长：封面配色用 64×64 足够代表，解码成本也可控。 */
const SAMPLE_SIDE: number = 64;
/** 鲜艳色的色相桶数量（每桶 15°）。 */
const HUE_BUCKETS: number = 24;
const MAX_COLOR_CACHE: number = 64;
const colorCache: Map<string, string> = new Map<string, string>();

function colorCacheKey(path: string, mode: string): string {
  return `${Session.providerKind}|${Session.baseUrl}|${path}|${mode}`;
}

function putColorCache(key: string, value: string): void {
  if (colorCache.size >= MAX_COLOR_CACHE && !colorCache.has(key)) {
    colorCache.clear();
  }
  colorCache.set(key, value);
}

/** 切换协议/刷新应用时清掉取色结果缓存，避免旧协议颜色残留。 */
export function clearColorCache(): void {
  colorCache.clear();
}

/** 下载图片并计算 64x64 平均色（跳过半透明像素），失败返回 null。 */
export async function averageColor(url: string): Promise<string | null> {
  const bytes = await loadSample(url);
  return bytes === null ? null : averageOf(bytes);
}

/** 按封面路径取平均色，优先复用取色结果/封面磁盘缓存，不重复请求网络。 */
export async function averageColorByPath(path: string): Promise<string | null> {
  const key = colorCacheKey(path, 'avg');
  const cached = colorCache.get(key);
  if (cached !== undefined) {
    return cached;
  }
  const bytes = await loadSampleByPath(path);
  const color = bytes === null ? null : averageOf(bytes);
  if (color !== null) {
    putColorCache(key, color);
  }
  return color;
}

/** 按封面路径取鲜艳色，优先复用取色结果/封面磁盘缓存，不重复请求网络。 */
export async function vividColorByPath(path: string): Promise<string | null> {
  const key = colorCacheKey(path, 'vivid');
  const cached = colorCache.get(key);
  if (cached !== undefined) {
    return cached;
  }
  const bytes = await loadSampleByPath(path);
  const color = bytes === null ? null : vividOf(bytes);
  if (color !== null) {
    putColorCache(key, color);
  }
  return color;
}

/**
 * 鲜艳色（印象色）。
 * 平均色会把互补色混成灰色，这里改为：按色相分桶，取饱和度权重最高的一簇，
 * 再提高饱和度、把亮度拉回中间调；整张图没有彩色像素时退回平均色。
 * 亮度跟随封面整体：浅色封面给浅色调，避免白封面配深色底。
 */
export async function vividColor(url: string): Promise<string | null> {
  const bytes = await loadSample(url);
  return bytes === null ? null : vividOf(bytes);
}

function vividOf(bytes: Uint8Array): string | null {
  const weights: number[] = [];
  const sinSums: number[] = [];
  const cosSums: number[] = [];
  const satSums: number[] = [];
  const lightSums: number[] = [];
  for (let i = 0; i < HUE_BUCKETS; i++) {
    weights.push(0);
    sinSums.push(0);
    cosSums.push(0);
    satSums.push(0);
    lightSums.push(0);
  }

  let vividTotal = 0;
  /** 整张封面的平均亮度：决定最终色应该偏亮还是偏暗。 */
  let overallLight = 0;
  let pixelCount = 0;
  for (let i = 0; i + 3 < bytes.length; i += 4) {
    if (bytes[i + 3] < 128) {
      continue;
    }
    // 内联 HSL，避免每个像素创建临时数组造成大量分配和 GC 卡顿。
    const red = bytes[i] / 255.0;
    const green = bytes[i + 1] / 255.0;
    const blue = bytes[i + 2] / 255.0;
    const max = Math.max(red, Math.max(green, blue));
    const min = Math.min(red, Math.min(green, blue));
    const lightness = (max + min) / 2;
    const delta = max - min;
    overallLight += lightness;
    pixelCount++;
    let saturation = 0;
    let hue = 0;
    if (delta > 0) {
      const denom = 1 - Math.abs(2 * lightness - 1);
      saturation = denom > 0 ? delta / denom : 0;
      if (max === red) {
        hue = ((green - blue) / delta) % 6;
      } else if (max === green) {
        hue = (blue - red) / delta + 2;
      } else {
        hue = (red - green) / delta + 4;
      }
      hue = hue * 60;
      if (hue < 0) {
        hue += 360;
      }
    }
    if (saturation < 0.2 || lightness < 0.08 || lightness > 0.92) {
      continue;
    }
    // 越鲜艳、越接近中间亮度，越能代表封面给人的色彩印象。
    const weight = saturation * saturation * Math.max(0, 1 - Math.abs(lightness - 0.5) * 1.3);
    if (weight <= 0) {
      continue;
    }
    const bucket = Math.floor(hue / 15) % HUE_BUCKETS;
    const radian = hue * Math.PI / 180;
    weights[bucket] += weight;
    sinSums[bucket] += Math.sin(radian) * weight;
    cosSums[bucket] += Math.cos(radian) * weight;
    satSums[bucket] += saturation * weight;
    lightSums[bucket] += lightness * weight;
    vividTotal += weight;
  }

  if (vividTotal < 3 || pixelCount === 0) {
    return averageOf(bytes);
  }

  let best = -1;
  let bestWeight = 0;
  for (let i = 0; i < HUE_BUCKETS; i++) {
    if (weights[i] > bestWeight) {
      bestWeight = weights[i];
      best = i;
    }
  }
  if (best < 0 || bestWeight <= 0) {
    return averageOf(bytes);
  }

  const overall = overallLight / pixelCount;
  const lightCover = overall > 0.6;
  const hue = (Math.atan2(sinSums[best], cosSums[best]) * 180 / Math.PI + 360) % 360;
  const saturation = lightCover
    ? clamp((satSums[best] / bestWeight) * 1.15 + 0.08, 0.32, 0.6)
    : clamp((satSums[best] / bestWeight) * 1.5 + 0.12, 0.55, 0.9);
  const clusterLight = lightSums[best] / bestWeight;
  const lightness = lightCover
    ? clamp(clusterLight * 0.5 + overall * 0.5 + 0.04, 0.64, 0.88)
    : clamp(clusterLight, 0.42, 0.6);
  return argbFromHsl(hue, saturation, lightness);
}

async function loadSampleByPath(path: string): Promise<Uint8Array | null> {
  try {
    return await ImageCache.loadSampleBytes(path, SAMPLE_SIDE);
  } catch (err) {
    return null;
  }
}

async function loadSample(url: string): Promise<Uint8Array | null> {
  const client = http.createHttp();
  try {
    await AppDns.ensure(Session.baseUrl);
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      connectTimeout: 10000,
      readTimeout: 20000,
      usingCache: true,
    };
    AppDns.applyTo(options);
    const resp = await client.request(url, options);
    if (resp.responseCode < 200 || resp.responseCode >= 300) {
      return null;
    }
    const buffer = resp.result as ArrayBuffer;
    const source = image.createImageSource(buffer);
    if (source === null || source === undefined) {
      return null;
    }
    try {
      const pixelMap = await source.createPixelMap({
        desiredSize: { width: SAMPLE_SIDE, height: SAMPLE_SIDE },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
      });
      if (pixelMap === null || pixelMap === undefined) {
        return null;
      }
      try {
        const info = await pixelMap.getImageInfo();
        const size = info.size.width * info.size.height * 4;
        const data = new ArrayBuffer(size);
        await pixelMap.readPixelsToBuffer(data);
        return new Uint8Array(data);
      } finally {
        pixelMap.release();
      }
    } finally {
      source.release();
    }
  } catch (err) {
    return null;
  } finally {
    client.destroy();
  }
}

function averageOf(bytes: Uint8Array): string | null {
  let red = 0;
  let green = 0;
  let blue = 0;
  let count = 0;
  for (let i = 0; i + 3 < bytes.length; i += 4) {
    if (bytes[i + 3] < 128) {
      continue;
    }
    red += bytes[i];
    green += bytes[i + 1];
    blue += bytes[i + 2];
    count++;
  }
  if (count === 0) {
    return null;
  }
  return argbFromRgb(red / count, green / count, blue / count);
}

function argbFromHsl(hue: number, saturation: number, lightness: number): string {
  const c = (1 - Math.abs(2 * lightness - 1)) * saturation;
  const hp = hue / 60;
  const x = c * (1 - Math.abs(hp % 2 - 1));
  let r = 0;
  let g = 0;
  let b = 0;
  if (hp < 1) {
    r = c;
    g = x;
  } else if (hp < 2) {
    r = x;
    g = c;
  } else if (hp < 3) {
    g = c;
    b = x;
  } else if (hp < 4) {
    g = x;
    b = c;
  } else if (hp < 5) {
    r = x;
    b = c;
  } else {
    r = c;
    b = x;
  }
  const m = lightness - c / 2;
  return argbFromRgb((r + m) * 255, (g + m) * 255, (b + m) * 255);
}

function argbFromRgb(red: number, green: number, blue: number): string {
  const hex = (v: number): string => {
    const s = Math.min(Math.max(Math.round(v), 0), 255).toString(16);
    return s.length === 1 ? `0${s}` : s;
  };
  return `#FF${hex(red)}${hex(green)}${hex(blue)}`;
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(Math.max(value, min), max);
}
