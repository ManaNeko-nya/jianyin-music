import { Api, ApiException } from './Api';
import { Session, User } from './Session';
import { JObj, jObj, jArr, jInt, jBool, jStr, isNull, errText } from './Json';
import {
  Album, Track, Playlist, AlbumDetail, PlaylistDetail, HomeData, PageData, SearchResults,
  ArtistDetail, CommentsPage, ProfileStats,
  parseAlbum, parseTrack, parsePlaylist, parseAlbumPage, parseTrackPage, parseArtist,
  parseComments, albumList, playlistList, intIds,
} from './Models';
import { MusicProvider } from './MusicProvider';
import { ProviderCapabilities, ProviderKind, PROVIDER_JIANYIN } from './ProviderTypes';

function params(entries: string[][]): Map<string, string> {
  const m = new Map<string, string>();
  for (const e of entries) {
    m.set(e[0], e[1]);
  }
  return m;
}

/** 简音自有后端。 */
export class JianYinProvider implements MusicProvider {
  readonly kind: ProviderKind = PROVIDER_JIANYIN;
  readonly capabilities: ProviderCapabilities = new ProviderCapabilities(true, true, true, true, true);

  private ensureLoggedIn(): void {
    if (!Session.loggedIn) {
      throw new Error('请先登录');
    }
  }

  async home(): Promise<HomeData> {
    const featuredP = this.recommendedAlbums(5);
    const latestP = this.trackPage(1, 8);
    const recommendedP = this.recommendedAlbums(10);
    const rankingP = this.albumPage(1, 8, 'score');
    const featured = await featuredP;
    const latest = await latestP;
    const recommended = await recommendedP;
    const rankingPage = await rankingP;
    const ranking = rankingPage.items.filter((a: Album): boolean => a.score !== null);
    return new HomeData(featured, recommended, latest.items, ranking);
  }

  private recommendedAlbums(limit: number): Promise<Album[]> {
    return Api.getArray(
      '/albums/recommendations', params([['limit', String(limit)]])).then(
      (arr: Object[]): Album[] => albumList(arr));
  }

  async albumPage(page: number = 1, pageSize: number = 30, sort: string = 'updated_at',
    query: string = ''): Promise<PageData<Album>> {
    const path = query.trim().length === 0 ? '/albums' : '/albums/search';
    const data = await Api.getObject(path, params([
      ['page', String(page)],
      ['page_size', String(pageSize)],
      ['sort', sort],
      ['q', query],
    ]));
    return parseAlbumPage(data);
  }

  async trackPage(page: number = 1, pageSize: number = 100, query: string = ''): Promise<PageData<Track>> {
    const data = await Api.getObject('/tracks', params([
      ['page', String(page)],
      ['page_size', String(pageSize)],
      ['q', query],
      ['sort', query.trim().length === 0 ? 'created_at' : 'title'],
    ]));
    return parseTrackPage(data);
  }

  async albumDetail(albumId: number): Promise<AlbumDetail> {
    const data = await Api.getObject(`/albums/${albumId}`, new Map());
    const album = parseAlbum(data);
    const tracks: Track[] = [];
    const array = jArr(data, 'tracks');
    for (let i = 0; i < array.length; i++) {
      const raw = array[i];
      if (raw instanceof Object && !(raw instanceof Array)) {
        tracks.push(parseTrack(raw as JObj, album));
      }
    }
    return new AlbumDetail(album, tracks);
  }

  async artistDetail(artistId: number): Promise<ArtistDetail> {
    const data = await Api.getObject(`/artists/${artistId}`, new Map());
    return parseArtist(data);
  }

  async artistTracks(artistId: number, page: number = 1, pageSize: number = 50): Promise<PageData<Track>> {
    const data = await Api.getObject(`/artists/${artistId}/tracks`, params([
      ['page', String(page)],
      ['page_size', String(pageSize)],
      ['sort', 'release'],
    ]));
    return parseTrackPage(data);
  }

  async lyrics(trackId: number): Promise<string> {
    const data = await Api.getObject(`/tracks/${trackId}/lyrics`);
    return jStr(data, 'lyrics');
  }

  async comments(trackId: number, page: number = 1, pageSize: number = 50): Promise<CommentsPage> {
    if (!Session.loggedIn) {
      return new CommentsPage([], 0);
    }
    const data = await Api.getObject(`/tracks/${trackId}/comments`, params([
      ['page', String(page)],
      ['page_size', String(pageSize)],
      ['sort', 'time'],
    ]));
    return parseComments(data);
  }

  async postComment(trackId: number, content: string): Promise<void> {
    this.ensureLoggedIn();
    const body: Record<string, Object> = { 'content': content };
    await Api.postObject(`/tracks/${trackId}/comments`, body);
  }

