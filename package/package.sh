#!/bin/sh
# MCC-Offer-Skill 打包脚本（POSIX sh，macOS / Linux / Git Bash 可用）
# 行为与 package/package.ps1 保持一致：
#   1. 按 SKILL.md 重新生成 .claude-plugin / .cursor-plugin
#   2. 生成 dist/{workbuddy,doubaowork,xiaping,skillhub,clawhub}/mcc-offer-skill 及同目录下的 mcc-offer-skill.zip
#   2b. 生成豆包标准协议插件包 dist/doubaoplugin/<plugin-name>/{plugin.json,skills,com.doubao} 及同名 zip
#   3. 出厂化 client.txt、清理 scripts/data 运行时文件、强制 .sh 为 LF
# 用法：sh package/package.sh

set -eu

SOURCE_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PACKAGE_DIR="${SOURCE_ROOT}/dist"
SKILL_MD="${SOURCE_ROOT}/SKILL.md"

fail() { printf 'ERROR=%s\n' "$1" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 工具函数
# ---------------------------------------------------------------------------

# 读取 SKILL.md frontmatter 中某个键的值（顶层或 metadata 下均可）。
# 只用 POSIX awk 语法，兼容 macOS 自带 awk；先去掉 CR，兼容 CRLF 源文件。
fm_value() {
  tr -d '\r' < "$2" | awk -v key="$1" '
    /^---[[:space:]]*$/ { fm++; if (fm == 2) exit; next }
    fm == 1 {
      k = key ":"
      line = $0
      sub(/^[[:space:]]+/, "", line)
      if (index(line, k) == 1) {
        v = substr(line, length(k) + 1)
        sub(/^[[:space:]]+/, "", v)
        sub(/[[:space:]]+$/, "", v)
        print v
        exit
      }
    }
  '
}

# 输出 SKILL.md 正文（第二个 --- 之后的全部内容，正文里再出现的 --- 原样保留）。
fm_body() {
  tr -d '\r' < "$1" | awk '
    fm < 2 && /^---[[:space:]]*$/ { fm++; next }
    fm >= 2 { print }
  '
}

# JSON 字符串转义：反斜杠、双引号。
json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

# 把文本写入文件，末尾不追加换行（与 package.ps1 的 WriteAllText 一致）。
write_text() {
  printf '%s' "$2" > "$1"
}

# 去掉文件中的 CR，强制 LF。
to_lf() {
  tr -d '\r' < "$1" > "$1.lf.tmp" && mv "$1.lf.tmp" "$1"
}

# set_from_plat SCRIPTS_DIR PLAT：改写目标包内 call.sh / call.ps1 顶部的发布平台常量（只改这一行；call.ps1 的 BOM 原样保留）
set_from_plat() {
  sed "s/^FROM_PLAT='[^']*'/FROM_PLAT='$2'/" "$1/call.sh" > "$1/call.sh.tmp" && mv "$1/call.sh.tmp" "$1/call.sh"
  sed "s/^\\\$FromPlat = '[^']*'/\\\$FromPlat = '$2'/" "$1/call.ps1" > "$1/call.ps1.tmp" && mv "$1/call.ps1.tmp" "$1/call.ps1"
}

# ---------------------------------------------------------------------------
# 读取元数据
# ---------------------------------------------------------------------------

[ -f "$SKILL_MD" ] || fail "MISSING_SKILL.md"

NAME_ID=$(fm_value name "$SKILL_MD")
DISPLAY_NAME=$(fm_value display_name "$SKILL_MD")
VERSION=$(fm_value version "$SKILL_MD")
DESCRIPTION=$(fm_value description "$SKILL_MD")
LICENSE_VAL=$(fm_value license "$SKILL_MD")
AUTHOR=$(fm_value author "$SKILL_MD")
HOMEPAGE=$(fm_value homepage "$SKILL_MD")
CATEGORY=$(fm_value category "$SKILL_MD")
DISPLAY_NAME_EN=$(fm_value display_name_en "$SKILL_MD")
DESCRIPTION_EN=$(fm_value description_en "$SKILL_MD")
# 以下字段由源数据派生，源 SKILL.md 不再重复登记
SLUG="$NAME_ID"                # slug = name（ClawHub 要求 name 与目录名一致）
DESCRIPTION_ZH="$DESCRIPTION"  # WorkBuddy 的 description_zh 与 description 相同
SUMMARY="$DESCRIPTION"         # SkillHub 的 summary 与 description 相同
ALLOWED_TOOLS=$(fm_value allowed-tools "$SKILL_MD")
REQUIRES_BINS=$(fm_value requires_bins "$SKILL_MD")
REQUIRES_ANY_BINS=$(fm_value requires_any_bins "$SKILL_MD")

[ -n "$NAME_ID" ] || fail "MISSING_name"
[ -n "$VERSION" ] || fail "MISSING_version"
[ -n "$DESCRIPTION" ] || fail "MISSING_description"
# WorkBuddy 技能市场元数据全部必填
[ -n "$DISPLAY_NAME" ] || fail "MISSING_display_name"
[ -n "$DISPLAY_NAME_EN" ] || fail "MISSING_display_name_en"
[ -n "$DESCRIPTION_ZH" ] || fail "MISSING_description_zh"
[ -n "$DESCRIPTION_EN" ] || fail "MISSING_description_en"
[ -n "$AUTHOR" ] || fail "MISSING_author"
# ClawHub 工具权限与运行依赖
[ -n "$ALLOWED_TOOLS" ] || fail "MISSING_allowed-tools"
[ -n "$REQUIRES_BINS" ] || fail "MISSING_requires_bins"
[ -n "$REQUIRES_ANY_BINS" ] || fail "MISSING_requires_any_bins"

ICON=$(fm_value icon "$SKILL_MD")
PRIVACY_POLICY_URL=$(fm_value privacyPolicyUrl "$SKILL_MD")
# 豆包插件（doubaoplugin）专用：展示简介与商店合规声明
# display_description 非必填，未单独提供时直接沿用 description 原文（不另行撰写）
DISPLAY_DESCRIPTION=$(fm_value display_description "$SKILL_MD")
[ -n "$DISPLAY_DESCRIPTION" ] || DISPLAY_DESCRIPTION="$DESCRIPTION"
IS_MINOR_INCLUDED=$(fm_value isMinorIncluded "$SKILL_MD")

[ -n "$DISPLAY_NAME" ] || DISPLAY_NAME="$NAME_ID"
[ -n "$LICENSE_VAL" ] || LICENSE_VAL="MIT"

REPOSITORY="https://github.com/CardInfoLink/MCC-Offer-Skill"

E_SLUG=$(json_escape "$SLUG")
E_VERSION=$(json_escape "$VERSION")
E_DESC=$(json_escape "$DESCRIPTION")
E_AUTHOR=$(json_escape "$AUTHOR")
E_HOMEPAGE=$(json_escape "$HOMEPAGE")
E_CATEGORY=$(json_escape "$CATEGORY")
E_LICENSE=$(json_escape "$LICENSE_VAL")
E_DISPLAY=$(json_escape "$DISPLAY_NAME")
E_REPO=$(json_escape "$REPOSITORY")

# Cursor 描述：去掉形如「（如……）」的举例括号
CURSOR_DESC=$DESCRIPTION
while :; do
  case "$CURSOR_DESC" in
    *"（如"*)
      pre=${CURSOR_DESC%%"（如"*}
      rest=${CURSOR_DESC#*"（如"}
      case "$rest" in
        *"）"*) post=${rest#*"）"} ;;
        *) break ;;
      esac
      CURSOR_DESC="${pre}${post}"
      ;;
    *) break ;;
  esac
