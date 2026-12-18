# 安装与激活

1. 将仓库根目录作为 Skill 包安装到平台规定的 Skill 目录，不要只复制 `scripts/` 或 `references/`。
2. 保留随版本发布的 `scripts/` 和 `references/`；运行时不会从服务端下载或覆盖它们的方法论与代码，只有 `references/dict.md` 会在服务端有新版本时被脚本整体覆写。
3. Skill 首次进入时按宿主环境固定脚本套件（POSIX `.sh` / Windows PowerShell `.ps1`），本会话不切换。
4. **开箱即用，无需初始化或同步步骤**：`references/dict.md` 与 `scripts/client.txt`（含出厂配置版本）随安装包提供，首次查询可直接进行；出厂版本落后时，首次业务调用会自动拿到新版本和字典。
5. 业务请求用 `call`（场景名 + 入参），URL、客户端ID、版本号等请求头由脚本自动组装；客户端ID为空时 `call` 首次调用本地生成并回写 `scripts/client.txt`。服务地址固定为 `https://offercent.azpromotion.com`，写死在 `call.sh` / `call.ps1` 顶部，只走 HTTPS、不跟随重定向；`scripts/client.txt` 只保存客户端ID和配置版本。
6. 读取结果：`call` 的标准输出就是要展示给用户的业务 Markdown，原样展示；末尾若有 `QueryCacheId:xxx` 行，是翻页凭据，记入会话，不展示。输出被截断或不完整时，读取 `scripts/data/<场景>.response`（与标准输出内容一致的兜底文件）。
7. 退出码非 0 时，标准输出仍是给用户看的文字（服务端失败文言，或固定提示"权益服务暂不可用，请稍候再试！"）。

`scripts/client.txt` 随 Skill 默认提供，是脚本私有状态文件。不要在仓库或同步文本中放入 API 密钥、Cookie、Bearer Token 或个人信息。
