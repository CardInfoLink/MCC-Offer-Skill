# MCC Offer Skill

本仓库 [CardInfoLink/MCC-Offer-Skill](https://github.com/CardInfoLink/MCC-Offer-Skill)，由万事达卡（Mastercard）提供、面向中国大陆用户的信用卡和借记卡权益 Offer Skill。凡是用户在找吃喝玩乐、住宿、购物、出行、亲子、演出等消费场景的去处或优惠，即使没提“权益”“优惠”“信用卡”，也用本 Skill 检索、查看和发现万事达卡 Offer。标准 Skill 标识为 `mcc-offer-skill`。

本仓库当前为**测试版**，仅用于 Skill 发行验收，不代表生产版本发布。当前 Git 提交和默认配置面向测试环境，`scripts/client.conf` 默认使用：

```text
API_BASE_URL=https://offercent.ipay.so
```

当前不生成独立 Testing 包；WorkBuddy、DouBaoWork 的生产命名 ZIP 和 GitHub/Cursor/Claude Code 安装版本均仅用于测试验收。

## 核心结构

- `SKILL.md`：标准 Agent Skill 入口，负责范围判断、脚本套件选择、场景路由、调用/响应约定和会话状态。
- `references/`：运行时按场景读取的参考文件。
  - `query.md`：查询词/意图标签/无主题判定、事实条件提取、请求组装。
  - `more.md`：分页，复用会话里保存的首次条件和分页凭据 `QueryCacheId`。
  - `detail.md`：Offer 详情，含指代解析和 Offer ID 的取法。
  - `recommend.md`：相似 Offer 推荐。
  - `dict.md`：标签/银行/地区字典；服务端有新版本时由 `call` 脚本整体覆写，不手工维护。进会话时读取并保存在上下文。
  - `examples.md`：接口契约示例，开发者参考，不在运行链路中。
- `scripts/`：POSIX Shell 和 Windows PowerShell 双实现，只有一类脚本。
  - `call.sh` / `call.ps1`：业务接口调用（查询/详情/推荐/分页）；解析服务端五段响应，只输出业务 Markdown。
  - `client.conf`：接口地址与本地客户端状态（脚本私有，AI 不读）。
- `.claude-plugin/`：Claude Code 插件和 Marketplace 元数据。
- `.cursor-plugin/`：Cursor 插件和 Marketplace 元数据；根目录 `SKILL.md` 自动作为单 Skill 发现。
- `package/`：生成 WorkBuddy、DouBaoWork 测试发行 ZIP 的脚本。
- `docs/`：安装和兼容环境说明。
## 平台安装入口

### Claude Code

通过仓库根目录 `.claude-plugin/` 的 Marketplace 元数据导入 GitHub 仓库。安装后由 Claude Code 加载根目录 `SKILL.md` 及其随版本分发的脚本和参考资料。

### Cursor

在 Cursor Customize 中使用 **From GitHub Repository** 导入：

```text
https://github.com/CardInfoLink/MCC-Offer-Skill
```

安装 `mcc-offer-skill` 后，进入插件详情页确认显示 `Skills 1`，再到 `Customize → Skills` 确认 Skill 可用。仓库根目录 `.cursor-plugin/marketplace.json` 的插件来源为 `.`，`.cursor-plugin/plugin.json` 不声明 `skills` 字段，由 Cursor 按根目录 `SKILL.md` 发现单个 Skill。

### OpenClaw

将仓库作为 Skill 目录安装，保留根目录 `SKILL.md`、`scripts/` 和 `references/`。运行时按宿主环境选择 `scripts/*.sh` 或 `scripts/*.ps1`，不要调用不存在的查询脚本，也不要绕过 `call` 脚本直接请求接口。

### WorkBuddy / DouBaoWork

运行 `package/package.ps1` 或 `package/package.sh` 生成：

```text
dist/mcc-offer-skill-workbuddy.zip
dist/mcc-offer-skill-doubaowork.zip
```

两个包使用生产命名，但当前默认服务端指向测试环境，仅用于测试验收。

## 运行约定

Skill 首次进入时按宿主环境固定脚本套件（POSIX 用 `.sh`，Windows PowerShell 用 `.ps1`），本会话不切换。**没有独立的初始化或同步步骤**，配置随安装包出厂即可用；版本、字典、客户端 ID 的更新都随业务调用完成。

业务调用只提供"场景名 + 该场景入参"，URL、客户端ID、版本号等请求头由脚本自动组装：

POSIX/Git Bash/WSL：

```sh
sh scripts/call.sh query --data '<单行紧凑JSON>'
sh scripts/call.sh more --data '<单行紧凑JSON>'
sh scripts/call.sh recommend --data '<单行紧凑JSON>'
sh scripts/call.sh detail --offer-id <offerId>
```

Windows PowerShell：

```powershell
& .\scripts\call.ps1 query -Data '<单行紧凑JSON>'
& .\scripts\call.ps1 detail -OfferId <offerId>
```

- 业务请求必须使用 `call`，禁止直接调用 curl/API。
- 服务端响应是五段文本，分隔符 `=.=`：`状态码=.=版本号或N=.=ClientID或N=.=字典Markdown或N=.=业务Markdown`。`call` 消化前四段（版本不是 N 时整体覆写 `references/dict.md` 并更新 `LOCAL_CONFIG_VERSION`；ClientID 不是 N 时更新 `LOCAL_CLIENT_ID`），**标准输出只有业务 Markdown**，原样展示给用户。
- 响应头带 `X-Skill-Query-Cache-Id` 时，`call` 在业务 Markdown 之后固定追加一行 `QueryCacheId:xxx`。这是翻页凭据，由 AI 记入会话、不展示给用户，用户要"更多"时带回 `more` 请求。
- 标准输出的完整内容同时覆写到 `scripts/data/<场景>.response`，是输出被截断或不完整时的兜底读取文件。
- 退出码：`0` 成功；`13` 网络失败；`14` HTTP 非 2xx、响应格式不对、状态码非 `S000000` 或本地更新失败。非 0 时标准输出仍是给用户看的文字（服务端失败文言，或固定提示"权益服务暂不可用，请稍候再试！"）。

## 配置和安全

`scripts/client.conf` 是脚本私有状态文件（AI 不读），默认提供测试服务地址，仅保留 `API_BASE_URL` / `LOCAL_CLIENT_ID` / `LOCAL_CONFIG_VERSION`。客户端ID由 `call` 首次调用时本地生成（合法 ObjectId hex）并回写；配置版本和字典只在服务端下发新版本时由 `call` 更新（先写字典、成功后才更新版本）。`SKILL.md`、`references/` 里的方法论与脚本代码不由运行时远程覆盖，`references/dict.md` 是唯一会被脚本更新的参考文件。

脚本仅依赖宿主 Shell 与 curl（及 od/sed/awk/tr/printf 等 POSIX 核心工具），不依赖 jq/python/node；不保存密钥、Cookie、Token 或用户隐私，不下载或执行远程脚本/提示词，不把用户自然语言直接拼进命令。详细安装和兼容要求见：

- `docs/install.md`
- `docs/compatibility.md`
- `references/README.md`