  async playlists(): Promise<Playlist[]> {
    if (!Session.loggedIn) {
      return [];
    }
    const arr = await Api.getArray('/favorite-lists');
    return playlistList(arr);
  }

  async playlistDetail(playlistId: number): Promise<PlaylistDetail> {
    this.ensureLoggedIn();
    const lists = await Api.getArray('/favorite-lists');
    const all = playlistList(lists);
    let matched: Playlist | null = null;
    for (const p of all) {
      if (p.id === playlistId) {
        matched = p;
        break;
      }
    }
    const name = matched !== null ? matched.name : '歌单';
    const tracks: Track[] = [];
    let cursor = '';
    let guard = 0;
    // /favorites 优先使用 keyset 游标分页（cursor 与 page 互斥）。
    while (guard < 1000) {
      const query = params([
        ['page_size', '100'],
        ['list_id', String(playlistId)],
      ]);
      if (cursor.length > 0) {
        query.set('cursor', cursor);
      } else {
        query.set('page', '1');
      }
      const data = await Api.getObject('/favorites', query);
      const items = jArr(data, 'items');
      for (let i = 0; i < items.length; i++) {
        const raw = items[i];
        if (!(raw instanceof Object) || raw instanceof Array) {
          continue;
        }
        const item = raw as JObj;
        const track = jObj(item, 'track');
        if (track !== null) {
          tracks.push(parseTrack(track));
        }
      }
      const next = isNull(data, 'next_cursor') ? '' : jStr(data, 'next_cursor');
      if (next.length === 0 || next === cursor) {
        break;
      }
      cursor = next;
      guard++;
    }
    return new PlaylistDetail(playlistId, name, matched !== null ? matched.coverUrl : '', tracks);
  }

  async createPlaylist(name: string): Promise<Playlist> {
    this.ensureLoggedIn();
    const body: Record<string, Object> = { 'name': name.trim() };
    const data = await Api.postObject('/favorite-lists', body);
    return parsePlaylist(data);
  }

  async renamePlaylist(playlistId: number, name: string): Promise<Playlist> {
    this.ensureLoggedIn();
    const body: Record<string, Object> = { 'name': name.trim() };
    const data = await Api.patchObject(`/favorite-lists/${playlistId}`, body);
    return parsePlaylist(data);
  }

  async deletePlaylist(playlistId: number): Promise<void> {
    this.ensureLoggedIn();
    await Api.deleteObject(`/favorite-lists/${playlistId}`);
  }

  async reorderPlaylists(listIds: number[]): Promise<void> {
    this.ensureLoggedIn();
    const body: Record<string, Object> = { 'list_ids': listIds };
    await Api.putObject('/favorite-lists/order', body);
  }

  async reorderPlaylistTracks(playlistId: number, trackIds: number[]): Promise<void> {
    this.ensureLoggedIn();
    const body: Record<string, Object> = { 'track_ids': trackIds };
    await Api.putObject(`/favorite-lists/${playlistId}/order`, body);
  }

  async addTracksToPlaylist(playlistId: number, trackIds: number[]): Promise<void> {
    this.ensureLoggedIn();
    for (const trackId of trackIds) {
      const check = await Api.getObject(`/favorites/check/${trackId}`);
      const existing = intIds(jArr(check, 'list_ids'));
      if (jBool(check, 'favorited')) {
        const merged = Array.from(new Set<number>([...existing, playlistId]));
        const body: Record<string, Object> = { 'list_ids': merged };
        await Api.patchObject(`/favorites/${trackId}`, body);
      } else {
        const body: Record<string, Object> = {
          'track_id': trackId,
          'list_ids': [playlistId],
        };
        await Api.postObject('/favorites', body);
      }
    }
  }

  async removeTracksFromPlaylist(playlistId: number, trackIds: number[]): Promise<void> {
    this.ensureLoggedIn();
    for (const trackId of trackIds) {
      const check = await Api.getObject(`/favorites/check/${trackId}`);
      if (!jBool(check, 'favorited')) {
        continue;
      }
      const existing = intIds(jArr(check, 'list_ids'));
      const remaining = existing.filter((id: number): boolean => id !== playlistId);
      if (remaining.length === 0) {
        await Api.deleteObject(`/favorites/${trackId}`);
      } else {
        const body: Record<string, Object> = { 'list_ids': remaining };
        await Api.patchObject(`/favorites/${trackId}`, body);
      }
    }
  }

  async search(query: string): Promise<SearchResults> {
    const albumsP = Api.getObject('/albums/search', params([
      ['q', query],
      ['page', '1'],
      ['page_size', '24'],
    ])).then((data: JObj): Album[] => parseAlbumPage(data).items);
    const tracksP = this.searchTracks(query, 1);
    const albums = await albumsP;
    const tracks = await tracksP;
    return new SearchResults(albums, tracks.items, tracks.total);
  }

