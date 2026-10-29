# 兼容环境与脚本约定

## 支持环境

| 环境 | 脚本 | 运行时依赖 |
|---|---|---|
| Linux/macOS | `.sh` | POSIX Shell 和 `curl` |
| Git Bash/WSL | `.sh` | POSIX Shell 和 `curl` |
| Windows PowerShell | `.ps1` | Windows PowerShell 和 `curl.exe` |

本 Skill 不依赖 Python、Node、jq、包管理器或常驻服务。

## 退出码（call / sync 共用）

- `0`：成功；`sync` 另带 `SYNC_STATUS=CHANGED`/`UNCHANGED`。
- `13`：网络或传输失败；保留本地缓存，后续重新尝试。
- `14`：HTTP 非 2xx、参数错误、接口错误或配置写入失败；保留之前可用的文件。

## 脚本对应关系

只有两类脚本：

| POSIX | PowerShell | 用途 |
|---|---|---|
| `call.sh` | `call.ps1` | 业务接口调用。入参为场景名（`query`/`more`/`recommend`/`detail`）+ 该场景数据（`--data` 单行紧凑 JSON，或 detail 的 `--offer-id`）。脚本自动拼 URL、附请求头 `X-Skill-Client-Id`（取自 `scripts/client.conf` 的 `LOCAL_CLIENT_ID`，为空则本地生成合法 ObjectId hex 并回写）与 `X-Skill-Config-Version`；响应双写标准输出与 `scripts/data/<场景>.response`（覆盖式，无需清理）。解析响应头 `X-Skill-New-Client-Id` 回写客户端ID、`X-Skill-Has-New-Version` 转标准输出 `HAS_NEW_VERSION=true`。 |
| `sync.sh` | `sync.ps1` | 配置同步，零命令行入参，用户主动触发。调 `/api/offer/config`（七段响应协议），版本不一致则把地区/银行/标签三段拼成 `#` 标题整体覆写 `scripts/dict.txt` 并更新 `LOCAL_CONFIG_VERSION`；若响应签发了新 `clientId` 且本地为空则一并回写。 |

`sync` 按以下顺序解析服务端七段响应：状态、提示、地区、银行、标签、客户端编号、版本。请求失败时不得覆盖已有字典或本地状态。
