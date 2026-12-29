import { Track } from '../data/Models';
import { L10n } from '../data/L10n';
import { LocalLibrary, LocalTrackRecord } from '../data/LocalLibrary';
import { localRecordsToTracks } from '../data/LocalProvider';
import { errText } from '../data/Json';
import { Player } from '../playback/PlayerEngine';
import { SongListPage } from './SongList';
import { Theme, Typo, withAlpha, TRANSPARENT } from './Theme';
import {
  InkText, Kicker, Hairline, InkButton, TextAction,
} from './Components';
import { AppModalSheet } from './AppModalSheet';
import { Backs } from './AppState';
import { AppNav } from './AppNav';
import {
  SelectionAction, SelectionActionBar, SheetActionRow,
} from './screens/TrackActions';

function formatBytes(bytes: number): string {
  if (bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  const kb = bytes / 1024;
  if (kb < 1024) {
    return `${kb.toFixed(1)} KB`;
  }
  const mb = kb / 1024;
  if (mb < 1024) {
    return `${mb.toFixed(1)} MB`;
  }
  return `${(mb / 1024).toFixed(2)} GB`;
}

/** 本地音乐删除确认：单个删除、多选删除、清空全部共用。 */
@ComponentV2
export struct LocalDeleteConfirmSheet {
  @Param title: string = '';
  @Param message: string = '';
  @Param confirmText: string = '删除';
  @Param busy: boolean = false;
  @Event onDismiss: () => void = () => {
  };
  @Event onConfirm: () => void = () => {
  };

  build() {
    AppModalSheet({
      onDismissRequest: () => this.onDismiss(),
      title: this.title,
      dismissEnabled: !this.busy,
    }) {
      Column({ space: 0 }) {
        InkText({
          text: this.message,
          style: Typo.bodyMedium,
          color: Theme.ink.inkMuted,
        })
        Row().height(20)
        Row({ space: 0 }) {
          Blank()
          TextAction({
            text: '取消',
            onTap: (): void => {
              if (!this.busy) {
                this.onDismiss();
              }
            },
            color: Theme.ink.inkMuted,
            showIcon: false,
          })
          Row().width(10).height(1)
          InkButton({
            text: this.confirmText,
            onTap: (): void => this.onConfirm(),
            isEnabled: !this.busy,
            loading: this.busy,
          })
            .width(110)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 20 })
    }
  }
}

/**
 * 「本地音乐设置」插件的页面正文：
 * 顶部为页签（概览 / 歌曲），概览负责导入、容量统计与一键清除；歌曲页复用全局歌曲列表样式，
 * 支持多选删除与单曲「更多 → 删除」，所有删除都先弹二次确认。
 */
@ComponentV2
export struct LocalMusicSettingsScreen {
  @Local tab: number = 0;
  @Local importing: boolean = false;
  @Local message: string = '';
  @Local records: LocalTrackRecord[] = [];
  @Local tracks: Track[] = [];
  @Local usedBytes: number = 0;
  @Local totalBytes: number = 0;
  @Local selectionMode: boolean = false;
  @Local selectedIds: Set<number> = new Set<number>();
  @Local sheetTrack: Track | null = null;
  @Local showConfirm: boolean = false;
  @Local confirmClearAll: boolean = false;
  @Local pendingIds: number[] = [];
  @Local confirmTitle: string = '';
  @Local confirmMessage: string = '';
  private backHandler: () => boolean = (): boolean => false;

  aboutToAppear(): void {
    this.refresh();
    this.backHandler = (): boolean => {
      if (this.selectionMode) {
        this.exitSelection();
        return true;
      }
      return false;
    };
    Backs.push(this.backHandler);
  }

  aboutToDisappear(): void {
    Backs.pop(this.backHandler);
  }

  private refresh(): void {
    this.records = LocalLibrary.all().slice();
    this.tracks = localRecordsToTracks(this.records);
    this.usedBytes = LocalLibrary.usedBytes();
    this.totalBytes = LocalLibrary.deviceTotalBytes();
    if (this.selectionMode) {
      this.selectedIds = new Set<number>();
      this.selectionMode = false;
    }
  }

  private storagePercent(): string {
    if (this.totalBytes <= 0) {
      return '—';
    }
    return `${(this.usedBytes / this.totalBytes * 100).toFixed(2)}%`;
  }

  private currentLocalId(): number {
    const playing = Player.state.track;
    if (playing === null) {
      return -1;
    }
    for (const record of this.records) {
      if (record.path === playing.audioUrl) {
        return record.id;
      }
    }
    return -1;
  }

  private importAudio(): void {
    if (this.importing) {
      return;
    }
    this.importing = true;
    this.message = '';
    LocalLibrary.importAudio().then((imported: number): void => {
      this.importing = false;
      this.message = imported > 0 ? L10n.fmt('fmt_imported_songs', [imported]) : L10n.tr('未选择音频文件');
      this.refresh();
    }).catch((err: Object): void => {
      this.importing = false;
      this.message = errText(err, '导入失败');
    });
  }

  private enterSelection(): void {
    this.selectionMode = true;
    this.selectedIds = new Set<number>();
    this.sheetTrack = null;
  }

  private exitSelection(): void {
    this.selectionMode = false;
    this.selectedIds = new Set<number>();
  }

  private toggleSelectAll(): void {
    if (this.allSelected()) {
      this.selectedIds = new Set<number>();
      return;
    }
    this.selectedIds = new Set<number>(this.tracks.map((t: Track): number => t.id));
  }

  private allSelected(): boolean {
    return this.tracks.length > 0 && this.selectedIds.size >= this.tracks.length;
  }

  private sheetTitle(): string {
    return this.sheetTrack !== null ? this.sheetTrack.title : '';
  }

  private sheetArtist(): string {
    return this.sheetTrack !== null ? this.sheetTrack.artistLabel : '';
  }

  private askDelete(ids: number[], title: string, message: string): void {
    if (ids.length === 0) {
      return;
    }
    this.pendingIds = ids.slice();
    this.confirmClearAll = false;
    this.confirmTitle = title;
    this.confirmMessage = message;
    this.showConfirm = true;
  }

  private askClearAll(): void {
    if (this.records.length === 0) {
      return;
    }
    this.pendingIds = [];
    this.confirmClearAll = true;
    this.confirmTitle = '清除全部本地音乐';
    this.confirmMessage = L10n.fmt('fmt_confirm_clear_library', [this.records.length]);
    this.showConfirm = true;
  }

  private confirmDelete(): void {
    const count = this.confirmClearAll ? this.records.length : this.pendingIds.length;
    if (this.confirmClearAll) {
      const ids = this.records.map((record: LocalTrackRecord): number => record.id);
      Player.removeTracks(ids);
      LocalLibrary.clear();
      this.message = L10n.tr('已清空本地音乐库');
    } else {
      Player.removeTracks(this.pendingIds);
      LocalLibrary.remove(this.pendingIds);
      this.message = L10n.fmt('fmt_deleted_local_songs', [count]);
    }
    this.showConfirm = false;
    this.pendingIds = [];
    this.confirmClearAll = false;
    this.sheetTrack = null;
    this.exitSelection();
    this.refresh();
  }

  @Builder
  private tabButton(label: string, index: number, count: number) {
    Column({ space: 0 }) {
      Row({ space: 6 }) {
        InkText({
          text: label,
          style: Typo.titleMedium,
          color: this.tab === index ? Theme.ink.ink : Theme.ink.inkMuted,
        })
        InkText({
          text: String(count),
          style: Typo.labelMedium,
          color: this.tab === index ? Theme.ink.inkMuted : withAlpha(Theme.ink.inkMuted, 0.6),
        })
      }
      .height(46)
      .alignItems(VerticalAlign.Center)

      Row()
        .width(this.tab === index ? 26 : 0)
        .height(2)
        .borderRadius(1)
        .backgroundColor(this.tab === index ? Theme.ink.accent : TRANSPARENT)
    }
    .padding({ right: 24 })
    .alignItems(HorizontalAlign.Start)
    .onClick((): void => {
      if (index === 1) {
        this.tab = 1;
        return;
      }
      this.exitSelection();
      this.tab = 0;
    })
  }

  @Builder
  private overviewPage() {
    Scroll() {
      Column({ space: 0 }) {
        Row().height(14)
        Kicker({ text: '本地曲库' })
        Row().height(6)
        InkText({
          text: '音频会复制到应用自己的目录并直接播放，不依赖网络与账号。',
          style: Typo.bodySmall,
          color: Theme.ink.inkMuted,
        })
        Row().height(16)
        Row({ space: 0 }) {
          Stack({ alignContent: Alignment.Center }) {
            Progress({
              value: this.usedBytes,
              total: this.totalBytes > 0 ? this.totalBytes : 1,
              type: ProgressType.Ring,
            })
              .width(104)
              .height(104)
              .color(Theme.ink.accent)
              .backgroundColor(Theme.ink.fill)
              .style({ strokeWidth: 8 })
            Column({ space: 0 }) {
              InkText({
                text: this.storagePercent(),
                style: Typo.titleMedium,
                color: Theme.ink.ink,
              })
              Row().height(2)
              InkText({ text: '设备存储', style: Typo.labelSmall, color: Theme.ink.inkMuted })
            }
            .alignItems(HorizontalAlign.Center)
          }

          Row().width(20).height(1)
          Column({ space: 0 }) {
            InkText({
              text: formatBytes(this.usedBytes),
              style: Typo.titleLarge,
              color: Theme.ink.ink,
            })
            Row().height(4)
            InkText({
              text: L10n.fmt('fmt_local_usage', [this.records.length]),
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
            })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ top: 18, bottom: 18, left: 18, right: 18 })
        .borderRadius(18)
        .backgroundColor(Theme.ink.raised)

        if (this.message.length > 0) {
          Row().height(12)
          InkText({
            text: this.message,
            style: Typo.bodySmall,
            color: Theme.ink.inkMuted,
          })
            .width('100%')
        }

        Row().height(20)
        InkButton({
          text: '导入本地音乐',
          onTap: (): void => this.importAudio(),
          loading: this.importing,
        })

        if (this.records.length > 0) {
          Row().height(10)
          Row() {
            TextAction({
              text: '一键清除全部本地音乐',
              onTap: (): void => this.askClearAll(),
              color: Theme.ink.danger,
              showIcon: false,
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)

          Row().height(16)
          Hairline()
          Row().height(14)
          Kicker({ text: '最近导入' })
          Row().height(6)
          ForEach(this.records.slice().reverse().slice(0, 5), (record: LocalTrackRecord) => {
            Column({ space: 0 }) {
              InkText({
                text: record.title,
                style: Typo.bodyMedium,
                color: Theme.ink.ink,
                lines: 1,
              })
                .width('100%')
              Row().height(2)
              InkText({
                text: record.artist.length > 0 ? record.artist : '未知歌手',
                style: Typo.bodySmall,
                color: withAlpha(Theme.ink.inkMuted, 0.9),
                lines: 1,
              })
                .width('100%')
              Row().height(10)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }, (record: LocalTrackRecord) => `local-${record.id}`)
        }
        Row().height(26 + AppNav.floatClearance)
      }
      .width('100%')
      .padding({ left: 22, right: 22 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .layoutWeight(1)
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  @Builder
  private listHeader() {
    Row({ space: 0 }) {
      InkText({
        text: L10n.fmt('fmt_local_total_songs', [this.tracks.length]),
        style: Typo.bodySmall,
        color: Theme.ink.inkMuted,
      })
      Blank()
      if (this.tracks.length > 0) {
        if (this.selectionMode) {
          TextAction({
            text: this.allSelected() ? '取消全选' : '全选',
            onTap: (): void => this.toggleSelectAll(),
            color: Theme.ink.inkSoft,
            showIcon: false,
          })
          TextAction({
            text: '完成',
            onTap: (): void => this.exitSelection(),
            color: Theme.ink.accent,
            showIcon: false,
          })
        } else {
          TextAction({
            text: '多选',
            onTap: (): void => this.enterSelection(),
            color: Theme.ink.inkSoft,
            showIcon: false,
          })
        }
      }
    }
    .width('100%')
    .height(48)
    .padding({ left: 22, right: 22 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private songsPage() {
    Stack({ alignContent: Alignment.Bottom }) {
      SongListPage({
        tracks: this.tracks,
        currentTrackId: this.currentLocalId(),
        selectionMode: this.selectionMode,
        selectedIds: this.selectedIds,
        hasMoreAction: true,
        topPadding: 0,
        bottomPadding: 24,
        showLocate: false,
        emptyTitle: '还没有本地歌曲',
        emptySubtitle: '去「概览」导入设备上的音频文件',
        header: (): void => {
          this.listHeader()
        },
        onPlay: (index: number): void => {
          const track = this.tracks[index];
          if (track === undefined) {
            return;
          }
          if (this.selectionMode) {
            const next = new Set<number>(this.selectedIds);
            if (next.has(track.id)) {
              next.delete(track.id);
            } else {
              next.add(track.id);
            }
            this.selectedIds = next;
          } else {
            Player.playQueue(this.tracks, index);
          }
        },
        onMore: (track: Track): void => {
          if (this.selectionMode) {
            return;
          }
          this.sheetTrack = track;
        },
      })

      if (this.selectionMode) {
        SelectionActionBar({
          actions: [
            new SelectionAction('删除', 'delete', (): void => {
              const ids = Array.from(this.selectedIds);
              this.askDelete(ids, '删除本地歌曲',
                L10n.fmt('fmt_confirm_delete_selected', [ids.length]));
            }, true),
          ],
          count: this.selectedIds.size,
        })
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column({ space: 0 }) {
        Row({ space: 0 }) {
          this.tabButton('概览', 0, this.records.length)
          this.tabButton('歌曲', 1, this.records.length)
          Blank()
        }
        .width('100%')
        .height(48)
        .padding({ left: 22, right: 22 })
        .alignItems(VerticalAlign.Center)
        Hairline()

        if (this.tab === 0) {
          this.overviewPage()
        } else {
          this.songsPage()
        }
      }
      .width('100%')
      .height('100%')

      if (this.sheetTrack !== null) {
        AppModalSheet({
          title: this.sheetTitle(),
          onDismissRequest: (): void => {
            this.sheetTrack = null;
          },
        }) {
          Column({ space: 0 }) {
            InkText({
              text: this.sheetArtist(),
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
              lines: 1,
            })
              .width('100%')
            Row().height(10)
            Hairline()
            SheetActionRow({
              icon: 'delete',
              title: '删除本地歌曲',
              subtitle: '同时删除应用内的音频副本',
              danger: true,
              onTap: (): void => {
                const track = this.sheetTrack as Track;
                this.sheetTrack = null;
                this.askDelete([track.id], '删除本地歌曲',
                  L10n.fmt('fmt_confirm_delete_track', [track.title]));
              },
            })
            Hairline()
          }
          .width('100%')
          .padding({ left: 20, right: 20, bottom: 18 })
        }
      }

      if (this.showConfirm) {
        LocalDeleteConfirmSheet({
          title: this.confirmTitle,
          message: this.confirmMessage,
          confirmText: this.confirmClearAll ? '清空' : '删除',
          onDismiss: (): void => {
            this.showConfirm = false;
            this.pendingIds = [];
            this.confirmClearAll = false;
          },
          onConfirm: (): void => this.confirmDelete(),
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
