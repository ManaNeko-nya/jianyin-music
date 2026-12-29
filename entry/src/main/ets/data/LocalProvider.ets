import {
  Album, AlbumDetail, ArtistDetail, CommentsPage, HomeData, PageData, Playlist,
  PlaylistDetail, ProfileStats, SearchResults, Track,
} from './Models';
import { User } from './Session';
import { MediaLink } from './MediaLink';
import { MusicProvider } from './MusicProvider';
import {
  BaseUrlRules, ProviderCapabilities, ProviderDescriptor, ProviderKind,
} from './ProviderTypes';
import { LocalLibrary, LocalTrackRecord } from './LocalLibrary';
import { LocalPlaylists, LocalPlaylistRecord } from './LocalPlaylists';
import { LocalAlbumGroup, LocalArtistGroup, LocalCatalogData, buildLocalCatalog, localAlbumKeyOf, localAlbumTitleOf, localArtistRefs } from './LocalCatalog';
import { L10n } from './L10n';

export const PROVIDER_LOCAL: ProviderKind = 'local';

export const LOCAL_DESCRIPTOR: ProviderDescriptor = new ProviderDescriptor(
  PROVIDER_LOCAL,
  '本地音乐',
  '导入设备上的音频文件，无需服务器与账号',
  new ProviderCapabilities({
    albums: true,
    artists: true,
    playlists: true,
    playlistWrite: true,
    playlistReorder: true,
    search: true,
    lyrics: true,
  }),
  [],
  [],
  [],
  new BaseUrlRules(),
);

function unsupported(action: string): Error {
  return new Error(L10n.fmt('fmt_local_unsupported', [action]));
}

const LRC_STAMP: RegExp = /\[\d{1,3}:[0-5]?\d/;

function formatLrcTime(ms: number): string {
  const total = Math.max(0, Math.round(ms));
  const minutes = Math.floor(total / 60000);
  const seconds = Math.floor((total % 60000) / 1000);
  const fraction = Math.floor((total % 1000) / 10);
  const mm = minutes < 10 ? `0${minutes}` : `${minutes}`;
  const ss = seconds < 10 ? `0${seconds}` : `${seconds}`;
  const ff = fraction < 10 ? `0${fraction}` : `${fraction}`;
  return `[${mm}:${ss}.${ff}]`;
}

/** 纯文本歌词没有时间标签；按总时长均匀铺开成 LRC，保证播放页能逐行展示与滚动。 */
function normalizeLyrics(raw: string, durationMs: number): string {
  const text = raw.replace(/\r\n/g, '\n').replace(/\r/g, '\n').trim();
  if (text.length === 0) {
    return '';
  }
  if (LRC_STAMP.test(text)) {
    return text;
  }
  const lines: string[] = [];
  for (const line of text.split('\n')) {
    const trimmed = line.trim();
    if (trimmed.length > 0) {
      lines.push(trimmed);
    }
  }
  if (lines.length === 0) {
    return '';
  }
  const total = durationMs > 0 ? durationMs : lines.length * 4000;
  const step = Math.max(1200, Math.floor(total / lines.length));
  const out: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    out.push(`${formatLrcTime(i * step)}${lines[i]}`);
  }
  return out.join('\n');
}

/** 把本地曲库记录转换为全局歌曲列表使用的 Track 结构，带上聚合出的专辑/艺人 ID。 */
export function localRecordsToTracks(records: LocalTrackRecord[], catalog: LocalCatalogData | null = null): Track[] {
  const index = catalog !== null ? catalog : buildLocalCatalog(records);
  const list: Track[] = [];
  for (let i = 0; i < records.length; i++) {
    const record = records[i];
    const album = index.albumByKey.get(localAlbumKeyOf(record));
    const refs = localArtistRefs(record);
    const artistId = refs.length > 0 ? refs[0].id : (album !== undefined ? album.artistId : 0);
    const artistName = refs.length > 0 ? refs[0].name : (album !== undefined ? album.artistName : '');
    list.push(new Track(
      record.id,
      album !== undefined ? album.id : 0,
      album !== undefined ? album.title : localAlbumTitleOf(record),
      artistId,
      artistName,
      record.coverPath,
      record.title,
      record.path,
      Math.max(0, Math.round(record.durationMs / 1000)),
      i,
      record.lyrics.length > 0,
      0,
      refs,
      record.meta.genre.length > 0 ? [record.meta.genre] : [],
    ));
  }
  return list;
}

/** 本地音乐插件：曲库完全来自 LocalLibrary，无网络请求、无账号体系。 */
export class LocalMusicProvider implements MusicProvider {
  readonly kind: ProviderKind = PROVIDER_LOCAL;
  readonly capabilities: ProviderCapabilities = LOCAL_DESCRIPTOR.capabilities;
  private catalogVersion: number = -1;
  private catalogCache: LocalCatalogData | null = null;

