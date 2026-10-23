# CollectionHub 插件与 App 设计 v1

日期：2026-10-23。状态：设计提案；未部署、未连接真实 CloudKit。

## 1. 产品决策

**同一个私人 iCloud 书房，两种操作入口：App 负责浏览与整理，ChatGPT 负责自然语言录入和维护。**

- 唯一主存储：本人 CloudKit private database。无需共享邀请，无需 Mac 常驻。
- App 保留四个 Tab：书籍、杂志、音乐、设置；保留书籍下的作者／作品／译著体验。
- 云端部署一个轻量 MCP 服务，处理 ChatGPT OAuth、Apple 网页授权、业务校验和 CloudKit 请求。
- 收藏实体、图片、修改历史均保存到 CloudKit；云端服务仅保存必要的加密授权会话和短期任务状态。
- SQLite 是离线缓存、迁移映射和待同步操作队列。它不是另一份独立的云端数据库。
- v1 使用单人单书房；暂不做跨用户共享、多人权限、社交和 App 内模型聊天。
- 当前 Xcode 只有 Personal Team，真实容器注册受会员资格限制。设计与原型不受此限制。

## 2. 系统边界

```mermaid
flowchart LR
  App[CollectionHub iPhone App] -->|原生 CloudKit SDK| CK[(私人 CloudKit)]
  App <-->|缓存与待同步操作| Local[(本地 SQLite)]
  Chat[ChatGPT 插件] -->|MCP + OAuth| Bridge[云端 CollectionHub 服务]
  Bridge -->|本人 Web Auth 会话| CK
  Bridge <-->|授权状态与加密会话| State[(最小服务状态存储)]
  Browser[本人浏览器] -->|在 Apple 页面登录| Apple[Apple 授权]
  Apple -->|回调| Bridge
```

| 模块 | 负责 | 不负责 |
| --- | --- | --- |
| iPhone App | 浏览、编辑、扫码、离线缓存、同步、历史恢复 | 保管插件的 Apple Web Auth Token |
| ChatGPT 插件 | 理解指令、检索收藏、提出修改、调用受控工具 | 执行任意 SQL、选择访问其他用户的数据库 |
| MCP 服务 | 身份校验、数据验证、去重、版本检查、原子写入、返回真实结果 | 持久化收藏库副本、保存 Apple 密码 |
| CloudKit | 记录、图片文件、关系、历史快照与操作收据 | 自动提供完整业务历史回滚 |

服务可以部署在普通 HTTPS 托管环境中，开发时使用平台域名。必须支持 MCP 请求所需的流式 HTTP、加密会话存储和同一用户请求的串行化；不绑定具体托管厂商。

## 3. App 信息架构与关键页面

### 3.1 书籍、杂志、音乐

沿用已实现的暖白背景、绿色主色、卡片与原生导航。同步是轻量状态，不增加第五个 Tab。

- 顶部书房标题旁显示：已同步、正在同步、待同步 N 项、需处理冲突、iCloud 不可用。
- 点击状态进入同步中心；页面显示最后成功同步时间，不把“发起请求”当作同步成功。
- 书籍右上角 + 继续提供手动导入、搜索导入、扫码导入。
- 作者视图分别展示作品与译著；保存书籍时同时关联作者和译者。
- 每条记录详情增加“修改历史”；内容更新成功后显示版本和来源，资料正文不堆技术字段。
- 插件写入后，App 下次成功同步即显示；不承诺被系统挂起时实时更新。

### 3.2 设置 → iCloud 书房

```text
设置
  iCloud 书房          已同步 · 刚刚
    书房名称          我的书房
    本地待同步        0 项
    立即同步
    同步问题          无
  ChatGPT
    连接 CollectionHub / 查看连接
    在连接网页中管理权限与断开连接
  数据与存储
    最近修改
    回收站
    图片缓存
    导出备份
```

原生 iCloud 状态与插件连接状态分开。插件详细授权状态以连接网页实时核验为准；App 不根据本机 iCloud 登录就显示“ChatGPT 已连接”。如果展示云端连接摘要，必须附最后核验时间，过期显示“状态待核验”。

### 3.3 初次启用 iCloud 与本地数据迁移