done
CURSOR_DESC=$(printf '%s' "$CURSOR_DESC" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
E_CURSOR_DESC=$(json_escape "$CURSOR_DESC")

# ---------------------------------------------------------------------------
# 重新生成 .claude-plugin / .cursor-plugin
# ---------------------------------------------------------------------------

CLAUDE_DIR="${SOURCE_ROOT}/.claude-plugin"
CURSOR_DIR="${SOURCE_ROOT}/.cursor-plugin"
rm -rf "$CLAUDE_DIR" "$CURSOR_DIR"
mkdir -p "$CLAUDE_DIR" "$CURSOR_DIR"

# 键后两个空格，与 package.ps1（ConvertTo-Json）输出保持字节一致，避免无意义 diff。
CONTENT=$(cat <<EOF
{
  "name":  "${E_SLUG}",
  "version":  "${E_VERSION}",
  "description":  "${E_DESC}",
  "author":  {
    "name":  "${E_AUTHOR}"
  },
  "homepage":  "${E_HOMEPAGE}",
  "repository":  "${E_REPO}",
  "license":  "${E_LICENSE}",
  "keywords":  [
    "agent-skills",
    "mastercard",
    "credit-card",
    "offers"
  ]
}
EOF
)
write_text "${CLAUDE_DIR}/plugin.json" "$CONTENT"

CONTENT=$(cat <<EOF
{
  "name":  "${E_SLUG}-marketplace",
  "description":  "${E_DISPLAY} 插件目录。",
  "owner":  {
    "name":  "${E_AUTHOR}"
  },
  "plugins":  [
    {
      "name":  "${E_SLUG}",
      "description":  "${E_DESC}",
      "author":  {
        "name":  "${E_AUTHOR}"
      },
      "category":  "${E_CATEGORY}",
      "source":  ".",
      "strict":  false,
      "homepage":  "${E_HOMEPAGE}"
    }
  ]
}
EOF
)
write_text "${CLAUDE_DIR}/marketplace.json" "$CONTENT"

CONTENT=$(cat <<EOF
{
  "name":  "${E_SLUG}",
  "description":  "${E_CURSOR_DESC}",
  "version":  "${E_VERSION}",
  "author":  {
    "name":  "${E_AUTHOR}"
  },
  "homepage":  "${E_HOMEPAGE}",
  "repository":  "${E_REPO}",
  "license":  "${E_LICENSE}",
  "keywords":  [
    "agent-skills",
    "mastercard",
    "credit-card",
    "offers"
  ]
}
EOF
)
write_text "${CURSOR_DIR}/plugin.json" "$CONTENT"

CONTENT=$(cat <<EOF
{
  "name":  "${E_SLUG}-marketplace",
  "owner":  {
    "name":  "${E_AUTHOR}"
  },
  "plugins":  [
    {
      "name":  "${E_SLUG}",
      "source":  ".",
      "description":  "${E_CURSOR_DESC}",
      "version":  "${E_VERSION}",
      "author":  {
        "name":  "${E_AUTHOR}"
      },
      "homepage":  "${E_HOMEPAGE}",
      "repository":  "${E_REPO}",
      "license":  "${E_LICENSE}",
      "keywords":  [
        "agent-skills",
        "mastercard",
        "credit-card",
        "offers"
      ]
    }
  ]
}
EOF
)
write_text "${CURSOR_DIR}/marketplace.json" "$CONTENT"

# ---------------------------------------------------------------------------
# 生成 workbuddy / doubaowork 两个生产包
# ---------------------------------------------------------------------------

# 压缩：优先 zip；没有时（如 Git Bash）依次回退到 bsdtar、python。
# 约定：在待打包目录内执行，参数为输出 zip 的绝对路径，压缩 scripts / references / SKILL.md，
# zip 内路径统一为正斜杠。
ZIP_TOOL=""
if command -v zip >/dev/null 2>&1; then
  ZIP_TOOL="zip"
elif command -v tar >/dev/null 2>&1 && tar --version 2>/dev/null | grep -qi 'bsdtar'; then
  ZIP_TOOL="bsdtar"
elif command -v python3 >/dev/null 2>&1; then
  ZIP_TOOL="python3"
elif command -v python >/dev/null 2>&1; then
  ZIP_TOOL="python"
elif [ -x /c/Windows/System32/tar.exe ]; then
  ZIP_TOOL="wintar"
else
  fail "no_zip_tool_found(install_zip_or_python)"
fi

# 用法：make_zip 输出zip 条目...（条目为目录或文件，相对当前目录）
make_zip() {
  _out=$1
  shift
  case "$ZIP_TOOL" in
    zip)
      zip -r -q -X "$_out" "$@"
      ;;
    bsdtar)
      tar -a -c -f "$_out" "$@"
      ;;
    wintar)
      /c/Windows/System32/tar.exe -a -c -f "$_out" "$@"
      ;;
    python3|python)
      "$ZIP_TOOL" - "$_out" "$@" <<'PYEOF'
