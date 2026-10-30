#!/bin/sh
# Offer Skill 业务接口调用（POSIX）。只依赖 Shell 与 curl（od/sed/awk/printf 为 POSIX 核心工具，随系统自带）。
#
# 用法：
#   call.sh <scene> --data '<单行紧凑JSON>'      # query / more / recommend
#   call.sh detail --offer-id <offerId>          # detail（GET，无 body）
#
# <scene> 白名单：query | more | recommend | detail；未知场景直接退出。
# 接口路径、方法写死脚本内；完整 URL = client.conf 的 API_BASE_URL + 场景路径。
# 客户端ID与本地配置版本由脚本从 client.conf 读取并作为必传请求头附加，调用方不感知：
#   X-Skill-Client-Id      LOCAL_CLIENT_ID 为空时本地生成合法 ObjectId hex（/dev/urandom）并覆写 client.conf 后上送
#   X-Skill-Config-Version LOCAL_CONFIG_VERSION（只读，不改写；仅同步脚本更新）
# 响应双写：标准输出打印响应正文（RESPONSE_BODY 之后到结尾），同时覆写固定文件 scripts/data/<scene>.response。
#   调用方优先读标准输出，失败再回退读固定文件。
#
# 标准输出（KEY=VALUE + 正文）：
#   HTTP_STATUS=...        HTTP 状态码
#   EXIT_CODE=0|13|14      0=成功(2xx) / 13=网络或传输失败 / 14=HTTP 非2xx
#   RESPONSE_FILE=...      固定响应文件路径（兜底读取用）
#   RESPONSE_BODY=         其后到输出结尾为服务端响应正文
# 退出码同 EXIT_CODE。

EXIT_NETWORK=13
EXIT_HTTP=14
TIMEOUT=30
RETRIES=3

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CONF_PATH="$SCRIPT_DIR/client.conf"
DATA_DIR="$SCRIPT_DIR/data"

usage() {
    printf '%s\n' 'Usage: call.sh <query|more|recommend|detail> [--data JSON | --offer-id ID]'
}

# ---- 参数解析：第 1 个位置参数为场景名，其余为选项 ----
SCENE=$1
[ -n "$SCENE" ] && shift
DATA=""
OFFER_ID=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --data) [ "$#" -ge 2 ] || { usage >&2; exit "$EXIT_HTTP"; }; DATA=$2; shift 2 ;;
        --offer-id) [ "$#" -ge 2 ] || { usage >&2; exit "$EXIT_HTTP"; }; OFFER_ID=$2; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit "$EXIT_HTTP" ;;
    esac
done

# ---- 场景 → 路径 + 方法（白名单；未知场景直接退出，不静默兜底）----
case "$SCENE" in
    query)     METHOD=POST; PATH_TPL=/api/offer/query ;;
    more)      METHOD=POST; PATH_TPL=/api/offer/more ;;
    recommend) METHOD=POST; PATH_TPL=/api/offer/recommend ;;
    detail)    METHOD=GET;  PATH_TPL=/api/offer/detail ;;
    *) printf '%s\n' 'SCENE_UNSUPPORTED' >&2; usage >&2; exit "$EXIT_HTTP" ;;
esac

# ---- 读取 client.conf（脚本私有；先清一次 UTF-8 BOM 以防万一）----
first_bytes=$(od -An -tx1 -N3 "$CONF_PATH" 2>/dev/null | tr -d ' \n')
if [ "$first_bytes" = "efbbbf" ]; then
    sed -i '1s/^\xEF\xBB\xBF//' "$CONF_PATH" 2>/dev/null
fi
get_value() {
    awk -F= -v wanted="$1" '$1 == wanted { sub(/^[^=]*=/, ""); print; exit }' "$CONF_PATH" 2>/dev/null | tr -d '\r'
}
BASE_URL=$(get_value API_BASE_URL)
CLIENT_ID=$(get_value LOCAL_CLIENT_ID | tr -d ' ')
CONFIG_VERSION=$(get_value LOCAL_CONFIG_VERSION | tr -d '\r ')

[ -n "$BASE_URL" ] || { printf '%s\n' 'API_BASE_URL_MISSING' >&2; exit "$EXIT_HTTP"; }

