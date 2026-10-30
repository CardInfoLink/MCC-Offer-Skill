# 变更记录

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
