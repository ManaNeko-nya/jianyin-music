# 简音项目审查问题报告

- 日期：2026-12-28
- 项目：`C:/Users/Administrator/Documents/projects/harmoney/music`
- 审查范围：`entry/src/main/ets` 共享代码、`entry/src/main/module.json5`、`entry/src/main/resources`、`AppScope` 配置，以及项目内的鸿蒙开发/移植文档；对照 HarmonyOS 通用 UX 标准与华为应用审核公开指引中与页面布局、设备适配、隐私合规相关的条目。
- 验证方式：源码、配置、资源与项目文档静态核对；遵循项目协作规则，未驱动真机 UI。标注“需真机复核”的项需要你按实际情况确认，其余均由代码路径可直接定位。

> 说明：本报告只列明确问题，不列“可以更好”的建设性建议。问题按影响分为：
> - **P0**：审核阻断、严重合规问题或明显影响核心体验的卡顿/失效。
> - **P1**：高概率复现的功能/适配/生命周期问题。
> - **P2**：中等影响的行为错误、性能或覆盖不全。
> - **P3**：低影响的资源、文案、边界问题。

---

## 0. 审查依据（外部公开规范）

本次检索到的华为官方/开发者社区公开页面摘要：

1. **通用应用 UX 体验标准**  
   `https://developer.huawei.com/consumer/cn/doc/design-guides/ux-guidelines-general-0000001760708152`
   - `2.1.1.1`：所有界面可执行系统返回；除一级界面外，所有全屏界面需要返回/关闭/取消按钮。
   - `2.1.2.1` 布局基础要求：应用支持不同屏幕尺寸设备，图片/视频等元素不能错位、截断、变形、模糊（适用手机、折叠屏、平板、2in1，等级“必须”）。
   - `2.1.2.2` 挖孔区适配：重要信息/交互操作与挖孔区有遮挡时需要局部避开。

2. **华为应用市场审核指南 / 用户隐私公开指引**  
   `https://developer.huawei.com/consumer/cn/doc/app/50129-07`
   - `7.1`：开发者需在应用内提供可便捷查看的隐私政策链接，内容需与实际个人信息处理一致且可正常打开。
   - `7.3`：账号体系应提供便捷的账号注销服务，不得设置不合理障碍。
   - `7.5`：访问、收集、使用或披露个人信息前需取得用户明确同意。

3. **华为 SDK 合规使用指南（隐私政策要求）**  
   `https://developer.huawei.com/consumer/cn/doc/HMSCore-Guides/sdk-compliance-usage-guide-foros-java-0000001742911141`
   - 隐私政策需有独立文本；App 首次运行收集处理个人信息前需以醒目方式提示用户阅读隐私政策；隐私政策应方便用户查看（例如主功能界面 4 次以内点击或滑动可访问）；需包含处理者名称、联系方式等。

4. **HarmonyOS 页面级一多适配（折叠屏&平板）指南 / 折叠屏适配文章**  
   `https://developer.huawei.com/consumer/cn/forum/topic/0201170693385873393?fid=0109140870620153026`  
   `https://developer.huawei.com/consumer/cn/blog/topic/03176047079442028`
   - 折叠屏需保证折叠态、支架态、展开态切换时输入不丢失、任务不中断、无崩溃/闪退/无响应；同时关注横竖屏与多窗适配。

---

## 1. 问题总览

| 编号 | 级别 | 模块 | 问题 |
| --- | --- | --- | --- |
| H-01 | P0 | 播放/封面 | ~~**用户反馈的选歌瞬间 UI 冻结直到开始播放**：选择歌曲时同步读封面、同步写缓存，并在主线程对整张 640×640 图片逐像素取色~~ ✅已修复（待验证） |
| H-02 | P0 | 首次引导/合规 | 隐私协议正文是占位符“隐私协议内容待补充”，应用内没有正式的隐私政策入口 |
| H-03 | P0 | 首次引导/合规 | 用户在同意隐私协议之前已经被要求填写服务器并提交登录/注册/游客请求，处理账号与服务器信息 |
| H-04 | P1 | 账号/合规 | 登录体系没有账号注销/删除账号入口 |
| H-05 | P1 | 生命周期 | ~~`MusicRoot` 每次重建都新增播放事件监听且从不移除；切换协议/重载后旧页面实例持续泄漏~~ ✅已修复（待验证） |
| H-06 | P1 | 图片缓存 | ~~图片缓存淘汰或“清理缓存”时释放 PixelMap，但界面组件仍持有同一 PixelMap，返回页面后封面可能失效/空白~~ ✅已修复（待验证） |
| H-07 | P1 | 本地音乐导入 | ~~本地音乐导入在主线程同步复制整首音频、同步读取最多 16MB 头数据、同步写文件；大文件/高码率导入明显卡顿或 ANR~~ ✅已修复（待验证） |
| H-08 | P1 | 媒体缓存 | ~~网络歌曲播放后整首音频以 `ArrayBuffer` 下载到内存并同步写盘，且音频磁盘缓存没有容量上限/淘汰策略~~ ✅已修复（待验证） |
| H-09 | P1 | 页面适配 | ~~首页在没有 Featured/推荐内容时（本地音乐必现）列表顶部没有状态栏/挖孔让位，“最近上架”直接顶到状态栏/挖孔区~~ ✅已修复（待验证） |
| H-10 | P1 | 页面适配 | 播放页为不可滚动的固定竖向布局，横屏/小窗/分屏高度不足时封面/歌词区域被压扁，控制区溢出或裁切 |
| H-11 | P1 | 设备适配 | 窗口尺寸、顶部/底部安全区只在启动时计算一次；旋转、折叠屏展开/折叠、分屏后不刷新；横向左右挖孔区域未处理 |
| H-12 | P1 | 播放/封面 | ~~封面取色异步回调没有校验当前歌曲/路径，切歌后旧封面的取色结果会覆盖当前歌曲背景色~~ ✅已修复（待验证） |
| H-13 | P1 | 本地音乐 | ~~导入/删除本地音乐后首页、曲库的数据视图模型没有失效；删除正在播放的本地歌曲后播放队列仍指向已删除文件~~ ✅已修复（待验证） |
| H-14 | P2 | 播放页 | ~~播放页“更多”中的“添加到歌单”不受协议能力/登录状态限制；本地音乐或游客点击后进入无法完成的空流程~~ ✅已修复（待验证） |
| H-15 | P2 | 搜索 | ~~搜索请求没有序号/关键词校验，旧关键词的响应可能后到并覆盖新关键词的搜索结果~~ ✅已修复（待验证） |
| H-16 | P2 | 播放列表 UI | ~~暂停状态下列表中的均衡器条仍然以 60ms 定时器持续动画，错误地表示“正在播放”~~ ✅已修复（待验证） |
| H-17 | P2 | 播放错误 | ~~`PlayerState.error` 会被写入但任何界面都没有展示，播放失败时用户没有错误反馈~~ ✅已修复（待验证） |
| H-18 | P2 | 后台播放 | ~~鸿蒙后台任务只有启动逻辑，`stopTask()`/`stopBackground()` 从未调用；重置播放时也不清系统媒体元数据~~ ✅已修复（待验证） |
| H-19 | P2 | 本地化 | 英文模式下大量新页面和错误提示仍显示中文（首次引导、本地音乐设置、服务协议、设置项等未进入 `L10n` 映射） |
| H-20 | P2 | 主题 | ~~无封面歌曲的 fallback 底色只在取色时读取一次当前主题；切换深浅色后播放页/迷你条的 fallback 底色不跟随~~ ✅已修复（待验证） |
| H-21 | P2 | Tab/多选 | ~~全部 Tab 常驻挂载，隐藏 Tab 中的 `SelectionActionBar` 仍存活并保留全局 `BottomBar.height`，导致迷你播放条在其他 Tab 被额外顶高~~ ✅已修复（待验证） |
| H-22 | P2 | 字体/触控适配 | 多个固定高度标题栏/底栏在系统大字体下会截断；`TextAction` 等文字按钮热区约 34vp，低于常用 48vp 最小触控热区 |
| H-23 | P2 | 页面适配 | 首页 Banner 固定 430vp、专辑/歌单头图固定 382vp、艺人头 353vp、专辑列表固定双列，均无断点/横屏/宽屏适配；`module.json5` 仅声明 phone |
| H-24 | P2 | 播放队列 | ~~队列 ForEach 以曲目 id 为 key，但 `enqueue()` 允许同一首歌重复加入，重复曲目会产生重复 key 和渲染异常~~ ✅已修复（待验证） |
| H-25 | P2 | 键盘适配 | 项目文档已记录：Android edge-to-edge 下搜索空态、登录页提交按钮等仍可能被 IME 覆盖；页面级 `RESIZE` 未覆盖这些场景 |
| H-26 | P3 | 工程/上架资料 | `AppScope/app.json5` 的 `vendor` 仍为模板值 `example`；`entry/oh-package.json5` 描述仍为模板占位；`startIcon.png` 仅 152×152 |
| H-27 | P3 | 本地歌词 | ~~内嵌歌词只读取文件前 16MB；M4A/MP4 的 `moov/©lyr` 位于文件尾部或文件超过 16MB 时会漏掉歌词~~ ✅已修复（待验证） |

