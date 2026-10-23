# CollectionHub (iOS / SwiftUI)

个人收藏管理 iOS 应用骨架，包含书籍、杂志、音乐（CD/黑胶）三大模块，内建本地 SQLite 存储，支持扫码导入、公开接口检索、作者管理与作者-作品映射管理。

## 书房使用

- 底部四个 Tab：书籍、杂志、音乐、设置，统一使用暖色背景与绿色主色。
- 书籍右上角 `+` 可选择手动导入、搜索导入、扫码导入。
- 扫码会校验 ISBN 并自动联网查询、保存；查无结果或网络不可用时，进入保留 ISBN 的手动录入页。手动录入只要求书名，ISBN 可稍后补充。
- 书籍页可切换书籍、作者、国别视图；更多分组和排序位于筛选菜单。
- 作者列表展示作品与译著的数量和书目摘要。作者详情分别展示作品列表和译著列表，可编辑档案，也可按作者／译者身份关联已有藏书。
- 作者国别／时代会自动识别，识别结果可修改；国别简称统一保存为全称。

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
- 作者详情与资料编辑，改名保留书籍关联
- 自动关联书籍作者与译者，按作品／译著分别展示，支持在详情页选择身份额外关联已有藏书
- 旧作者前缀规范化，同名档案合并保留资料及关联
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
5. 当前代码使用本地 SQLite，尚未接入 CloudKit 同步。云端接入参见 [CloudKit 配置](docs/CloudKit配置.md)；App 与 ChatGPT 插件共用私人 CloudKit 的方案参见 [插件与 App 设计 v1](docs/CollectionHub插件与App设计-v1.md)。不要通过同步 SQLite 文件实现多端并发编辑。

## 注意事项

- Open Library/Crossref/MusicBrainz 为公开接口，字段完整性取决于外部数据源。
- 豆瓣图书抓取可用于中文图书检索；若地区网络或接口策略限制不可用，系统会自动回退到 Open Library。
- MusicBrainz 请求头需有效联系信息，`RemoteSearchService` 中默认值请替换为你的真实邮箱。
- 同一作者的国别、时代和简介在作者档案与关联书籍之间共享。

## TLS 连接问题排查

- 已在 `Info.plist` 针对 `accounts.douban.com` / `search.douban.com` / `www.douban.com` 添加最小范围 ATS 例外（`NSExceptionRequiresForwardSecrecy = NO`）。
- 可在“设置 -> 豆瓣账号”中先完成登录，系统会保存 Cookie 并在爬取时自动携带。
- 可用系统工具做 ATS 诊断：
  - `nscurl --ats-diagnostics "https://www.douban.com/search?cat=1001&q=harry"`
  - `nscurl --ats-diagnostics https://openlibrary.org/search.json?q=harry`


## 回归验证

在 macOS 上执行 `sh Tests/run-tests.sh`。测试使用临时 SQLite 数据库和离线检索替身，不修改应用数据、不访问网络，覆盖作者前缀与国别标准化、ISBN 校验、扫码检索成功／失败、作者与译者改名、作品／译著关联、重复关联去重、旧档案与身份迁移及取消请求。
