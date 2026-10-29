# 安装与激活

1. 将仓库根目录作为 Skill 包安装到平台规定的 Skill 目录，不要只复制 `sub-skills/` 或 `scripts/`。
2. 保留随版本发布的 `scripts/` 和 `sub-skills/`；运行时不会从服务端下载或覆盖它们的方法论与代码。
3. Skill 首次进入时按宿主环境固定脚本套件（POSIX `.sh` / Windows PowerShell `.ps1`），本会话不切换。
4. **开箱即用，无需会话开始的强制初始化**：`scripts/dict.txt` 与 `scripts/client.conf`（含出厂配置版本）随安装包提供，首次查询可直接进行。
5. 业务请求用 `call`（场景名 + 入参），URL、客户端ID、版本号等请求头由脚本自动组装；客户端ID为空时 `call` 首次调用本地生成并回写 `scripts/client.conf`。服务端地址取自 `scripts/client.conf` 的 `API_BASE_URL`。
6. 读取结果：优先读 `call` 标准输出 `RESPONSE_BODY=` 之后的正文；为空或解析失败时回退读 `RESPONSE_FILE`（`scripts/data/<场景>.response`）。固定响应文件覆盖式写入，无需清理。
7. `EXIT_CODE` 非 0 或顶层 `code` 非 `S000000`（详情 `F080104` 除外）时停止当前链路，不编造权益结果。
8. **配置同步按需、用户主动触发**：当 `call` 标准输出出现 `HAS_NEW_VERSION=true`、或用户明确要求"同步/更新"时，运行 `sync.sh` / `sync.ps1`（零参数）更新本地字典与版本号。不同步不影响查询，仅部分新权益可能匹配不到。

`scripts/client.conf` 随 Skill 默认提供，是脚本私有状态文件。不要在仓库或同步文本中放入 API 密钥、Cookie、Bearer Token 或个人信息。