---

## 2. 详细问题

### H-01（P0）选歌瞬间 UI 静止，直到开始播放

**用户反馈现象**：本地音乐（其他协议未测）里选中封面分辨率较高或音频码率较高的歌曲时，点击选中的瞬间 UI 卡住，直到开始播放。

**定位链路（源码确认）**：

1. 点击歌曲后 `SongListPage.onPlay -> Player.playQueue -> loadTrack`：  
   `entry/src/main/ets/playback/PlayerEngine.ets:451-472`  
   `loadTrack()` 同步执行：
   - `this.state.track = track`；
   - `this.notifyTrack()`（同步通知 `MusicRoot` 的监听器）；
   - `this.pushSessionMetadata()`；
   - 之后才把实际 `doLoadTrack()` 挂到 `loadChain.then(...)`。
2. `MusicRoot` 的监听器在换歌时同步调用 `refreshArtColor()`：  
   `entry/src/main/ets/ui/MusicRoot.ets:54-62`  
   `:94-117` `refreshArtColor()` 调用 `vividColorByPath(path)` / `averageColorByPath(path)`。
3. 封面取色路径存在主线程重活：  
   `entry/src/main/ets/data/ArtworkColor.ets:8` 定义了 64px `SAMPLE_SIDE`，但**只在网络 URL 的 `loadSample()` 里使用**（`:155`）。  
   `loadSampleByPath()`（`:116-136`）对本地封面直接拿 `ImageCache.loadCover()` 的完整 640×640 PixelMap，`readPixelsToBuffer` 读出全部 640×640×4≈1.6MB 像素。  
   `vividOf()`（`:41-97`）在主线程逐像素循环，每个像素调用 `rgbToHsl()`（`:201`），该函数每像素返回一个新的 3 元素数组；最多约 409,600 个像素都会走这套逻辑。
4. 首次加载本地封面还有同步文件 IO：  
   `entry/src/main/ets/data/ImageCache.ets:52-75` 中，`isLocalPath` 分支调用 `readLocalFile(path)`；`readLocalFile()`（`:90-112`）用 `fileIo.openSync/statSync/readSync` **同步读取整张封面文件**；随后 `MediaCache.saveArtwork(key, bytes)`（`MediaCache.ets:198-204`）走 `writeBytes()`（`:156-183`）的 `openSync/writeSync/renameSync` **同步写入整张封面**。
5. 本地导入时保存的内嵌封面没有缩小：  
   `entry/src/main/ets/data/LocalLibrary.ets:276-285` 只设置 `{ format: 'image/jpeg', quality: 85 }`，没有 `desiredSize`；从高分辨率内嵌封面提取出的 JPEG 可以有几 MB 到十几 MB，进一步放大上述同步读/写和后续解码成本。
6. 上述同步文件 IO 与像素循环占住 JS 主线程时，`loadChain.then(doLoadTrack)` 的 AVPlayer `/prepare()/play()` 也只能排在后面，因此表现为“选中瞬间 UI 静止，直到播放开始”。

**为什么高码率音频也可能触发**：高码率/无损音频通常同时带更大的内嵌封面，或文件本身更大；封面被完整提取保存后，选歌路径同样落入 `readLocalFile -> saveArtwork -> 解码 -> vividOf`。即使某些文件无封面，`notifyTrack` 仍在播放加载前同步执行，任何封面处理延迟都会直接推迟播放链路。