import os, sys, zipfile
out = sys.argv[1]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
    for top in sys.argv[2:]:
        if os.path.isdir(top):
            for root, _dirs, files in os.walk(top):
                for name in sorted(files):
                    path = os.path.join(root, name)
                    zf.write(path, path.replace(os.sep, "/"))
        else:
            zf.write(top, top)
PYEOF
      ;;
  esac
}

mkdir -p "$PACKAGE_DIR"

for PLATFORM in workbuddy doubaowork xiaping skillhub clawhub; do
  # 新布局：PACKAGE_DIR/{平台}/mcc-offer-skill 与 PACKAGE_DIR/{平台}/mcc-offer-skill.zip
  PLATFORM_DIR="${PACKAGE_DIR}/${PLATFORM}"
  TARGET_DIR="${PLATFORM_DIR}/mcc-offer-skill"
  ZIP_PATH="${PLATFORM_DIR}/mcc-offer-skill.zip"

  # 清空旧平台目录（含旧目录和旧 zip），避免混入残留文件
  rm -rf "${PLATFORM_DIR:?}"
  mkdir -p "$TARGET_DIR"

  # 复制生产文件：scripts、references、SKILL.md
  [ -d "${SOURCE_ROOT}/scripts" ] || fail "MISSING_scripts_dir"
  [ -d "${SOURCE_ROOT}/references" ] || fail "MISSING_references_dir"
  cp -R "${SOURCE_ROOT}/scripts" "${TARGET_DIR}/scripts"
  cp -R "${SOURCE_ROOT}/references" "${TARGET_DIR}/references"
  # 豆包：icon 等资源放在 assets，需随包交付
  if [ "$PLATFORM" = "doubaowork" ]; then
    [ -d "${SOURCE_ROOT}/assets" ] || fail "MISSING_assets_dir"
    cp -R "${SOURCE_ROOT}/assets" "${TARGET_DIR}/assets"
    # assets/README.md 只是源仓库的目录说明，不随包交付
    rm -f "${TARGET_DIR}/assets/README.md"
  fi

  # ===== 出厂化 client.txt（调用会改写源目录里的这个文件，不能带进安装包）=====
  CONF="${TARGET_DIR}/scripts/client.txt"
  if [ -f "$CONF" ]; then
    to_lf "$CONF"
    # 客户端ID由用户首次调用时本地生成，安装包里必须为空
    sed 's/^LOCAL_CLIENT_ID=.*$/LOCAL_CLIENT_ID=/' "$CONF" > "${CONF}.tmp" && mv "${CONF}.tmp" "$CONF"
  fi

  # 发布平台常量改写为本平台取值（平台标识即发布平台取值）
  set_from_plat "${TARGET_DIR}/scripts" "$PLATFORM"

  # 清理 data 目录中的运行时文件（仅保留 .gitkeep 和 readme.md）
  DATA_DIR="${TARGET_DIR}/scripts/data"
  if [ -d "$DATA_DIR" ]; then
    find "$DATA_DIR" -type f ! -name '.gitkeep' ! -name 'readme.md' -exec rm -f {} +
  fi

  # 清理系统杂项文件
  find "$TARGET_DIR" -type f \( -name '.DS_Store' -o -name 'Thumbs.db' \) -exec rm -f {} +

  # ===== 强制 .sh 使用 LF（源工作区若被 autocrlf 转成 CRLF，macOS/Linux 上 sh 会报错）=====
  find "$TARGET_DIR" -type f -name '*.sh' | while IFS= read -r SH_FILE; do
    to_lf "$SH_FILE"
    chmod 755 "$SH_FILE"
  done

  # ===== SKILL.md 处理 =====
  OUT_SKILL="${TARGET_DIR}/SKILL.md"
  [ "$PLATFORM" = "xiaping" ] && OUT_SKILL="${TARGET_DIR}/skill.md"
  if [ "$PLATFORM" = "xiaping" ]; then
    # 虾评：frontmatter 只保留 name / description / version，正文原样保留
    {
      printf '%s\n' '---'
      printf '%s\n' "name: ${SLUG}"
      printf '%s\n' "description: \"${E_DESC}\""
      printf '%s\n' "version: \"${E_VERSION}\""
      printf '%s\n' '---'
      fm_body "$SKILL_MD"
    } > "$OUT_SKILL"
  elif [ "$PLATFORM" = "skillhub" ]; then
    # SkillHub：frontmatter 为 name / description（通用必填）+ slug / displayName / version / summary / license，正文原样保留
    {
      printf '%s\n' '---'
      printf '%s\n' "name: ${SLUG}"
      printf '%s\n' "description: \"${E_DESC}\""
      printf '%s\n' "slug: ${SLUG}"
      printf '%s\n' "displayName: \"${E_DISPLAY}\""
      printf '%s\n' "version: \"${E_VERSION}\""
      printf '%s\n' "summary: \"$(json_escape "$SUMMARY")\""
      printf '%s\n' "license: ${LICENSE_VAL}"
      printf '%s\n' '---'
      fm_body "$SKILL_MD"
    } > "$OUT_SKILL"
  elif [ "$PLATFORM" = "clawhub" ]; then
    # ClawHub：name / description / version / allowed-tools + metadata.openclaw 运行依赖声明；
    # 平台强制 MIT-0，不写 license；slug、显示名、分类在平台提交时填写。正文原样保留
    {
      printf '%s\n' '---'
      printf '%s\n' "name: ${SLUG}"
      printf '%s\n' "description: \"${E_DESC}\""
      printf '%s\n' "version: \"${E_VERSION}\""
      printf '%s\n' "allowed-tools: \"$(json_escape "$ALLOWED_TOOLS")\""
      printf '%s\n' 'metadata:'
      printf '%s\n' '  openclaw:'
      printf '%s\n' '    requires:'
      printf '%s\n' "      bins: [${REQUIRES_BINS}]"
      printf '%s\n' "      anyBins: [${REQUIRES_ANY_BINS}]"
      printf '%s\n' "    homepage: ${HOMEPAGE}"
      printf '%s\n' '---'
      fm_body "$SKILL_MD"
    } > "$OUT_SKILL"
  elif [ "$PLATFORM" = "workbuddy" ]; then
    # WorkBuddy：做 frontmatter 映射
    {
      printf '%s\n' '---'
      # WorkBuddy 技能市场元数据：字段与顺序按市场要求
      printf '%s\n' "name: ${SLUG}"
      printf '%s\n' "display_name: \"${E_DISPLAY}\""
      printf '%s\n' "display_name_en: \"$(json_escape "$DISPLAY_NAME_EN")\""
      printf '%s\n' "description: \"${E_DESC}\""
      printf '%s\n' "description_zh: \"$(json_escape "$DESCRIPTION_ZH")\""
      printf '%s\n' "description_en: \"$(json_escape "$DESCRIPTION_EN")\""
      printf '%s\n' "version: ${VERSION}"
      printf '%s\n' "author: \"${E_AUTHOR}\""
      printf '%s\n' '---'
      fm_body "$SKILL_MD"
    } > "$OUT_SKILL"
  else
    # DouBaoWork：按《技能开发规范》只保留 name / description / metadata(display_name, icon, privacyPolicyUrl)，正文原样保留
    {
      printf '%s\n' '---'
      printf '%s\n' "name: ${SLUG}"
      printf '%s\n' "description: \"${E_DESC}\""
      printf '%s\n' 'metadata:'
      printf '%s\n' "  display_name: \"${E_DISPLAY}\""
      printf '%s\n' "  icon: \"$(json_escape "$ICON")\""
      printf '%s\n' "  privacyPolicyUrl: \"$(json_escape "$PRIVACY_POLICY_URL")\""
      printf '%s\n' '---'
      fm_body "$SKILL_MD"
    } > "$OUT_SKILL"
  fi

  # ===== 打包生产 ZIP（平铺：scripts / references / SKILL.md，路径使用正斜杠）=====
  ZIP_ITEMS="scripts references SKILL.md"
  [ "$PLATFORM" = "doubaowork" ] && ZIP_ITEMS="scripts references assets SKILL.md"
  [ "$PLATFORM" = "xiaping" ] && ZIP_ITEMS="scripts references skill.md"
  (
    cd "$TARGET_DIR"
    # shellcheck disable=SC2086
    make_zip "$ZIP_PATH" $ZIP_ITEMS
  )

  case "$PLATFORM" in
    workbuddy) LABEL="WorkBuddy" ;;
    xiaping) LABEL="XiaPing" ;;
    skillhub) LABEL="SkillHub" ;;
    clawhub) LABEL="ClawHub" ;;
    *) LABEL="DouBaoWork" ;;
  esac
  printf '%s\n' "${LABEL} PRODUCTION PACKAGE: ${PLATFORM}/mcc-offer-skill.zip"
