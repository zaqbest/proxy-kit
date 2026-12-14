#!/usr/bin/env bash
#
# 拉取订阅链接，同时生成 Surge 与 Clash 配置文件到 Vendor 目录。
# 用法:
#   fetch_subscription.sh <name> <url> [-H "Key: Value"]...
#
# 输出:
#   Vendor/<name>-surge.conf
#   Vendor/<name>-clash.yml

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENDOR_DIR="${SCRIPT_DIR}/../Vendor"
TIMEOUT=20

err() { printf '[-] %s\n' "$*" >&2; }
log() { printf '[*] %s\n' "$*"; }

usage() {
    cat <<EOF
用法: $(basename "$0") <name> <url> [-H "Key: Value"]...

  name  订阅名称，用于输出文件名
  url   订阅链接
  -H    自定义 Header，可多次指定

输出到 ${VENDOR_DIR}/:
  <name>-surge.conf
  <name>-clash.yml
EOF
    exit "${1:-0}"
}

# 各格式默认 User-Agent
ua_for() {
    case "$1" in
        surge) echo "Surge/5.0 iOS" ;;
        clash) echo "clash.meta/1.18.0" ;;
    esac
}

# 校验内容是否为期望格式
is_format() {
    local file="$1" fmt="$2"
    case "$fmt" in
        surge) grep -qE '^[[:space:]]*\[Proxy\][[:space:]]*$' "$file" ;;
        clash) grep -qE '^[[:space:]]*proxies[[:space:]]*:' "$file" ;;
    esac
}

# fetch_format <fmt> <url> <out> [headers...]
fetch_format() {
    local fmt="$1" url="$2" out="$3"
    shift 3
    local tmp ua code
    tmp=$(mktemp)
    ua=$(ua_for "$fmt")

    # 自定义 Header 放在后面，同名 User-Agent 会覆盖默认值
    local -a args=(-sS -L --max-time "$TIMEOUT" -A "$ua" -H "Accept: */*" -o "$tmp" -w '%{http_code}')
    local h
    for h in ${HEADERS[@]+"${HEADERS[@]}"}; do
        args+=(-H "$h")
    done

    log "拉取 ${fmt}: ${url}"
    if ! code=$(curl "${args[@]}" "$url" 2>&1); then
        rm -f "$tmp"; err "${fmt}: 网络错误: ${code}"; return 1
    fi
    if [[ "$code" != 2?? ]]; then
        rm -f "$tmp"; err "${fmt}: HTTP ${code}"; return 1
    fi
    if ! is_format "$tmp" "$fmt"; then
        rm -f "$tmp"; err "${fmt}: 返回内容不是 ${fmt} 格式"; return 1
    fi

    mkdir -p "$(dirname "$out")"
    mv "$tmp" "$out"
    return 0
}

HEADERS=()

main() {
    local name="" url=""

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -H)
                [[ $# -ge 2 ]] || { err "-H 缺少参数"; usage 1; }
                [[ "$2" == *:* ]] || { err "非法 Header: $2（应为 'Key: Value'）"; exit 1; }
                HEADERS+=("$2"); shift 2 ;;
            -h|--help) usage 0 ;;
            -*) err "未知选项: $1"; usage 1 ;;
            *)
                if [[ -z "$name" ]]; then name="$1"
                elif [[ -z "$url" ]]; then url="$1"
                else err "多余参数: $1"; usage 1
                fi
                shift ;;
        esac
    done

    [[ -n "$name" && -n "$url" ]] || usage 1
    # 文件名中不允许路径分隔符
    [[ "$name" != */* ]] || { err "name 不能包含 /"; exit 1; }

    mkdir -p "$VENDOR_DIR"
    VENDOR_DIR="$(cd "$VENDOR_DIR" && pwd)"
    local surge_out="${VENDOR_DIR}/${name}-surge.conf"
    local clash_out="${VENDOR_DIR}/${name}-clash.yml"
    local fail=0

    local surge_ok=0 clash_ok=0
    fetch_format surge "$url" "$surge_out" && surge_ok=1 || fail=1
    fetch_format clash "$url" "$clash_out" && clash_ok=1 || fail=1

    echo "----------------------------------------"
    [[ $surge_ok -eq 1 ]] && echo "Surge: ${surge_out}"
    [[ $clash_ok -eq 1 ]] && echo "Clash: ${clash_out}"

    if [[ $fail -ne 0 ]]; then
        err "部分格式拉取失败"
        exit 1
    fi
}

main "$@"