  private catalog(): LocalCatalogData {
    const version = LocalLibrary.version;
    if (this.catalogCache === null || this.catalogVersion !== version) {
      this.catalogCache = buildLocalCatalog(LocalLibrary.all());
      this.catalogVersion = version;
    }
    return this.catalogCache;
  }

  private records(): LocalTrackRecord[] {
    return LocalLibrary.all();
  }

  private findRecord(trackId: number): LocalTrackRecord | null {
    for (const record of LocalLibrary.all()) {
      if (record.id === trackId) {
        return record;
      }
    }
    return null;
  }

  private toTracks(records: LocalTrackRecord[]): Track[] {
    return localRecordsToTracks(records, this.catalog());
  }

  private filteredTracks(query: string): Track[] {
    const keyword = query.trim().toLowerCase();
    const all = this.records();
    const matched: LocalTrackRecord[] = [];
    for (const record of all) {
      if (keyword.length === 0) {
        matched.push(record);
        continue;
      }
      const haystack = `${record.title}\n${record.artist}\n${record.album}\n${record.meta.albumArtist}`.toLowerCase();
      if (haystack.includes(keyword)) {
        matched.push(record);
      }
    }
    return this.toTracks(matched);
  }

  private filteredAlbums(query: string): Album[] {
    const keyword = query.trim().toLowerCase();
    const albums = this.catalog().albums;
    if (keyword.length === 0) {
      return albums.map((group: LocalAlbumGroup): Album => group.toAlbum());
    }
    const out: Album[] = [];
    for (const group of albums) {
      const haystack = `${group.title}\n${group.artistName}`.toLowerCase();
      if (haystack.includes(keyword)) {
        out.push(group.toAlbum());
      }
    }
    return out;
  }

  private slice<T>(items: T[], page: number, pageSize: number): PageData<T> {
    const safePage = page > 0 ? page : 1;
    const safeSize = pageSize > 0 ? pageSize : 20;
    const total = items.length;
    const start = (safePage - 1) * safeSize;
    const pageItems = start < total ? items.slice(start, Math.min(start + safeSize, total)) : [];
    const totalPages = total === 0 ? 0 : Math.ceil(total / safeSize);
    return new PageData<T>(pageItems, total, safePage, safeSize, totalPages);
  }

  async home(): Promise<HomeData> {
    const records = this.records().slice();
    records.sort((a: LocalTrackRecord, b: LocalTrackRecord): number => b.addedAt - a.addedAt);
    const albums = this.catalog().albums;
    const featured = albums.slice(0, 6).map((group: LocalAlbumGroup): Album => group.toAlbum());
    const recommended = albums.slice(0, 12).map((group: LocalAlbumGroup): Album => group.toAlbum());
    const ranking = albums.slice().sort((a: LocalAlbumGroup, b: LocalAlbumGroup): number =>
      b.tracks.length - a.tracks.length).slice(0, 5).map((group: LocalAlbumGroup): Album => group.toAlbum());
    const latest = this.toTracks(records.slice(0, 20));
    return new HomeData(featured, recommended, latest, ranking);
  }

  async albumPage(page: number, pageSize: number, _sort: string, query: string): Promise<PageData<Album>> {
    return this.slice(this.filteredAlbums(query), page, pageSize);
  }

  async trackPage(page: number, pageSize: number, query: string): Promise<PageData<Track>> {
    return this.slice(this.filteredTracks(query), page, pageSize);
  }

  async albumDetail(albumId: number): Promise<AlbumDetail> {
    const group = this.catalog().albumById.get(albumId);
    if (group === undefined) {
      throw new Error('未找到该专辑');
    }
    return new AlbumDetail(group.toAlbum(), this.toTracks(group.tracks));
  }

  async artistDetail(artistId: number): Promise<ArtistDetail> {
    const group = this.catalog().artistById.get(artistId);
    if (group === undefined) {
      throw new Error('未找到该艺人');
    }
    return new ArtistDetail(group.id, group.name, group.coverUrl, '',
      group.toAlbums().length, group.toAlbums(), group.tracks.length);
  }

  async artistTracks(artistId: number, page: number, pageSize: number): Promise<PageData<Track>> {
    const group: LocalArtistGroup | undefined = this.catalog().artistById.get(artistId);
    if (group === undefined) {
      return this.slice<Track>([], page, pageSize);
    }
    return this.slice(this.toTracks(group.tracks), page, pageSize);
  }

  async lyrics(trackId: number): Promise<string> {
    const record = this.findRecord(trackId);
    if (record === null || record.lyrics.length === 0) {
      return '';
    }
    return normalizeLyrics(record.lyrics, record.durationMs);
  }

  async comments(_trackId: number, _page: number, _pageSize: number): Promise<CommentsPage> {
    return new CommentsPage([], 0);
  }

  async postComment(_trackId: number, _content: string): Promise<void> {
    throw unsupported('评论');
  }