**处理方向（供修复时参考，非单独建议项）**：
- 取色使用真正的 64×64 缩略图（`desiredSize` 在 PixelMap 采样/解码阶段就做，不要读取 640×640 全图后循环）；
- 避免 `rgbToHsl` 每像素创建数组，改为局部标量计算；
- 本地封面读写改为异步 `fileIo` 或移到 Worker/TaskPool，选歌回调不要同步执行大文件 IO；
- 导入本地音乐时把封面缩放到固定最大边长再保存；
- 封面取色结果按路径缓存，并给取色回调加当前歌曲/路径校验。

---

### H-02（P0）隐私协议是占位文本，应用内没有正式隐私政策入口

**证据**：

- `entry/src/main/ets/ui/screens/OnboardingScreen.ets:19-20`：
  ```ts
  /** 隐私协议正文占位：等正式文本确定后替换这里即可。 */
  const PRIVACY_PLACEHOLDER: string = '隐私协议内容待补充';
  ```
- `:499-525` 隐私页正文直接渲染 `PRIVACY_PLACEHOLDER`，没有任何正式条款。
- `:540-556` 只有“我已阅读并同意《隐私协议》”勾选框和“同意并进入”。
- 设置页没有隐私政策入口：`entry/src/main/ets/ui/screens/SettingsScreens.ets:37-92` 的菜单只有服务协议、网络、播放、主题、缓存、开源协议、关于；`ProfileScreen.ets` 也只有登录/账户/设置入口。首次引导完成后无法再次查看隐私政策。

**审核影响**：按检索到的华为隐私公开要求，应用内需提供可便捷查看（主功能界面 4 次点击/滑动内可访问）的独立隐私政策链接；当前正文是占位、且进入应用后没有入口，属于明确的审核阻断项。

---

### H-03（P0）用户同意隐私协议之前就已经提交服务器/账号信息

**证据**：

- 首次引导顺序见 `OnboardingScreen.ets:25` 注释及页面状态：`protocol -> setup -> login -> privacy`。
- `advanceAfterSetup()` 在填写服务器配置后进入登录页（`OnboardingScreen.ets:170-188`）。
- 登录、注册、游客三个入口都会在进入 privacy 阶段前发起网络请求：
  - `submitLogin()`：`OnboardingScreen.ets:228-271`，先 `MusicRepository.register(...)` / `MusicRepository.login(...)`，成功后才 `this.goTo('privacy')`；
  - `enterGuest()`：`:273-290`，先 `MusicRepository.guest(Session.baseUrl)`，成功后才 `goTo('privacy')`。
- `finish()`（`:292-298`）只有在用户点击“同意并进入”后才 `Session.completeOnboarding()`。

**问题**：用户在勾选隐私协议前已经被要求输入账号/密码或请求服务器，并产生网络请求/账号处理。这与“首次运行收集处理个人信息前需以醒目方式提示阅读隐私政策并取得同意”的公开合规要求不一致。需要先取得隐私同意，再进行连接/登录等处理；或至少在提交前明确展示并取得同意。

---

### H-04（P1）登录体系缺少账号注销/删除账号入口

**证据**：

- `entry/src/main/ets/ui/screens/AccountScreen.ets` 的账户页只有昵称编辑、修改密码、更换头像、退出登录（`:195-235` 附近），没有“注销账号/删除账号”。
- 全项目搜索“注销/删除账号”无命中；`JianYinProvider` / `MusicRepository` 也没有账号注销接口调用。
- 项目支持 GuoBeng 注册/登录/账号资料（`JianYinProvider.ets` 能力声明含 `login/register/account/profileEdit/...`），属于账号体系。

**审核影响**：华为公开的隐私审核要求明确提到账号体系应提供便捷的账号注销服务；当前没有入口，且客户端也没有调用相应注销接口。若以 GuoBeng 账号模式提交，存在明确驳回风险。

---

### H-05（P1）`MusicRoot` 播放事件监听泄漏，重载后旧页面实例不会释放

**证据**：

- `entry/src/main/ets/ui/MusicRoot.ets:52-67` 的 `aboutToAppear()` 中：
  ```ts
  Player.addTrackListener((track: Track | null) => { ... });
  ```
  监听器里闭包捕获了当前 `MusicRoot` 实例（以及它持有的四个 ViewModel、playerExtras 等）。
- `MusicRoot.ets` 没有实现 `aboutToDisappear()`，没有调用 `Player.removeTrackListener(...)`。
- `PlayerEngine.ets:51-57` 提供了 `addTrackListener/removeTrackListener`，但全项目搜索只有 `addTrackListener` 被调用，`removeTrackListener` 从未使用。
- `AppLifecycle.ets` 的 `refreshApplication()` 会通过 `shellKey` 销毁并重建 `MusicRoot`：首次引导完成、切换服务协议、切换服务器后都会多注册一个监听器。

**影响**：每次协议切换/应用内重载后，旧的 `MusicRoot` 及其视图模型被监听器持有无法回收；下次换歌所有旧实例都会执行 `refreshArtColor()`，旧实例的 `getUIContext().animateTo` 可能抛异常或向已销毁页面写状态，同时产生重复取色计算，放大 H-01 的卡顿。

**处理方向**：把监听器保存为实例字段，在 `aboutToDisappear()` 中 `Player.removeTrackListener(this.trackListener)`；并在 `PlayerEngine.resetPlayback()` 或重建流程中断开旧监听。

---

### H-06（P1）图片缓存的 PixelMap 被提前 `release()`，界面仍持有同一对象

**证据**：

- `entry/src/main/ets/data/ImageCache.ets:184-196` `clearMemory()` 对每个缓存项调用 `this.release(value)`；`release()`（`:227-232`）调用 `pixelMap.release()`。
- `:198-217` `put()` 在缓存超过 `MAX_ENTRIES=32` 时淘汰旧项并调用 `release(value)`；同一 PixelMap 可能同时被多个 `SignedImage` 使用（同一封面在列表、迷你条、播放页共享内存缓存）。
- `entry/src/main/ets/ui/SignedImage.ets:18-35` 把 `ImageCache.loadCover()` 返回的 PixelMap 直接保存在 `@Local pixelMap` 并交给 `Image(...)` 渲染，没有引用计数，也不在缓存淘汰时获知释放。
- 每个 Tab 页面常驻挂载（`MusicRoot.ets:332-378`）；`SettingsScreens.ets:638-651` 的“清理缓存”会调用 `ImageCache.clearMemory()`，然后返回根页面时原 `SignedImage` 仍持有已释放的 PixelMap。

