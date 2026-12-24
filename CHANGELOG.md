# 变更记录

## 1.0.6 - 2026-12-24
- `call.sh` / `call.ps1`：HTTP 非 2xx 时不再解析响应、不更新 `references/dict.md` 与 `scripts/client.txt`，直接输出固定提示并以退出码 14 结束（stderr `HTTP_STATUS_<状态码>`），与退出码约定一致。

## 1.0.5 - 2026-12-24
- `SKILL.md` §10 补充“外部请求”披露：只通过 HTTPS 访问固定权益服务、不跟随重定向；说明每次请求发送的内容（查询条件、匿名客户端标识、来源 Agent、发布平台）及用途。
- `references/more.md` 明确分页前提：会话里有上一轮查询或推荐结果时才进入分页，去掉“再来一些”；说明末页后仍可调用的情形。
- `references/query.md` 发请求处补充指向 §10 的引用；`SKILL.md` §5 兜底文件改为文字描述，不再写成路径占位符。

## 1.0.4 - 2026-12-24
- 新增发布平台上送：`call.sh` / `call.ps1` 顶部常量 `FROM_PLAT` / `$FromPlat`（源仓库为 `github`），每次请求带请求头 `X-Skill-From-Plat`；打包时各平台包改写为 `clawhub`、`doubaowork`（含豆包插件包）、`skillhub`、`workbuddy`、`xiaping`。
- 来源 Agent 映射：路径关键词 `codebuddy` 的 Agent 名称由 `CodeBuddy` 改为 `WorkBuddy`。

## 1.0.3 - 2026-12-18
- 服务地址写死在 `call.sh` / `call.ps1` 顶部，`scripts/client.txt` 移除 `API_BASE_URL`，只保留客户端ID和配置版本。
- curl 只允许 HTTPS（`--proto =https`），不再跟随重定向（去掉 `-L`），请求只会发往固定服务域名。
- 源 `SKILL.md` 统一登记 `allowed-tools`（只允许执行随包的 `call.sh` / `call.ps1` 和读取技能文件）及 ClawHub 运行依赖 `requires_bins` / `requires_any_bins`，ClawHub 包从中生成。

## 1.0.2 - 2026-12-17
- 脚本私有状态文件 `scripts/client.conf` 改名为 `scripts/client.txt`（部分平台不允许 .conf 文件），内容格式不变；从旧版升级的客户端会重新生成客户端标识。

## 未发布
基于 MCC-16172 优化改造设计：业务接口改为五段文本响应，客户端大幅压缩响应处理。
- 单一脚本：移除 `sync.sh` / `sync.ps1`、同步场景（`references/sync.md`）、`scripts/dict.txt`；字典改为 `references/dict.md`，版本、字典、客户端ID 随业务调用按需更新。
- 响应解析：`call` 按五段（`状态码=.=版本号|N=.=ClientID|N=.=字典Markdown|N=.=业务Markdown`）解析，标准输出只有业务 Markdown；不再输出 `HTTP_STATUS`/`EXIT_CODE`/`RESPONSE_FILE`/`RESPONSE_BODY`/`HAS_NEW_VERSION`；输出内容同时覆写 `scripts/data/<场景>.response` 作为截断时的兜底读取文件；拿不到后端响应、网络异常、响应格式不对时输出固定文言"权益服务暂不可用，请稍候再试！"。
- 翻页凭据：响应头 `X-Skill-Query-Cache-Id` 由 `call` 转成输出末尾一行 `QueryCacheId:xxx`，AI 记入会话、不展示给用户，`more` 带回。
- 失败处理：网络失败（13）、HTTP 非 2xx/响应格式不对/状态码非成功（14）；标准输出仍是给用户看的文字。
- Agent 侧压缩：`SKILL.md` §5 精简为"直接展示脚本输出，截断时读兜底文件"；`query.md` / `more.md` / `detail.md` / `recommend.md` 删除对响应 JSON 字段（`isDefault`/`hasMore`/`currentPage` 等）和渲染格式的约定；开场、结尾、兜底说明都由服务端写好。
- Offer ID：服务端在每个 Offer 标题行下输出注释 `<!-- id:xxx -->`，详情/相似推荐由此取 ID；`QueryCacheId` 仍走响应头，由脚本输出到末尾。
- 字典读取：进会话时读取 `references/dict.md` 保存在上下文。
- 来源 Agent：`call.sh` / `call.ps1` 按脚本所在目录路径（小写）匹配内置的 37 行映射表，第一个命中者为准，未命中为 `UnKnown`，每次请求带请求头 `X-Skill-From-Agent`。
- 固定结束语服务端化：含 Offer 的输出末尾由服务端追加以 `> ` 开头的固定结束语，SKILL 原样展示、不自行追加；`fixed` 只剩 `bank`（布尔；提及银行或卡产品为 `true`，标准卡等级不算卡产品）和 `cardBankName`，删除 `cardBank`。
- 地区编码：`filters.regions` 改为 `filters.regionCodes`，按四级编码规范只上送能分析出的最低一级；只说"中国"传 `CN`/`HK`/`MO`/`TW`，"中国大陆"只传 `CN`；字典不再下发 `# 地区`。
- 模糊检索：高意图 L3 标签无结果时服务端返回其余标签的类似结果（开场/结尾文案由服务端写好），SKILL 无需处理，原样展示。
## 0.2.0 - 2026-10-29

