import { i18n, resourceManager } from '@kit.LocalizationKit';
import { util } from '@kit.ArkTS';
import { JObj, jStr, parseJson } from './Json';

@ObservedV2
class L10nState {
  /** 当前生效语言代码：zh / en；变化时读取过它的界面会自动重建文案。 */
  @Trace code: string = 'zh';
}

const L10nStateStore: L10nState = new L10nState();

/** 中文源文案 → 资源名。资源文件按系统/应用偏好语言解析，页面只调用 tr/fmt。 */
export class L10n {
  private static zh: JObj | null = null;
  private static en: JObj | null = null;
  private static readonly keys: Map<string, string> = new Map<string, string>([
    ['未知艺人', 's_unknown_artist'],
    ['加载失败', 's_failed_to_load'],
    ['专辑', 's_album'],
    ['全选', 's_select_all'],
    ['播放全部', 's_play_all'],
    ['歌单', 's_playlist'],
    ['已加入播放列表', 's_added_to_queue'],
    ['更多', 's_more'],
    ['曲库', 's_library'],
    ['我的', 's_profile'],
    ['取消全选', 's_deselect_all'],
    ['歌曲', 's_songs'],
    ['未知专辑', 's_unknown_album'],
    ['登录账户', 's_sign_in'],
    ['重试', 's_retry'],
    ['下一首', 's_next'],
    ['首页', 's_home'],
    ['加载歌曲失败', 's_failed_to_load_songs'],
    ['歌单名称不能为空', 's_playlist_name_cannot_be_empty'],
    ['歌词加载失败', 's_failed_to_load_lyrics'],
    ['完成', 's_done'],
    ['曲目', 's_tracks'],
    ['搜索', 's_search'],
    ['播放列表', 's_queue'],
    ['评论', 's_comments'],
    ['时长', 's_duration'],
    ['添加到歌单', 's_add_to_playlist'],
    ['重命名歌单', 's_rename_playlist'],
    ['新建歌单', 's_new_playlist'],
    ['外观主题', 's_appearance'],
    ['换一个关键词试试', 's_try_another_keyword'],
    ['加入播放列表', 's_add_to_queue'],
    ['添加到其他歌单', 's_add_to_another_playlist'],
    ['取消', 's_cancel'],
    ['关闭', 's_close'],
    ['登录后查看\n你的歌单', 's_sign_in_to_view_your_playlists'],
    ['登录账号后同步收藏列表与歌单顺序。', 's_sign_in_to_sync_favorites_and_playlist_order'],
    ['去登录', 's_sign_in_2'],
    ['暂停', 's_pause'],
    ['播放', 's_play'],
    ['创建歌单失败', 's_failed_to_create_playlist'],
    ['保存歌单顺序失败', 's_failed_to_save_playlist_order'],
    ['重命名失败', 's_rename_failed'],
    ['删除歌单失败', 's_failed_to_delete_playlist'],
    ['保存歌曲顺序失败', 's_failed_to_save_track_order'],
    ['搜索失败', 's_search_failed'],
    ['登录失败', 's_sign_in_failed'],
    ['游客模式连接失败', 's_failed_to_connect_in_guest_mode'],
    ['注册失败', 's_registration_failed'],
    ['评论加载失败', 's_failed_to_load_comments'],
    ['登录后才能发表评论', 's_sign_in_to_comment'],
    ['评论已发布', 's_comment_posted'],
    ['评论发送失败', 's_failed_to_send_comment'],
    ['搜索歌曲、专辑', 's_search_songs_albums'],
    ['暂无歌曲', 's_no_songs'],
    ['专辑还没有歌曲', 's_this_album_has_no_songs'],
    ['未找到可播放歌曲', 's_upload_audio_in_the_admin_panel_to_play'],
    ['未知年份', 's_unknown_year'],
    ['未标记曲风', 's_no_genre'],
    ['艺人', 's_artist'],
    ['还没有公开专辑', 's_no_public_albums_yet'],
    
    ['暂无参与歌曲', 's_no_tracks_yet'],
    
    ['为你推荐', 's_for_you'],
    ['全部专辑', 's_all_albums'],
    ['最近上架', 's_recently_added'],
    ['热门专辑', 's_popular_albums'],
    ['选择歌曲', 's_select_songs'],
    ['曲库还没有歌曲', 's_no_songs_in_the_library'],
    ['未找到专辑', 's_albums_by_this_artist_will_appear_here'],
    ['未找到歌曲', 's_collaborations_by_this_artist_will_appear_here'],
    ['未找到歌曲', 's_they_will_appear_after_the_admin_adds_them'],
    ['曲库还没有专辑', 's_no_albums_in_the_library'],
    ['未找到专辑', 's_they_will_appear_after_the_admin_adds_them_2'],
    ['播放速度', 's_playback_speed'],
    ['收起', 's_collapse'],
    ['左右滑动查看歌词', 's_swipe_left_or_right_for_lyrics'],
    ['暂无歌词', 's_no_lyrics'],
    ['未找到歌词', 's_this_track_has_no_lrc_lyrics'],
    ['上一首', 's_previous'],
    ['歌词', 's_lyrics'],
    ['列表', 's_queue_2'],
    ['还没有评论', 's_no_comments_yet'],
    ['说说你听完这首歌的感受', 's_share_your_thoughts'],
    ['加载中…', 's_loading'],
    ['查看更多评论', 's_view_more_comments'],
    ['登录后可以发表评论', 's_sign_in_to_comment_2'],
    ['说点什么…', 's_say_something'],
    ['听', 's_listen'],
    ['查看专辑', 's_view_album'],
    ['选择目标歌单', 's_choose_a_playlist'],
    ['刚刚', 's_just_now'],
    ['移出歌单失败', 's_failed_to_remove_from_playlist'],
    ['这个歌单还没有歌曲', 's_this_playlist_has_no_songs'],
    ['在曲库中长按歌曲即可加入歌单', 's_long_press_a_song_in_the_library_to_add_it'],
    ['保存', 's_save'],
    ['点击歌曲进行选择', 's_tap_songs_to_select'],
    ['长按歌曲可拖动排序', 's_long_press_a_song_to_reorder'],
    ['还没有歌单', 's_no_playlists_yet'],
    ['点击右上角加号创建你的第一个歌单', 's_tap_in_the_top_right_to_create_your_first_playli'],
    ['创建', 's_create'],
    ['登录后同步歌单与收藏', 's_sign_in_to_sync_playlists_and_favorites'],
    ['设置', 's_settings'],
    ['关于简音', 's_about_jianyin'],
    ['版本、服务器与客户端信息', 's_version_server_and_client_information'],
    ['创建账户', 's_create_account'],
    ['注册后即可同步歌单与收藏。', 's_register_to_sync_playlists_and_favorites'],
    ['服务器、账号与登录令牌都保存在本机，可随时切换。', 's_server_account_and_tokens_are_stored_on_this_dev'],
    ['服务类型', 's_service_type'],
    ['快捷填充', 's_quick_fill'],
    ['已删除该登录记录', 's_login_record_deleted'],
    ['服务器地址', 's_server_address'],
    ['用户名', 's_username'],
    ['账号', 's_account'],
    ['设置一个用户名', 's_choose_a_username'],
    ['你的账号', 's_your_account'],
    ['昵称', 's_nickname'],
    ['可留空', 's_optional'],
    ['密码', 's_password'],
    ['输入密码', 's_enter_password'],
    ['注册并登录', 's_register_and_sign_in'],
    ['登录', 's_sign_in_3'],
    ['仅浏览（游客模式）', 's_browse_only_guest_mode'],
    ['已有账号？返回登录', 's_already_have_an_account_sign_in'],
    ['没有账号？创建一个', 's_no_account_create_one'],
    ['超级管理员', 's_super_admin'],
    ['管理员', 's_admin'],
    ['普通用户', 's_user'],
    ['退出登录', 's_sign_out'],
    ['搜索你的音乐库', 's_search_your_library'],
    ['输入歌名、专辑名或艺人名', 's_enter_a_song_album_or_artist'],
    ['没有找到歌曲', 's_no_songs_found'],
    ['打开 GitHub', 's_open_github'],
    ['简音', 's_jianyin'],
    ['版本 1.1.3', 's_version_1_1_3'],
    ['使用体验更像常规流媒体的音乐前端APP', 's_a_music_frontend_that_feels_closer_to_a_mainstre'],
    ['简音希望把自托管音乐库的使用体验做得像日常流媒体一样顺手：打开就能看到封面、推荐、专辑和艺人，播放、队列、歌词、搜索、歌单都在熟悉的位置。界面克制、动画流畅、信息层级清楚；音乐数据留在自己的服务器上，不绑定云账号，也不锁定单一后端。GuoBeng 与 Navidrome/Subsonic 都可以接入，未开放登录的服务器也可以用游客模式直接浏览。', 's_our_philosophy_is_to_make_the_experience_feel_cl'],
    ['开源后端', 's_open_source_backends'],
    ['关于', 's_about'],
    ['移出歌单', 's_remove_from_playlist'],
    ['加载歌单失败', 's_failed_to_load_playlists'],
    ['没有其他歌单，请先在歌单页创建。', 's_no_other_playlists_create_one_on_the_playlists_p'],
    ['从该歌单移出', 's_remove_from_this_playlist'],
    ['歌单名称', 's_playlist_name'],
    ['给歌单起个名字', 's_name_your_playlist'],
    ['歌单会被删除，歌曲本身不会从音乐库移除。', 's_the_playlist_will_be_deleted_the_songs_stay_in_y'],
    ['删除', 's_delete'],
    ['歌单操作', 's_playlist_actions'],
    ['删除歌单', 's_delete_playlist'],
    ['加入歌单失败', 's_failed_to_add_to_playlist'],
    ['长按可排序', 's_long_press_to_reorder'],
    ['跟随系统', 's_follow_system'],
    ['浅色', 's_light'],
    ['深色', 's_dark'],
    ['随手机的深色模式自动切换', 's_follow_system_dark'],
    ['始终使用亮色界面', 's_always_light'],
    ['始终使用暗色界面', 's_always_dark'],
    ['顺序播放', 's_play_in_order'],
    ['列表循环', 's_repeat_all'],
    ['单曲循环', 's_repeat_one'],
    ['随机播放', 's_shuffle'],
    ['中文', 's_chinese'],
    ['English', 's_english'],
    ['随系统语言自动切换', 's_system_language'],
    ['始终使用中文', 's_always_chinese'],
    ['始终使用英文', 's_always_english'],
    ['语言', 's_language'],
    ['单曲', 's_single'],
    ['原声', 's_soundtrack'],
    ['合辑', 's_compilation'],
    ['迷你专辑', 's_mini_album'],
    ['听众', 's_listener'],
    ['网络错误', 's_network_error'],
    ['请求失败', 's_request_failed'],
    ['登录已过期，请重新登录', 's_session_expired'],
    ['服务器未返回登录令牌', 's_no_access_token'],
    ['服务器未返回注册令牌', 's_no_register_token'],
    ['服务器返回了非 JSON 响应', 's_non_json'],
    ['服务器返回了非 Subsonic 响应', 's_non_subsonic'],
    ['请先登录', 's_please_sign_in'],
    ['请填写服务器地址', 's_enter_server'],
    ['当前不是 Navidrome/Subsonic 服务', 's_not_subsonic'],
    ['该服务不支持注册', 's_no_register'],
    ['该服务不支持评论', 's_no_comments'],
    ['该服务不支持歌单排序', 's_no_playlist_sort'],
    ['该服务不支持歌单内排序', 's_no_track_sort'],
    ['专辑不存在', 's_album_missing'],
    ['歌单不存在', 's_playlist_missing'],
    ['艺人不存在', 's_artist_missing'],
    ['媒体 ID 已失效，请刷新列表', 's_media_expired'],
    ['Subsonic 请求失败', 's_subsonic_failed'],
    ['播放器进入错误状态', 's_player_error'],
    ['开源项目', 's_open_source_projects'],
    ['简音客户端', 's_jianyin_client'],
    ['GuoBeng 后端', 's_guobeng_backend'],
    // 设置入口与子页面
    ['服务类型、服务器地址、IP 协议与兜底 DNS', 's_settings_network_desc'],
    ['播放设置', 's_playback_settings'],
    ['播放页与小窗的封面取色', 's_playback_settings_desc'],
    ['主题设置', 's_theme_settings'],
    ['深浅色外观与界面语言', 's_theme_settings_desc'],
    ['开源协议', 's_licenses'],
    ['开源项目与许可信息', 's_licenses_desc'],
    ['关于软件', 's_about_app'],
    ['版本与客户端信息', 's_about_app_desc'],
    ['网络设置', 's_network_settings'],
    ['请先在账户页退出登录，再切换服务类型', 's_sign_out_before_switching'],
    ['已登录状态下不能切换服务类型，修改服务器地址后需要重新登录。', 's_network_locked'],
    ['填 Navidrome/Subsonic 的根地址，默认端口通常是 4533，不要带 /rest', 's_network_hint_subsonic'],
    ['真机填电脑的局域网 IP 和端口，例如 http://your-server:8000', 's_network_hint_guobeng'],
    ['IP 协议', 's_ip_protocol'],
    ['两者都要', 's_ip_both'],
    ['IPv4', 's_ipv4'],
    ['IPv6', 's_ipv6'],
    ['解析服务器域名时优先使用的地址族；「两者都要」会在设备有可用 IPv6 时优先使用 IPv6。', 's_ip_protocol_desc'],
    ['域名解析', 's_domain_resolution'],
    ['阿里 DNS', 's_dns_ali'],
    ['腾讯 DNS', 's_dns_tencent'],
    ['DoH 地址', 's_doh_endpoint'],
    ['兜底 DNS 服务器', 's_fallback_dns'],
    ['系统 DNS 解析失败时，先用 DoH 地址查询服务器 IP，再通过这些 DNS 兜底访问；多个地址用逗号分隔。', 's_dns_desc'],
    ['网络设置已保存', 's_network_saved'],
    ['封面取色', 's_cover_color'],
    ['平均色', 's_average_color'],
    ['鲜艳色', 's_vivid_color'],
    ['整张封面的平均值，颜色更柔和', 's_average_color_desc'],
    ['提取封面最鲜明的颜色，底色更有辨识度', 's_vivid_color_desc'],
    ['取色结果同时用于播放页背景与迷你播放条；浅色封面会自动改用浅色底与深色文字。', 's_cover_color_desc'],
    ['本项目', 's_this_project'],
    ['简音客户端以 MIT 许可证开源，你可以自由使用、修改和分发，但需要保留版权声明与许可声明。', 's_license_body'],
    ['开源许可见「设置 → 开源协议」。', 's_license_link_hint'],
    // 账户与个人设置
    ['账户', 's_account_title'],
    ['保存昵称', 's_save_nickname'],
    ['显示在评论和账户卡片上', 's_nickname_placeholder'],
    ['昵称不能为空', 's_nickname_required'],
    ['昵称已更新', 's_nickname_updated'],
    ['更换头像', 's_change_avatar'],
    ['正在上传…', 's_uploading'],
    ['头像已更新', 's_avatar_updated'],
    ['更换头像失败', 's_avatar_failed'],
    ['Navidrome/Subsonic 的账号资料由服务器维护，客户端只支持查看。', 's_account_readonly'],
    ['修改密码', 's_change_password'],
    ['输入原密码后设置新密码', 's_change_password_desc'],
    ['原密码', 's_old_password'],
    ['输入当前密码', 's_enter_current_password'],
    ['请输入原密码', 's_enter_old_password'],
    ['新密码', 's_new_password'],
    ['至少 8 位，字母/数字/大小写至少两类', 's_new_password_hint'],
    ['新密码至少 8 位', 's_new_password_too_short'],
    ['确认新密码', 's_confirm_new_password'],
    ['再输入一次新密码', 's_confirm_new_password_placeholder'],
    ['两次输入的新密码不一致', 's_password_mismatch'],
    ['新密码不能与原密码相同', 's_password_same_as_old'],
    ['修改成功后所有设备都需要重新登录。', 's_password_changed_relogin'],
    ['密码已修改，请重新登录', 's_password_changed'],
    ['我的数据', 's_my_stats'],
    ['已上传歌曲', 's_uploaded_songs'],
    ['歌单内歌曲', 's_playlist_tracks'],
    ['网络、播放、主题、开源协议与关于', 's_settings_desc_profile'],
    ['登录后即可同步你的歌单与收藏。', 's_sign_in_sync_desc'],
    ['请先在「设置 → 服务协议」中填写服务器地址', 's_enter_server_in_settings'],
    ['ArkUI-X 跨平台框架', 's_x_1'],
    ['Copyright © 2026 简音 / JianYin contributors\n\n本软件及其源代码依据 MIT 许可证发布。任何分发、修改或再发布均须保留上述版权声明及本许可声明；软件按“原样”提供，不附带任何明示或暗示的担保。', 's_x_2'],
    ['GuoBeng 设置', 's_x_3'],
    ['Hamock 测试辅助库', 's_x_4'],
    ['Hypium 测试框架', 's_x_5'],
    ['IP 协议与兜底 DNS', 's_x_6'],
    ['Navidrome / Subsonic 兼容服务', 's_x_7'],
    ['Navidrome 设置', 's_x_8'],
    ['一键清除全部本地音乐', 's_x_9'],
    ['下一步', 's_x_10'],
    ['专辑详情', 's_x_11'],
    ['以上项目仅作为平台、协议或测试工具被引用，其著作权归各自作者所有，并分别适用其仓库中声明的开源许可证。Navidrome 与本项目无隶属关系；接入 Subsonic/OpenSubsonic 兼容服务端仅表示协议兼容，不代表对相关商标或作品的认领。', 's_x_12'],
    ['以下变量由当前协议声明并只保存在它自己的配置中。', 's_x_13'],
    ['保存头像失败', 's_x_14'],
    ['保存昵称失败', 's_x_15'],
    ['修改密码失败', 's_x_16'],
    ['先选择要连接的服务类型；如果该协议声明了连接变量，下一步再填写。', 's_x_17'],
    ['切换协议后，原来的协议配置与登录状态仍保存在它自己的命名空间中，切回时会恢复。', 's_x_18'],
    ['创建歌单', 's_x_19'],
    ['删除本地歌曲', 's_x_20'],
    ['去「概览」导入设备上的音频文件', 's_x_21'],
    ['同一时间只能启用一个协议。切换并重新载入后会销毁当前页面、播放状态与缓存；协议自己的变量与选项在设置首页的专属入口中维护。', 's_x_22'],
    ['同意并进入', 's_x_23'],
    ['同时删除应用内的音频副本', 's_x_24'],
    ['图片不能超过 10 MB', 's_x_25'],
    ['多选', 's_x_26'],
    ['头像上传', 's_x_27'],
    ['导入失败', 's_x_28'],
    ['导入本地音乐', 's_x_29'],
    ['导入设备上的音频文件，无需服务器与账号', 's_x_30'],
    ['封面缓存', 's_x_31'],
    ['已加载过的封面', 's_x_32'],
    ['已听过的歌曲', 's_x_33'],
    ['已听过的歌曲与已加载过的封面缓存', 's_x_34'],
    ['已清空本地音乐库', 's_x_35'],
    ['应用并重新载入', 's_x_36'],
    ['开源项目与引用', 's_x_37'],
    ['当前使用', 's_x_38'],
    ['当前协议不存在', 's_x_39'],
    ['当前服务不支持上传头像', 's_x_40'],
    ['当前服务不支持修改头像', 's_x_41'],
    ['当前服务不支持修改密码', 's_x_42'],
    ['当前服务不支持修改昵称', 's_x_43'],
    ['当前服务不支持歌单', 's_x_44'],
    ['当前服务不支持注册', 's_x_45'],
    ['当前服务协议的专属设置', 's_x_46'],
    ['当前服务协议的账号资料由服务器维护，客户端只支持查看。', 's_x_47'],
    ['我已阅读并同意《隐私协议》', 's_x_48'],
    ['播放器初始化失败：', 's_x_49'],
    ['播放失败：', 's_x_50'],
    ['播放过的歌曲与加载成功的封面会自动缓存在本机，下次播放或打开播放器时直接使用缓存，不再重复请求网络。清理后不会删除账号与设置。', 's_x_51'],
    ['无法打开文件选择器', 's_x_52'],
    ['无法读取图片', 's_x_53'],
    ['最近导入', 's_x_54'],
    ['服务协议', 's_x_55'],
    ['服务器已关闭游客访问，请登录', 's_x_56'],
    ['服务器未返回头像地址', 's_x_57'],
    ['服务器未返回媒体链接', 's_x_58'],
    ['服务器未返回用户信息', 's_x_59'],
    ['未知歌手', 's_x_60'],
    ['未知歌曲', 's_x_61'],
    ['未知的服务协议', 's_x_62'],
    ['未选择音频文件', 's_x_63'],
    ['本地曲库', 's_x_64'],
    ['本地音乐', 's_x_65'],
    ['本地音乐库尚未初始化', 's_x_66'],
    ['本地音乐设置', 's_x_67'],
    ['概览', 's_x_68'],
    ['歌单写入', 's_x_69'],
    ['歌单排序', 's_x_70'],
    ['注册', 's_x_71'],
    ['清理缓存', 's_x_72'],
    ['清理缓存失败', 's_x_73'],
    ['清空', 's_x_74'],
    ['清除全部本地音乐', 's_x_75'],
    ['游客访问失败', 's_x_76'],
    ['版权声明', 's_x_77'],
    ['第三方组件说明', 's_x_78'],
    ['简音自有服务端，支持评论、歌单与账户资料', 's_x_79'],
    ['缓存已清理', 's_x_80'],
    ['缓存管理', 's_x_81'],
    ['艺人详情', 's_x_82'],
    ['获取媒体链接失败', 's_x_83'],
    ['解析', 's_x_84'],
    ['设备存储', 's_x_85'],
    ['该协议未声明歌单能力', 's_x_86'],
    ['请先登录 Navidrome/Subsonic 服务', 's_x_87'],
    ['请先选择服务协议', 's_x_88'],
    ['请选择服务协议', 's_x_89'],
    ['请阅读并同意以下协议后进入应用。', 's_x_90'],
    ['账号资料修改', 's_x_91'],
    ['输入新密码', 's_x_92'],
    ['还没有本地歌曲', 's_x_93'],
    ['连接变量', 's_x_94'],
    ['连接设置', 's_x_95'],
    ['选择服务协议', 's_x_96'],
    ['配置已保存，正在重新载入', 's_x_97'],
    ['配置未变化', 's_x_98'],
    ['隐私协议', 's_x_99'],
    ['隐私协议内容待补充', 's_x_100'],
    ['音频会复制到应用自己的目录并直接播放，不依赖网络与账号。', 's_x_101'],
    ['音频缓存', 's_x_102'],
  ]);