  async resolveImageUrl(path: string): Promise<MediaLink> {
    // 本地封面是应用沙箱内的文件路径，用 file:// 显式标记，避免与网络协议的相对路径混淆。
    const url = path.startsWith('file://') ? path : `file://${path}`;
    // 封面已由导入流程导出到应用私有目录，不再允许 ImageCache 重复落盘缓存。
    return new MediaLink(url, 86400, false);
  }

  async resolveAudioUrl(_trackId: number, directUrl: string): Promise<MediaLink> {
    return new MediaLink(directUrl, 86400);
  }

  private recordMap(): Map<number, LocalTrackRecord> {
    const map = new Map<number, LocalTrackRecord>();
    for (const record of LocalLibrary.all()) {
      map.set(record.id, record);
    }
    return map;
  }

  private playlistCover(record: LocalPlaylistRecord, byId: Map<number, LocalTrackRecord>): string {
    for (const id of record.trackIds) {
      const found = byId.get(id);
      if (found !== undefined && found.coverPath.length > 0) {
        return found.coverPath;
      }
    }
    return '';
  }

  private playlistCount(record: LocalPlaylistRecord, byId: Map<number, LocalTrackRecord>): number {
    let count = 0;
    for (const id of record.trackIds) {
      if (byId.has(id)) {
        count++;
      }
    }
    return count;
  }

  private toPlaylist(record: LocalPlaylistRecord, byId: Map<number, LocalTrackRecord>): Playlist {
    return new Playlist(record.id, record.name,
      this.playlistCount(record, byId), this.playlistCover(record, byId));
  }

  async playlists(): Promise<Playlist[]> {
    const byId = this.recordMap();
    return LocalPlaylists.all().map((record: LocalPlaylistRecord): Playlist =>
      this.toPlaylist(record, byId));
  }

  async playlistDetail(playlistId: number): Promise<PlaylistDetail> {
    const record = LocalPlaylists.find(playlistId);
    if (record === undefined) {
      throw new Error('未找到该歌单');
    }
    const byId = this.recordMap();
    const tracks: LocalTrackRecord[] = [];
    for (const id of record.trackIds) {
      const found = byId.get(id);
      if (found !== undefined) {
        tracks.push(found);
      }
    }
    return new PlaylistDetail(record.id, record.name,
      this.playlistCover(record, byId), this.toTracks(tracks));
  }

  async createPlaylist(name: string): Promise<Playlist> {
    const byId = this.recordMap();
    return this.toPlaylist(LocalPlaylists.create(name), byId);
  }

  async renamePlaylist(playlistId: number, name: string): Promise<Playlist> {
    const byId = this.recordMap();
    return this.toPlaylist(LocalPlaylists.rename(playlistId, name), byId);
  }

  async deletePlaylist(playlistId: number): Promise<void> {
    LocalPlaylists.delete(playlistId);
  }

  async reorderPlaylists(listIds: number[]): Promise<void> {
    LocalPlaylists.reorder(listIds);
  }

  async reorderPlaylistTracks(playlistId: number, trackIds: number[]): Promise<void> {
    LocalPlaylists.reorderTracks(playlistId, trackIds);
  }

  async addTracksToPlaylist(playlistId: number, trackIds: number[]): Promise<void> {
    LocalPlaylists.addTracks(playlistId, trackIds);
  }

  async removeTracksFromPlaylist(playlistId: number, trackIds: number[]): Promise<void> {
    LocalPlaylists.removeTracks(playlistId, trackIds);
  }

  async search(query: string): Promise<SearchResults> {
    const all = this.filteredTracks(query);
    const tracks = all.slice(0, 30);
    const albums = this.filteredAlbums(query).slice(0, 20);
    return new SearchResults(albums, tracks, all.length);
  }

  async searchTracks(query: string, page: number, pageSize: number): Promise<PageData<Track>> {
    return this.slice(this.filteredTracks(query), page, pageSize);
  }

  async login(_baseUrl: string, _account: string, _password: string): Promise<User | null> {
    throw unsupported('登录');
  }

  async guest(_baseUrl: string): Promise<void> {
  }

  async register(_baseUrl: string, _username: string, _password: string, _nickname: string): Promise<User | null> {
    throw unsupported('注册');
  }

  async logout(): Promise<void> {
  }

  async updateNickname(_nickname: string): Promise<User> {
    throw unsupported('账号资料修改');
  }

  async updateAvatar(_avatarUrl: string): Promise<User> {
    throw unsupported('账号资料修改');
  }

  async uploadAvatar(_data: ArrayBuffer, _fileName: string, _contentType: string): Promise<string> {
    throw unsupported('头像上传');
  }

  async changePassword(_oldPassword: string, _newPassword: string): Promise<void> {
    throw unsupported('修改密码');
  }

  async profileStats(): Promise<ProfileStats> {
    const byId = this.recordMap();
    let playlistTracks = 0;
    for (const record of LocalPlaylists.all()) {
      playlistTracks += this.playlistCount(record, byId);
    }
    return new ProfileStats(LocalLibrary.count(), LocalPlaylists.all().length, playlistTracks);
  }
}
