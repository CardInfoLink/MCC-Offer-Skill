# MCC Offer Skill

本仓库是 [CardInfoLink/MCC-Offer-Skill](https://github.com/CardInfoLink/MCC-Offer-Skill)，提供面向中国大陆用户的万事达信用卡权益 Offer Skill。标准 Skill 标识为 `mcc-offer-skill`。

本仓库当前为**测试版**，仅用于 Skill 发行验收，不代表生产版本发布。当前 Git 提交和默认配置面向测试环境，`scripts/client.conf` 默认使用：

```text
API_BASE_URL=https://offercent.ipay.so
```

当前不生成独立 Testing 包；WorkBuddy、DouBaoWork 的生产命名 ZIP 和 GitHub/Cursor/Claude Code 安装版本均仅用于测试验收。

## 核心结构

- `SKILL.md`：标准 Agent Skill 入口，负责范围判断、脚本套件选择、场景路由、调用/响应约定、渲染铁律和安全边界。
- `sub-skills/`：5 个自包含场景文件，各自内联该场景所需的全部内容，不二层读取公共文件。
  - `query.md`：查询词/意图标签/无主题判定、事实条件提取、请求组装与列表字段（含对本地字典 `scripts/dict.txt` 的使用）。
  - `detail.md`：Offer 详情查询与展示。
  - `recommend.md`：相似 Offer 推荐。
  - `more.md`：分页查询与会话条件复用。
  - `sync.md`：用户主动触发的配置同步。
- `references/`：开发者维护接口契约的参考资料，**不在运行链路中**（AI 不读）：`api-offer-query.md`、`api-offer-detail.md`、`api-offer-recommend.md`、`api-offer-more.md`。
- `scripts/`：POSIX Shell 和 Windows PowerShell 双实现。
  - `call.sh` / `call.ps1`：业务接口调用（查询/详情/推荐/分页）。
  - `sync.sh` / `sync.ps1`：按需的配置同步（用户主动触发，零命令行入参）。
  - `client.conf`：接口地址与本地客户端状态（脚本私有，AI 不读）。
  - `dict.txt`：标签/银行/地区纯数据字典（`#` 标题分三区）。
  - `data/req/`、`data/res/`：运行时请求/响应临时文件目录。
- `.claude-plugin/`：Claude Code 插件和 Marketplace 元数据。
- `.cursor-plugin/`：Cursor 插件和 Marketplace 元数据；根目录 `SKILL.md` 自动作为单 Skill 发现。
- `package/`：生成 WorkBuddy、DouBaoWork 测试发行 ZIP 的脚本。
- `docs/`：安装和兼容环境说明。

## 平台安装入口

### Claude Code

通过仓库根目录 `.claude-plugin/` 的 Marketplace 元数据导入 GitHub 仓库。安装后由 Claude Code 加载根目录 `SKILL.md` 及其随版本分发的脚本、子 Skill 和参考资料。

### Cursor

在 Cursor Customize 中使用 **From GitHub Repository** 导入：

```text
https://github.com/CardInfoLink/MCC-Offer-Skill
```

安装 `mcc-offer-skill` 后，进入插件详情页确认显示 `Skills 1`，再到 `Customize → Skills` 确认 Skill 可用。仓库根目录 `.cursor-plugin/marketplace.json` 的插件来源为 `.`，`.cursor-plugin/plugin.json` 不声明 `skills` 字段，由 Cursor 按根目录 `SKILL.md` 发现单个 Skill。

### OpenClaw

将仓库作为 Skill 目录安装，保留根目录 `SKILL.md`、`sub-skills/`、`scripts/` 和 `references/`。运行时按宿主环境选择 `scripts/*.sh` 或 `scripts/*.ps1`，不要调用不存在的查询脚本，也不要绕过 `call` 脚本直接请求接口。

### WorkBuddy / DouBaoWork

运行 `package/package.ps1` 或 `package/package.sh` 生成：

```text
dist/mcc-offer-skill-workbuddy.zip
dist/mcc-offer-skill-doubaowork.zip
```

两个包使用生产命名，但当前默认服务端指向测试环境，仅用于测试验收。

## 运行约定

Skill 首次进入时按宿主环境固定脚本套件（POSIX 用 `.sh`，Windows PowerShell 用 `.ps1`），本会话不切换。**不需要会话开始的强制初始化**——配置随安装包出厂即可用。

业务调用只提供"场景名 + 该场景入参"，URL、客户端ID、版本号等请求头由脚本自动组装：

POSIX/Git Bash/WSL：

```sh
sh scripts/call.sh query --data '<单行紧凑JSON>'
sh scripts/call.sh more --data '<单行紧凑JSON>'
sh scripts/call.sh recommend --data '<单行紧凑JSON>'
sh scripts/call.sh detail --offer-id <offerId>
sh scripts/sync.sh                 # 用户主动同步，无参数
```

Windows PowerShell：

```powershell
& .\scripts\call.ps1 query -Data '<单行紧凑JSON>'
& .\scripts\call.ps1 detail -OfferId <offerId>
& .\scripts\sync.ps1
```

- 业务请求必须使用 `call`，禁止 `query.ps1`/`query.sh` 之类不存在的脚本或直接调用 curl/API。
- `call` 标准输出含 `HTTP_STATUS=` / `EXIT_CODE=` / `RESPONSE_FILE=` /（可选）`HAS_NEW_VERSION=true` / `RESPONSE_BODY=` + 正文；优先读 stdout，为空再回退读 `RESPONSE_FILE`。
- `EXIT_CODE` 非 0 或顶层 `code` 非 `S000000`（详情 `F080104` 除外）时停止当前链路，不编造权益结果。
- `isDefault=true` 必须向用户说明为参考推荐、不是精确匹配。

## 配置和安全

`scripts/client.conf` 是脚本私有状态文件（AI 不读），默认提供测试服务地址，仅保留 `API_BASE_URL` / `LOCAL_CLIENT_ID` / `LOCAL_CONFIG_VERSION`。客户端ID由 `call` 首次调用时本地生成（合法 ObjectId hex）并回写；配置版本只由 `sync` 更新。字典 `scripts/dict.txt` 随安装包出厂，`sync` 时整体覆写；`SKILL.md`、`sub-skills/`、`scripts/` 的方法论与代码不由运行时远程覆盖。

脚本仅依赖宿主 Shell 与 curl（及 od/sed/tr/printf 等 POSIX 核心工具），不依赖 jq/python/node；不保存密钥、Cookie、Token 或用户隐私，不下载或执行远程脚本/提示词，不把用户自然语言直接拼进命令。详细安装和兼容要求见：

- `docs/install.md`
- `docs/compatibility.md`
- `references/README.md`
