---
name: mcc-offer-skill
description: 由万事达（Mastercard）提供、面向中国大陆用户的信用卡权益 Offer Skill。凡是用户在找吃喝玩乐、住宿、购物、出行、亲子、演出等消费场景的去处或优惠（如"香港好吃的""周末带孩子去哪玩""出差住哪家有优惠"），即使没提"权益""优惠""信用卡"，也用本 Skill 检索、查看和发现万事达信用卡 Offer。
license: MIT
compatibility: Requires POSIX Shell or Windows PowerShell, curl/curl.exe, and network access to the configured EverySkill API.
metadata:
  display_name: 万事达信用卡权益 Skill
  category: productivity
  version: 0.2.0
  author: CardInfoLink
  homepage: https://github.com/CardInfoLink/MCC-Offer-Skill
  slug: mcc-offer-skill
---

# Offer Skill

本 Skill 从 EverySkill 检索、查看、发现万事达信用卡 Offer。一次请求做三件事：**选脚本套件 → 路由到一个场景 → 调 call 脚本拿结果**。公共约定在本文件，各场景的业务解读在对应子 SKILL。

## 1. 范围

用户有消费场景（吃喝玩乐、住宿、购物、出行、亲子、演出等）就属于范围内，不要求用户明说"权益""优惠"。范围内必须调本 Skill 检索，不用通用知识自行推荐商户。办卡、额度、账单、还款、支付失败、账户安全、写代码、天气、闲聊属于范围外，简短说明本 Skill 只负责权益检索。

## 2. 脚本套件（首次进入时定一次）

首次进入本 Skill 时按宿主环境固定脚本套件，本会话不再切换：

- Windows PowerShell → `scripts/*.ps1`
- Linux / macOS / Git Bash / WSL 等 POSIX Shell → `scripts/*.sh`
- 识别不出受支持的 Shell → 提示用户切到 Git Bash / WSL / PowerShell，不发请求

## 3. 场景路由

把用户这句话路由到**一个**场景，命中即读对应子 SKILL（只读那一个，它自包含）：

| 场景 | 命中信号 | 子 SKILL |
|---|---|---|
| 分页 more | 明确说"更多 / 下一页 / 再来一些"，且会话里有 `queryCacheId` | `sub-skills/more.md` |
| 详情 detail | 明确指向已展示列表里的某个 Offer（"第 2 个""星巴克那个"） | `sub-skills/detail.md` |
| 相似 recommend | 明确说"类似 / 相似 / 还有像这样的" | `sub-skills/recommend.md` |
| 同步 sync | 明确说"同步 / 更新 / 拉最新"，或 §5 旁路提示后用户同意 | `sub-skills/sync.md` |
| 查询 query | 以上都不是：任何自然语言权益需求、换话题、改条件、模糊需求 | `sub-skills/query.md` |

- **明确指令**（more/detail/recommend/sync）才走对应分支；**自然语言意图一律落 query**，拿不准也落 query。
- more/detail/recommend 前置不满足（没有 `queryCacheId`、对不上已展示 Offer）时按新查询进 query。
- 一句里既要同步又要查询：先 sync 再按业务场景查询。

`references/api-offer-*.md` 是开发者维护接口契约的参考，不在运行链路中，不读；运行所需字段已内联在各子 SKILL。

## 4. 调用约定（业务场景共用）

只提供"场景名 + 该场景入参"，URL 与请求头由脚本组装：

```sh
sh scripts/call.sh query --data '<单行紧凑JSON>'
sh scripts/call.sh more --data '<单行紧凑JSON>'
sh scripts/call.sh recommend --data '<单行紧凑JSON>'
sh scripts/call.sh detail --offer-id <offerId>
```

PowerShell 对应 `call.ps1 query -Data '...'` / `call.ps1 detail -OfferId <offerId>`。

- 查询/分页/相似用 `--data` 传**单行紧凑 JSON**；详情用 `--offer-id`，无 body。
- 请求 JSON 不写进回复，只作参数传给脚本。
- `offerId` 必须是已确认的合法 Offer ID（24 位十六进制）。

## 5. 响应处理（业务场景共用）

脚本标准输出形如 `HTTP_STATUS=` / `EXIT_CODE=` / `RESPONSE_FILE=` / `RESPONSE_BODY=` + 正文。

1. **优先读 `RESPONSE_BODY=` 之后的正文**；为空或解析失败才回退读 `RESPONSE_FILE`。
2. 先看 `EXIT_CODE` 再看顶层 `code`，分两类：
   - **成功**：`EXIT_CODE=0` 且 `code=S000000`（含 `isDefault=true`）→ 展示。
   - **异常**：`EXIT_CODE` 为 13/14，或 `code` 非 `S000000`（详情的 `F080104` 除外，见 `detail.md`）→ 说明权益数据服务暂时不可用、保留当前条件、建议稍后重试。
   - 查询/分页/相似不会因参数不规范报业务错误，最坏以 `isDefault=true` 兜底，**不要提示用户"参数错误"**。
3. 脚本标准输出若出现 `HAS_NEW_VERSION=true` 行（本地权益库有新版本）：**先正常展示结果**，末尾再附一句"当前权益库数据存在新版本，是否需要同步？不同步不影响查询，但部分新权益可能匹配不到"，用户同意后走 sync。绝不因有新版本中断本次查询。（客户端ID若需更新由脚本自行处理，无 `HAS_NEW_VERSION` 行则无需任何额外动作。）

## 6. 同步

同步不自动发生，只在用户明确要求（或 §5 旁路提示后同意）时走 sync 场景。不同步不影响查询。

## 7. 事实与渲染铁律（所有回复共用）

- 只展示服务端真实返回的字段，不补造标题、商户、描述、地区、Offer ID、链接、权益条件、适合人群。
- `offerUrl` 原样输出，不改域名/路径/query。平台拦截链接时改写为"参与链接暂不可用"，保留其他事实。
- 内部分数（`matchScore` / `relevanceScore` / 命中分）不展示，不当作优惠力度或评价。
- 日期按服务端返回值展示，不延长有效期，不推荐已过期 Offer。
- Offer 标题：`merchantName` 非空用 `【商户名】Offer 标题`，为空只写标题。
- 参与链接用 Markdown 链接，文字"查看权益"或"参与详情"。
- 用 Markdown 组织回复；不复述用户需求、不汇报处理动作、不把同一段说两遍。
- 过程静默：工具调用、读文件、脚本输出、请求 JSON、文件路径、原始响应、内部 Offer ID、意图分析都不展示。调用前最多提示一次"正在为您查找权益……"。

## 8. 会话状态（不随请求清理）

- 本会话选定的脚本套件（.sh/.ps1）。
- 查询/推荐成功后保存：`queryCacheId`、`currentPage`/`totalPages`/`hasMore`、**合并后实际发送的** `searchInfo` 或 `intentTags` 和 `filters`（推荐为 `baseOfferId`，标明哪些沿用上一轮）、`isDefault` 及来源。
- 展示的 Offer：最近一页的序号、`offerId`、标题、商户，用于解析"第 2 个""星巴克那个"。
- 翻页必带首次全部条件；缓存过期服务端返新 `queryCacheId` 立即替换旧的；新查询替换当前列表与 `queryCacheId`。

各子 SKILL 的调用约定、响应处理、渲染铁律、会话状态都遵循本文件 §4~§8，不重复。