**影响**：
- 浏览超过 32 张不同封面后，较早的可见封面可能突然空白/渲染失败；
- 在缓存管理页点“清理缓存”后返回，首页/曲库/迷你播放条仍挂着的封面使用的是已释放 PixelMap；
- `ArtworkColor.loadSampleByPath()` 与 `ImageCache` 共享 PixelMap，淘汰发生在异步 `readPixelsToBuffer()` 期间时也可能读取失败。

**处理方向**：明确 PixelMap 的所有权。让每个使用方自行 `release()`，或在缓存内做引用计数/延迟释放；淘汰时不要释放仍被视图引用的对象；`clearMemory()` 不能直接释放界面仍持有的 PixelMap。

---

### H-07（P1）本地音乐导入在主线程做同步大文件 IO 和歌词扫描

**证据**：

- `entry/src/main/ets/data/LocalLibrary.ets:331-357` `importHarmony()` 对每个选中文件：
  - `fs.copyFileSync(source.fd, targetPath)`（`:347`）——同步复制整首音频，高码率无损文件可达几十 MB；选 50 首时连续阻塞主线程；
  - `await this.addImportedFile(...)`（`:351`）。
- `addImportedFile -> readMetadata`（`:247-321`）：
  - `:316` `this.readHeadBytes(path, 16 * 1024 * 1024)`，`readHeadBytes`（`:223-245`）用 `openSync/statSync/readSync` 同步读取最多 16MB（本地文件再大也只读前 16MB，但对每个文件仍是主线程同步读）；
  - `:277-285` 提取内嵌封面后 `packer.packToData(pixelMap, options)` 不设 `desiredSize`，高分辨率封面会被完整编码保存；
  - `saveCover()`（`:207-221`）同步 `openSync/writeSync/closeSync` 写封面。
- `entry/src/main/ets/data/LocalTags.ets:289-318` `scanLyricsAssignment()` 对最多 2MB 字节逐字节扫描并匹配 3 个 key；对每个导入文件执行一次。
- `LocalMusicSettings.ets:162-175` 导入结束前 `importing=true`，期间 UI 无法响应。

**影响**：导入高码率/大文件时界面长时间卡住，严重时系统触发 ANR；这也与 H-01 的“大文件/高分辨率封面处理在主线程”属于同一类性能根因。

**处理方向**：复制与歌词/元数据提取放 TaskPool/Worker 或使用异步文件 API；流式/分块解析而非整块 `readSync`；封面在保存前缩放到 640px 级；给导入进度和取消能力。

---

### H-08（P1）网络音频整首下载到内存并同步写盘，缓存无上限

**证据**：

- `entry/src/main/ets/playback/PlayerEngine.ets:541-543`：播放开始后调用 `MediaCache.cacheAudio(audioKey, audioUrl)`。
- `entry/src/main/ets/data/MediaCache.ets:215-229`：`cacheAudio()` 发起 `download(url)`，其 Promise 返回 `ArrayBuffer`；`download()`（`:231-255`）用 `expectDataType: http.HttpDataType.ARRAY_BUFFER` 一次性把**整首歌曲**放进内存。
- `:221-224` 下载完成后调用 `saveAudio(key, buffer)`；`saveAudio`（`:206-212`）调用 `writeBytes`（`:156-183`），`fileIo.writeSync(file.fd, data)` 同步把整首歌曲写入磁盘。
- `MediaCache` 只有 `clear()` 全量清理，没有按大小/LRU/时长淘汰的策略；`stats()`（`:289`）会同步遍历目录计算大小。

**影响**：
- 高码率/无损长音频单首可达几十到上百 MB，`ArrayBuffer` 常驻内存，容易造成内存峰值、GC 抖动甚至 OOM；
- 播放开始后主线程同步 `writeSync` 大文件，会造成播放中卡顿；
- 用户听过的每首歌都会永久占用 cacheDir，直到手动清理或系统清缓存，长期使用可能占满存储。

---

### H-09（P1）首页无 Featured/推荐内容时内容顶到状态栏/挖孔区

**证据**：

- `entry/src/main/ets/data/LocalProvider.ets:146-150`：本地音乐 `home()` 返回 `new HomeData([], [], latest, [])`，即 `featured` 和 `recommended` 恒为空。
- `entry/src/main/ets/ui/screens/HomeScreen.ets:106-125`：`HomeContent` 的 `SongListPage` 没有传 `topPadding`，使用默认值 `0`（`SongList.ets:94`）。
- `HomeScreen.ets:129-144`：`headerItems` 在 featured 为空时跳过 `FeaturedPager`，若 recommended 也为空，第一个实际内容就是 `SectionHeading({ title: '最近上架' })`，从屏幕最顶部（y=0）开始布局。
- HomeScreen 只有右上角搜索按钮加了 `top: AppTopBar.topPad + 6`（`HomeScreen.ets:75-87`），列表本身没有让位。

**影响**：本地音乐首页、或 GuoBeng/Subsonic 没有推荐数据的账号，首屏“最近上架”标题和歌曲行会被状态栏/挖孔遮挡，初始状态无法完整看到第一项；属于长页面顶部安全区未适配。

**处理方向**：当没有满屏 Featured 作为顶部沉浸内容时，给列表首个条目补 `AppTopBar.topPad`（或统一页头让位）；不要只在搜索按钮上补 topPad。

---

### H-10（P1）横屏/小窗/分屏下播放页固定竖向布局被压扁或溢出

**证据**：

- `entry/src/main/ets/ui/screens/NowPlayingScreen.ets:149-230`：播放页是 `Column` 竖向固定结构：`TopPlayerBar` + `layoutWeight(1)` 的封面/歌词 `Swiper` + `ControlBlock`，没有 Scroll、断点或横屏重排。
- `TopPlayerBar` 高度为 `64 + AppTopBar.topPad`（`:465` 附近）。
- `ControlBlock`（`:783-899`）由多段固定高度组成：`10 + PlayerSeekBar(36) + 时间行 + 8 + 控制按钮行(72 高中心按钮) + 12 + 操作栏 + 10 + 底部 safe area`；其中 `CenterPlayButton` 固定 72×72（`:956-957`），`SeekBar` 固定 36（`:1020`），`PlayerAction` 约 46 高。
- `Swiper`/`CoverPage`/`LyricPage` 都依赖 `layoutWeight(1)` 剩余高度；`CoverPage` 的 `SignedImage` 填满剩余空间（`NowPlayingScreen.ets:513-520` 附近）。