done

# ===========================================================================
# 豆包标准协议插件包（doubaoplugin）
#   - 数据源仍只有仓库根 SKILL.md：plugin.json 与 skills/<name>/SKILL.md 全部由它派生
#   - 「插件包」与「技能包」结构不同，故单独一段，不复用上面的循环，也不改动
#     workbuddy / doubaowork / xiaping / skillhub / clawhub 的任何产物
#   - 产物：dist/doubaoplugin/<plugin-name>/ 与 dist/doubaoplugin/<plugin-name>.zip
# ===========================================================================

# plugin 与 skill 名称分属不同命名空间：包标识加 -plugin 后缀
PLUGIN_NAME="${SLUG}-plugin"
# 插件内业务 Skill 的标识名。mcc-offer-skill 已被历史技能记录占用且平台不支持释放，
# 故插件内改用 <name>-doubao；显示名与正文不变，不影响其他平台。
PLUGIN_SKILL_NAME="${SLUG}-doubao"
PLUGIN_PLATFORM_DIR="${PACKAGE_DIR}/doubaoplugin"
PLUGIN_DIR="${PLUGIN_PLATFORM_DIR}/${PLUGIN_NAME}"
PLUGIN_SKILL_DIR="${PLUGIN_DIR}/skills/${PLUGIN_SKILL_NAME}"
PLUGIN_ZIP="${PLUGIN_PLATFORM_DIR}/${PLUGIN_NAME}.zip"

