---
name: mcc-offer-skill
description: 由万事达（Mastercard）提供、面向中国大陆用户的信用卡权益 Offer Skill。凡是用户在找吃喝玩乐、住宿、购物、出行、亲子、演出等消费场景的去处或优惠，即使没提"权益""优惠""信用卡"，也用本 Skill 检索、查看和发现万事达信用卡 Offer。
license: MIT
compatibility: Requires POSIX Shell or Windows PowerShell, curl/curl.exe, and network access to the configured EverySkill API.
metadata:
  display_name: 万事达信用卡权益 Skill
  category: productivity
  version: 0.4.0
  author: CardInfoLink
  homepage: https://github.com/CardInfoLink/MCC-Offer-Skill
  slug: mcc-offer-skill
---

# 万事达信用卡权益 Skill

本 Skill 从 EverySkill 检索、查看、发现万事达信用卡 Offer。

## 1. 范围

用户有消费场景（吃喝玩乐、住宿、购物、出行、亲子、演出等）就属于范围内。范围内必须调本 Skill 检索，不用通用知识自行推荐商户。办卡、额度、账单、还款、支付失败、账户安全、写代码、天气、闲聊属于范围外。

## 2. 脚本套件

首次进入本 Skill 时按宿主环境固定脚本套件，本会话不再切换：

- Windows PowerShell → `scripts/*.ps1`
- Linux / macOS / Git Bash / WSL → `scripts/*.sh`
- 无法识别 → 提示用户切到 Git Bash / WSL / PowerShell

## 3. 场景路由

把用户的消息路由到一个场景：

| 场景 | 命中信号 | 处理 |
|---|---|---|
| 查询 query | 首次提问、换话题、改条件、模糊需求 | `references/query.md` |
| 分页 more | 明确说"更多/下一页"，且会话有 `queryCacheId` | `references/more.md` |
| 详情 detail | 明确指向列表里的某个 Offer（"第 2 个""星巴克那个"） | `references/detail.md` |
| 相似 recommend | 明确说"类似/相似" | `references/recommend.md` |

**规则**：明确指令才走对应分支；自然语言意图一律落 query。前置不满足时也按新查询进 query。

## 4. 调用约定

场景实现直接调脚本：

```sh
sh scripts/call.sh query --data '<单行 JSON>'
sh scripts/call.sh more --data '<单行 JSON>'
sh scripts/call.sh recommend --data '<单行 JSON>'
sh scripts/call.sh detail --offer-id <24位16进制ID>
```

PowerShell：`call.ps1 query -Data '...'` / `detail -OfferId <ID>`。

**脚本执行策略**：直接按示例调用，无需预先检查脚本存在性或可执行性。脚本自行处理错误（网络、超时、参数校验、HTTP 非 2xx）。

## 5. 响应处理

脚本标准输出格式：`HTTP_STATUS=` / `EXIT_CODE=` / `RESPONSE_FILE=` / `RESPONSE_BODY=` + 正文。

- **成功**：`EXIT_CODE=0` 且 `code=S000000` → 展示。
- **异常**：`EXIT_CODE=13/14` 或 `code≠S000000`（detail 的 `F080104` 除外）→ 说明服务暂时不可用，保留条件，建议稍后重试。

不因参数不规范报"参数错误"；最坏兜底是 `isDefault=true` 随机推荐。

## 6. 间隙输出

工具在跑，用户看不见过程。
间隙里说一句，是接着他的话往下走，不是打卡汇报。

**说什么**
- **承接语境**：接住他刚说的那句——地方、目的、顾虑、语气，往下接。
- **带信息**：几条、覆盖哪块、条件怎么变。数字、链接、有效期取服务端返回值。
- **安抚**：慢就说慢；没结果先讲难处再讲下一步。

**怎么说**
像聊天，短句、语气词、转折都行，一句话讲完一件事。

**emoji 时机**

| 时机（按执行顺序） | emoji | 例 |
|---|---|---|
| 读完 SKILL（首轮） | 加 | `香港好吃的挺集中 🎁` |
| 读完 references → 发起 query 前 | 素 | `按餐厅和自助扫一遍，稍等` |
| query 返回、命中不错 | 加 | `扫到 5 条，还挺全 🎁` |
| query 返回、没命中 | 加 | `这次没匹配上，我放宽试试 🎁` |
| 发起 more 前 | 素 | `后面还有两页，接着翻` |
| more 返回 | 素 | `又翻出来 3 条` |
| 发起 detail 前 | 素 | `这就去翻第 2 个的细则` |
| 发起 recommend 前 | 素 | `按第 1 个找相似的` |

用 🎁 打底，场景清楚换贴题的（🍜🏨🎢）。
一轮一个，连续两轮加过第三轮素着。

列表与详情字段见 `references/query.md`、`references/detail.md`。

## 7. 文件读取优化（初期入口）

**一次性读取多个参考文件，避免串行往返**：首次进入本 Skill 时，AI 可并行读取：

```
references/query.md
references/more.md
references/detail.md
references/recommend.md
references/dict.md
```

这些文件在同一会话内不再重读。

## 8. 字典缓存策略

- **首次读取**：进会话时读 `references/dict.md`，缓存到会话状态。
- **使用**：所有场景通过会话缓存查询标签、银行、地区映射。
- **更新**：脚本根据服务端响应更新本地 dict（TODO：尚未实现），下一轮查询自动用新数据。
- **同会话无需重读**。

## 9. 会话状态

保存：脚本套件、字典缓存、`queryCacheId`、分页状态、展示的 Offer 列表（用于指代解析）。

## 10. 详见

各场景完整逻辑、条件提取、主题判定、请求/响应格式详见 `references/` 中的对应文档。
