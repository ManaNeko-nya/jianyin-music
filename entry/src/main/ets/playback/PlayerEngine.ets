import { media } from '@kit.MediaKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { L10n } from '../data/L10n';
import { MediaLinks } from '../data/MediaLinks';
import { MediaCache } from '../data/MediaCache';
import { ImageCache } from '../data/ImageCache';
import { AppSettings, PlayMode } from '../data/AppSettings';
import { Track } from '../data/Models';
import { errText } from '../data/Json';
import { SystemSession, normalizeSpeed } from './SystemSession';
import { IS_ANDROID } from '../platform/BridgeClient';

/** 播放器对外状态（等价于安卓端 PlayerState + StateFlow）。 */
@ObservedV2
export class PlayerState {
  @Trace track: Track | null = null;
  @Trace queue: Track[] = [];
  @Trace currentIndex: number = -1;
  @Trace isPlaying: boolean = false;
  @Trace positionMs: number = 0;
  @Trace durationMs: number = 0;
  @Trace speed: number = 1;
  @Trace playMode: PlayMode = PlayMode.Order;
  @Trace error: string | null = null;
}

/**
 * 播放内核：AVPlayer + AVSession + 后台常驻任务。
 * 等价于安卓端 PlaybackService(Media3 MediaSessionService) + MediaController 组合，
 * 单例常驻，界面只读写 state。
 */
export class PlayerEngine {
  readonly state: PlayerState = new PlayerState();
  private queue: Track[] = [];
  private player: media.AVPlayer | null = null;
  private system: SystemSession = new SystemSession();
  private context: common.UIAbilityContext | null = null;
  private trackListeners: Array<(track: Track | null) => void> = [];
  private lastTrackId: number = -1;
  private endHandled: boolean = false;
  private loading: boolean = false;
  private loadToken: number = 0;
  /** 用户/系统的播放意图：UI 图标与异步播放器回调以此为准，避免状态落后一次点击。 */
  private desiredPlaying: boolean = false;
  /** 加载过程中用户主动暂停后，禁止缓存在途的自动播放把声音又打开。 */
  private autoPlayCancelled: boolean = false;
  /** 仅串行化 AVPlayer 操作，不阻塞网络链接解析，慢网切歌也能立刻响应。 */
  private playerChain: Promise<void> = Promise.resolve();
  private playPauseChain: Promise<void> = Promise.resolve();
  private cachedFd: number = -1;
  private interruptionPaused: boolean = false;
  private fallbackCover: image.PixelMap | null = null;

  addTrackListener(fn: (track: Track | null) => void): void {
    this.trackListeners.push(fn);
  }

  removeTrackListener(fn: (track: Track | null) => void): void {
    this.trackListeners = this.trackListeners.filter((f): boolean => f !== fn);
  }

  private notifyTrack(): void {
    if (this.state.track !== null && this.state.track.id === this.lastTrackId) {
      return;
    }
    this.lastTrackId = this.state.track !== null ? this.state.track.id : -1;
    for (const fn of this.trackListeners) {
      fn(this.state.track);
    }
  }

  /** 绑定 UIAbility 上下文并初始化 AVSession（只在 EntryAbility 里调用一次）。 */
  bind(context: common.UIAbilityContext): void {
    this.context = context;
    const savedSpeed = normalizeSpeed(AppSettings.speed);
    this.state.speed = savedSpeed;
    if (savedSpeed !== AppSettings.speed) {
      AppSettings.setSpeed(savedSpeed);
    }
    this.state.playMode = AppSettings.playMode;
    this.ensureFallbackCover();
    this.initSession();
  }

  private async initSession(): Promise<void> {
    if (this.context === null) {
      return;
    }
    await this.system.init(this.context,
      (): void => {
        if (!this.desiredPlaying) {
          this.toggle();
        }
      },
      (): void => {
        if (this.desiredPlaying) {
          this.toggle();
        }
      },
      (): void => this.next(),
      (): void => this.previous(),
      (time: number): void => this.seekTo(time),
      (): void => {
        this.pauseInternal();
      });
  }

  private async ensureTask(): Promise<void> {
    if (this.context === null) {
      return;
    }
    await this.system.startBackground(this.context);
  }

  private async stopTask(): Promise<void> {
    if (this.context === null) {
      return;
    }
    await this.system.stopBackground(this.context);
  }