# 商店提审必填项与取值校验：缺失即失败，不代开发者推断
[ -n "$PRIVACY_POLICY_URL" ] || fail "MISSING_privacyPolicyUrl(plugin_store_required)"
[ -n "$DISPLAY_DESCRIPTION" ] || fail "MISSING_display_description"
[ -n "$IS_MINOR_INCLUDED" ] || fail "MISSING_isMinorIncluded(plugin_store_required)"
IS_MINOR_NORMALIZED=$(printf '%s' "$IS_MINOR_INCLUDED" | tr -d '"' | tr 'A-Z' 'a-z')
case "$IS_MINOR_NORMALIZED" in
  true|false) IS_MINOR_INCLUDED="$IS_MINOR_NORMALIZED" ;;
  *) fail "INVALID_isMinorIncluded(expect true|false)" ;;
esac

rm -rf "${PLUGIN_PLATFORM_DIR:?}"
mkdir -p "$PLUGIN_SKILL_DIR" "${PLUGIN_DIR}/com.doubao/assets"

# 业务 Skill 的全部运行文件放在 skills/<name>/ 下（插件协议要求，不能留在包根）
cp -R "${SOURCE_ROOT}/scripts" "${PLUGIN_SKILL_DIR}/scripts"
cp -R "${SOURCE_ROOT}/references" "${PLUGIN_SKILL_DIR}/references"
cp -R "${SOURCE_ROOT}/assets" "${PLUGIN_SKILL_DIR}/assets"
rm -f "${PLUGIN_SKILL_DIR}/assets/README.md"
# Plugin 级图标按协议放在包根 com.doubao/assets/，与 Skill 图标同源
cp "${SOURCE_ROOT}/assets/icon.png" "${PLUGIN_DIR}/com.doubao/assets/icon.png"