1. 先制作本地数据库与本地封面的迁移备份；用户确认同步范围。
2. 每个本地实体分配稳定云端 UUID，保存 `本地 ID → 云端 UUID` 对照，不把 Int64 当作跨设备身份。
3. 上传 Person，再上传收藏和 Contribution；先上传图片资源，最后提交引用它们的实体。
4. 如果云端已有数据，先获取云端清单并生成合并预览。ISBN、杂志刊期、音乐发行版的歧义由用户选择。
5. 每批成功回执后才标记对应项目已同步；失败保留检查点，下次续传，保留本地数据。
6. 切换或退出 iCloud 账号时立即停止队列，按账号隔离缓存和迁移映射；不得把上一账号的队列传给新账号。

### 3.4 同步中心与冲突处理

- 同步中心只呈现需要用户处理的项目；普通重试自动退避。
- 离线保存立即更新本地，并显示“已保存到此设备，待同步”。
- 联网后先获取云端版本，比较本次编辑的基线与当前云端字段。
- 不同字段的修改自动合并；同一字段均被修改时显示“云端值 / 本机值”。
- 用户按字段选择后提交新版本；冲突未解决前保留本机编辑，不伪装已同步。
- 示例：插件把译者改为“刘绍铭”，手机离线把同一字段改为“董乐山”，显示二选一；不能简单按手机时间覆盖。

### 3.5 历史与回收站

- 历史显示时间、来源（此设备／ChatGPT）、变更字段和版本。
- 恢复先展示差异，确认后创建新版本，不改写旧历史。
- 恢复一本书只恢复该书字段、图片引用及其作品／译著关系，不偷偷回滚被多本书共用的作者档案。
- 删除默认进入回收站，列表隐藏但同步保留 tombstone。恢复复用原 UUID。
- v1 不自动永久清空，不向插件暴露永久删除工具。历史清理和图片回收后续单独设计。

## 4. 连接 ChatGPT 的用户流程

### 4.1 正常连接

1. 在支持的 ChatGPT 客户端安装 CollectionHub 个人插件，选择连接。
2. 打开 CollectionHub 的 HTTPS 授权页面，展示服务名称、容器环境、请求权限和用途。
3. 用户选择“查看收藏”或“查看与维护收藏”，点击“继续到 Apple 登录”。
4. 只在 Apple 官方页面输入账号与密码；此处获取的是 CloudKit 网页授权，不是仅验证身份的 Sign in with Apple token。
5. 服务调用 `private/users/current` 验证真实账号，读取 Library 元数据，展示书房名称；拿不到账号或书房时不显示连接成功。
6. 用户确认授权后，CollectionHub 完成 ChatGPT 的 OAuth code + PKCE 流程并返回 ChatGPT。
7. 插件运行 `get_connection`，返回书房名称、授予的权限和云端可用性。

首次测试客户端为 ChatGPT 网页版 Work；手机 ChatGPT 客户端及其他入口的插件兼容性在上线时实测，不假设所有客户端一致。

### 4.2 两层授权

| 授权 | 连接双方 | 生命周期 |
| --- | --- | --- |
| 原生 iCloud | iPhone App ↔ Apple | 由系统 iCloud 账号管理 |
| MCP OAuth 2.1 + PKCE | ChatGPT ↔ CollectionHub 云端服务 | 自己的 access / refresh token |
| CloudKit Web Auth | CollectionHub 云端服务 ↔ Apple | Apple 会话；可轮换、失效并要求重新登录 |

后两层不可互相替代。服务端加密保存 Apple token，按用户串行处理 CloudKit 请求，并持久化响应返回的新 token；云端多实例运行时也需要跨实例用户锁。ChatGPT 的刷新令牌不能让过期的 Apple 会话重新有效。

CloudKit 当前网页授权不应被描述成可限制到某个书房的标准细粒度 OAuth scope。网页必须说明其实际授权边界：所配置容器中本人的私人数据库；CollectionHub 服务再把工具限制到专用记录区和允许的实体。容器、环境和记录区由服务配置决定，不能由模型参数更改。

### 4.3 失效、断开与错误账号

- Apple 会话失效：插件返回 `reauth_required` 和连接入口，写操作停止；App 的原生 iCloud 同步继续工作。
- 重新授权时如果返回不同的 CloudKit 用户，不能静默替换旧连接。先显示“连接了不同书房”，要求用户明确建立新连接。
- 用户断开：撤销自己的 MCP OAuth 会话并删除服务保存的 Apple token；收藏、图片和历史留在 iCloud。不得声称这种操作能撤销所有 Apple 端既有凭证。
- 查询失败不能回复“没有收藏”；权限不足不能回复“已更新”。

