# 相似推荐 recommend

处理"还有类似的吗"。本场景直接用已确认的 `baseOfferId`，不重新解析标签。

调用约定、响应处理见 `SKILL.md`。

## 流程

1. **定 `baseOfferId`**：优先用当前正在看的详情；否则按用户指代从最近展示列表解析（规则同 `detail.md`）。对不上就请用户选，不猜。
2. 请求体只有 `{"baseOfferId":"..."}` 或带 filters，不发 `intentTags` / `searchInfo`。按 `SKILL.md` §4 调 `call recommend --data '{"baseOfferId":"..."}'`。
3. 按 `SKILL.md` §5 判定响应；成功后保存 `queryCacheId`、当前页和 `baseOfferId`，后续"更多"转 `more.md`。

## 列表字段

展示规则同查询列表：每项取 `title`、`merchantName`、`description`、`offerUrl`，按服务端顺序展示，每页最多 5 条。`hasMore=true` 时结尾问是否继续。

`isDefault=true`（基准 Offer 已失效或无相似项）：说明找不到相似权益、以下是通用推荐，不提供"更多"。

## 约束

- 不把基准 Offer 自己放进结果（服务端已排除，不补）。
- 不自行补造相似权益。
- 不丢弃 `baseOfferId`（缓存失效后靠它重新匹配）。