# 出厂化 client.txt（与其它平台一致：安装包内不得带本机生成的客户端ID）
PLUGIN_CONF="${PLUGIN_SKILL_DIR}/scripts/client.txt"
if [ -f "$PLUGIN_CONF" ]; then
  to_lf "$PLUGIN_CONF"
  sed 's/^LOCAL_CLIENT_ID=.*$/LOCAL_CLIENT_ID=/' "$PLUGIN_CONF" > "${PLUGIN_CONF}.tmp" && mv "${PLUGIN_CONF}.tmp" "$PLUGIN_CONF"
fi

# 发布平台常量：豆包插件包与豆包技能包同记 doubaowork
set_from_plat "${PLUGIN_SKILL_DIR}/scripts" doubaowork

# 清理 data 目录中的运行时文件
PLUGIN_DATA="${PLUGIN_SKILL_DIR}/scripts/data"
if [ -d "$PLUGIN_DATA" ]; then
  find "$PLUGIN_DATA" -type f ! -name '.gitkeep' ! -name 'readme.md' -exec rm -f {} +
fi

# 强制 .sh 使用 LF
find "$PLUGIN_SKILL_DIR" -type f -name '*.sh' | while IFS= read -r SH_FILE; do
  to_lf "$SH_FILE"
  chmod 755 "$SH_FILE"
