#!/bin/sh
# Offer Skill 配置同步（POSIX）——用户主动触发（"同步/更新"场景），不在会话开始强制运行。
# 只依赖 Shell 与 curl（od/sed/awk/printf 为 POSIX 核心工具）。
#
# 流程：读 client.conf 的 LOCAL_CLIENT_ID + LOCAL_CONFIG_VERSION → 调 /api/offer/config（七段纯文本协议）
#   → 版本一致：无更新；版本不一致：把响应的 地区/银行/标签 三段拼成 # 标题 dict.txt 整体覆写，并更新 LOCAL_CONFIG_VERSION。
# 同步不留请求/响应文件；单次超时 10 秒、只试 1 次。
#
# 标准输出：
#   SYNC_STATUS=CHANGED | UNCHANGED | FAILED
#   SYNC_REASON=...        仅 FAILED 时（NETWORK / INVALID_RESPONSE / INTERFACE_ERROR）
#   CONFIG_VERSION=...     同步后的本地配置版本

EXIT_NETWORK=13
EXIT_INTERFACE=14
TIMEOUT=10

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CONF_PATH="$SCRIPT_DIR/client.conf"
DICT_PATH="$SCRIPT_DIR/dict.txt"
PLACEHOLDER=$(printf '\346\227\240')   # “无”

# ---- 读 client.conf（先清一次 BOM）----
first_bytes=$(od -An -tx1 -N3 "$CONF_PATH" 2>/dev/null | tr -d ' \n')
if [ "$first_bytes" = "efbbbf" ]; then
    sed -i '1s/^\xEF\xBB\xBF//' "$CONF_PATH" 2>/dev/null
fi
get_value() {
    awk -F= -v wanted="$1" '$1 == wanted { sub(/^[^=]*=/, ""); print; exit }' "$CONF_PATH" 2>/dev/null | tr -d '\r'
}
BASE_URL=$(get_value API_BASE_URL)
LOCAL_CLIENT_ID=$(get_value LOCAL_CLIENT_ID | tr -d ' ')
LOCAL_VERSION=$(get_value LOCAL_CONFIG_VERSION | tr -d ' ')

fail() {
    printf 'SYNC_STATUS=FAILED\n'
    printf 'SYNC_REASON=%s\n' "$1"
    printf 'CONFIG_VERSION=%s\n' "$LOCAL_VERSION"
    exit "$2"
}
[ -n "$BASE_URL" ] || fail NO_ENDPOINT "$EXIT_NETWORK"

# ---- 按分隔符取响应第 N 段（去首尾空行、回车）----
segment() {
    printf '%s\n' "$response" | awk -v RS='=[.]==[.]=' -v n="$1" 'NR == n { print; exit }' | tr -d '\r' | sed '1{/^$/d};${/^$/d}'
}
json_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

# ---- 发同步请求（现拼请求体，不落盘）----
config_url=${BASE_URL%/}/api/offer/config
request=$(printf '{"clientId":"%s","configVersion":"%s"}' "$(json_escape "$LOCAL_CLIENT_ID")" "$(json_escape "$LOCAL_VERSION")")
response=$(curl -sS -L -X POST -H 'Content-Type: application/json' --connect-timeout 5 --max-time "$TIMEOUT" --data-binary "$request" "$config_url" 2>/dev/null)
curl_exit=$?
if [ "$curl_exit" -ne 0 ] || [ -z "$response" ]; then
    fail NETWORK "$EXIT_NETWORK"
fi

# 七段校验（$(...) 吃掉末尾换行，补一个保证最后一段可数）
count=$(printf '%s\n' "$response" | awk -v RS='=[.]==[.]=' 'END { print NR }')
[ "$count" -eq 7 ] || fail INVALID_RESPONSE "$EXIT_INTERFACE"
code=$(segment 1)
[ "$code" = S000000 ] || fail INTERFACE_ERROR "$EXIT_INTERFACE"