  async searchTracks(query: string, page: number, pageSize: number = 30): Promise<PageData<Track>> {
    const data = await Api.getObject('/tracks', params([
      ['q', query],
      ['page', String(page)],
      ['page_size', String(pageSize)],
      ['sort', 'title'],
    ]));
    return parseTrackPage(data);
  }

  async login(baseUrl: string, account: string, password: string): Promise<User | null> {
    Session.setProviderKind(PROVIDER_JIANYIN);
    const normalized = Session.normalizeBase(baseUrl, PROVIDER_JIANYIN);
    if (normalized !== Session.baseUrl) {
      Session.setBaseUrl(normalized);
    }
    const result = await Api.login(account.trim(), password);
    if (result.accessToken.length === 0) {
      throw new Error('服务器未返回登录令牌');
    }
    Session.saveLogin(result.accessToken, result.refreshToken, result.user);
    return result.user;
  }

  async guest(baseUrl: string): Promise<void> {
    Session.setProviderKind(PROVIDER_JIANYIN);
    const normalized = Session.normalizeBase(baseUrl, PROVIDER_JIANYIN);
    if (normalized.length === 0) {
      throw new Error('请填写服务器地址');
    }
    Session.setBaseUrl(normalized);
    try {
      await Api.getObject('/albums', params([
        ['page', '1'],
        ['page_size', '1'],
      ]), false);
    } catch (err) {
      if (err instanceof ApiException && err.status === 401) {
        throw new Error('服务器已关闭游客访问，请登录');
      }
      throw new Error(errText(err, '游客访问失败'));
    }
    Session.enterGuest();
  }

  async register(baseUrl: string, username: string, password: string, nickname: string): Promise<User | null> {
    Session.setProviderKind(PROVIDER_JIANYIN);
    const normalized = Session.normalizeBase(baseUrl, PROVIDER_JIANYIN);
    if (normalized !== Session.baseUrl) {
      Session.setBaseUrl(normalized);
    }
    const result = await Api.register(username.trim(), password, nickname.trim());
    if (result.accessToken.length === 0) {
      throw new Error('服务器未返回注册令牌');
    }
    Session.saveLogin(result.accessToken, result.refreshToken, result.user);
    return result.user;
  }

  /** 退出登录立即生效：本地会话先清，服务端登出放后台，不等网络返回。 */
  async logout(): Promise<void> {
    const pending = Api.logout();
    Session.clear();
    try {
      await pending;
    } catch (err) {
    }
  }

  async updateNickname(nickname: string): Promise<User> {
    this.ensureLoggedIn();
    const trimmed = nickname.trim();
    if (trimmed.length === 0) {
      throw new Error('昵称不能为空');
    }
    const data = await Api.patchObject('/users/me', { 'nickname': trimmed });
    return this.applyUser(data);
  }

  async updateAvatar(avatarUrl: string): Promise<User> {
    this.ensureLoggedIn();
    const data = await Api.patchObject('/users/me', { 'avatar_url': avatarUrl });
    return this.applyUser(data);
  }

  async uploadAvatar(data: ArrayBuffer, fileName: string, contentType: string): Promise<string> {
    this.ensureLoggedIn();
    const idempotencyKey =
      `avatar-${Date.now().toString(36)}-${Math.floor(Math.random() * 0x7fffffff).toString(36)}`;
    const out = await Api.uploadFile('/files/upload', params([['kind', 'avatar']]),
      'file', fileName, contentType, data, idempotencyKey);
    const url = jStr(out, 'url');
    if (url.length === 0) {
      throw new Error('服务器未返回头像地址');
    }
    return url;
  }

  async changePassword(oldPassword: string, newPassword: string): Promise<void> {
    this.ensureLoggedIn();
    await Api.postObject('/users/me/password', {
      'old_password': oldPassword,
      'new_password': newPassword,
    });
  }

  async profileStats(): Promise<ProfileStats> {
    if (!Session.loggedIn) {
      return new ProfileStats(0, 0, 0);
    }
    const tracks = await Api.getObject('/tracks', params([
      ['page', '1'],
      ['page_size', '1'],
    ]));
    const lists = await Api.getArray('/favorite-lists');
    const playlists = playlistList(lists);
    let playlistTracks = 0;
    for (const playlist of playlists) {
      playlistTracks += playlist.count;
    }
    return new ProfileStats(jInt(tracks, 'total'), playlists.length, playlistTracks);
  }

  private applyUser(data: JObj): User {
    const user = User.from(data);
    if (user === null) {
      throw new Error('服务器未返回用户信息');
    }
    Session.saveUser(user);
    return user;
  }
}