# ---- 客户端ID：为空或非合法 ObjectId hex 时本地生成并覆写 client.conf ----
# 合法 = 24 位十六进制；匿名（24个0）也视为无效，重新生成
is_valid_client_id() {
    case "$1" in
        000000000000000000000000) return 1 ;;
        *[!0-9a-fA-F]*) return 1 ;;
        *) [ "${#1}" -eq 24 ] ;;
    esac
}
gen_client_id() {
    # 合法 ObjectId hex：4字节 Unix 秒级时间戳(8位hex) + 8字节强随机(16位hex)
    # 随机取自 /dev/urandom（内核设备，Shell 重定向读取，不依赖外部运行时；禁用 $RANDOM）
    ts=$(printf '%08x' "$(date +%s)")
    rnd=$(od -An -N8 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')
    # 兜底：极少数环境无 /dev/urandom 时用进程号+纳秒凑足 16 位十六进制（仍合法 ObjectId，非 $RANDOM）
    [ "${#rnd}" -eq 16 ] || rnd=$(printf '%016x' "$(( ($$ * 1000000) + $(date +%N 2>/dev/null | sed 's/[^0-9]//g; s/^0*//; s/^$/0/') ))" | cut -c1-16)
    printf '%s%s' "$ts" "$rnd"
}
persist_client_id() {
    pending="$SCRIPT_DIR/.client.conf.pending.$$"
    if awk -v id="$1" '
        /^LOCAL_CLIENT_ID=/ { print "LOCAL_CLIENT_ID=" id; found=1; next }
        { print }
        END { if (!found) print "LOCAL_CLIENT_ID=" id }
    ' "$CONF_PATH" > "$pending" 2>/dev/null; then
        mv -f "$pending" "$CONF_PATH" 2>/dev/null || rm -f "$pending"
    else
        rm -f "$pending"
    fi
}
if ! is_valid_client_id "$CLIENT_ID"; then
    CLIENT_ID=$(gen_client_id)
    persist_client_id "$CLIENT_ID"
fi

# ---- 组装 URL ----
URL=${BASE_URL%/}$PATH_TPL
if [ "$SCENE" = detail ]; then
    # offerId 必须是合法 ID（24位十六进制），再拼入 URL，不接受任意串
    case "$OFFER_ID" in
        *[!0-9a-fA-F]*|'') printf '%s\n' 'OFFER_ID_INVALID' >&2; exit "$EXIT_HTTP" ;;
    esac
    [ "${#OFFER_ID}" -eq 24 ] || { printf '%s\n' 'OFFER_ID_INVALID' >&2; exit "$EXIT_HTTP"; }
    URL="$URL/$OFFER_ID"
fi

# ---- JSON 直传的脚本侧兜底校验：拒绝裸换行等破坏性内容（query/more/recommend）----
if [ "$SCENE" != detail ] && [ -n "$DATA" ]; then
    case "$DATA" in
        *"
"*) printf '%s\n' 'DATA_CONTAINS_NEWLINE' >&2; exit "$EXIT_HTTP" ;;
    esac
fi

# ---- 发请求（固定响应文件覆盖式；临时文件收响应体与响应头）----
RESPONSE_FILE="$DATA_DIR/$SCENE.response"
mkdir -p "$DATA_DIR" 2>/dev/null || { printf '%s\n' 'DATA_DIR_CREATE_FAILED' >&2; exit "$EXIT_NETWORK"; }
TMP_ROOT=${TMPDIR:-/tmp}
TMP_RESP="$TMP_ROOT/offer-skill-$SCENE.$$"
TMP_HEAD="$TMP_ROOT/offer-skill-$SCENE.$$.h"
TMP_REQ="$TMP_ROOT/offer-skill-$SCENE.$$.q"
trap 'rm -f "$TMP_RESP" "$TMP_HEAD" "$TMP_REQ"' EXIT HUP INT TERM
# 请求体经文件传给 curl：命令行参数在部分系统（如 Windows 下的 Git Bash）会按本地代码页转码，导致中文被破坏
[ "$SCENE" = detail ] || printf '%s' "$DATA" > "$TMP_REQ"

