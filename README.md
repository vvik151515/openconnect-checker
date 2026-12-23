# OpenConnect VPN check

Cronból futtatott Bash szkript, amely ellenőrzi, hogy egy OpenConnect VPN kapcsolat felépíthető-e, és hiba esetén levelet küld.

*Cron-driven Bash health check for an OpenConnect VPN, with failure and recovery e-mails.*

> Éles környezetben használt megoldás anonimizált változata. Minden név, cím és domain kitalált.

## Működés

Felépíti, majd bontja a VPN kapcsolatot, alapesetben legfeljebb három próbával.

| Előző futás | Mostani futás | Levél |
|---|---|---|
| bármi | hiba | VPN HIBA |
| hiba | siker | VPN HELYREÁLLT |
| siker | siker | nincs |

- Egyszerre csak egy példány fut (`flock`), összeomlás után sem ragad be a zár.
- Csak a saját `openconnect` folyamatát állítja le, a gép többi VPN kapcsolatát nem érinti.
- Futás közben létezik a `/run/vpn-check.lock`, ezt más szkriptek is figyelhetik.

## Telepítés

Szükséges: Linux, `openconnect`, `mail` (pl. `bsd-mailx`), `flock`, `pgrep`, root jogosultság.

```bash
install -m 755 vpn_check.sh /usr/local/bin/vpn_check.sh
install -m 600 vpn-check.conf.example /etc/vpn-check.conf
install -m 600 /dev/null /root/vpn.pass   # ebbe kerül a jelszó
```

```cron
0 * * * * /usr/local/bin/vpn_check.sh > /dev/null
```

A napló helye: `/var/log/vpn-check.log`.

## Teszt

Hamis `openconnect` és `mail` paranccsal fut, valódi VPN nem kell hozzá:

```bash
bash tests/test_vpn_check.sh
```