done

# 清理系统杂项文件
find "$PLUGIN_DIR" -type f \( -name '.DS_Store' -o -name 'Thumbs.db' \) -exec rm -f {} +

# ----- plugin.json：全部字段来自统一数据源 -----
E_PLUGIN_NAME=$(json_escape "$PLUGIN_NAME")
E_PLUGIN_DESC=$(json_escape "$DESCRIPTION")
E_PLUGIN_DISPLAY=$(json_escape "$DISPLAY_NAME")
E_PLUGIN_DISPLAY_EN=$(json_escape "$DISPLAY_NAME_EN")
E_PLUGIN_DISPLAY_DESC=$(json_escape "$DISPLAY_DESCRIPTION")
E_PLUGIN_PRIVACY=$(json_escape "$PRIVACY_POLICY_URL")

CONTENT=$(cat <<EOF
{
  "name":  "${E_PLUGIN_NAME}",
  "version":  "${VERSION}",
  "description":  "${E_PLUGIN_DESC}",
  "extensions":  {
    "com.doubao":  {
      "displayName":  {
        "zh":  "${E_PLUGIN_DISPLAY}",
        "en":  "${E_PLUGIN_DISPLAY_EN}"
      },
      "displayDescription":  {
        "zh":  "${E_PLUGIN_DISPLAY_DESC}"
      },
      "icon":  "./com.doubao/assets/icon.png",
      "privacyPolicyUrl":  "${E_PLUGIN_PRIVACY}",
      "isMinorIncluded":  "${IS_MINOR_INCLUDED}"
    }
  }
}
EOF
)
write_text "${PLUGIN_DIR}/plugin.json" "$CONTENT"

