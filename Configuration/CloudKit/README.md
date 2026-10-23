# CloudKit 配置准备

当前：未开通开发者会员，所有模板均未激活。App 继续使用本地 SQLite。

| 文件 | 用途 | 何时填写 |
| --- | --- | --- |
| `CloudKit.Base.xcconfig.example` | 付费团队、实际容器、权限文件路径 | 会员激活并注册容器后 |
| `CloudKit.Debug.xcconfig.example` | Development 环境 | 同上 |
| `CloudKit.Release.xcconfig.example` | Production 环境 | 发布配置时 |
| `CollectionHub.entitlements` | 原生 CloudKit 权限声明 | 随配置引用，无需手改容器 |
| `project.cloudkit.yml.example` | XcodeGen 可选叠加配置 | 三个本地 xcconfig 就绪后 |
| `bridge.env.example` | 未来 MCP 服务环境变量约定 | 服务实现、部署时 |

先不填写虚构 Team ID、API Token 或域名，也不生成授权密钥。`.xcconfig` 本地副本和 `bridge.env` 已被 Git 忽略。

会员就绪后依次完成：注册容器 → 填写原生配置 → Development 环境验证 → 部署授权服务 → 创建 API Token 并配置真实回调 → 验证 App 与插件读写同一测试记录。

配置文件不会自动实现同步或启动 MCP 服务。完整步骤见 [CloudKit 配置](../../docs/CloudKit配置.md)，产品与数据协议见 [设计 v1](../../docs/CollectionHub插件与App设计-v1.md)。