  private async createPlayerIfNeeded(): Promise<media.AVPlayer | null> {
    if (this.player !== null) {
      return this.player;
    }
    try {
      const player = await media.createAVPlayer();
      this.attach(player);
      this.player = player;
      return player;
    } catch (err) {
      this.state.error = L10n.fmt('fmt_player_init_failed', [errText(err)]);
      return null;
    }
  }

  private attach(player: media.AVPlayer): void {
    player.on('stateChange', (state: media.AVPlayerState, _reason: media.StateChangeReason) => {
      // 直接采用回调携带的状态，不读可能滞后的 player.state getter。
      this.syncPlaybackState(state);
      if (state === 'completed') {
        this.onTrackEnded();
      }
    });
    // 网络流播放结束只发 endOfStream，completed 不一定到达，两个都接。
    player.on('endOfStream', (): void => {
      this.onTrackEnded();
    });
    player.on('timeUpdate', (time: number) => {
      // 切歌加载期间忽略旧播放器迟到的进度回调，避免刚归零的进度条又被旧歌覆盖。
      if (time >= 0 && !this.loading) {
        this.state.positionMs = time;
        this.pushSessionPlaybackState();
      }
    });
    player.on('durationUpdate', (duration: number) => {
      if (duration > 0 && !this.loading) {
        this.state.durationMs = duration;
        this.pushSessionMetadata();
      }
    });
    player.on('seekDone', (seeked: number) => {
      if (seeked >= 0 && !this.loading) {
        this.state.positionMs = seeked;
        this.pushSessionPlaybackState();
      }
    });
    player.on('speedDone', (speed: number) => {
      // Android 回调的是 PlaybackSpeed 档位码（0..4），不是倍速值。
      if (IS_ANDROID) {
        const rates = [0.75, 1, 1.25, 1.75, 2];
        const reported = speed >= 0 && speed < rates.length ? rates[speed] : speed;
        // 换曲/初始化时播放器会回一个默认档位码（0 → 0.75x），但实际倍速是继承下来的；
        // 不能把这种「非用户操作」的回调写进 state，否则 UI 被打回 0.75、下一首才真正应用。
        // 以 state.speed 为准：回调与 UI 不一致时把播放器拉回 UI 的倍速。
        if (reported > 0 && Math.abs(reported - this.state.speed) > 0.01) {
          this.applyPlaybackRate(player, this.state.speed);
        }
        return;
      }
      if (speed > 0) {
        this.state.speed = speed;
      }
    });
    player.on('error', (err: BusinessError) => {
      this.state.error = L10n.fmt('fmt_play_failed', [errText(err)]);
      this.desiredPlaying = false;
      this.state.isPlaying = false;
      this.pushSessionPlaybackState();
    });
    this.system.attachInterrupt(player, (): void => {
      this.interruptionPaused = this.state.isPlaying;
      this.pauseInternal();
    }, (): void => {
      if (this.interruptionPaused) {
        this.interruptionPaused = false;
        this.resumeInternal();
      }
    }, (): void => {
      this.interruptionPaused = false;
      this.pauseInternal();
    });
  }

  /** 播放一组歌曲；过滤无可播放地址的项，起点按 id 对齐。 */
  playQueue(tracks: Track[], startIndex: number): void {
    const playable = tracks.filter((t: Track): boolean => t.audioUrl.length > 0);
    if (playable.length === 0) {
      return;
    }
    const target = startIndex >= 0 && startIndex < tracks.length ? tracks[startIndex].id : -1;
    let index = 0;
    for (let i = 0; i < playable.length; i++) {
      if (playable[i].id === target) {
        index = i;
        break;
      }
    }
    this.queue = playable;
    this.loadTrack(index, true);
  }

  playAt(index: number): void {
    if (index < 0 || index >= this.queue.length) {
      return;
    }
    this.loadTrack(index, true);
  }

  /** 把歌曲追加到当前播放队列；队列为空时直接开始播放。 */
  enqueue(tracks: Track[]): void {
    const playable = tracks.filter((t: Track): boolean => t.audioUrl.length > 0);
    if (playable.length === 0) {
      return;
    }
    if (this.queue.length === 0 || this.state.currentIndex < 0) {
      this.playQueue(playable, 0);
      return;
    }
    this.queue = this.queue.concat(playable);
    this.state.queue = this.queue;
  }

  /** 串行化同一类异步操作，快速连点后按最终意图执行，避免 play/pause 交错。 */
  private serializeOp(chain: 'player' | 'playPause', op: () => Promise<void>): Promise<void> {
    if (chain === 'player') {
      const run = this.playerChain.then(op, op);
      this.playerChain = run.catch((): void => {
      });
      return run;
    }
    const run = this.playPauseChain.then(op, op);
    this.playPauseChain = run.catch((): void => {
    });
    return run;
  }