面向境内 Agent 运行开销的结构与调用链优化（MCC-16172）。

- 目录收敛：移除 `config/`，`client.conf`、运行时 `data/` 迁入 `scripts/`；三份字典合并为单一 `scripts/dict.txt`（`#` 标题分三区）。
- 链路一跳：公共约定（环境/脚本路由、调用与响应约定、渲染铁律、会话状态）上移 `SKILL.md`；`sub-skills/` 重组为 5 个自包含场景文件（query/detail/recommend/more/sync），删除 `common.md`、`result.md`；`references/` 移出运行链路（仅作开发者参考）。
- 调用简化：`call` 改为"场景名 + 入参"（query/more/recommend 直传紧凑 JSON，detail 用 `--offer-id`）；接口路径、必传请求头（客户端ID、配置版本）由脚本自动组装；移除请求 ID；响应双写（标准输出 + 固定文件 `scripts/data/<场景>.response`）。
- 客户端ID：由 `call` 首次调用时本地生成合法 ObjectId hex（取自 `/dev/urandom` / RandomNumberGenerator，禁用 `$RANDOM`）并回写；服务端仅对空/非法ID兜底颁发，经响应头 `X-Skill-New-Client-Id` 回写。
- 版本旁路：业务接口经响应头 `X-Skill-Has-New-Version` 提示本地字典有新版本，`call` 转为标准输出 `HAS_NEW_VERSION=true`，不阻断查询。
- 同步独立：取消会话开始的强制初始化；`init` 更名 `sync` 并简化为零入参的用户主动同步脚本；配置随安装包出厂即可用。
- 移除 `clean` 脚本（固定响应文件覆盖式写入，无需清理）。
- 修复 MCC-16671：`call.sh` 状态码判定去除外部 `grep`，改用 Shell 内建 `case`，满足零依赖。
- 修复：`call.sh` / `call.ps1` 请求体改经无 BOM UTF-8 临时文件交给 curl，避免 Windows 下命令行参数转码破坏中文。

## 0.1.0 - 2026-10-13

- 初始化万事达信用卡权益 Offer Skill。
- 提供标准 Agent Skills 入口和 query/detail/recommend/more 能力路由。
- 提供 POSIX Shell 与 Windows PowerShell 双端运行脚本。
- 提供配置同步、请求/响应文件留痕和事件 ID清理能力。
- 提供 EverySkill 查询、详情、相似推荐和分页接口契约。
- 提供测试环境联调脚本和多平台适配说明。
- P1 平台发行包支持 Claude Code、Cursor、OpenClaw、WorkBuddy 和 npm；GitHub 提供发布前 CI、Issue/PR 模板和 Release 说明。