attempt=1
http_status=000
curl_exit=1
while [ "$attempt" -le "$RETRIES" ]; do
    : > "$TMP_RESP"
    : > "$TMP_HEAD"
    if [ "$SCENE" = detail ]; then
        http_status=$(curl -sS -L -X "$METHOD" \
            -H 'Content-Type: application/json' \
            -H "X-Skill-Client-Id:$CLIENT_ID" \
            -H "X-Skill-Config-Version:$CONFIG_VERSION" \
            --connect-timeout 5 --max-time "$TIMEOUT" \
            -D "$TMP_HEAD" -o "$TMP_RESP" -w '%{http_code}' "$URL" 2>/dev/null)
    else
        http_status=$(curl -sS -L -X "$METHOD" \
            -H 'Content-Type: application/json' \
            -H "X-Skill-Client-Id:$CLIENT_ID" \
            -H "X-Skill-Config-Version:$CONFIG_VERSION" \
            --connect-timeout 5 --max-time "$TIMEOUT" \
            --data-binary "@$TMP_REQ" \
            -D "$TMP_HEAD" -o "$TMP_RESP" -w '%{http_code}' "$URL" 2>/dev/null)
    fi
    curl_exit=$?
    if [ "$curl_exit" -eq 0 ]; then
        case "$http_status" in
            2[0-9][0-9]) break ;;   # 2xx 成功
            5[0-9][0-9]) ;;         # 5xx 重试
            *) break ;;             # 其余状态码不重试
        esac
    fi
    [ "$attempt" -lt "$RETRIES" ] || break
    attempt=$((attempt + 1))
    sleep 1
done

# ---- 解析旁路响应头（成功响应才处理）：
#   X-Skill-New-Client-Id  → 回写 client.conf（服务端兜底颁发时才有；常态无，正常流程本地已生成）
#   X-Skill-Has-New-Version → 打到标准输出 HAS_NEW_VERSION=，供 AI 读后决定是否提示用户同步
# 头名大小写不敏感，先把头文件整体转小写再用 sed 取值（POSIX 核心工具，不用 grep）
new_client_id=""
has_new_version=""
if [ -s "$TMP_HEAD" ]; then
    head_lc=$(tr 'A-Z' 'a-z' < "$TMP_HEAD")
    new_client_id=$(printf '%s\n' "$head_lc" | sed -n 's/^x-skill-new-client-id:[ ]*\([0-9a-f]*\).*/\1/p' | head -n1 | tr -d '\r')
    has_new_version=$(printf '%s\n' "$head_lc" | sed -n 's/^x-skill-has-new-version:[ ]*\([a-z]*\).*/\1/p' | head -n1 | tr -d '\r')
fi
# 兜底颁发的新ID（合法24位hex）回写 client.conf，后续调用复用
case "$new_client_id" in
    *[!0-9a-f]*|'') ;;
    *) [ "${#new_client_id}" -eq 24 ] && persist_client_id "$new_client_id" ;;
esac

# ---- 判定 EXIT_CODE：Shell 内建 case，不依赖 grep（MCC-16671）----
result_code=0
if [ "$curl_exit" -ne 0 ] || [ "$http_status" = 000 ] || [ -z "$http_status" ]; then
    result_code=$EXIT_NETWORK
else
    case "$http_status" in
        2[0-9][0-9]) result_code=0 ;;
        *) result_code=$EXIT_HTTP ;;
    esac
fi

# ---- 响应双写：覆写固定文件 + 打印到标准输出 ----
# 所有 KEY=VALUE 必须在 RESPONSE_BODY 之前（RESPONSE_BODY= 之后到结尾都算正文）
cat "$TMP_RESP" > "$RESPONSE_FILE" 2>/dev/null
printf 'HTTP_STATUS=%s\n' "$http_status"
printf 'EXIT_CODE=%s\n' "$result_code"
printf 'RESPONSE_FILE=%s\n' "$RESPONSE_FILE"
[ "$has_new_version" = true ] && printf 'HAS_NEW_VERSION=true\n'
printf 'RESPONSE_BODY=\n'
cat "$TMP_RESP" 2>/dev/null

if [ "$result_code" -eq "$EXIT_NETWORK" ]; then
    printf '%s\n' 'NETWORK_REQUEST_FAILED' >&2
    exit "$EXIT_NETWORK"
fi
if [ "$result_code" -eq "$EXIT_HTTP" ]; then
    printf 'HTTP_NON_SUCCESS_%s\n' "$http_status" >&2
    exit "$EXIT_HTTP"
fi
exit 0