**影响**：在横屏手机（可用高度约 320–400vp）、折叠屏外屏、分屏/小窗模式下，固定顶栏+控制区会占掉大部分高度，封面/歌词可视区域被压扁到很小甚至接近 0；若最小高度更小，`Column` 只能裁切底部控件。华为 UX 标准 `2.1.2.1` 要求不同屏幕尺寸下不错位/截断/变形，当前播放页不满足。

**处理方向**：为播放页增加横屏/宽高比断点布局（横屏左右分栏、压缩控制区/滚动），或明确限制播放页方向并在 `module.json5` 中声明；不能依赖固定高度叠放。

---

### H-11（P1）窗口尺寸/安全区只在启动时计算一次，旋转/折叠/分屏后失效；左右挖孔未适配

**证据**：

- `entry/src/main/ets/entryability/EntryAbility.ets:125-143` 的 `computeMetrics()` 只在 `onWindowStageCreate()` 中调用一次：
  - `display.getDefaultDisplaySync()` 取默认显示高度，而非当前窗口 `windowRect`；
  - `AppTopBar.topPad` 只读取 `TYPE_SYSTEM.topRect`；
  - `AppMetrics.navBottom` 只读取 `TYPE_NAVIGATION_INDICATOR.bottomRect`；
  - 完全没有读取 `leftRect/rightRect` 或 `TYPE_CUTOUT`。
- `EntryAbility.ets:181-184` 的 `onConfigurationUpdate()` 只处理 `colorMode`，没有重新计算 metrics，也没有监听 `windowSizeChange` / avoidArea 变化。
- `AppTopBar.screenHeight`、`topPad`、`AppMetrics.navBottom` 是静态非观察字段（`Components.ets:213-232`、`AppState.ets:100-105`）；`AppModalSheet.ets:141-142, 272` 用 `AppTopBar.screenHeight` 计算弹窗高度和入场位移；`MusicRoot` 播放页展开/收起动画同样使用 `screenHeight`。

**影响**：
- 旋转、折叠屏展开/折叠、分屏/小窗改变窗口高度后，顶部安全区、底部导航条让位、弹窗高度、播放器滑动距离仍是旧值；会出现内容被状态栏遮挡、底部按钮被手势条遮挡、弹窗过高/过低、滑入动画距离错误；
- 横屏时摄像头挖孔通常在左/右侧，当前只避开顶部状态栏，返回按钮、搜索框、标题等可能落入挖孔区域，不符合 UX 标准 `2.1.2.2`。

**处理方向**：监听窗口尺寸与 avoidArea 变化，每次变化更新 metrics；使用当前窗口实际尺寸而非默认 display；并考虑 `TYPE_CUTOUT` 和左右安全区。

---

### H-12（P1）封面取色异步竞态：旧歌曲颜色覆盖当前歌曲

**证据**：

- `entry/src/main/ets/ui/MusicRoot.ets:94-117`：`refreshArtColor()` 读取当前 `track.coverUrl` 后调用 `averageColorByPath(path)` / `vividColorByPath(path)`；两个 `.then()` 都无条件执行 `this.applyThemeColor(...)`。
- 回调没有检查 `Player.state.track` 的当前 id 或 `coverUrl === path`。
- 取色在 `ArtworkColor.ets` 中经过读图/解码/循环，耗时与封面大小相关；当用户快速切歌时，先选中的大封面慢返回，后选中的小封面快返回，旧回调最后到达就会把播放页/迷你条背景改回上一首的颜色。

**影响**：快速切换歌曲时背景色与当前歌曲封面不一致；与 H-01 叠加时旧封面处理还可能占用主线程。

**处理方向**：给取色请求加版本号/token，回调前校验当前 track id/coverUrl；切歌时取消或忽略旧请求。

---

### H-13（P1）本地音乐导入/删除后首页、曲库不刷新；删除正在播放歌曲不更新队列

**证据**：

- `entry/src/main/ets/ui/LocalMusicSettings.ets:131-140` `refresh()` 只更新本地设置页自己的 `records/tracks/usedBytes`；`:168-171` 导入完成后只调用 `this.refresh()`。
- `HomeViewModel` / `LibraryViewModel` 的 `loadedOnce` 机制（`ScreenViewModels.ets:10-26, 45-61`）表示首次加载后，页面重建不会重新请求；导入或删除本地歌曲没有递增 `Session.dataVersion`、没有调用 `homeVm.libraryVm` 的刷新/失效，也没有通知当前播放队列。
- `LocalMusicSettings.ets:232-247` `confirmDelete()` 调用 `LocalLibrary.remove/clear` 后只本地 `refresh()`；`LocalLibrary.ets:428-488` 只删除文件和索引记录，没有修改 `Player.queue`/`state.track`。
- `LocalMusicSettings.ets:149-160` 当前播放高亮通过 `record.path === playing.audioUrl` 查找；被删记录查找返回 -1，但 `Player` 中仍保留已删除路径的 `Track`。
- `PlayerEngine.ets:520-527` 当 `isLocalAudioFile(audioUrl)` 返回 false 且 `cachedFile` 为 null 时，会把已删除的本地路径当作 `player.url` 赋值；这对本地绝对路径是无效 URL，播放/循环会失败。

**影响**：
- 本地设置页导入歌曲后返回首页/曲库，列表仍为空或旧数据，必须手动下拉刷新；
- 删除/清空正在播放的本地歌曲后，迷你播放条仍显示旧歌，循环/上一首/下一首/单曲循环重播会去播放已不存在的文件并失败。

**处理方向**：本地曲库变更时触发数据版本/显式刷新首页和曲库；删除记录时同步从播放队列移除/停止当前播放，重新计算 `currentIndex`，并避免把本地绝对路径当 `player.url`。

---

### H-14（P2）播放页“更多”的“添加到歌单”未按能力/登录状态隐藏

**证据**：

- `entry/src/main/ets/ui/screens/NowPlayingScreen.ets:1543-1549` 的 `MorePane` 无条件渲染：
  ```ts
  MoreAction({ icon: 'playlistAdd', title: '添加到歌单', ... onTap: () => this.onAddToPlaylist() })
  ```
  没有检查 `MusicRepository.canWritePlaylists`，也没有像 `TrackMoreSheet`（`TrackActions.ets` 中）一样按能力降级。
