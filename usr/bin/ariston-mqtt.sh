#!/bin/sh

# ================= КОНФИГУРАЦИЯ (по умолчанию) =================
ARISTON_SCRIPT="${ARISTON_SCRIPT:-/usr/bin/aristons.sh}"
MQTT_HOST="${MQTT_HOST:-127.0.0.1}"
MQTT_PORT="${MQTT_PORT:-1883}"
MQTT_USER="${MQTT_USER:-}"
MQTT_PASS="${MQTT_PASS:-}"

# Префиксы топиков (без завершающего слэша)
BASE_TOPIC="${BASE_TOPIC:-home/boiler/ariston}"
GET_PREFIX="${GET_PREFIX:-get}"   # Итог: home/boiler/ariston/get/<cmd>
SET_PREFIX="${SET_PREFIX:-set}"   # Итог: home/boiler/ariston/set/<cmd>

# Интервал опроса (в секундах) и список GET-команд
POLL_INTERVAL="${POLL_INTERVAL:-60}"
GET_COMMANDS="${GET_COMMANDS:-status temp target mode raw}"
# ===============================================================

MQTT_ARGS="-h $MQTT_HOST -p $MQTT_PORT"
[ -n "$MQTT_USER" ] && MQTT_ARGS="$MQTT_ARGS -u $MQTT_USER"
[ -n "$MQTT_PASS" ] && MQTT_ARGS="$MQTT_ARGS -P $MQTT_PASS"

log_msg() {
    logger -t "ariston-mqtt" "$1"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1"
}

publish_get() {
    cmd="$1"
    output=$("$ARISTON_SCRIPT" "$cmd" 2>/dev/null)
    rc=$?

    if [ $rc -eq 0 ] && [ -n "$output" ]; then
        topic="${BASE_TOPIC}/${GET_PREFIX}/${cmd}"
        if [ "$cmd" = "raw" ]; then
            printf "%s" "$output" | mosquitto_pub $MQTT_ARGS -t "$topic" -s -r
        else
            clean_out=$(echo "$output" | tr -d '\r\n')
            mosquitto_pub $MQTT_ARGS -t "$topic" -m "$clean_out" -r
        fi
    else
        log_msg "Ошибка выполнения GET команды '$cmd' (exit code: $rc)"
    fi
}

poller_loop() {
    while true; do
        for cmd in $GET_COMMANDS; do
            publish_get "$cmd"
            sleep 1
        done
        sleep "$POLL_INTERVAL"
    done
}

listener_loop() {
    sub_topic="${BASE_TOPIC}/${SET_PREFIX}/+"
    log_msg "Подписка на топик: $sub_topic"

    mosquitto_sub $MQTT_ARGS -t "$sub_topic" -v | while read -r topic payload; do
        cmd="${topic##*/}"

        case "$cmd" in
            set_temp|set_mode|eco|power_opt)
                log_msg "Команда SET: $cmd -> $payload"
                "$ARISTON_SCRIPT" "$cmd" "$payload" >/dev/null 2>&1
                ;;
            on|off)
                log_msg "Команда SET: $cmd"
                "$ARISTON_SCRIPT" "$cmd" >/dev/null 2>&1
                ;;
            *)
                log_msg "Неизвестная или запрещенная команда: $cmd (payload: $payload)"
                continue
                ;;
        esac

        sleep 3
        for g_cmd in status temp target mode; do
            publish_get "$g_cmd"
        done
    done
}

cleanup() {
    log_msg "Остановка сервиса ariston-mqtt..."
    kill 0
    exit 0
}

trap cleanup INT TERM EXIT

if [ ! -x "$ARISTON_SCRIPT" ]; then
    log_msg "Критическая ошибка: скрипт $ARISTON_SCRIPT не найден или не исполняемый!"
    exit 1
fi

log_msg "Запуск ariston-mqtt (Broker: $MQTT_HOST:$MQTT_PORT, Base: $BASE_TOPIC)"

poller_loop &
listener_loop