  toggle(): void {
    if (this.desiredPlaying) {
      this.pauseInternal();
      return;
    }
    this.resumeInternal();
  }

  private pauseInternal(): void {
    // 点击瞬间先同步 UI 与系统播控，再异步调用底层暂停。
    this.autoPlayCancelled = true;
    this.desiredPlaying = false;
    this.state.isPlaying = false;
    this.pushSessionPlaybackState();
    this.serializeOp('playPause', async (): Promise<void> => {
      const player = this.player;
      if (player === null) {
        return;
      }
      try {
        await player.pause();
      } catch (err) {
      }
    });
  }

  private resumeInternal(): void {
    this.autoPlayCancelled = false;
    this.desiredPlaying = true;
    this.state.isPlaying = true;
    this.pushSessionPlaybackState();
    this.serializeOp('playPause', async (): Promise<void> => {
      if (!this.desiredPlaying) {
        return;
      }
      const player = this.player;
      if (player === null) {
        return;
      }
      try {
        if (this.state.positionMs >= this.state.durationMs && this.state.durationMs > 0) {
          await player.seek(0);
        }
        await player.play();
        await this.ensureTask();
      } catch (err) {
        this.desiredPlaying = false;
        this.state.isPlaying = false;
        this.pushSessionPlaybackState();
      }
    });
  }

  next(): void {
    if (this.state.playMode === PlayMode.Shuffle) {
      this.playAt(this.randomIndex());
      return;
    }
    const next = this.state.currentIndex + 1;
    if (next < this.queue.length) {
      this.playAt(next);
    } else if (this.state.playMode === PlayMode.LoopList && this.queue.length > 0) {
      this.playAt(0);
    }
  }

  previous(): void {
    if (this.state.positionMs > 3000) {
      this.seekTo(0);
    } else if (this.state.currentIndex > 0) {
      this.playAt(this.state.currentIndex - 1);
    } else {
      this.seekTo(0);
    }
  }

  seekTo(positionMs: number): void {
    const player = this.player;
    const safe = Math.max(positionMs, 0);
    if (player !== null) {
      try {
        player.seek(safe);
      } catch (err) {
      }
    }
    this.state.positionMs = safe;
    this.pushSessionPlaybackState();
  }

  setSpeed(value: number): void {
    const safe = normalizeSpeed(Math.min(Math.max(value, 0.5), 2.5));
    AppSettings.setSpeed(safe);
    this.state.speed = safe;
    const player = this.player;
    if (player !== null) {
      this.applyPlaybackRate(player, safe);
    }
    this.pushSessionPlaybackState();
  }

  /** setPlaybackRate 支持任意倍率；平台不支持时由 SystemSession 退回固定档位。 */
  private applyPlaybackRate(player: media.AVPlayer, rate: number): void {
    const state = player.state;
    if (state !== 'prepared' && state !== 'playing' && state !== 'paused' && state !== 'completed') {
      return;
    }
    this.system.applyRate(player, rate);
  }