## 5. 插件的产品行为与工具范围

v1 优先使用 ChatGPT 原生对话和结构化工具结果，不另做一套插件内大型管理界面。读写结果返回摘要、具体记录和状态，后续按需增加可视组件。

| 用户意图 | 交互 |
| --- | --- |
| “把这个 ISBN 的书加入书房” | 查找元数据 → 去重 → 资料明确时写入 → 返回书名、作者、译者和保存版本；多版本候选时先选择 |
| “把《1984》的译者改成刘绍铭” | 先查找具体版本 → 有歧义则选书 → 读取最新版本 → 修改译者关系并返回差异 |
| “补充王安石的生平” | 检索可信来源 → 返回带来源的补全提案；空白字段可按明确请求补全，已有手工信息存在冲突时先询问 |
| “删除这张重复唱片” | 找到具体发行版并按明确指令移入回收站 → 返回可恢复的记录 ID；不按模糊标题直接批量删除 |
| “录入这期杂志” | 需要刊名与刊期，ISSN 只识别刊物，不独自识别每一期 |
| “恢复昨天改过的作者资料” | 查询历史 → 展示候选版本与差异 → 按用户选择创建恢复版本 |

明确且无歧义的单条操作不额外增加无意义确认。检索候选、覆盖手工资料、历史恢复等需要选择的操作展示具体差异后再提交。

### 5.1 拟定 MCP 工具

以下是设计接口名，不是已安装的工具。

| 工具 | 输入要点 | 权限 |
| --- | --- | --- |
| `get_connection` | 无账号参数 | read |
| `search_collection` | types、query、cursor、limit | read |
| `get_item` | type、id | read |
| `search_people` / `get_person` | query 或 personId；返回作品与译著 | read |
| `import_book_by_isbn` | isbn、operationId；多候选返回选择结果 | write |
| `create_book` / `update_book` | typed data / patch、id、expectedVersion、operationId | write |
| `create_magazine` / `update_magazine` | 刊物与刊期字段、版本与 operationId | write |
| `create_music` / `update_music` | 发行版标识、创作者、介质、曲目、版本与 operationId | write |
| `update_person` | personId、patch、字段来源、expectedVersion、operationId | write |
| `link_book_person` / `unlink_book_person` | bookId、personId、role=author/translator、版本 | write |
| `set_cover` | itemId、已有 assetId，或检索导入产生的受控候选；版本与 operationId | write |
| `trash_item` / `restore_item` | type、id、expectedVersion、operationId | write |
| `get_history` | entityRef、cursor | read |
| `preview_restore` / `restore_revision` | revisionId、最新版本、operationId | read / write |

服务端必须验证每个输入，工具不接受 SQL、Apple token、任意 owner、任意 container 或数据库 URL。写入支持稀疏 patch：省略字段保持不变，显式 null 仅在字段允许清空时生效。

工具的 `readOnlyHint`、`destructiveHint` 和 `idempotentHint` 按真实行为设置。软删除工具仍改变状态，不能标成只读；幂等性必须由服务实现，而不是只填写 annotation。

### 5.2 统一返回结果

```json
{
  "status": "committed",
  "operationId": "op_3a8e...",
  "entity": {"type": "book", "id": "book_92c1..."},
  "version": {"revision": 12, "changeTag": "opaque-cloudkit-tag"},
  "changedFields": ["translatorIds"],
  "source": "chatgpt",
  "committedAt": "2026-10-23T08:00:00Z"
}
```

只有 CloudKit 确认提交后才返回 `committed`。`needs_selection`、`version_conflict`、`reauth_required`、`temporarily_unavailable`、`quota_exceeded` 为不同结果。`expectedVersion` 是上次读取的版本，不由模型猜测。

## 6. CloudKit 数据设计

所有业务记录置于本人的自定义记录区 `CollectionHubV1`（拟定名称），以便把实体、关系、历史和操作收据放入同一原子提交。CloudKit private database 是权威来源；本地显示的 revision 不取代 CloudKit change tag。

