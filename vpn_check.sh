#!/bin/bash
#
# OpenConnect VPN elérhetőség-ellenőrző (cronból futtatva).
#   - hiba esetén minden futásnál levelet küld
#   - siker esetén csak akkor, ha az előző futás hibás volt

export PATH="/usr/sbin:/usr/bin:/sbin:/bin:$PATH"

# Az alábbi értékek a konfigurációs fájlból felülírhatók (lásd vpn-check.conf.example).
VPN_HOST="vpn.example.com"
VPN_GROUP="VPN_GROUP"
VPN_USER="VPN_USER"
PASS_FILE="/root/vpn.pass"

MAIL_FROM="vpn-check@example.com"
MAIL_TO="support@example.com"

MAX_TRIES=3
WAIT_TIME=15
RETRY_DELAY=5
CONNECT_TIMEOUT=60

STATE_FILE="/var/lib/vpn-check/state"
LOCK_FILE="/run/vpn-check.lock"
PID_FILE="/run/vpn-check.pid"
LOG_FILE="/var/log/vpn-check.log"

CONFIG_FILE="${VPN_CHECK_CONF:-/etc/vpn-check.conf}"
# shellcheck source=/dev/null
[ -f "$CONFIG_FILE" ] && . "$CONFIG_FILE"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

send_mail() {
    mail -r "$MAIL_FROM" -s "$1" "$MAIL_TO" || log "HIBA: a levél küldése nem sikerült: $1"
}

# Csak a saját, PID fájlban rögzített openconnect folyamatot kezeljük,
# a gépen futó többi VPN kapcsolathoz nem nyúlunk.
vpn_running() {
    [ -s "$PID_FILE" ] && pgrep -F "$PID_FILE" -x openconnect >/dev/null 2>&1
}

stop_vpn() {
    if vpn_running; then
        pkill -F "$PID_FILE" -x openconnect
        sleep 3
    fi
    rm -f "$PID_FILE"
}

cleanup() {
    stop_vpn
    rm -f "$LOCK_FILE"
}

# A zárolást a kernel tartja, ezért összeomlás után sem ragad be.
# A fájl létezéséből más szkriptek is láthatják, hogy teszt fut.
exec 9>>"$LOCK_FILE" || exit 1
if ! flock -n 9; then
    log "VPN teszt már fut, kilépés."
    exit 0
fi

# Csak a zár megszerzése után, különben a második példány a futó tesztet bontaná.
trap cleanup EXIT

mkdir -p "$(dirname "$STATE_FILE")"
PREV_STATE=$(cat "$STATE_FILE" 2>/dev/null || echo "OK")
VPN_OK=0

log "VPN teszt indul. Szerver: $VPN_HOST"

if [ ! -f "$PASS_FILE" ]; then
    echo "FAIL" > "$STATE_FILE"
    log "HIBA: jelszófájl nem található: $PASS_FILE"

    send_mail "VPN TESZT HIBA - hiányzó jelszófájl" <<MSG
A VPN teszt nem futott le, mert a jelszófájl nem található.

Szerver: $VPN_HOST
VM: $(hostname)
Hiányzó fájl: $PASS_FILE
Időpont: $(date)

Kérlek ellenőrizd.
MSG
    exit 1
fi

for TRY in $(seq 1 "$MAX_TRIES")
do
    log "VPN próba $TRY/$MAX_TRIES"
    stop_vpn

    # A 9>&- nélkül a háttérbe kerülő openconnect örökölné a zárat.
    cat "$PASS_FILE" | timeout "$CONNECT_TIMEOUT" openconnect "$VPN_HOST" \
        --authgroup="$VPN_GROUP" \
        --user="$VPN_USER" \
        --passwd-on-stdin \
        --background \
        --pid-file="$PID_FILE" >> "$LOG_FILE" 2>&1 9>&-

    sleep "$WAIT_TIME"

    if vpn_running; then
        log "VPN sikeresen felépült. Bontás."
        stop_vpn
        VPN_OK=1
        break
    fi

    log "Sikertelen próbálkozás."
    sleep "$RETRY_DELAY"
done

if [ "$VPN_OK" -eq 1 ]; then
    echo "OK" > "$STATE_FILE"
    log "VPN teszt eredmény: OK"

    if [ "$PREV_STATE" = "FAIL" ]; then
        send_mail "VPN HELYREÁLLT" <<MSG
A VPN kapcsolat helyreállt.

Szerver: $VPN_HOST
VM: $(hostname)
Időpont: $(date)
MSG
    fi
    exit 0
fi

echo "FAIL" > "$STATE_FILE"
log "VPN teszt eredmény: FAIL"

send_mail "VPN HIBA" <<MSG
A VPN kapcsolat $MAX_TRIES próbából sem épült fel.

Szerver: $VPN_HOST
VM: $(hostname)
Időpont: $(date)

Kérlek ellenőrizd.
MSG
exit 1
