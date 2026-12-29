#!/usr/bin/env bash
# Nasazení nové verze Handmade.net na server (VPS).
#
# Spouštěj NA SERVERU z adresáře projektu:
#   /opt/handmade/deploy/deploy.sh             nasadí novou verzi
#   /opt/handmade/deploy/deploy.sh rollback    vrátí předchozí verzi aplikace
#
# Předpoklad: repozitář je naklonovaný (/opt/handmade), vedle
# docker-compose.prod.yml leží .env s vyplněnými hodnotami a nginx už je
# nakonfigurovaný.
#
# Když nová verze po spuštění neodpoví, skript sám vrátí tu předchozí.
# Uklízí se až úplně nakonec, když je jisté, že nová verze běží.
#
# POZOR — migrace: u nás NEjede samostatná služba `migrate` (jako v Prisma
# projektech). TypeORM spouští migrace sám při startu backendu
# (migrationsRun=true v produkci). Proto se před přepnutím dělá záloha databáze
# a proto se po proběhlé migraci předchozí verze NEVRACÍ sama: mohla by nad
# změněným schématem naběhnout a chybovat až uživatelům.

set -euo pipefail

# Do kořene projektu — skript pak funguje bez ohledu na to, odkud ho spustíš.
cd "$(dirname "$0")/.."

MODE="${1:-deploy}"
case "$MODE" in
  deploy|rollback) ;;
  *) echo "Použití: deploy/deploy.sh [rollback]" >&2; exit 2 ;;
esac

COMPOSE="docker compose -f docker-compose.prod.yml"
SERVICES="backend frontend"

if [ ! -f .env ]; then
  echo "Chybí .env. Zkopíruj .env.example do .env a doplň hodnoty." >&2
  exit 1
fi

# V jiném režimu TypeORM sám přepisuje schéma databáze (synchronize) a migrace
# nespustí. Radši nenasadit než tiše přijít o sloupec.
NODE_ENV_VALUE="$(grep -E '^NODE_ENV=' .env | tail -n 1 | cut -d= -f2- | tr -d "[:space:]\"'" || true)"
if [ "$NODE_ENV_VALUE" != "production" ]; then
  echo "V .env musí být NODE_ENV=production (teď: '${NODE_ENV_VALUE:-nic}'). Nenasazuji." >&2
  exit 1
fi

# Porty na hostu. Jsou NAPEVNO v docker-compose.prod.yml (127.0.0.1:3001 a 3000).
# Schválně je NEčteme z .env: PORT v .env je port UVNITŘ kontejneru a nemusí
# odpovídat mapování na host. Health check musí klepat na skutečně namapovaný
# port — jinak trefí frontend (3000) a dostane 404, i když backend běží v pořádku.
# (Přesně to se stalo při prvním ostrém deploji.)
BACKEND_URL="http://127.0.0.1:3001/api/health"
FRONTEND_URL="http://127.0.0.1:3000/"

# Ve složce projektu (je v .gitignore), ať skript nepotřebuje práva roota.
STATE_DIR=".deploy"
BACKUP_DIR="$STATE_DIR/backups"
KEEP_BACKUPS=5
FAILURE_LOG="$STATE_DIR/last-failure.log"
mkdir -p "$BACKUP_DIR"
chmod 700 "$STATE_DIR" "$BACKUP_DIR"

# --- Pomocné funkce --------------------------------------------------------

# /api/health sahá i do databáze (SELECT 1) — 200 znamená, že backend
# nastartoval, migrace proběhly a na DB dosáhne. Frontend se ptáme zvlášť:
# API umí běžet, i když web vrací chybu.
is_healthy() {
  curl -fsS -m 10 -o /dev/null "$BACKEND_URL" 2>/dev/null &&
    curl -fsS -m 10 -o /dev/null "$FRONTEND_URL" 2>/dev/null
}

# Třikrát po sobě, ne jednou: kontejner, který padá a znovu nabíhá,
# mezi pády klidně jednou odpoví.
wait_healthy() {
  local deadline=$((SECONDS + 90)) streak=0
  while [ "$SECONDS" -lt "$deadline" ]; do
    if is_healthy; then
      streak=$((streak + 1))
      if [ "$streak" -ge 3 ]; then return 0; fi
    else
      streak=0
    fi
    sleep 2
  done
  return 1
}

running_image() {
  docker inspect --format '{{.Image}}' "handmade_$1" 2>/dev/null || true
}

