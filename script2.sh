#!/usr/bin/env bash
# Мониторинг Linux. Отчёты сохраняются в каталоге, из которого вызван START.
set -euo pipefail
export LC_ALL=C

if [[ $# != 1 || ! ${1:-} =~ ^(START|STOP|STATUS)$ ]]; then
    echo "Использование: $0 START|STOP|STATUS" >&2
    exit 1
fi

script=$(realpath -- "$0")
pid_file="${script}.pid"
header='timestamp;all_memory;free_memory;%memory_used;%cpu_used;%disk_used;load_average_1m'

read_cpu() {
    local user nice system idle iowait irq softirq steal
    # Первая строка содержит суммарные счётчики времени всех ядер.
    # Время guest уже учтено в user и nice.
    read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
    cpu_idle=$((idle + iowait))
    cpu_total=$((user + nice + system + cpu_idle + irq + softirq + steal))
}

write_report() {
    local previous_total=$cpu_total previous_idle=$cpu_idle
    local cpu memory disk load timestamp file
    read_cpu
    cpu=$(awk -v total="$((cpu_total - previous_total))" \
              -v idle="$((cpu_idle - previous_idle))" 'BEGIN {
        printf "%.2f", (total > 0 ? 100 * (total - idle) / total : 0)
    }')

    # Объёмы в КиБ. В занятую память входит и системный кеш.
    memory=$(awk '
        /^MemTotal:/ { total = $2 }
        /^MemFree:/  { free = $2 }
        END { printf "%s;%s;%.2f", total, free, 100 * (total - free) / total }
    ' /proc/meminfo)
    disk=$(df -P / | awk 'NR == 2 { print $5 + 0 }')
    read -r load _ < /proc/loadavg

    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    file="system_report_${timestamp%% *}.csv"
    if [[ ! -s "$file" ]]; then
        echo "$header" >> "$file"
    fi
    echo "$timestamp;$memory;$cpu;$disk;$load" >> "$file"
}

monitor() {
    # wait прерывается по SIGTERM, поэтому STOP не ждёт окончания 10 минут.
    local timer=''
    trap 'if [[ -n "$timer" ]]; then kill "$timer" 2>/dev/null || true; fi; exit 0' TERM
    while true; do
        sleep 600 9>&- &
        timer=$!
        wait "$timer"
        timer=''
        write_report
    done
}

# Блокировка 8 упорядочивает команды, а 9 удерживается всё время работы монитора.
exec 8<"$script"
flock 8
exec 9<>"$pid_file"
pid=''
if ! flock -n 9; then
    read -r pid < "$pid_file"
    # Перед отправкой сигнала проверяем, что процесс держит наш PID-файл.
    if [[ ! $pid =~ ^[1-9][0-9]*$ || ! /proc/$pid/fd/9 -ef "$pid_file" ]]; then
        echo "Не удалось подтвердить PID монитора." >&2
        exit 1
    fi
fi

case "$1" in
    START)
        if [[ -n $pid ]]; then
            echo "Монитор уже запущен. PID: $pid"
            exit 0
        fi
        # Открываем журнал до запуска, чтобы сразу заметить ошибку доступа.
        exec 7>>system_monitor.log
        # Первый замер ЦП за секунду, последующие между записями отчёта.
        read_cpu
        sleep 1
        write_report
        trap '' HUP
        monitor 8<&- </dev/null >/dev/null 2>&7 7>&- &
        pid=$!
        echo "$pid" > "$pid_file"
        echo "Монитор запущен. PID: $pid"
        ;;
    STATUS)
        if [[ -n $pid ]]; then
            echo "Монитор запущен. PID: $pid"
        else
            echo "Монитор не запущен."
        fi
        ;;
    STOP)
        if [[ -z $pid ]]; then
            echo "Монитор не запущен."
            exit 0
        fi
        kill -TERM "$pid"
        if ! flock -w 5 9; then
            echo "Монитор не завершился за 5 секунд. PID: $pid" >&2
            exit 1
        fi
        : > "$pid_file"
        echo "Монитор остановлен. PID: $pid"
        ;;
esac
