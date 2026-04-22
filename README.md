# CollectionHub (iOS / SwiftUI)

个人收藏管理 iOS 应用骨架，包含书籍、杂志、音乐（CD/黑胶）三大模块，内建本地 SQLite 存储，支持扫码导入、公开接口检索、作者管理与作者-作品映射管理。

## 已实现能力

- 书籍管理
- ISBN 扫码导入（`AVCaptureMetadataOutput`）
- ISBN 公共接口检索（Open Library）
- 模糊导入（书名/作者关键词）
- 模糊检索数据源聚合：豆瓣网页爬取（支持登录态）+ Open Library
- 图书字段：ISBN、名称、作者、译者、出版社、价格、出版时间、内容简介、作者简介、标签
- 杂志管理
- 编号扫码导入
- 公共接口检索（Crossref Journals）
- 杂志字段：名称、编号、版别、内容简介
- 音乐管理（古典音乐导向）
- 条码扫码导入
- 公共接口检索（MusicBrainz）
- 音乐字段：标题、创作者、作品列表、介质、唯一编码、ISPF 路由
- 作者管理
- 独立作者 CRUD
- 作者-作品映射页面
- 检索能力
- 繁简体归一化检索
- 模糊检索（统一归一化文本 + `LIKE`）

## 目录说明

- `CollectionHubApp/App`: 应用入口与 Tab 布局
- `CollectionHubApp/Models`: 业务实体定义
- `CollectionHubApp/Data`: SQLite 数据层与检索归一化
- `CollectionHubApp/Services`: 扫码与远程检索
- `CollectionHubApp/ViewModels`: 页面状态管理
- `CollectionHubApp/Views`: 书籍/杂志/音乐/作者页面

## 接入到 Xcode

1. 如果已安装 `xcodegen`，可在仓库根目录执行：`xcodegen generate`，然后打开 `CollectionHub.xcodeproj`。
2. 如果未安装 `xcodegen`，在 Xcode 新建 `App`（SwiftUI, iOS 17+）工程，命名 `CollectionHub`，并将仓库内 `CollectionHubApp` 目录下全部 `.swift` 文件拖入工程。
3. `Target -> Build Settings` 添加 `libsqlite3.tbd`。
4. `Info.plist` 增加相机权限：
   - `Privacy - Camera Usage Description` = `用于扫描 ISBN、杂志编号和音乐条码`
5. 启用 iCloud 备份/同步能力：
   - `Signing & Capabilities` 添加 `iCloud`
   - 勾选 `iCloud Documents`（用于 SQLite 文件进入 iCloud 备份域）
   - 如需跨设备实时同步，可再接入 `CloudKit`（当前代码为本地 SQLite + 系统备份）

## 注意事项

- Open Library/Crossref/MusicBrainz 为公开接口，字段完整性取决于外部数据源。
- 豆瓣图书抓取可用于中文图书检索；若地区网络或接口策略限制不可用，系统会自动回退到 Open Library。
- MusicBrainz 请求头需有效联系信息，`RemoteSearchService` 中默认值请替换为你的真实邮箱。
- 作者-作品映射目前为显式手动映射，后续可扩展为保存时自动推断。

## TLS 连接问题排查

- 已在 `Info.plist` 针对 `accounts.douban.com` / `search.douban.com` / `www.douban.com` 添加最小范围 ATS 例外（`NSExceptionRequiresForwardSecrecy = NO`）。
- 可在“书籍 -> 导入 -> 豆瓣登录”中先完成登录，系统会保存 Cookie 并在爬取时自动携带。
- 可用系统工具做 ATS 诊断：
  - `nscurl --ats-diagnostics "https://www.douban.com/search?cat=1001&q=harry"`
  - `nscurl --ats-diagnostics https://openlibrary.org/search.json?q=harry`