  static init(rm: resourceManager.ResourceManager): void {
    L10n.zh = L10n.loadDict(rm, 'i18n_zh.json');
    L10n.en = L10n.loadDict(rm, 'i18n_en.json');
  }

  private static loadDict(rm: resourceManager.ResourceManager, name: string): JObj | null {
    try {
      const bytes = rm.getRawFileContentSync(name);
      const text = util.TextDecoder.create('utf-8').decodeToString(bytes);
      return parseJson(text);
    } catch (err) {
      return null;
    }
  }

  /** 应用语言设置：不重启，直接切换字典并通知界面重新取文案。 */
  static applyMode(mode: string): void {
    let code = 'zh';
    if (mode === 'English') {
      code = 'en';
    } else if (mode === 'Chinese') {
      code = 'zh';
    } else {
      try {
        const system = i18n.System.getSystemLanguage();
        code = system.toLowerCase().startsWith('zh') ? 'zh' : 'en';
      } catch (err) {
        code = 'zh';
      }
    }
    if (L10nStateStore.code !== code) {
      L10nStateStore.code = code;
    }
  }

  private static dict(): JObj | null {
    // 读取 @Trace 字段，使依赖文案的界面在语言切换时自动刷新。
    const code = L10nStateStore.code;
    return code === 'en' ? L10n.en : L10n.zh;
  }

  static tr(text: string): string {
    if (text.length === 0) {
      return text;
    }
    const key = L10n.keys.get(text);
    if (key === undefined) {
      return text;
    }
    const dict = L10n.dict();
    if (dict === null) {
      return text;
    }
    const value = jStr(dict, key, '');
    return value.length > 0 ? value : text;
  }

  static fmt(key: string, args: Array<string | number>): string {
    const dict = L10n.dict();
    if (dict === null) {
      return key;
    }
    let template = jStr(dict, key, key);
    for (let i = 0; i < args.length; i++) {
      const d = template.indexOf('%d');
      const s = template.indexOf('%s');
      let at = -1;
      if (d >= 0 && s >= 0) {
        at = d < s ? d : s;
      } else if (d >= 0) {
        at = d;
      } else if (s >= 0) {
        at = s;
      }
      if (at < 0) {
        break;
      }
      template = template.substring(0, at) + String(args[i]) + template.substring(at + 2);
    }
    return template;
  }
}
