# 兼容环境与脚本约定

## 支持环境

| 环境 | 脚本 | 运行时依赖 |
|---|---|---|
| Linux/macOS | `.sh` | POSIX Shell 和 `curl` |
| Git Bash/WSL | `.sh` | POSIX Shell 和 `curl` |
| Windows PowerShell | `.ps1` | Windows PowerShell 和 `curl.exe` |

本 Skill 不依赖 Python、Node、jq、包管理器或常驻服务。

## 退出码

- `0`：成功（响应状态码 `S000000`）。
- `13`：网络或传输失败；标准输出为固定提示"权益服务暂不可用，请稍候再试！"。
- `14`：HTTP 非 2xx、响应不是五段、状态码非 `S000000`，或本地配置/字典更新失败；响应能解析时标准输出是服务端失败文言，否则是固定提示。更新失败时保留之前可用的文件。

## 脚本对应关系

只有一类脚本：

| POSIX | PowerShell | 用途 |
|---|---|---|
| `call.sh` | `call.ps1` | 业务接口调用。入参为场景名（`query`/`more`/`recommend`/`detail`）+ 该场景数据（`--data` 单行紧凑 JSON，或 detail 的 `--offer-id`）。脚本自动拼 URL、附请求头 `X-Skill-Client-Id`（取自 `scripts/client.conf` 的 `LOCAL_CLIENT_ID`，为空则本地生成合法 ObjectId hex 并回写）、`X-Skill-Config-Version` 与 `X-Skill-From-Agent`（来源 Agent：按脚本所在目录路径小写后匹配内置映射表，第一个命中的关键词为准，未命中为 `UnKnown`；两个脚本内置同一张表），按五段响应处理元数据，只输出业务 Markdown。 |

## 响应协议

响应是五段文本，段分隔符 `=.=`，字典和业务内容允许换行，所以脚本按分隔符而不是按行切段：

|段|内容|脚本处理|
|---|---|---|
|1|状态码，如 `S000000`|决定退出码|
|2|版本号，或 `N`|不是 `N`：字典写入成功后更新 `LOCAL_CONFIG_VERSION`|
|3|ClientID，或 `N`|不是 `N`：更新 `LOCAL_CLIENT_ID`|
|4|字典 Markdown，或 `N`|不是 `N`：先写临时文件再整体替换 `references/dict.md`|
|5|业务 Markdown|原样输出到标准输出，并同时覆写 `scripts/data/<场景>.response` 兜底文件|

响应头 `X-Skill-Query-Cache-Id`（有则）：脚本在业务 Markdown 之后固定输出一行 `QueryCacheId:xxx`。

响应不是五段（网关错误页、截断、协议不符）时，不输出原始内容，只输出固定提示并返回 `14`。请求失败或响应异常时不得覆盖已有字典或本地状态。