| Record Type | 主要字段 |
| --- | --- |
| Library | libraryId、name、schemaVersion、migrationVersion |
| Book | UUID、ISBN、title、出版社、出版信息、summary、tags、coverAssetId |
| MagazineIssue | UUID、刊名、ISSN、刊期／日期、版别、summary、coverAssetId |
| MusicRelease | UUID、title、barcode／catalogNumber、medium、creator、tracks、coverAssetId |
| Person | UUID、name、countryCode、countryDisplayName、era、originalName、biography、representativeWorks |
| Contribution | UUID、bookId、personId、role、displayOrder；作者和译者均可多位 |
| Asset | UUID／内容哈希、CKAsset 原图、缩略图、MIME、像素尺寸、字节数、来源与校验值 |
| Revision | entityRef、revision、snapshot、relationSnapshot、assetRefs、source、operationId、time |
| OperationReceipt | operationId、requestHash、受影响实体与提交版本；解决超时重试重复写入 |
| LookupKey | 规范化 ISBN／刊期／发行版键的哈希、entityRef；并发创建时占用同一键以避免重复 |

实体公共字段：`schemaVersion`、`revision`、`createdAt`、`modifiedAt`、`modifiedBy`、`deletedAt`、`fieldProvenance`。CloudKit 原生系统字段还包括 `recordID` 和 `recordChangeTag`；客户端持久化它们，不能仅凭本机时间判断新旧。

字段来源至少记录：来源类型、来源 URL（如有）、检索时间、是否手工锁定。AI 不得把生成内容标为已核实事实。名称中的国别前缀沿用当前识别规则；新增标准 countryCode，与 UI 使用的中文国别全称分开。

Contribution 的逻辑唯一键为 `(bookId, personId, role)`。同一个人可以同时是作者和译者；同一角色内去重。

## 7. 一致性、版本与同步协议

### 7.1 写入协议

1. 根据已验证会话确定本人容器、环境与记录区。
2. 先查询相同 operationId 的收据；如果请求哈希相同且已提交，返回原结果；哈希不同则拒绝复用。
3. 读取最新实体与关系，比较 expectedVersion。更新只使用正常条件保存，不使用 forceUpdate 绕过冲突。
4. 在同一自定义记录区原子提交：实体／关系更新、历史快照、必要的 LookupKey、OperationReceipt。App 与服务端遵循同一协议。
5. 只有原子提交成功后才告知用户成功。请求超时属于“结果未知”，先查收据再重试；不得直接重复新增。
6. 多实体批量操作在服务能力范围内分成有清楚结果的批次；超出 CloudKit 限制时不承诺整体原子性。

v1 的字段级冲突处理使用编辑基线做三方比较。修改不同字段可以重读后重试；同字段冲突返回两边值。修订号仅用于展示和排序，不单独充当分布式锁。

### 7.2 App 同步

- 首次全量读取，随后使用 CloudKit 的增量变更 token 拉取记录和 tombstone。
- 启动、回前台、下拉刷新时同步；推送只作为增量获取的提示，不作为唯一可靠通道。
- 收到云端变化后，在本地事务中更新 SQLite，再通知现有 ViewModel 刷新。
- 云端读取异常时保留本地视图与“最后同步时间”；不能把失败的云端查询当空库覆盖缓存。
- 本地修改入队时保存 operationId、基线值、云端版本、patch。上传成功后再移除队列。
- 账号切换、token 失效、容器环境不一致有独立状态；不能跨用户重放任务。

### 7.3 插件同步

- 每次工具操作读取云端，不依赖 iPhone 在线，也不把服务缓存当最新版本。
- 搜索返回受控页大小、游标和查询时间；跨页变更不冒充数据库级快照。
- 写操作响应包含云端确认的版本；插件与 App 不互相发“同步指令”，都对接同一个 CloudKit。

## 8. 图片与版本管理

- 图片作为独立 Asset 记录，业务实体保存稳定 assetId，不保存某台手机的绝对路径。
- 原图和缩略图分别存 CKAsset。哈希用于去重、校验和缓存失效；取图需经当前用户的授权。
- 替换封面创建或复用新 Asset 后再提交书籍引用；失败不丢失旧封面。
- 历史 Revision 保留旧 assetId，历史保留期间不得清理旧资源。v1 不自动做不可逆图片回收。
- 元数据列表不下载原图；优先缩略图，详情按需加载原图。本地缓存不是唯一副本。
- App 可拍照／选图上传；插件第一版支持选已有图片或导入时从受控元数据来源获取封面。
- ChatGPT 任意附件直接上传、复杂图片生成和编辑留作后续；需先验证客户端附件能力，不在第一版承诺。
- 网络图片下载需要限制来源、重定向、文件类型和大小，避免把模型提供的任意 URL 变成服务器请求入口。

