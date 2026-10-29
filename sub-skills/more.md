# 分页

处理"更多 / 下一页 / 再来一些"。调用约定、响应处理、渲染铁律、会话状态见 `SKILL.md` §4~§8。本场景只用会话里保存的首次条件，不重新解析需求。

## 流程

1. 从会话取 `queryCacheId`，目标页 = `currentPage + 1`。
2. 带上首次全部条件：查询场景带原来的 `searchInfo` 或 `intentTags` 和 `filters`，推荐场景带 `baseOfferId`；用不到的字段传空。不能只传 `queryCacheId` 和 `page`。
3. 按 `SKILL.md` §4 调 `call more --data '<含 queryCacheId/page/原始条件的 JSON>'`。
4. 按 §5 判定响应，并用响应里的 `queryCacheId`/`currentPage`/`totalPages`/`hasMore` 更新会话状态。

请求 JSON 示例：

```json
{"queryCacheId":"cache_123","page":2,"intentTags":[{"tagName":"温泉度假","matchScore":85}],"filters":{"regions":["香港"]},"baseOfferId":""}
```

响应分支：

| 响应 | 做法 |
|---|---|
| 正常下一页（`isDefault=false`，页号相符） | 按列表展示；`hasMore=true` 结尾问是否继续 |
| 缓存过期重新匹配（请求 `page>1` 却返回 `currentPage=1`） | 当作第 1 页展示，换用新 `queryCacheId`；不让用户重新描述需求、不提页号 |
| `isDefault=true`（没有更多了） | 说明没有更多符合条件的权益、展示参考推荐；不再提供"更多"，会话 `hasMore` 置 `false` |

列表字段取值同查询：每项取 `title`、`merchantName`、`description`、`offerUrl`，每页最多 5 条，不重排。

## 不允许

- 不传 `pageSize`；不继续用已被替换的旧 `queryCacheId`；不因缓存过期提示用户重新开始。
- 不把用户后说的新条件混进分页：分页冻结首次条件，新条件走新的 query。
- 会话里没有 `queryCacheId` 时不调本接口，回到 query。
