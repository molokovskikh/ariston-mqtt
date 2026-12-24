#!/bin/sh

# ================= НАСТРОЙКИ =================
ARISTON_USER="johnsymbol97@gmail.com"
ARISTON_PASS="KBaN(@n;=*3^ETI85"
PLANT_TYPE="medPlantData"

CACHE_DIR="/tmp/ariston_cache"
TOKEN_FILE="$CACHE_DIR/token"
GW_FILE="$CACHE_DIR/gw_id"


BASE_URL="https://www.ariston-net.remotethermo.com/api/v2"
UA="Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36"

REQUEST_MAX_TIME=25
CURL_OPTS="-m $REQUEST_MAX_TIME -s "
#CURL_OPTS="-m $REQUEST_MAX_TIME -vvv "

mkdir -p "$CACHE_DIR"

# ================= ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ =================

json_val() {
    key="$1"
    awk -v k="\"$key\"" '
    {
        pos = index($0, k)
        if (pos > 0) {
            s = substr($0, pos + length(k))
            sub(/^[[:space:]]*:[[:space:]]*/, "", s)
            if (substr(s, 1, 1) == "\"") {
                s = substr(s, 2)
                sub(/".*$/, "", s)
            } else {
                sub(/[,}].*$/, "", s)
            }
            print s
            exit
        }
    }'
}

login() {
    resp=$(curl ${CURL_OPTS} -X POST "$BASE_URL/accounts/login" \
        -H "Content-Type: application/json" \
        -H "User-Agent: $UA" \
        -d "{\"usr\":\"$ARISTON_USER\",\"pwd\":\"$ARISTON_PASS\",\"rememberMe\":\"true\"}")

    token=$(printf '%s' "$resp" | json_val "token")
    if [ -z "$token" ]; then
        echo "ERROR: Auth failed. Response: $resp" >&2
        return 1
    fi
    printf '%s' "$token" > "$TOKEN_FILE"

    plants=$(curl ${CURL_OPTS} -X GET "$BASE_URL/velis/plants" \
        -H "ar.authToken: $token" \
        -H "User-Agent: $UA")

    gw=$(printf '%s' "$plants" | json_val "gw")
    if [ -z "$gw" ]; then
        echo "ERROR: Gateway ID (gw) not found. Response: $plants" >&2
        return 1
    fi
    printf '%s' "$gw" > "$GW_FILE"
    return 0
}

api_req() {
    method="$1"
    endpoint="$2"
    data="$3"

    if [ ! -f "$TOKEN_FILE" ] || [ ! -f "$GW_FILE" ]; then
        login || return 1
    fi

    token=$(cat "$TOKEN_FILE")
    gw=$(cat "$GW_FILE")
    url="$BASE_URL/velis/$PLANT_TYPE/$gw$endpoint"

    if [ "$method" = "GET" ]; then
        raw=$(curl ${CURL_OPTS} -w "\n%{http_code}" -X GET "$url" \
            -H "ar.authToken: $token" \
            -H "User-Agent: $UA")
    else
        raw=$(curl ${CURL_OPTS} -w "\n%{http_code}" -X POST "$url" \
            -H "ar.authToken: $token" \
            -H "Content-Type: application/json" \
            -H "User-Agent: $UA" \
            -d "$data")
    fi

    http_code=$(printf '%s\n' "$raw" | tail -n 1)
    body=$(printf '%s\n' "$raw" | sed '$d')

    if [ "$http_code" = "401" ] || [ "$http_code" = "403" ]  || [ "$http_code" = "405" ]; then
        login || return 1
        token=$(cat "$TOKEN_FILE")
        gw=$(cat "$GW_FILE")
        url="$BASE_URL/velis/$PLANT_TYPE/$gw$endpoint"

        if [ "$method" = "GET" ]; then
            raw=$(curl ${CURL_OPTS} -w "\n%{http_code}" -X GET "$url" \
                -H "ar.authToken: $token" \
                -H "User-Agent: $UA")
        else
            raw=$(curl ${CURL_OPTS} -w "\n%{http_code}" -X POST "$url" \
                -H "ar.authToken: $token" \
                -H "Content-Type: application/json" \
                -H "User-Agent: $UA" \
                -d "$data")
        fi
        http_code=$(printf '%s\n' "$raw" | tail -n 1)
        body=$(printf '%s\n' "$raw" | sed '$d')
    fi

    if [ "$http_code" -lt 200 ] || [ "$http_code" -ge 300 ]; then
        echo "ERROR: HTTP $http_code -> $body" >&2
        return 1
    fi

    printf '%s' "$body"
    return 0
}

# ================= ОСНОВНЫЕ КОМАНДЫ =================