- 本地音乐 `LOCAL_DESCRIPTOR` 未声明 `playlistWrite/playlists`（`LocalProvider.ets:13-24`）；游客/未登录时 `canWritePlaylists` 也为 false。
- 点击后进入 `TrackActionsHost` 的 `PlaylistPickerSheet`，它调用 `MusicRepository.playlists()`；本地协议返回 `[]`，界面显示“没有其他歌单，请先在歌单页创建”，但本地协议没有歌单页；游客请求也可能报错。

**影响**：本地音乐/游客用户在播放页看到不可完成的入口，点击后得到无法执行的引导，属于功能与权限能力不一致。

---

### H-15（P2）搜索请求竞态：旧结果覆盖新关键词

**证据**：

- `entry/src/main/ets/ui/ScreenViewModels.ets:425-456`：
  - `updateQuery()` 只对启动搜索做 350ms 防抖，不能取消已经发出的请求；
  - `search()` 读取当前 `query` 发起 `MusicRepository.search(query)`，`.then()` 中直接 `this.state.results = result`，没有校验 `this.state.query` 仍是发起时的 `query`，也没有请求序号。
- 例如输入 `a` 发起请求 A，继续输入 `ab` 350ms 后发起请求 B；若 A 比 B 晚返回，界面最终显示 A 的结果而搜索框是 `ab`。
- `loadMore()`（`:459-482`）同样使用当前 `state.query` 拉下一页并直接合并到 `state.results`，若期间用户再次修改关键词，会把旧查询的分页结果拼进新查询。

**同类问题**：`SongExtrasViewModel.loadComments()`（`ScreenViewModels.ets:766-796`）的 `.then/.catch` 也没有校验 `this.comments.trackId === trackId`，切换歌曲/重新打开评论时旧请求可能写回当前评论状态。

---

### H-16（P2）暂停时均衡器条仍然动画

**证据**：

- `entry/src/main/ets/ui/Components.ets:478-479` `TrackRow` 在当前歌曲行渲染 `EqualizerBars({ playing: true, ... })`，只判断 `isCurrent`（按 track id），没有接收/判断 `Player.state.isPlaying`。
- `entry/src/main/ets/ui/screens/NowPlayingScreen.ets:1187` 的 `QueueTrackRow` 同样固定传入 `playing: true`。
- `EqualizerBars`（`Components.ets:527-571`）在 `playing=true` 时启动 `setInterval(..., 60)` 持续更新 `t`；暂停播放后色条继续上下跳动，而且每个当前歌曲行持续运行 60ms 定时器耗电。

**影响**：暂停状态 UI 仍显示“正在播放”的视觉动效，误导用户并增加后台定时器负载。

---

### H-17（P2）播放器错误状态没有任何界面展示

**证据**：

- `PlayerState.error` 在 `PlayerEngine.ets:129, 181, 546` 被赋值（初始化失败、播放失败、prepare/load 异常）。
- 全项目检查 UI 使用 `state.error` 的只有评论/歌词等 ViewModel（`NowPlayingScreen.ets` 用的是 `state.items` 的评论错误和 `extras.lyrics.error`），没有播放器 `Player.state.error` 的展示。
- `PlayerEngine.clearError()` 也没有 UI 调用。

**影响**：选到损坏文件、服务器地址不可达、媒体链接失效或播放器初始化失败时，用户看到的是“点了没反应/没声音”，没有错误提示和重试入口。

---

### H-18（P2）鸿蒙后台任务只有启动没有停止；重置播放不清系统媒体元数据

**证据**：

- `entry/src/main/ets/playback/HarmonySession.ts:50-77` 提供 `startBackground()` / `stopBackground()`。
- `entry/src/main/ets/playback/PlayerEngine.ets:112-117` 定义 `stopTask()`，但全项目搜索 `stopTask` 只有定义，从未调用；`SystemSession.stopBackground()` / `HarmonySession.stopBackground()` 也没有调用点。
- `PlayerEngine.ets:536-539` 每次 `autoPlay` 都调用 `ensureTask()` 启动后台任务。
- `PlayerEngine.ets:373-402` `resetPlayback()` 只把 `state.isPlaying=false` 并 `pushSessionPlaybackState()`；没有清 AVSession metadata，也没有调用 `stopTask()`/停止后台任务；`state.track` 置空后系统媒体卡片仍可能保留旧歌曲元数据。
- 播放结束 `onTrackEnded()`（`:405-430`）同样只改 `isPlaying`，不释放后台任务。

**影响**：暂停、播放结束、切换协议/本地音乐后，应用仍长时间持有 `audioPlayback` 后台任务；系统播控/通知可能显示旧歌曲信息，是审核可能关注的资源占用/后台任务未释放问题。

---

### H-19（P2）英文模式本地化严重缺失

**证据**：

- `entry/src/main/ets/data/L10n.ets` 的 `keys` 映射只覆盖部分中文文案；`L10n.tr()` 对不在映射中的字符串原样返回中文。
- 以下新增页面/功能存在大量未加入映射的中文字面量（静态扫描结果）：
  - `OnboardingScreen.ets`：`选择服务协议`、`连接设置`、`登录账户`、`隐私协议`、`同意并进入` 等（`:317-555`）；
  - `LocalMusicSettings.ets`：`概览`、`导入本地音乐`、`一键清除全部本地音乐`、`最近导入`、`设备存储`、`还没有本地歌曲` 等；
  - `ProtocolSettingsScreen.ets`：`服务协议`、`应用并重新载入`、协议切换说明等；
  - `SettingsScreens.ets`：`服务协议`、`缓存管理`、`音频缓存`、`清理缓存`、开源说明等；
  - `AccountScreen.ets`：`输入新密码`、账户只读说明等；
  - 以及多个 `errText(err, '...')` / 插值 toast（如 `已导入 ${imported} 首歌曲`）在英文模式下仍显示中文。
- 表现：系统或设置切换为 English 后，首次引导、本地音乐设置、服务协议切换、缓存管理等页面仍是中文/中英混杂，与 README “中英双语”和设置里的语言选项不一致。

**处理方向**：把所有用户可见文案（含错误提示、插值文案、引导/设置/本地音乐/服务协议页面）统一接入 `L10n` 的资源键；动态文案使用带占位符的资源格式。

---

### H-20（P2）切换主题后无封面歌曲的 fallback 底色不跟随

**证据**：

- `entry/src/main/ets/ui/MusicRoot.ets:94-100`：
  ```ts
  const fallback = Theme.ink.raised;
  if (path.length === 0) {
    this.applyThemeColor(fallback);
    return;
  }
  ```
