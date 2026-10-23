# CollectionHub：本人授权访问私人 CloudKit

## 当前状态

- 用户已确认尚未开通 Apple Developer Program；当前仅准备配置，不注册云端资源、不部署服务。
- 方案：iPhone 原生 CloudKit + 云端 MCP 桥接 + 本人的 CloudKit 网页授权。不需要 Mac 伴随程序，也不需要共享邀请。
- 项目当前 Bundle ID：`com.example.collectionhub`。
- 建议容器 ID：`iCloud.com.example.collectionhub`。这是待注册的建议值，不代表已创建成功；如 Apple 提示被占用，需要选择可用 ID，并保持两端一致。
- 已在本机 Xcode 检查：当前列出的开发团队均为 Personal Team，尚未找到支持 CloudKit 的付费开发团队。
- 当前 App 仍使用本地 SQLite。这里准备的权限文件和配置模板未启用，尚未实现或部署 CloudKit 同步、OAuth 授权服务或 MCP 服务。

## 1. 准备开发团队

在 Xcode → Settings → Accounts 添加已开通 Apple Developer Program 的账号。若该账号有多个团队，需要选择有 CloudKit 管理权限的团队。免费 Personal Team 不满足创建 CloudKit 容器的条件。

没有会员资格时，需要账号持有人在 Apple 官方完成注册、协议与付费流程；配置模板不会代替这个步骤。

## 2. 注册原生 App 的容器

1. 打开 `CollectionHub.xcodeproj`，选择 CollectionHub target → Signing & Capabilities。
2. 开启 Automatically manage signing，选择已经激活的付费团队。
3. 保持现有 Bundle ID，避免无意更改应用身份和本地数据容器。
4. 点击 `+ Capability`，添加 `iCloud`，勾选 `CloudKit`。
5. 创建或选择实际可用的容器，记录完整 ID。
6. 确认 Xcode 的签名与 provisioning profile 刷新成功。

`Configuration/CloudKit/CollectionHub.entitlements` 已准备好通过 build setting 引用容器 ID。账号就绪后可以复制同目录 `.xcconfig.example` 为 `.xcconfig`，填入付费 Team ID 和实际容器 ID，再将 Debug/Release 配置关联到 target 的对应 build configuration。配置未关联前不会生效。也可直接在 Xcode 设置相同的 build settings，不需要同时采用两套方式。

使用 `project.yml` 重新生成工程之前，必须同步填入实际 Team ID、`CODE_SIGN_ENTITLEMENTS`、容器 ID 与 Debug/Release 环境；否则重新生成工程会丢失 Xcode 中手工修改的能力配置。

已提供可选的 `Configuration/CloudKit/project.cloudkit.yml.example` 叠加配置。会员与容器就绪、三个 `.xcconfig` 文件填写完成后，可在仓库根目录运行：

```sh
xcodegen generate --spec Configuration/CloudKit/project.cloudkit.yml.example
```

该命令会重新生成工程，应先保存现有工程修改。普通本地开发继续使用根目录 `project.yml`，无需启用此叠加配置。此模板尚未在真实付费团队上验证签名。

开发调试使用 Development，发布使用 Production。原生 App 与 MCP 服务必须指向同一容器和同一环境。

## 3. 开启 CloudKit Web Services

在 https://icloud.developer.apple.com/ 打开实际容器的 API Access：

1. 创建 **API Token**，用于用户授权访问 private database。
2. 不使用 Server-to-Server Key 替代；后者只支持 public database。
3. 部署云端连接服务后，将其真实 HTTPS 回调 URL 填入 Sign In Callback。
4. 如使用网页 CloudKit JS，将 Allowed Origins 限定为真实连接网页的 origin（不包括路径）。

回调路径约定为 `/auth/cloudkit/callback`，不是 Apple 自动分配的地址；必须先有实现该路由的服务。`bridge.env.example` 仅记录未来服务需要的配置项，不能直接启动服务。

## 4. 云端授权与部署

需要一个 HTTPS 运行环境承载 MCP 与授权路由。可以先使用托管平台自动提供的 HTTPS 子域名，无须先购买自有域名，但这个部署环境尚未选择或创建。

- `/mcp`：ChatGPT 调用的 MCP 入口。
- `/auth/cloudkit/callback`：Apple 网页登录完成后的回调。
- OAuth metadata、authorize 和 token endpoints：负责 ChatGPT → CollectionHub 的 OAuth 2.1 + PKCE 授权。
- CloudKit 网页授权：负责 CollectionHub → Apple 私人数据库的访问，是另一层授权，不能仅凭普通“通过 Apple 登录”的身份 token 替代。

云端可以不保存收藏数据副本，但需要安全保存自己的 OAuth 状态与加密后的 CloudKit 授权会话。Apple token 可能轮换或失效；需要按响应保存新 token，失效时重新授权。ChatGPT OAuth 的 refresh token 不代表 Apple 会话永久有效。

不要把 Apple 账号密码、CloudKit Web Auth Token 或服务器加密密钥填写在聊天、源代码、iOS plist 或公开配置中。通过 Apple 官方登录页面完成本人授权。

## 5. 最小联调验收

先在 Development 环境验证，不能只以 unsigned simulator build 成功作为 CloudKit 配置成功的证据：

1. 原生 App 成功读取 iCloud 账号状态并访问实际容器。
2. 连接网页完成 Apple 登录，Web Services 的 `private/users/current` 能返回当前用户。
3. 在专用测试记录上创建、读取、基于 `recordChangeTag` 更新和删除。
4. 原生 App 与云端能互相读取这条测试记录。
5. 检查 Apple 会话轮换、失效后重新授权，以及 OAuth 回调和 PKCE。
6. 验证通过后，再实现收藏实体同步、历史版本与图片管理，以及 ChatGPT 的正式 CRUD 工具。

## 官方参考

- https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app
- https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/SettingUpWebServices.html
- https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/ModifyRecords.html
- https://developers.openai.com/plugins/build/auth