## 9. 最小部署、迁移与实施顺序

### P0：验证授权链路

前置：付费 Apple 开发团队、可用容器、CloudKit API Token、HTTPS 服务地址。

只验证本人登录 → private/users/current → 专用测试记录创建／读取／条件更新／删除 → 原生 App 读取同一记录。验证 token 轮换、过期重新授权和不同 Apple 账号隔离。失败先修验证链路，不提前宣称插件已接通。

### P1：App 的 iCloud 书房

实现共同的记录协议、UUID 映射、待同步队列、图片迁移、基础历史与回收站。先把当前 SQLite 内容安全迁移，再开放正式插件写权限。

### P2：个人插件

实现 OAuth + MCP 工具、书籍／杂志／音乐录入更新、人物与作品／译著关联、软删除、恢复，以及统一版本回执。先私有安装测试，不以公开上架为第一版前置。

### P3：体验完善

补全来源提案、冲突处理、历史比较、存储管理与客户端兼容性验证。多人共享、任意聊天附件导入和公开插件发布不纳入首版。

### 建议代码模块

| 现有模块 | 演进 |
| --- | --- |
| DatabaseManager.swift | 保留 SQLite CRUD，增加云端 UUID／版本映射、缓存事务和本地 outbox；不把整份 SQLite 放 iCloud 同步 |
| CollectionViewModels.swift | 依赖 CollectionRepository，接收同步事件；搜索与编辑仍维持现有页面逻辑 |
| Services | 增加 CloudKitStore、SyncCoordinator、AssetStore |
| Models | 增加 CloudRecord、Revision、Contribution 的显式编码协议 |
| Settings | 增加 iCloud 书房、同步中心、连接网页入口、历史与回收站 |
| 新增云端项目 | MCP、OAuth、CloudKit Web adapter、业务验证、加密会话存储；不需要新建收藏数据库 |

## 10. 验收场景

1. 插件新增一本书，App 前台刷新后出现相同 UUID、作者和译者。
2. 手机断网新增，联网后上传；相同 operationId 重试不会出现两本。
3. App 与插件同时导入相同 ISBN，LookupKey 冲突后返回已有条目或版本选择，不产生静默重复。
4. 一个 Person 的作品和译著分别正确，改名不丢关联，多作者／多译者角色不串。
5. 手机和插件改不同字段可合并；改同一字段必须保留冲突并让用户选择。
6. 替换封面后可以恢复旧封面；列表无需下载原图。
7. 删除记录后旧设备同步不会将它复活；恢复保留原 UUID。
8. Apple 网页会话过期只影响插件，App 自己的 iCloud 同步继续可用。
9. 重新授权到不同账号不会显示或修改上一个书房。
10. 云端提交超时先检查操作收据，工具不谎报失败后再重复执行。
11. 无网、额度不足、容器配置错误均有明确状态，不把数据清空。
12. 退出 iCloud 或切换开发／生产环境，不跨账号、跨环境上传现有 outbox。

## 11. 官方依据与待验证事项

以下官方能力是设计依据；接入组合仍需 P0 真实环境联调，不能由文档替代：

- [OpenAI：定义插件工具](https://developers.openai.com/plugins/plan/tools)
- [OpenAI：MCP OAuth 授权](https://developers.openai.com/plugins/build/auth)
- [Apple：CloudKit 用户网页授权与服务器访问边界](https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/SettingUpWebServices.html)
- [Apple：记录修改、自定义记录区原子提交](https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/ModifyRecords.html)
- [Apple：CKAsset](https://developer.apple.com/documentation/cloudkit/ckasset)
- [Apple：recordChangeTag](https://developer.apple.com/documentation/cloudkit/ckrecord/recordchangetag)

待验证：真实容器的用户网页登录回调与 token 轮换、跨原生／网页的用户身份对齐、各 ChatGPT 客户端入口、目标部署环境的会话串行化与流式请求能力。