- `MusicRoot` 只在以下时机调用 `refreshArtColor()`：`aboutToAppear`、`Player` 换歌监听、`@Monitor('settings.coverColorMode')`。没有监听 `Theme` 深/浅色变化。
- 当歌曲无封面时，`animatedThemeColor` 保存的是当时主题下的 `Theme.ink.raised`（深色 `#FF14161B` 或浅色 `#FFEAE9E4`）；之后在设置里切换浅色/深色主题，播放页/迷你播放条仍使用旧主题的 `raised` 底色，而根页面 canvas 已切换。

**影响**：无封面歌曲在浅色主题下可能显示深色播放条/播放页，或反之，主题切换后视觉不一致。

---

### H-21（P2）隐藏 Tab 的多选栏残留全局 `BottomBar.height`

**证据**：

- `MusicRoot.ets:332-378` 把 Home/Library/Playlists/Profile 四个 Tab 同时挂载在同一个 Stack 中，只用 `opacity/translate/hitTestBehavior` 控制显示；切 Tab 不会销毁/隐藏组件。
- `LibraryScreen.ets:259-268`：只要 `selectionMode=true` 就始终构建 `SelectionActionBar`，即使 Library 已不在当前 Tab。
- `TrackActions.ets:54-56, 69-72`：`SelectionActionBar` 在 `onAreaChange` 里写全局 `BottomBar.height = n.height`，只在 `aboutToDisappear()` 归零。
- `MusicRoot.ets:300-303` `miniBottomInset()` 使用 `BottomBar.height` 计算迷你播放条底部位置。

**影响**：用户在「曲库」进入多选后直接点底部 Dock 切到其他 Tab（不退出多选），`SelectionActionBar` 仍然存在并保留高度，其他 Tab 的迷你播放条被额外顶高，出现异常空白；隐藏 Tab 也继续占用全局状态。

---

### H-22（P2）固定高度栏位在大字体下截断；文字按钮热区偏小

**证据**：

- `entry/src/main/ets/ui/TopBar.ets:44-62`：`SecondaryTitleBar` 的标题行固定 `.height(AppTopBar.barHeight)`（56vp），内部是 title（`Typo.titleLarge`: 19/lineHeight 24） + 可选 subtitle（`Typo.bodySmall`: 12/lineHeight 17）；系统字体放大到 1.4x 以上时两行高度超过 56vp，会被裁切或溢出。
- `Components.ets` 的 `InkBottomDock` 底部栏高度固定 60vp，内部 icon 21 + 3 + label 13 + 3 + 指示条 2，放大字体后同样超限；`TopPlayerBar` 固定 `64 + topPad` 内含两行标题/副标题。
- `Components.ets:293-323` `TextAction` 的点击区域只有内容 + `padding({ top: 8, bottom: 8 })`，标签行高约 18vp，总高约 34vp；`BarChrome.ets` 的 `BarTextButton` 约 34vp。项目内 `RoundIconButton` 已按 48vp 最小热区处理，但这两类文字按钮没有。

**影响**：系统字体调大时标题/副标题、底部导航、播放页标题被截断；取消/完成/全选/设置项等文字按钮热区偏小，不符合常见 48vp 触控目标和无障碍适配要求。属于 UX 标准“布局基础要求/可访问性”风险项（需真机按系统字体大小复核）。

---

### H-23（P2）固定高度头图与固定双列网格没有大屏/横屏断点

**证据**：

- `HomeScreen.ets:186`：FeaturedPager 固定 `.height(430)`，横屏/小高度窗口里单张 Banner 超过视口。
- `AlbumScreen.ets:203` 和 `PlaylistScreen.ets:337`：头图固定 `.height(382)`；`ArtistScreen.ets:18, 334`：`ARTIST_HEADER_HEIGHT=353`（封面 300 + 标签栏 52 + 线）。
- `LibraryScreen.ets:369-396` 的 `AlbumGrid.chunkedRows()` 固定每次切 2 个，每项 `layoutWeight(1)` 自适应宽度；`ArtistScreen.ets:277-290` 同样固定双列。展开折叠屏/横屏/宽窗口时，双列每个封面会变得异常巨大，没有 GridRow/断点/列数调整。
- `entry/src/main/module.json5` 的 `deviceTypes` 只有 `"phone"`，没有声明平板/2in1；当前项目也没有针对不同宽度/高度的断点布局逻辑。

**影响**：折叠屏展开态、横屏、Pura X 等宽屏/异形屏上出现超大空白卡片、头部图片占满大半屏、内容密度失衡；结合 H-10/H-11，无法满足华为“一多”适配审核对折叠屏/多窗/横竖屏的要求。

---

### H-24（P2）队列 ForEach 使用 track id 作为 key，重复加入同一首歌产生重复 key

**证据**：

- `PlayerEngine.ets:195-217` `enqueue()` 直接 `this.queue.concat(playable)`，没有去重或按队列项生成唯一 key；同一首歌可以多次加入播放列表。
- `NowPlayingScreen.ets:1080-1108` `QueueList`：
  ```ts
  ForEach(this.state.queue, (item: Track, index?: number) => { ... }, (item: Track) => `q-${item.id}`)
  ```
  重复曲目 id 生成相同的 `q-<id>` key。
- 同时 `PlayerEngine.notifyTrack()` 仅按 `track.id` 去重（`:58-66`），如果同一个 id 的曲目对象重复出现，某些 UI 更新按 id 比较也无法区分队列项。

**影响**：重复添加同一歌曲后，队列列表可能出现 ArkUI “Duplicate key” 警告、节点复用错乱、显示/点击索引错位；属于明确的 UI 状态一致性问题。

---

### H-25（P2）跨平台键盘避让仍存在已知缺口

**证据（项目自身文档已确认）**：

- `ai_docs/mistakes-review-2026-10-29.md` 第 18 节“已知未解决 / 平台限制”第 1 条：
  > 搜索页空态、登录页提交按钮仍可能被 IME 覆盖：edge-to-edge 下页面级 RESIZE 不缩窗口；这两处不是弹窗，尚未改成 `bindSheet` 或滚动避让。属于已知缺口。
- `EntryAbility.ets:84-89` 仅设置 `uiContext.setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE)`；项目文档 `ai_docs/arkui-x-android-porting-notes.md` 5.3 也说明该模式只作用于 Page，不覆盖 `bindContentCover`，且 Android edge-to-edge 下窗口不一定缩小。
- 同样模式存在于 `OnboardingScreen` 的登录/连接配置页和 `LoginScreen`：`Scroll` 内字段/提交按钮没有键盘避让处理。