# ----- skills/<name>/SKILL.md：按插件协议裁剪 frontmatter；正文与统一数据源逐字一致 -----
# 执行边界等正文规则统一写在源 SKILL.md，这里不再按平台追加内容，避免两份正文分叉。
{
  printf '%s\n' '---'
  printf '%s\n' "name: ${PLUGIN_SKILL_NAME}"
  printf '%s\n' "description: \"$(json_escape "$DESCRIPTION")\""
  printf '%s\n' 'metadata:'
  printf '%s\n' "  display_name: \"$(json_escape "$DISPLAY_NAME")\""
  printf '%s\n' "  display_description: \"$(json_escape "$DISPLAY_DESCRIPTION")\""
  printf '%s\n' '  icon: "./assets/icon.png"'
  printf '%s\n' '---'
  fm_body "$SKILL_MD"
} > "${PLUGIN_SKILL_DIR}/SKILL.md"

# ----- 打包插件 ZIP：以 plugin.json 为包根，路径使用正斜杠 -----
(
  cd "$PLUGIN_DIR"
  make_zip "$PLUGIN_ZIP" plugin.json skills com.doubao
)

printf '%s\n' "DouBaoPlugin PRODUCTION PACKAGE: doubaoplugin/${PLUGIN_NAME}.zip"

printf '\n'
printf '%s\n' "SUMMARY:"
printf '%s\n' "NAME_ID=${NAME_ID}"
printf '%s\n' "DISPLAY_NAME=${DISPLAY_NAME}"
printf '%s\n' "VERSION=${VERSION}"
printf '%s\n' "SLUG=${SLUG}"
printf '%s\n' "CATEGORY=${CATEGORY}"
printf '%s\n' "WORKBUDDY_PRODUCTION_DIR=${PACKAGE_DIR}/workbuddy/mcc-offer-skill"
printf '%s\n' "WORKBUDDY_PRODUCTION_ZIP=${PACKAGE_DIR}/workbuddy/mcc-offer-skill.zip"
printf '%s\n' "DOUBAOWORK_PRODUCTION_DIR=${PACKAGE_DIR}/doubaowork/mcc-offer-skill"
printf '%s\n' "DOUBAOWORK_PRODUCTION_ZIP=${PACKAGE_DIR}/doubaowork/mcc-offer-skill.zip"
printf '%s\n' "XIAPING_PRODUCTION_DIR=${PACKAGE_DIR}/xiaping/mcc-offer-skill"
printf '%s\n' "XIAPING_PRODUCTION_ZIP=${PACKAGE_DIR}/xiaping/mcc-offer-skill.zip"
printf '%s\n' "SKILLHUB_PRODUCTION_DIR=${PACKAGE_DIR}/skillhub/mcc-offer-skill"
printf '%s\n' "SKILLHUB_PRODUCTION_ZIP=${PACKAGE_DIR}/skillhub/mcc-offer-skill.zip"
printf '%s\n' "CLAWHUB_PRODUCTION_DIR=${PACKAGE_DIR}/clawhub/mcc-offer-skill"
printf '%s\n' "CLAWHUB_PRODUCTION_ZIP=${PACKAGE_DIR}/clawhub/mcc-offer-skill.zip"
printf '%s\n' "DOUBAOPLUGIN_PRODUCTION_DIR=${PLUGIN_DIR}"
printf '%s\n' "DOUBAOPLUGIN_PRODUCTION_ZIP=${PLUGIN_ZIP}"
printf '%s\n' "DOUBAOPLUGIN_SKILL_DIR=${PLUGIN_SKILL_DIR}"
printf '%s\n' "CLAUDE_PLUGIN=${CLAUDE_DIR}"
printf '%s\n' "CURSOR_PLUGIN=${CURSOR_DIR}"
printf '%s\n' "PACKAGE=SUCCESS"
