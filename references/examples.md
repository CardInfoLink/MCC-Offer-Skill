# MCC-Offer-Skill API 技术示例

开发者参考，不在运行链路中（AI 运行时不读本文件）。示例中的商户名称、链接等为模拟数据，真实内容由服务端返回。

## 基础信息

- **Base URL**：`https://offercent.ipay.so`（安装包 `scripts/client.conf` 的出厂默认值）
- **Content-Type**：`application/json`
- **请求头**（`call` 自动附加）：`X-Skill-Client-Id`（客户端ID）、`X-Skill-Config-Version`（本地配置版本）

## 响应协议

所有业务接口返回五段文本，分隔符 `=.=`，后两段允许换行：

```text
状态码=.=版本号或N=.=ClientID或N=.=字典Markdown或N=.=业务Markdown
```

版本号和请求头里的本地版本不一致（含本地为空）时，第 2 段为服务端当前版本、第 4 段为完整字典；一致时两段都是 `N`。第 3 段只有服务端颁发了新 ClientID 时才不是 `N`。

响应头 `X-Skill-Query-Cache-Id`（结果还能翻页时有）：`call` 在输出末尾追加 `QueryCacheId:xxx`。

---

## 示例 1：查询（意图标签）

```
POST {BASE_URL}/api/offer/query
```

```json
{"intentTags":[{"tagName":"温泉度假","matchScore":85}],"filters":{"regions":["香港"]}}
```

响应（本地版本已是最新）：

```text
S000000=.=N=.=N=.=N=.=我为您找到很多适合您的 Offer，先给您推荐可能最符合您喜好的部分：

### 【香港山泉度假酒店】香港温泉酒店万事达专享礼遇
<!-- id:507f1f77bcf86cd799439012 -->
- **简介**：使用万事达信用卡预订香港温泉酒店，可享住宿折扣及亲子温泉体验。
- **参与方式**：[查看权益](https://offercent.ipay.so/offer/go/507f1f77bcf86cd799439012?client=507f1f77bcf86cd799439011)

还有更多相关的 Offer，想要再看看吗？
```

`call` 的输出（响应头带 `X-Skill-Query-Cache-Id: cache_507f1f77bcf86cd799439013`）：

```text
我为您找到很多适合您的 Offer，先给您推荐可能最符合您喜好的部分：

### 【香港山泉度假酒店】香港温泉酒店万事达专享礼遇
<!-- id:507f1f77bcf86cd799439012 -->
- **简介**：使用万事达信用卡预订香港温泉酒店，可享住宿折扣及亲子温泉体验。
- **参与方式**：[查看权益](https://offercent.ipay.so/offer/go/507f1f77bcf86cd799439012?client=507f1f77bcf86cd799439011)

还有更多相关的 Offer，想要再看看吗？

QueryCacheId:cache_507f1f77bcf86cd799439013
```

## 示例 2：查询（查询词）

```json
{"searchInfo":"星巴克","filters":null}
```

## 示例 3：首次调用，带回新版本和字典

本地版本落后时（第 2 段为新版本，第 4 段为完整字典）：

```text
S000000=.=plan-261102=.=N=.=# 标签
旅游出行：出行、旅行、度假相关的泛类权益
# 银行
ABC：中国农业银行、农行=.=### 【星巴克】买一送一
<!-- id:507f1f77bcf86cd799439014 -->
- **参与方式**：[查看权益](https://offercent.ipay.so/offer/go/507f1f77bcf86cd799439014)
```

`call` 把第 4 段整体写入 `references/dict.md`、再把 `plan-261102` 写入 `LOCAL_CONFIG_VERSION`，输出只有第 5 段。

## 示例 4：分页

```
POST {BASE_URL}/api/offer/more
```

```json
{"queryCacheId":"cache_507f1f77bcf86cd799439013","page":2,"intentTags":[{"tagName":"温泉度假","matchScore":85}],"filters":{"regions":["香港"]},"baseOfferId":""}
```

## 示例 5：相似推荐

```
POST {BASE_URL}/api/offer/recommend
```

```json
{"baseOfferId":"507f1f77bcf86cd799439012"}
```

## 示例 6：详情

```
GET {BASE_URL}/api/offer/detail/507f1f77bcf86cd799439012
```

## 示例 7：失败

状态码非 `S000000` 时第 5 段为服务端写好的失败文言，`call` 照常输出并以退出码 `14` 结束：

```text
F000000=.=N=.=N=.=N=.=未找到该权益。
```
