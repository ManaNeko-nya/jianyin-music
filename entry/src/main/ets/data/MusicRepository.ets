import { Session, User } from './Session';
import {
  Album, AlbumDetail, ArtistDetail, CommentsPage, HomeData, PageData, Playlist,
  PlaylistDetail, ProfileStats, SearchResults, Track,
} from './Models';
import { MusicProvider } from './MusicProvider';
import { MediaLink } from './MediaLink';
import { ProviderCapabilities } from './ProviderTypes';
import { ProviderRegistry } from './ProviderRegistry';

/**
 * 全应用唯一的数据门面。
 * 页面只依赖这里；具体协议由内置协议注册表按当前生效协议实例化。
 */
class MusicRepositoryFacade {
  private providers: Map<string, MusicProvider> = new Map();
  private activeKey: string = '';

  /** 会话切换/刷新时丢弃所有协议实例及其内部 ID 映射缓存。 */
  reset(): void {
    this.providers = new Map();
    this.activeKey = '';
  }

  private active(): MusicProvider {
    const kind = Session.providerKind;
    if (kind.length === 0) {
      throw new Error('请先选择服务协议');
    }
    // 协议、地址或会话版本变化后重新实例化，避免沿用旧协议的 ID 映射与缓存。
    const key = `${kind}|${Session.baseUrl}|${Session.dataVersion}`;
    if (key !== this.activeKey) {
      this.providers = new Map();
      this.activeKey = key;
    }
    const existing = this.providers.get(kind);
    if (existing !== undefined) {
      return existing;
    }
    const created = ProviderRegistry.create(kind);
    if (created === null) {
      throw new Error('未知的服务协议');
    }
    this.providers.set(kind, created);
    return created;
  }

  get capabilities(): ProviderCapabilities {
    return this.active().capabilities;
  }

  /** 歌单读取：能力存在；需要登录的协议必须已登录（游客或未登录不读取）。 */
  get canReadPlaylists(): boolean {
    const caps = this.capabilities;
    return caps.playlists && (!caps.login || Session.loggedIn);
  }

  /** 歌单写入：在可读基础上要求声明了写入能力。 */
  get canWritePlaylists(): boolean {
    const caps = this.capabilities;
    return this.canReadPlaylists && caps.playlistWrite;
  }

  /** 评论：能力存在，且声明需要登录的协议必须已登录。 */
  get canPostComments(): boolean {
    const caps = this.capabilities;
    return caps.comments && (!caps.login || Session.loggedIn);
  }

  home(): Promise<HomeData> {
    return this.active().home();
  }

  albumPage(page: number = 1, pageSize: number = 30, sort: string = 'updated_at',
    query: string = ''): Promise<PageData<Album>> {
    return this.active().albumPage(page, pageSize, sort, query);
  }

  trackPage(page: number = 1, pageSize: number = 100, query: string = ''): Promise<PageData<Track>> {
    return this.active().trackPage(page, pageSize, query);
  }

  albumDetail(albumId: number): Promise<AlbumDetail> {
    return this.active().albumDetail(albumId);
  }

  artistDetail(artistId: number): Promise<ArtistDetail> {
    return this.active().artistDetail(artistId);
  }

  artistTracks(artistId: number, page: number = 1, pageSize: number = 50): Promise<PageData<Track>> {
    return this.active().artistTracks(artistId, page, pageSize);
  }

  lyrics(trackId: number): Promise<string> {
    return this.active().lyrics(trackId);
  }

  resolveImageUrl(path: string): Promise<MediaLink> {
    return this.active().resolveImageUrl(path);
  }

  resolveAudioUrl(trackId: number, directUrl: string): Promise<MediaLink> {
    return this.active().resolveAudioUrl(trackId, directUrl);
  }

  comments(trackId: number, page: number = 1, pageSize: number = 50): Promise<CommentsPage> {
    return this.active().comments(trackId, page, pageSize);
  }

  postComment(trackId: number, content: string): Promise<void> {
    return this.active().postComment(trackId, content);
  }

  playlists(): Promise<Playlist[]> {
    return this.active().playlists();
  }

  playlistDetail(playlistId: number): Promise<PlaylistDetail> {
    return this.active().playlistDetail(playlistId);
  }

  createPlaylist(name: string): Promise<Playlist> {
    return this.active().createPlaylist(name);
  }

  renamePlaylist(playlistId: number, name: string): Promise<Playlist> {
    return this.active().renamePlaylist(playlistId, name);
  }

  deletePlaylist(playlistId: number): Promise<void> {
    return this.active().deletePlaylist(playlistId);
  }

  reorderPlaylists(listIds: number[]): Promise<void> {
    return this.active().reorderPlaylists(listIds);
  }

  reorderPlaylistTracks(playlistId: number, trackIds: number[]): Promise<void> {
    return this.active().reorderPlaylistTracks(playlistId, trackIds);
  }

  addTracksToPlaylist(playlistId: number, trackIds: number[]): Promise<void> {
    return this.active().addTracksToPlaylist(playlistId, trackIds);
  }

  removeTracksFromPlaylist(playlistId: number, trackIds: number[]): Promise<void> {
    return this.active().removeTracksFromPlaylist(playlistId, trackIds);
  }

  search(query: string): Promise<SearchResults> {
    return this.active().search(query);
  }

  searchTracks(query: string, page: number, pageSize: number = 30): Promise<PageData<Track>> {
    return this.active().searchTracks(query, page, pageSize);
  }

  /** 对当前生效协议登录；协议切换只在引导/服务协议设置里发生。 */
  login(baseUrl: string, account: string, password: string): Promise<User | null> {
    return this.active().login(baseUrl, account, password);
  }

  /** 对当前生效协议进入游客模式。 */
  guest(baseUrl: string): Promise<void> {
    return this.active().guest(baseUrl);
  }

  /** 注册能力由协议声明；不支持注册的协议会直接抛出错误。 */
  register(baseUrl: string, username: string, password: string, nickname: string): Promise<User | null> {
    if (!this.active().capabilities.register) {
      return Promise.reject(new Error('当前服务不支持注册'));
    }
    return this.active().register(baseUrl, username, password, nickname);
  }

  logout(): Promise<void> {
    return this.active().logout();
  }

  updateNickname(nickname: string): Promise<User> {
    return this.active().updateNickname(nickname);
  }

  updateAvatar(avatarUrl: string): Promise<User> {
    return this.active().updateAvatar(avatarUrl);
  }

  uploadAvatar(data: ArrayBuffer, fileName: string, contentType: string): Promise<string> {
    return this.active().uploadAvatar(data, fileName, contentType);
  }

  changePassword(oldPassword: string, newPassword: string): Promise<void> {
    return this.active().changePassword(oldPassword, newPassword);
  }

  profileStats(): Promise<ProfileStats> {
    return this.active().profileStats();
  }
}

export const MusicRepository: MusicRepositoryFacade = new MusicRepositoryFacade();