cmd_status() {
    json=$(api_req "GET" "") || exit 1

    power=$(printf '%s' "$json" | json_val "on")
    mode=$(printf '%s' "$json" | json_val "mode")
    temp=$(printf '%s' "$json" | json_val "temp")
    req_temp=$(printf '%s' "$json" | json_val "reqTemp")
    proc_temp=$(printf '%s' "$json" | json_val "procReqTemp")
    heat_req=$(printf '%s' "$json" | json_val "heatReq")
    eco=$(printf '%s' "$json" | json_val "eco")
    pwr_opt=$(printf '%s' "$json" | json_val "pwrOpt")
    anti_leg=$(printf '%s' "$json" | json_val "antiLeg")
    showers=$(printf '%s' "$json" | json_val "avShw")
    rem_time=$(printf '%s' "$json" | json_val "rmTm")

    case "$mode" in
        1) mode_name="manual" ;;
        2) mode_name="program" ;;
        5) mode_name="night" ;;
        9) mode_name="boost" ;;
        *) mode_name="unknown($mode)" ;;
    esac

    echo "power=$power"
    echo "mode=$mode"
    echo "mode_name=$mode_name"
    echo "temp=$temp"
    echo "req_temp=$req_temp"
    echo "proc_temp=$proc_temp"
    echo "heating=$heat_req"
    echo "eco=$eco"
    echo "power_opt=$pwr_opt"
    echo "anti_leg=$anti_leg"
    echo "showers=$showers"
    echo "rem_time=$rem_time"
}

cmd_get_temp() {
    json=$(api_req "GET" "") || exit 1
    printf '%s\n' "$json" | json_val "temp"
}

cmd_get_target() {
    json=$(api_req "GET" "") || exit 1
    printf '%s\n' "$json" | json_val "reqTemp"
}

cmd_get_mode() {
    json=$(api_req "GET" "") || exit 1
    mode=$(printf '%s' "$json" | json_val "mode")
    eco=$(printf '%s' "$json" | json_val "eco")
    pwr_opt=$(printf '%s' "$json" | json_val "pwrOpt")
    echo "mode=$mode eco=$eco power_opt=$pwr_opt"
}

cmd_set_temp() {
    new_temp="$1"
    if [ -z "$new_temp" ]; then
        echo "Usage: $0 set_temp <40..80>" >&2
        exit 1
    fi
    json=$(api_req "GET" "") || exit 1
    old_temp=$(printf '%s' "$json" | json_val "reqTemp")
    [ -z "$old_temp" ] && old_temp="$new_temp"

    api_req "POST" "/temperature" "{\"new\":$new_temp,\"old\":$old_temp}" >/dev/null && echo "OK"
}

cmd_power() {
    state="$1"
    api_req "POST" "/switch" "$state" >/dev/null && echo "OK"
}

cmd_set_mode() {
    new_mode="$1"
    case "$new_mode" in
        manual)  new_mode=1 ;;
        program) new_mode=2 ;;
        night)   new_mode=5 ;;
        boost)   new_mode=9 ;;
    esac

    if [ -z "$new_mode" ]; then
        echo "Usage: $0 set_mode <1|2|5|9|manual|program|night|boost>" >&2
        exit 1
    fi
    json=$(api_req "GET" "") || exit 1
    old_mode=$(printf '%s' "$json" | json_val "mode")
    [ -z "$old_mode" ] && old_mode="1"

    api_req "POST" "/mode" "{\"new\":$new_mode,\"old\":$old_mode}" >/dev/null && echo "OK"
}

cmd_bool_opt() {
    opt="$1"
    state="$2"
    if [ "$state" != "true" ] && [ "$state" != "false" ]; then
        echo "Usage: $0 $opt <true|false>" >&2
        exit 1
    fi
    api_req "POST" "/$opt" "$state" >/dev/null && echo "OK"
}



# ================= ТОЧКА ВХОДА =================
case "$1" in
    status)      cmd_status ;;
    temp)        cmd_get_temp ;;
    target)      cmd_get_target ;;
    mode)        cmd_get_mode ;;
    set_temp)    cmd_set_temp "$2" ;;
    set_mode)    cmd_set_mode "$2" ;;
    eco)         cmd_bool_opt "switchEco" "$2" ;;
    power_opt)   cmd_bool_opt "pwrOpt" "$2" ;;
    on)          cmd_power "true" ;;
    off)         cmd_power "false" ;;
    raw)         api_req "GET" "" && echo "" ;;
    *)
        echo "Usage: $0 {status|temp|target|mode|set_temp <T>|set_mode <ID|name>|eco <true|false>|power_opt <true|false>|on|off|raw}"
        exit 1
        ;;
esac


