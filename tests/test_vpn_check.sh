#!/bin/bash
# A vpn_check.sh tesztje hamis openconnect és mail parancsokkal. Linuxon fut, valódi VPN nem kell hozzá.
# A két független rész külön ideiglenes mappában, párhuzamosan fut.
cd "$(dirname "$0")/.." || exit 1

setup() {
    T=$(mktemp -d)
    FAILED=0
    trap 'rm -rf "$T"' EXIT

    cat > "$T/openconnect" <<'STUB'
#!/bin/bash
cat > /dev/null
[ -f "$STUB_DIR/up" ] || exit 1
for a in "$@"; do case "$a" in --pid-file=*) PIDF="${a#*=}";; esac; done
( trap 'exit 0' TERM; for _ in $(seq 300); do sleep 0.1; done ) </dev/null >/dev/null 2>&1 &
echo $! > "$PIDF"
STUB
    cat > "$T/mail" <<'STUB'
#!/bin/bash
cat > /dev/null
prev=
for a in "$@"; do [ "$prev" = -s ] && echo "$a" >> "$STUB_DIR/mails"; prev="$a"; done
STUB
    chmod +x "$T/openconnect" "$T/mail"
    echo dummy > "$T/pass"
    cat > "$T/conf" <<CONF
PATH="$T:\$PATH"
PASS_FILE="$T/pass"; STATE_FILE="$T/state/s"; LOCK_FILE="$T/lock"; PID_FILE="$T/pid"; LOG_FILE="$T/log"
MAX_TRIES=2; WAIT_TIME=\${TEST_WAIT:-1}; RETRY_DELAY=0
CONF
    export STUB_DIR="$T" VPN_CHECK_CONF="$T/conf"
}

check() {
    if [ "$2" = "$3" ]; then echo "ok   - $1"; else echo "HIBA - $1: várt [$2], kapott [$3]"; FAILED=1; fi
}
run() { ./vpn_check.sh > /dev/null; }
mails() { [ -f "$T/mails" ] && paste -sd, "$T/mails"; rm -f "$T/mails"; }
exists() { [ -e "$1" ] && echo yes || echo no; }

test_mails() (
    setup
    touch "$T/up"; run; check "siker, nem volt hiba: nincs levél" "" "$(mails)"
    rm "$T/up";    run; check "hiba: levél" "VPN HIBA" "$(mails)"
                   run; check "ismételt hiba: újra levél" "VPN HIBA" "$(mails)"
    touch "$T/up"; run; check "helyreállás: levél" "VPN HELYREÁLLT" "$(mails)"
                   run; check "utána siker: nincs levél" "" "$(mails)"
    mv "$T/pass" "$T/pass2"
                   run; check "hiányzó jelszófájl: levél" "VPN TESZT HIBA - hiányzó jelszófájl" "$(mails)"
    exit "$FAILED"
)

test_locking() (
    setup
    touch "$T/up"
    mkdir "$T/other" && cp "$(command -v sleep)" "$T/other/openconnect"
    "$T/other/openconnect" 60 & OTHER=$!

    TEST_WAIT=5 ./vpn_check.sh > /dev/null & FIRST=$!
    sleep 3
    check "futás közben van lock" yes "$(exists "$T/lock")"
    ./vpn_check.sh | grep -q "már fut"; check "második példány kilép" 0 "$?"
    check "második példány nem törli a lockot" yes "$(exists "$T/lock")"
    wait "$FIRST"; check "az első példány sikeresen végez" 0 "$?"
    check "nem kellett újrapróbálni" 1 "$(grep -c 'VPN próba' "$T/log")"
    check "lock törölve a végén" no "$(exists "$T/lock")"
    check "idegen openconnect tovább fut" yes "$(kill -0 "$OTHER" 2>/dev/null && echo yes)"
    kill "$OTHER"

    touch "$T/lock"; run; check "beragadt lock fájl nem akadály" 0 "$?"
    exit "$FAILED"
)

test_mails & A=$!
test_locking & B=$!
wait "$A"; RA=$?
wait "$B"; RB=$?
exit $((RA | RB))