regions=$(segment 3)
banks=$(segment 4)
tags=$(segment 5)
response_client_id=$(segment 6)
response_version=$(segment 7)

# 同步接口若签发了 clientId（第6段），且本地为空 → 回写，避免后续 call 另生成一个导致双ID/双 client 记录
if [ -n "$response_client_id" ] && [ "$response_client_id" != "$PLACEHOLDER" ] && [ -z "$LOCAL_CLIENT_ID" ]; then
    case "$response_client_id" in
        *[!0-9a-fA-F]*) ;;  # 非法 hex 不回写
        *)
            if [ "${#response_client_id}" -eq 24 ]; then
                cid_pending="$SCRIPT_DIR/.client.conf.cid.$$"
                if awk -v id="$response_client_id" '
                    /^LOCAL_CLIENT_ID=/ { print "LOCAL_CLIENT_ID=" id; found=1; next }
                    { print }
                    END { if (!found) print "LOCAL_CLIENT_ID=" id }
                ' "$CONF_PATH" > "$cid_pending" 2>/dev/null; then
                    mv -f "$cid_pending" "$CONF_PATH" 2>/dev/null || rm -f "$cid_pending"
                else
                    rm -f "$cid_pending"
                fi
            fi
            ;;
    esac
fi

# ---- 版本一致（第7段为“无”或等于本地）→ 无更新 ----
if [ -z "$response_version" ] || [ "$response_version" = "$PLACEHOLDER" ] || [ "$response_version" = "$LOCAL_VERSION" ]; then
    printf 'SYNC_STATUS=UNCHANGED\n'
    printf 'CONFIG_VERSION=%s\n' "$LOCAL_VERSION"
    exit 0
fi

# ---- 版本不一致 → 把三段拼成 # 标题 dict.txt 整体覆写（先写 pending 再换名）----
# 任一段为“无”时沿用本地该区；全部有内容时整体覆写
[ "$regions" = "$PLACEHOLDER" ] && regions=""
[ "$banks" = "$PLACEHOLDER" ] && banks=""
[ "$tags" = "$PLACEHOLDER" ] && tags=""

# 若某段为空，从现有 dict.txt 取回该区，避免覆写时丢数据
cur_section() {
    [ -f "$DICT_PATH" ] || return 0
    awk -v want="$1" '
        /^# / { sec = substr($0, 3); next }
        sec == want { print }
    ' "$DICT_PATH"
}
[ -n "$tags" ] || tags=$(cur_section 标签)
[ -n "$banks" ] || banks=$(cur_section 银行)
[ -n "$regions" ] || regions=$(cur_section 地区)

pending="$SCRIPT_DIR/.dict.txt.pending.$$"
{
    printf '# 标签\n%s\n\n' "$tags"
    printf '# 银行\n%s\n\n' "$banks"
    printf '# 地区\n%s\n' "$regions"
} > "$pending" 2>/dev/null || fail CONFIG_WRITE_FAILED "$EXIT_INTERFACE"
mv -f "$pending" "$DICT_PATH" 2>/dev/null || { rm -f "$pending"; fail CONFIG_WRITE_FAILED "$EXIT_INTERFACE"; }

# ---- 更新 client.conf 的 LOCAL_CONFIG_VERSION ----
conf_pending="$SCRIPT_DIR/.client.conf.pending.$$"
if awk -v v="$response_version" '
    /^LOCAL_CONFIG_VERSION=/ { print "LOCAL_CONFIG_VERSION=" v; found=1; next }
    { print }
    END { if (!found) print "LOCAL_CONFIG_VERSION=" v }
' "$CONF_PATH" > "$conf_pending" 2>/dev/null; then
    mv -f "$conf_pending" "$CONF_PATH" 2>/dev/null || rm -f "$conf_pending"
else
    rm -f "$conf_pending"
fi

printf 'SYNC_STATUS=CHANGED\n'
printf 'CONFIG_VERSION=%s\n' "$response_version"
exit 0
