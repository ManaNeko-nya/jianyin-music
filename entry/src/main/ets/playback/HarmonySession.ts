// @ts-nocheck
// 只在鸿蒙端被动态加载；Android 不会执行这里的静态 import。
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { wantAgent } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN = 0x0000;
const TAG = 'JianYinSession';

export class HarmonySession {
  private session: ESObject = null;
  private taskRunning: boolean = false;
  private resumeAfterInterrupt: boolean = false;

  async init(context: ESObject, onPlay: () => void, onPause: () => void, onNext: () => void,
    onPrevious: () => void, onSeek: (time: number) => void, onStop: () => void): Promise<void> {
    if (this.session !== null) {
      return;
    }
    try {
      const session = await avSession.createAVSession(context, 'music_playback', 'audio');
      session.on('play', onPlay);
      session.on('pause', onPause);
      session.on('playNext', onNext);
      session.on('playPrevious', onPrevious);
      session.on('seek', onSeek);
      session.on('stop', onStop);
      try {
        const agent = await wantAgent.getWantAgent({
          wants: [{ bundleName: 'com.uniucy.music', abilityName: 'EntryAbility' }],
          operationType: wantAgent.OperationType.START_ABILITY,
          requestCode: 0,
          wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
        });
        await session.setLaunchAbility(agent);
      } catch (err) {
      }
      await session.activate();
      this.session = session;
      hilog.info(DOMAIN, TAG, 'AVSession ready');
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'AVSession init failed');
    }
  }

  async startBackground(context: ESObject): Promise<void> {
    if (this.taskRunning) {
      return;
    }
    try {
      const info = {
        wants: [{ bundleName: 'com.uniucy.music', abilityName: 'EntryAbility' }],
        operationType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
      };
      const agent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(
        context, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent);
      this.taskRunning = true;
      hilog.info(DOMAIN, TAG, 'background task started');
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'background task failed');
    }
  }

  async stopBackground(context: ESObject): Promise<void> {
    if (!this.taskRunning) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
    } catch (err) {
    }
    this.taskRunning = false;
  }

  setMetadata(metadata: ESObject): void {
    if (this.session === null) {
      return;
    }
    try {
      this.session.setAVMetadata(metadata);
    } catch (err) {
    }
  }

  clearMetadata(): void {
    if (this.session === null) {
      return;
    }
    try {
      this.session.setAVMetadata({ assetId: '', title: '', artist: '', album: '', duration: 0 });
    } catch (err) {
    }
  }

  setPlaybackState(isPlaying: boolean, positionMs: number, speed: number): void {
    if (this.session === null) {
      return;
    }
    try {
      // PlaybackState：2=PLAY，3=PAUSE（0=INITIAL，1=PREPARE）
      this.session.setAVPlaybackState({
        state: isPlaying ? 2 : 3,
        position: { elapsedTime: positionMs, updateTime: new Date().getTime() },
        speed: speed,
      }).catch((err: ESObject): void => {
        hilog.error(DOMAIN, TAG, `setAVPlaybackState failed: ${JSON.stringify(err)}`);
      });
    } catch (err) {
      hilog.error(DOMAIN, TAG, `setAVPlaybackState throw: ${JSON.stringify(err)}`);
    }
  }

  /** audioRendererInfo 只允许在 initialized 状态设置（提前/延后都会报 Operate Not Permit）。 */
  configureRendererInfo(player: ESObject): void {
    try {
      // 显式声明为音乐流，系统才会按音乐应用处理音频焦点并在中断结束后允许恢复。
      player.audioRendererInfo = {
        usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
        rendererFlags: 0,
      };
    } catch (err) {
    }
  }

  /** audioInterruptMode 只允许在 prepared/playing/paused/completed 状态设置。 */
  configureInterruptMode(player: ESObject): void {
    try {
      // 独立焦点模式由应用自己暂停/恢复，保证状态与系统播控中心一致。
      player.audioInterruptMode = audio.InterruptMode.INDEPENDENT_MODE;
    } catch (err) {
    }
  }

  attachInterrupt(player: ESObject, onPause: () => void, onResume: () => void, onStop: () => void): void {
    try {
      player.on('audioInterrupt', (event: ESObject): void => {
        const hint = event.hintType;
        if (hint === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
          this.resumeAfterInterrupt = player.state === 'playing';
          onPause();
        } else if (hint === audio.InterruptHint.INTERRUPT_HINT_RESUME) {
          if (this.resumeAfterInterrupt) {
            this.resumeAfterInterrupt = false;
            onResume();
          }
        } else if (hint === audio.InterruptHint.INTERRUPT_HINT_STOP) {
          this.resumeAfterInterrupt = false;
          onStop();
        }
      });
    } catch (err) {
    }
  }
}