image_id() {
  docker image inspect --format '{{.Id}}' "$1" 2>/dev/null || true
}

# Kolik migrací databáze zná. Prázdný výstup = nešlo zjistit.
migration_count() {
  docker exec handmade_postgres psql -U handmade -d handmade -tAc \
    'SELECT count(*) FROM migrations' 2>/dev/null | tr -d '[:space:]' || true
}

rollback() {
  local svc
  for svc in $SERVICES; do
    if [ -z "$(image_id "handmade-$svc:previous")" ]; then
      echo "Předchozí verze (handmade-$svc:previous) neexistuje, není se k čemu vrátit." >&2
      return 1
    fi
  done
  echo "==> Vracím předchozí verzi"
  for svc in $SERVICES; do
    docker tag "handmade-$svc:previous" "handmade-$svc:latest" || return 1
  done
  $COMPOSE up -d --no-build $SERVICES || return 1
  if ! wait_healthy; then
    echo "Neodpovídá ani předchozí verze. Zkontroluj: $COMPOSE logs --tail=100" >&2
    return 1
  fi
  echo "Předchozí verze běží a odpovídá."
}

# --- Zámek a chování při chybě ----------------------------------------------

# Dvě nasazení najednou by si přepisovala images. flock drží jádro, takže se
# uvolní i po pádu skriptu.
exec 9>"$STATE_DIR/lock"
if ! flock -n 9; then
  echo "Jiné nasazení už běží." >&2
  exit 1
fi

# Zámek, podle kterého (budoucí) hlídač dostupnosti pozná, že nedostupnost
# během nasazení je naše práce, a nemá kvůli ní budit. Uklízí se i při chybě
# a přerušení — zapomenutý zámek by hlídače umlčel natrvalo.
LOCK="/var/tmp/handmade-deploy.lock"

# Jak daleko se došlo: start → build → switch → done.
STAGE="start"
RUNNING_backend=""
RUNNING_frontend=""
MIGRATIONS_BEFORE=""
BACKUP_FILE=""

on_exit() {
  local code=$? svc running after
  # Návrat se nesmí přerušit v půlce, ani Ctrl+C ani spadlým SSH.
  trap - EXIT
  trap '' INT TERM HUP
  set +e

  case "$STAGE" in
    build)
      # Stará verze pořád běží, ale „latest" už může ukazovat na novou
      # a obyčejné `up -d` (třeba po změně .env) by ji spustilo bez kontroly.
      echo "Nasazení skončilo před přepnutím. Běžící aplikace se neměnila." >&2
      if [ -n "$BACKUP_FILE" ]; then rm -f "$BACKUP_FILE.tmp"; fi
      for svc in $SERVICES; do
        running="RUNNING_$svc"
        if [ -n "${!running}" ]; then docker tag "${!running}" "handmade-$svc:latest"; fi
      done
      ;;
    switch)
      echo "Nová verze se nerozjela." >&2
      # Návrat kontejnery nahradí a jejich logy zmizí s nimi.
      (umask 077; $COMPOSE logs --no-color --tail=300 $SERVICES >"$FAILURE_LOG" 2>&1)
      tail -n 30 "$FAILURE_LOG" >&2
      echo "Celý log je v $FAILURE_LOG" >&2
      after="$(migration_count)"
      if [ -z "$after" ] || [ "$after" != "$MIGRATIONS_BEFORE" ]; then
        echo "Databáze se mezitím změnila (nebo to nejde ověřit), předchozí verzi NEVRACÍM." >&2
        echo "Záloha z doby před nasazením: $BACKUP_FILE" >&2
        echo "Když změna databáze staré verzi nevadí: ./deploy/deploy.sh rollback" >&2
        echo "NASAZENÍ SE NEPOVEDLO A APLIKACE POTŘEBUJE ZÁSAH." >&2
      elif rollback; then
        echo "NASAZENÍ SE NEPOVEDLO, běží předchozí verze." >&2
      else
        echo "NASAZENÍ SE NEPOVEDLO A APLIKACE POTŘEBUJE ZÁSAH." >&2
      fi
      ;;
  esac

  rm -f "$LOCK"
  exit "$code"
}
trap on_exit EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
touch "$LOCK"

if [ "$MODE" = "rollback" ]; then
  rollback
  exit
fi

# --- Nasazení ----------------------------------------------------------------