**影响**：Android 端（以及未验证的鸿蒙刘海/分屏场景）输入时，登录提交按钮、搜索空态内容可能被输入法遮挡；华为审核若覆盖多平台/键盘场景会作为体验问题。

---

### H-26（P3）上架资料与资源细节仍是模板/低分辨率状态

**证据**：

- `AppScope/app.json5`：
  - `"vendor": "example"`，仍为模板默认值；
  - 其余版本号、bundleName 已配置。
- `entry/oh-package.json5`：`"description": "Please describe the basic information."`，`"author": ""`。
- `entry/src/main/resources/base/media/startIcon.png` 实测尺寸 **152×152 px**；应用图标 `background.png/foreground.png` 为 1024×1024。高密度屏幕上启动图标会被放大显示（具体显示尺寸需真机核对），存在启动页图标模糊风险。
- `AppScope/resources` 只有 `base` 资源，没有英文 `app_name`；若系统/启动器按 AppScope 名称显示，英文环境下应用名仍可能为中文“简音”。

**影响**：低风险但属于上架资料/资源规范不完整项；不影响核心功能。

---

### H-27（P3）本地内嵌歌词只读取前 16MB，部分文件会漏歌词

**证据**：

- `entry/src/main/ets/data/LocalLibrary.ets:315-319`：
  ```ts
  const head = this.readHeadBytes(path, 16 * 1024 * 1024);
  if (head !== null) {
    lyrics = extractEmbeddedLyrics(head);
  }
  ```
- `readHeadBytes()`（`:223-245`）只从文件开头读取最多 16MB。
- `LocalTags.ets` 的 `parseMp4Lyrics()`（`:254-287` 附近）在传入的字节中扫描 `©lyr` + `data` atom；如果 M4A/MP4 的 `moov`/歌词 atom 位于文件尾部，或文件总大小超过 16MB 且歌词在 16MB 之后，传入的 `head` 不包含该区域，歌词必然提取为空。
- 对 FLAC/ID3v2 通常在文件头，受影响较小；但对大体积 M4A/高码率文件存在明确漏读条件。

**影响**：部分本地音频（尤其是大体积/非 faststart MP4）导入后歌词页显示“暂无歌词”，尽管文件内实际包含内嵌歌词；属于功能边界缺陷，非建议项。

---

## 3. 重点结论汇总（给修复排期）

1. **先修 H-01 + H-07 + H-08**：三者同属“主线程同步 IO / 大文件整块处理”，是用户已复现卡顿的直接原因，也符合华为审核对流畅性和性能的关注。  
   - H-01 重点：`ArtworkColor` 采样、`ImageCache` 本地同步读写、导入时封面不缩放。  
   - H-07/H-08 重点：本地导入复制/16MB 读取/歌词扫描全部移到异步或 Worker；网络音频缓存改为流式写入并加容量上限。

2. **审核阻断优先 H-02/H-03/H-04**：隐私政策目前是“内容待补充”，且同意前已登录/请求服务器、没有账号注销入口。需要先出正式隐私政策、调整首次引导顺序、补账号注销。

3. **页面/设备适配重点 H-09/H-10/H-11/H-23**：审核会对页面显示和设备适配进行检查；当前首页本地模式顶状态栏、播放页横屏挤压、窗口尺寸安全区只算一次、固定高度/固定双列在折叠屏/横屏会明显暴露。

4. **稳定性/状态一致性重点 H-05/H-06/H-12/H-13/H-21/H-24/H-19**：监听泄漏、PixelMap 提前释放、取色/搜索竞态、本地曲库状态不同步、隐藏 Tab 全局底部高度残留、队列重复 key、英文模式中文残留。

5. **其他功能性问题**：H-14（播放页添加到歌单能力不一致）、H-15（搜索竞态）、H-16（暂停仍动画）、H-17（播放错误无提示）、H-18（后台任务不释放）、H-20（主题 fallback 色不跟随）、H-25（已知键盘避让缺口）、H-26/H-27（上架资料与本地歌词边界）。

---

## 4. 附：源码证据文件清单

- `entry/src/main/ets/playback/PlayerEngine.ets`
- `entry/src/main/ets/playback/HarmonySession.ts`
- `entry/src/main/ets/playback/SystemSession.ts`
- `entry/src/main/ets/data/ArtworkColor.ets`
- `entry/src/main/ets/data/ImageCache.ets`
- `entry/src/main/ets/data/MediaCache.ets`
- `entry/src/main/ets/data/LocalLibrary.ets`
- `entry/src/main/ets/data/LocalTags.ets`
- `entry/src/main/ets/data/LocalProvider.ets`
- `entry/src/main/ets/data/L10n.ets`
- `entry/src/main/ets/ui/MusicRoot.ets`
- `entry/src/main/ets/ui/Components.ets`
- `entry/src/main/ets/ui/TopBar.ets`
- `entry/src/main/ets/ui/AppModalSheet.ets`
- `entry/src/main/ets/ui/AppState.ets`
- `entry/src/main/ets/ui/AppLifecycle.ets`
- `entry/src/main/ets/ui/ScreenViewModels.ets`
- `entry/src/main/ets/ui/SignedImage.ets`
- `entry/src/main/ets/ui/SongList.ets`
- `entry/src/main/ets/ui/LocalMusicSettings.ets`
- `entry/src/main/ets/ui/screens/HomeScreen.ets`
- `entry/src/main/ets/ui/screens/NowPlayingScreen.ets`
- `entry/src/main/ets/ui/screens/OnboardingScreen.ets`
- `entry/src/main/ets/ui/screens/SettingsScreens.ets`
- `entry/src/main/ets/ui/screens/AccountScreen.ets`
- `entry/src/main/ets/ui/screens/LibraryScreen.ets`
- `entry/src/main/ets/ui/screens/AlbumScreen.ets`
- `entry/src/main/ets/ui/screens/PlaylistScreen.ets`
- `entry/src/main/ets/ui/screens/ArtistScreen.ets`
- `entry/src/main/ets/entryability/EntryAbility.ets`
- `entry/src/main/module.json5`
- `AppScope/app.json5`
- `entry/oh-package.json5`
- `ai_docs/mistakes-review-2026-10-29.md`
- `ai_docs/arkui-x-android-porting-notes.md`