  /** 等待 AVPlayer 进入指定状态；url 赋值后的 initialized 是异步事件。 */
  private waitForState(player: media.AVPlayer, target: media.AVPlayerState,
    timeoutMs: number): Promise<void> {
    if (player.state === target) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve, reject) => {
      let settled = false;
      let timer: number = -1;
      const onState = (state: media.AVPlayerState, _reason: media.StateChangeReason): void => {
        if (settled) {
          return;
        }
        if (state === target) {
          settled = true;
          clearTimeout(timer);
          player.off('stateChange', onState);
          resolve();
        } else if (state === 'error') {
          settled = true;
          clearTimeout(timer);
          player.off('stateChange', onState);
          reject(new Error('播放器进入错误状态'));
        }
      };
      timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          player.off('stateChange', onState);
          reject(new Error(`等待播放器状态 ${target} 超时`));
        }
      }, timeoutMs);
      player.on('stateChange', onState);
    });
  }

  clearError(): void {
    this.state.error = null;
  }

  /** 切换协议/刷新应用时彻底清空播放状态，避免旧协议队列与正在播放信息残留。 */
  resetPlayback(): void {
    this.loadToken = this.loadToken + 1;
    this.loading = false;
    this.endHandled = true;
    this.autoPlayCancelled = true;
    this.desiredPlaying = false;
    const player = this.player;
    if (player !== null) {
      try {
        player.reset().catch((_err: Object): void => {
        });
      } catch (err) {
      }
    }
    if (this.cachedFd >= 0) {
      try {
        fileIo.closeSync(this.cachedFd);
      } catch (err) {
      }
      this.cachedFd = -1;
    }
    this.queue = [];
    this.state.queue = [];
    this.state.track = null;
    this.state.currentIndex = -1;
    this.state.isPlaying = false;
    this.state.positionMs = 0;
    this.state.durationMs = 0;
    this.state.error = null;
    this.lastTrackId = -1;
    this.system.clearMetadata();
    this.stopTask();
    this.pushSessionPlaybackState();
  }

  /** 本地曲目被删除后同步队列；当前曲目被删时停止并清空播放状态。 */
  removeTracks(ids: number[]): void {
    if (ids.length === 0) {
      return;
    }
    const removing: Set<number> = new Set<number>();
    for (const id of ids) {
      removing.add(id);
    }
    const current = this.state.track;
    if (current !== null && removing.has(current.id)) {
      this.resetPlayback();
      return;
    }
    if (this.queue.length === 0) {
      return;
    }
    const kept = this.queue.filter((track: Track): boolean => !removing.has(track.id));
    if (kept.length === this.queue.length) {
      return;
    }
    const currentId = current !== null ? current.id : -1;
    let nextIndex = -1;
    for (let i = 0; i < kept.length; i++) {
      if (kept[i].id === currentId) {
        nextIndex = i;
        break;
      }
    }
    this.queue = kept;
    this.state.queue = kept;
    this.state.currentIndex = nextIndex;
  }

  /** 一曲结束：completed 与 endOfStream 可能都到达，用标志去重。 */
  private onTrackEnded(): void {
    if (this.endHandled || this.loading) {
      return;
    }
    this.endHandled = true;
    const mode = this.state.playMode;
    if (mode === PlayMode.LoopOne) {
      this.playAt(this.state.currentIndex);
      return;
    }
    if (mode === PlayMode.Shuffle) {
      this.playAt(this.randomIndex());
      return;
    }
    const next = this.state.currentIndex + 1;
    if (next < this.queue.length) {
      this.playAt(next);
      return;
    }
    if (mode === PlayMode.LoopList && this.queue.length > 0) {
      this.playAt(0);
      return;
    }
    this.desiredPlaying = false;
    this.state.isPlaying = false;
    this.pushSessionPlaybackState();
    this.stopTask();
  }

  private randomIndex(): number {
    if (this.queue.length <= 1) {
      return this.state.currentIndex;
    }
    let pick = this.state.currentIndex;
    while (pick === this.state.currentIndex) {
      pick = Math.floor(Math.random() * this.queue.length);
    }
    return pick;
  }

  /** 播放顺序按钮：顺序 → 列表循环 → 单曲循环 → 随机。 */
  cyclePlayMode(): void {
    const order: PlayMode[] = [PlayMode.Order, PlayMode.LoopList, PlayMode.LoopOne, PlayMode.Shuffle];
    const next = order[(order.indexOf(this.state.playMode) + 1) % order.length];
    this.state.playMode = next;
    AppSettings.setPlayMode(next);
  }

  private loadTrack(index: number, autoPlay: boolean): Promise<void> {
    const track = this.queue[index];
    if (track === undefined) {
      return Promise.resolve();
    }
    const token = ++this.loadToken;
    // 点击切歌瞬间就停掉旧播放并归零进度，不等网络链接解析，避免封面已切而歌曲仍在响。
    this.autoPlayCancelled = !autoPlay;
    this.desiredPlaying = false;
    this.state.isPlaying = false;
    const player = this.player;
    if (player !== null) {
      // reset 会立即停止播放并归零底层进度，避免与 pause 并发造成状态机竞态。
      try {
        player.reset().catch((): void => {
        });
      } catch (err) {
      }
    }
    if (this.cachedFd >= 0) {
      try {
        fileIo.closeSync(this.cachedFd);
      } catch (err) {
      }
      this.cachedFd = -1;
    }
    this.state.track = track;
    this.state.queue = this.queue;
    this.state.currentIndex = index;
    this.state.positionMs = 0;
    this.state.durationMs = track.durationMs;
    this.state.error = null;
    this.interruptionPaused = false;
    // 先锁住结束事件，等旧播放器 reset 完再放开，防止 completed/endOfStream 重复触发跳两首。
    this.endHandled = true;
    this.loading = true;
    this.notifyTrack();
    this.pushSessionMetadata();
    this.pushSessionPlaybackState();
    return this.prepareAndLoadTrack(track, autoPlay, token);
  }

  /** 链接解析不进入播放器串行队列，慢网切歌不会被上一首的在途请求拖住。 */
  private async prepareAndLoadTrack(track: Track, autoPlay: boolean, token: number): Promise<void> {
    let cachedFile: string | null = null;
    let audioUrl = '';
    const audioKey = MediaCache.audioKey(track.id, track.audioUrl);
    cachedFile = MediaCache.audioFile(audioKey);
    if (cachedFile === null) {
      try {
        audioUrl = await MediaLinks.audioUrl(track.id, track.audioUrl);
      } catch (err) {
        if (token === this.loadToken) {
          this.state.error = L10n.fmt('fmt_play_failed', [errText(err)]);
          this.loading = false;
        }
        return;
      }
    }
    if (token !== this.loadToken || this.state.track !== track) {
      return;
    }
    await this.serializeOp('player', (): Promise<void> => this.doLoadTrack(track, autoPlay, token, audioKey, cachedFile, audioUrl));
  }

  /** 应用沙箱内的本地音频文件（本地音乐插件）：绝对路径且存在时直接走 fdSrc。 */
  private isLocalAudioFile(path: string): boolean {
    if (path.length === 0 || !path.startsWith('/')) {
      return false;
    }
    try {
      return fileIo.accessSync(path);
    } catch (err) {
      return false;
    }
  }

  private async doLoadTrack(track: Track, autoPlay: boolean, token: number,
    audioKey: string, cachedFile: string | null, audioUrl: string): Promise<void> {
    if (token !== this.loadToken || this.state.track !== track) {
      return;
    }
    this.loading = true;
    const player = await this.createPlayerIfNeeded();
    if (player === null) {
      this.loading = false;
      return;
    }
    try {
      await player.reset();
      await this.waitForState(player, 'idle', 5000);
      if (this.cachedFd >= 0) {
        try {
          fileIo.closeSync(this.cachedFd);
        } catch (err) {
        }
        this.cachedFd = -1;
      }
      if (token !== this.loadToken || this.state.track !== track) {
        return;
      }
      this.endHandled = false;
      // 本地协议直接给出应用私有目录里的文件路径，无需下载缓存，直接用 fd 播放。
      const localFile = cachedFile === null && this.isLocalAudioFile(audioUrl) ? audioUrl : cachedFile;
      if (localFile !== null) {
        const file = fileIo.openSync(localFile, fileIo.OpenMode.READ_ONLY);
        this.cachedFd = file.fd;
        const stat = fileIo.statSync(file.fd);
        player.fdSrc = { fd: file.fd, offset: 0, length: stat.size };
      } else {
        player.url = audioUrl;
      }
      await this.waitForState(player, 'initialized', 8000);
      if (token !== this.loadToken || this.state.track !== track) {
        return;
      }
      // 音频流信息只能在 initialized 状态设置。
      await this.system.configureRendererInfo(player);
      await player.prepare();
      await this.waitForState(player, 'prepared', 15000);
      if (token !== this.loadToken || this.state.track !== track) {
        return;
      }
      // prepared 状态下才允许设置音频焦点/中断模式；提前设置会触发 AVPlayer error 事件。
      await this.system.configureInterruptMode(player);
      this.applyPlaybackRate(player, this.state.speed);
      if (autoPlay && !this.autoPlayCancelled && token === this.loadToken) {
        this.desiredPlaying = true;
        await player.play();
        await this.ensureTask();
        // 播放启动期间用户可能已点暂停，只在意图仍为播放时同步图标。
        if (this.desiredPlaying && token === this.loadToken) {
          this.state.isPlaying = true;
        }
        this.pushSessionPlaybackState();
      } else {
        this.desiredPlaying = false;
        this.state.isPlaying = false;
        this.pushSessionPlaybackState();
      }
      if (localFile === null && audioUrl.length > 0) {
        MediaCache.cacheAudio(audioKey, audioUrl);
      }
    } catch (err) {
      if (token === this.loadToken) {
        this.desiredPlaying = false;
        this.state.error = L10n.fmt('fmt_play_failed', [errText(err)]);
        this.state.isPlaying = false;
        this.pushSessionPlaybackState();
      }
    } finally {
      if (token === this.loadToken) {
        this.loading = false;
      }
    }
  }

  private async ensureFallbackCover(): Promise<image.PixelMap | null> {
    if (this.fallbackCover !== null) {
      return this.fallbackCover;
    }
    if (this.context === null) {
      return null;
    }
    try {
      const bytes = await this.context.resourceManager.getMediaContent($r('app.media.startIcon').id);
      const source = image.createImageSource(bytes.buffer as ArrayBuffer);
      const pixelMap = await source.createPixelMap();
      source.release();
      this.fallbackCover = pixelMap;
      return pixelMap;
    } catch (err) {
      return null;
    }
  }

  /** 以 stateChange 回调状态为准；与 desiredPlaying 共同决定图标，避免异步回调导致状态错一位。 */
  private syncPlaybackState(reported?: media.AVPlayerState): void {
    const player = this.player;
    if (player === null) {
      return;
    }
    try {
      const state = reported !== undefined ? reported : player.state;
      if (state === 'playing') {
        if (this.desiredPlaying) {
          this.state.isPlaying = true;
        }
      } else if (state === 'error' || state === 'completed' || state === 'stopped' || !this.desiredPlaying) {
        // 播放意图仍为播放时，忽略启动期迟到的 paused/prepared 回调，防止图标回跳。
        this.desiredPlaying = false;
        this.state.isPlaying = false;
      }
      if (!this.loading) {
        if (player.duration > 0) {
          this.state.durationMs = player.duration;
        }
        if (player.currentTime >= 0) {
          this.state.positionMs = player.currentTime;
        }
      }
      this.pushSessionPlaybackState();
    } catch (err) {
    }
  }

  private pushSessionMetadata(): void {
    const track = this.state.track;
    if (track === null) {
      return;
    }
    const assetId = String(track.id);
    const title = track.title;
    const artist = track.artistLabel.length > 0 ? track.artistLabel : L10n.tr('未知艺人');
    const album = track.albumTitle.length > 0 ? track.albumTitle : L10n.tr('简音');
    const duration = this.state.durationMs;
    const coverPath = track.coverUrl;
    const base: ESObject = { assetId, title, artist, album, duration };
    if (IS_ANDROID) {
      // Android 通知栏封面优先复用本地封面缓存，未命中时才换取签名 URL。
      this.system.setMetadata(base);
      if (coverPath.length === 0) {
        return;
      }
      const cachedArt = MediaCache.artworkFile(MediaCache.artworkKey(coverPath));
      if (cachedArt !== null) {
        const cached: ESObject = { assetId, title, artist, album, duration, mediaImage: '', mediaFile: cachedArt };
        this.system.setMetadata(cached);
        return;
      }
      MediaLinks.imageUrl(coverPath).then((url: string): void => {
        if (this.state.track !== null && this.state.track.id === track.id) {
          const data: ESObject = { assetId, title, artist, album, duration, mediaImage: url, mediaFile: '' };
          this.system.setMetadata(data);
        }
      }).catch((err: Object): void => {
        console.error(`[media] 获取封面链接失败 ${coverPath}: ${err}`);
      });
      return;
    }
    // 鸿蒙 AVSession 需要 PixelMap；先带默认封面立即切标题，封面加载成功后再替换。
    const first: ESObject = { assetId, title, artist, album, duration };
    if (this.fallbackCover !== null) {
      first.mediaImage = this.fallbackCover;
    }
    this.system.setMetadata(first);
    if (coverPath.length === 0) {
      return;
    }
    ImageCache.loadCover(coverPath).then((pixelMap: image.PixelMap | null): void => {
      if (this.state.track !== null && this.state.track.id === track.id) {
        const data: ESObject = { assetId, title, artist, album, duration };
        if (pixelMap !== null) {
          data.mediaImage = pixelMap;
        } else if (this.fallbackCover !== null) {
          data.mediaImage = this.fallbackCover;
        }
        this.system.setMetadata(data);
      }
    }).catch((err: Object): void => {
      console.error(`[media] 加载封面失败 ${coverPath}: ${err}`);
      if (this.state.track !== null && this.state.track.id === track.id && this.fallbackCover !== null) {
        const data: ESObject = { assetId, title, artist, album, duration, mediaImage: this.fallbackCover };
        this.system.setMetadata(data);
      }
    });
  }

  private pushSessionPlaybackState(): void {
    this.system.setPlaybackState(this.state.isPlaying, this.state.positionMs, this.state.speed);
  }
}

export const Player: PlayerEngine = new PlayerEngine();

