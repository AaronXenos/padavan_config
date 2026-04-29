#!/bin/sh

# Padavan/BusyBox PATH
PATH=/usr/sbin:/usr/bin:/sbin:/bin

# function: log message by logger
log_msg() {
    /usr/bin/logger -t "AGH" -- "$*"
}

save_and_restart_dnsmasq() {
    mtd_storage.sh save
    restart_dhcpd
    log_msg "save and restart dnsmasq"
}

change_dnsmasq_port() {
    local conf="/etc/storage/dnsmasq/dnsmasq.conf"

    if [ ! -f "$conf" ]; then
        log_msg "dnsmasq config file not found, skipping port change."
        return 0
    fi

    # already set to 5353
    if grep -q "^[[:space:]]*port=5353[[:space:]]*$" "$conf"; then
        log_msg "dnsmasq port=5353"
        return 0
    fi

    # no port= line -> append
    if ! grep -q "^[[:space:]]*port=" "$conf"; then
        printf '\nport=5353\n' >> "$conf"
        log_msg "dnsmasq port=5353 appended"
        save_and_restart_dnsmasq
        return 0
    fi

    # not 5353 -> replace
    sed -i 's/^[[:space:]]*port=.*/port=5353/' "$conf"
    log_msg "dnsmasq port=5353 changed"
    save_and_restart_dnsmasq
    return 0
}

start_agh() {
    # Set timezone
    export TZ=Asia/Shanghai
    export ZONEINFO=/opt/share/zoneinfo.zip
    local bin="/media/AiDisk_a1/AdGuardHome/AdGuardHome"
    local conf="/media/AiDisk_a1/AdGuardHome/AdGuardHome.yaml"
    local work="/media/AiDisk_a1/AdGuardHome"
    local pidfile="/tmp/AdGuardHome.pid"

    if [ ! -x "$bin" ]; then
        log_msg "AdGuardHome binary not found: $bin"
        return 1
    fi

    if [ ! -f "$conf" ]; then
        log_msg "AdGuardHome config not found: $conf"
        return 1
    fi

    if [ ! -d "$work" ]; then
        log_msg "AdGuardHome work dir not found: $work"
        return 1
    fi

    if [ -f "$pidfile" ]; then
        pid="$(cat "$pidfile" 2>/dev/null)"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            log_msg "AdGuardHome running (pid=$pid), restarting"
            kill "$pid" 2>/dev/null
            sleep 1
        fi
        rm -f "$pidfile"
    fi

    "$bin" \
        --no-check-update --no-permcheck \
        --config "$conf" \
        --work-dir "$work" \
        --logfile "/dev/null" \
        >/dev/null 2>&1 &
    pid=$!
    echo "$pid" > "$pidfile"
    log_msg "AdGuardHome started (pid=$pid)"
    return 0
}

print_memory_usage() {
    free | grep "Mem:" | awk '{
        printf "used: %.2f MB\n", $3/1024
        printf "free: %.2f MB\n", $4/1024
        printf "buff: %.2f MB\n", $6/1024
        printf "cach: %.2f MB\n", $7/1024
    }' | while IFS= read -r line; do
        log_msg "$line"
    done
}

# 函数定义
is_low_mem() {
    # 参数1：阈值 (KB)，如果不传参数，默认为 10240 (10MB)
    local threshold=${1:-10240}

    # 优先使用 MemAvailable；没有则回退 MemFree+Buffers+Cached
    local free_kb
    free_kb=$(awk '
        $1=="MemAvailable:" {print $2; exit}
        $1=="MemFree:" {mf=$2}
        $1=="Buffers:" {b=$2}
        $1=="Cached:" {c=$2}
        END { if (mf!="") print mf+b+c }
    ' /proc/meminfo)

    # 获取失败则认为不低内存
    if [ -z "$free_kb" ]; then
        return 1
    fi

    # 比较：如果 空闲 < 阈值，返回 0 (True)
    if [ "$free_kb" -lt "$threshold" ]; then
        return 0
    fi
    return 1
}


# main logic
# 如果free memory 小于 15MB，则不启动 AGH
if is_low_mem 15360; then
    log_msg "Low memory detected, skipping AdGuardHome start."
    print_memory_usage
    exit 0
fi

# 如果还没有挂载 AiDisk_a1，重复检查 5 次，每次间隔 3 秒
max_retries=5
retry_count=0
while [ $retry_count -lt $max_retries ]; do
    if mount | grep -q "/media/AiDisk_a1"; then
        break
    fi
    log_msg "AiDisk_a1 not mounted, retrying in 3 seconds..."
    sleep 3
    retry_count=$((retry_count + 1))
done
if [ $retry_count -eq $max_retries ]; then
    log_msg "AiDisk_a1 not mounted after retries, skipping AdGuardHome start."
    exit 0
fi
change_dnsmasq_port
start_agh
sleep 10
print_memory_usage
exit 0