echo "==> Stahuji změny z gitu"
SCRIPT_BEFORE="$(cksum <deploy/deploy.sh)"
git pull --ff-only
# Bash dál čte starou podobu skriptu. Bez tohohle by se každá jeho oprava
# projevila až o jedno nasazení později.
if [ "$SCRIPT_BEFORE" != "$(cksum <deploy/deploy.sh)" ]; then
  echo "==> Změnil se i tenhle skript, pouštím jeho novou podobu"
  exec 9>&-
  exec bash deploy/deploy.sh
fi

echo "==> Označuji běžící verzi pro případný návrat"
RUNNING_backend="$(running_image backend)"
RUNNING_frontend="$(running_image frontend)"
OLD_PREVIOUS=""
# Jen když aplikace odpovídá: rozbitá verze nesmí přepsat poslední dobrou.
if [ -n "$RUNNING_backend" ] && [ -n "$RUNNING_frontend" ] && is_healthy; then
  for svc in $SERVICES; do
    running="RUNNING_$svc"
    OLD_PREVIOUS="$OLD_PREVIOUS $(image_id "handmade-$svc:previous")"
    docker tag "${!running}" "handmade-$svc:previous"
  done
else
  echo "    aplikace teď neodpovídá, nechávám dřívější značku (pokud je)"
fi

STAGE="build"
echo "==> Sestavuji images (backend, frontend)"
# --pull: bez něj Docker staví nad node obrazem, který si stáhl kdysi poprvé,
# a bezpečnostní opravy Node (např. CVE-2026-111497, node2shell) se sem nedostanou.
$COMPOSE build --pull $SERVICES

echo "==> Zálohuji databázi"
$COMPOSE up -d --wait postgres
BACKUP_FILE="$BACKUP_DIR/pred-nasazenim-$(date +%Y%m%d-%H%M%S).sql.gz"
# Do .tmp a teprve hotové přejmenovat, ať nedopsaná záloha nevypadá jako dobrá.
(umask 077; docker exec handmade_postgres pg_dump -U handmade -d handmade | gzip >"$BACKUP_FILE.tmp")
mv "$BACKUP_FILE.tmp" "$BACKUP_FILE"
echo "    $BACKUP_FILE ($(du -h "$BACKUP_FILE" | cut -f1))"
MIGRATIONS_BEFORE="$(migration_count)"

STAGE="switch"
echo "==> Spouštím novou verzi"
# Backend při startu sám spustí TypeORM migrace a teprve pak začne poslouchat.
$COMPOSE up -d --remove-orphans

echo "==> Čekám, až naběhne backend i web"
if ! wait_healthy; then
  echo "Aplikace do 90 s neodpověděla." >&2
  exit 1
fi
STAGE="done"
echo "Nová verze odpovídá."

# --- Úklid ---------------------------------------------------------------------
#
# Až tady, když je jisté, že nová verze běží. Zůstává běžící a předchozí verze.
# Chyba v úklidu už nasazení neshodí. Žádný globální `docker image prune`:
# na serveru běží i jiné projekty.

echo "==> Uklízím"
for img in $OLD_PREVIOUS; do
  # Bez -f: image, který má ještě značku nebo běží, Docker smazat odmítne.
  if [ "$img" != "$(image_id handmade-backend:previous)" ] &&
    [ "$img" != "$(image_id handmade-frontend:previous)" ]; then
    docker image rm "$img" >/dev/null 2>&1 || true
  fi
done
# Zbytky po nepovedených buildech, jen tohoto projektu.
docker image prune -f --filter "label=com.docker.compose.project=$(basename "$PWD")" >/dev/null ||
  echo "VAROVÁNÍ: úklid images selhal." >&2
# Cache z buildů si Docker drží donekonečna. Týden je kompromis: běžné
# nasazení ji má k dispozici, staré vrstvy odejdou.
docker builder prune -f --filter until=168h >/dev/null || echo "VAROVÁNÍ: úklid cache selhal." >&2
# Jen zálohy z nasazení, nejnovějších $KEEP_BACKUPS zůstává.
find "$BACKUP_DIR" -maxdepth 1 -name 'pred-nasazenim-*.sql.gz' -type f | sort -r |
  tail -n "+$((KEEP_BACKUPS + 1))" | while IFS= read -r old; do rm -f "$old"; done

echo "Hotovo — nová verze běží, odpovídá backend i web."
