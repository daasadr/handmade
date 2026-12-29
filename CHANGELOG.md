# CHANGELOG — Handmade.net

> **Instrukce pro agenta:** Po každé změně přidej záznam na začátek tohoto souboru
> (pod tento blok s instrukcemi) ve formátu níže. Buď konkrétní — piš CO bylo změněno,
> PROČ a JAKÝM způsobem. Uveď i soubory. Nikdy nepřepisuj existující záznamy.

## [2026-12-29] Security: Next.js 16.5.3, Node 24 a nasazení s návratem verze

**Typ:** fix (bezpečnost), chore
**Soubory:** `frontend/package.json`, `frontend/package-lock.json`, `backend/Dockerfile`,
`frontend/Dockerfile`, `deploy/deploy.sh`, `docker-compose.prod.yml`, `.gitignore`, `CLAUDE.md`
**Commit:** viz git

### Co bylo změněno
- `next` a `eslint-config-next` 16.2.3 → 16.5.3, `dompurify` → 3.5.0.
- Docker images z `node:22-alpine` na `node:24-alpine`.
- `deploy.sh`: `--pull`, záloha databáze před přepnutím, kontrola backendu i frontendu,
  automatický návrat předchozí verze, zámek proti dvěma nasazením, úklid cache z buildů.
- Compose: limit velikosti logů, výchozí `NODE_ENV` je `production`.

### Proč
- Next.js 16.2.3 měl řadu známých zranitelností včetně prosincových (např. CVE-2026-154801).
- Bez `--pull` server stavěl nad starým Node obrazem, takže opravy (CVE-2026-111497,
  node2shell) by se na něj nedostaly.
- Po nepovedeném nasazení zůstala běžet rozbitá verze a vracelo se ručně. Migrace běžely
  bez zálohy. Logy Dockeru rostly bez omezení.

### Způsob provedení
Po proběhlé migraci se předchozí verze sama nevrací: nad změněným schématem by mohla
naběhnout a chybovat až uživatelům. Skript vypíše cestu k záloze a příkaz pro ruční návrat.
Skript je vyzkoušený jen simulací s falešným Dockerem (úspěch, rozbitá verze, rozbitá verze
po migraci, spadlý build, spadlá záloha), ne na serveru.

### Nasazení
Napoprvé `git pull` zvlášť, jinak ještě běží stará podoba skriptu:
`cd /opt/handmade && git pull --ff-only && ./deploy/deploy.sh`

## [2026-12-29] Security: administrace pouštěla každého přihlášeného + převzetí účtu přes Google

**Typ:** fix (bezpečnost)
**Soubory:** `backend/src/common/guards/roles.guard.ts`, `backend/src/auth/auth.service.ts`,
`backend/src/auth/google.strategy.ts`, `backend/src/users/user.entity.ts`,
nové testy `roles.guard.spec.ts`, `auth.service.spec.ts`
**Commit:** viz git

### Co bylo změněno
- `RolesGuard` čte `@Roles` z metody i z třídy (`getAllAndOverride`).
- Propojení s Google účtem smaže heslo u účtu, jehož e-mail nikdo nepotvrdil.
- Podle e-mailu se účet propojí nebo založí, jen když Google e-mail ověřil.

### Proč
- `AdminController` a `BlogController` mají `@Roles(ADMIN)` na třídě, guard ale četl jen
  metodu. Každý přihlášený tak mohl číst seznam uživatelů, měnit role, plány a VIP
  (i sám sobě) a upravovat blog.
- Kdo se předem zaregistroval na cizí e-mail se svým heslem, dostal se do účtu, jakmile
  se majitel přihlásil přes Google (účet se tím označil za ověřený a heslo zůstalo).

### Způsob provedení
`passwordHash` se maže hodnotou `null`; `undefined` TypeORM při `save()` přeskočí.
Schéma DB se nemění, migrace není potřeba. Testy guardu běží nad skutečnými controllery;
na starém kódu 9 z nich selhalo. Typecheck, build a nové testy OK (Node 24).

### Po nasazení
Zkontrolovat, kdo má v DB roli `admin` a VIP. Oprava už přidělená práva nikomu nebere.

## [2026-11-26] Fix: x-api-key musí být keystring:shared_secret (403 od Etsy)

**Typ:** fix
**Soubory:** `backend/src/etsy-connect/etsy-oauth.service.ts`,
`backend/src/etsy-connect/etsy-connect.service.ts`,
`backend/src/etsy-connect/etsy-listing.service.ts`
**Commit:** viz git

### Co bylo změněno
`getClientId()` (vracel jen keystring) nahrazen `getApiKeyHeader()`, který vrací
**celé `keystring:shared_secret`** z `ETSY_API_KEY`. Přepnuto všech 5 míst, kde se
posílá hlavička `x-api-key` (propojení přes getMe + 4 volání u odeslání konceptu).

### Proč
Po přihlášení a souhlasu padal callback na getMe s **403**:
`{"error":"Shared secret is required in x-api-key header."}` (viz log na serveru).
Etsy **od začátku 2026 změnilo formát hlavičky `x-api-key`** — musí obsahovat obě
části `keystring:shared_secret`, ne jen keystring. My tam posílali jen keystring.
Pozn.: OAuth `client_id` (authorize + výměna/obnova tokenu) je naopak **jen keystring**
— proto přihlášení i výměna tokenu fungovaly, zatímco datová volání (getMe, dopravní
profil, taxonomie, createDraft) vracela 403. Ty dvě hodnoty se nesmí plést.

### Způsob provedení
Potvrzeno Etsy dokumentací (Request Standards: `x-api-key: keystring:shared_secret`).
Surová env hodnota `ETSY_API_KEY` je přesně v tomhle tvaru, takže se posílá rovnou.
`npm run check` OK (26 testů). **Nevyžaduje novou autorizaci** — jen redeploy a znovu
kliknout „Propojit Etsy" (minulý pokus se neuložil, protože spadl před uložením).

## [2026-11-26] Fix: Etsy propojení padalo na načtení obchodu (scope shops_r + getMe)

**Typ:** fix
**Soubory:** `backend/src/etsy-connect/etsy-oauth.service.ts`,
`backend/src/etsy-connect/etsy-connect.service.ts`
**Commit:** viz git

### Co bylo změněno
1. OAuth scope rozšířen z `listings_r listings_w` na **`listings_r listings_w shops_r`**.
2. `fetchShopId` přepsán z `getShopByOwnerUserId` (`/users/{id}/shops`) na **`getMe`**
   (`/users/me` → `{ user_id, shop_id }`). Přidáno logování HTTP statusu + útržku těla
   při selhání a jasná hláška, když účet nemá otevřený obchod.
3. Uložený `scopes` string se teď bere z `oauth.getScope()` (nový getter) — bez driftu.

### Proč
Po úspěšném přihlášení na Etsy a „Grant" padalo propojení v callbacku na
„**Nepodařilo se načíst váš Etsy obchod**" (log na serveru). Z Etsy OpenAPI specifikace:
- `getMe` i `getShopShippingProfiles` (ten je nutný i pro pozdější odeslání konceptu)
  **vyžadují scope `shops_r`**, o který jsme nežádali.
- `getShopByOwnerUserId` je navíc křehký (403/404 podle odvození user_id z tokenu).
`getMe` vrací `shop_id` přímo a je kanonické. Bez `shops_r` by později selhalo i načtení
dopravního profilu u konceptu — řešíme obojí jedním scope.

### Způsob provedení
Scopy ověřeny stažením `https://www.etsy.com/openapi/generated/oas/3.0.0.json` a
prohledáním operací (getMe/getShopShippingProfiles → `shops_r`; createDraftListing →
`listings_w`). `npm run check` OK (26 testů). **Nutný redeploy + nová autorizace**
(stará udělená oprávnění shops_r neobsahují → uživatel musí znovu „Propojit Etsy").

## [2026-11-16] Fix: ETSY_TOKEN_KEY se nepředával do backend kontejneru (503)

**Typ:** fix
**Soubory:** `docker-compose.prod.yml`
**Commit:** viz git

### Co bylo změněno
Do `environment:` backend služby přidáno `ETSY_TOKEN_KEY` (a volitelné
`ETSY_DEFAULT_TAXONOMY_ID`). Dosud se předával jen `ETSY_API_KEY`.

### Proč
Propojení s Etsy padalo na **503** hned při „Propojit Etsy obchod". Příčina:
`isEnabled()` = `oauth.isConfigured() && cipher.isConfigured()`. `TokenCipher`
čte `process.env.ETSY_TOKEN_KEY`, jenže compose ho do kontejneru vůbec nepředával,
takže i se správně vyplněným serverovým `.env` byl uvnitř undefined → integrace
vypnutá → 503 na `/etsy/oauth/*`. Klasická past: proměnná je v `.env`, ale chybí
v `environment:` mapě → do kontejneru se nedostane.

### Způsob provedení
Přidán řádek `ETSY_TOKEN_KEY: ${ETSY_TOKEN_KEY}` + `ETSY_DEFAULT_TAXONOMY_ID:
${ETSY_DEFAULT_TAXONOMY_ID:-}`. Nutný **redeploy** (znovuvytvoření kontejneru, aby
načetl nové env). Názvy proměnných už byly v `.env.example`.

## [2026-11-16] Brandovaná favicon + anglický OG náhled pro sdílení

**Typ:** feat
**Soubory:** `frontend/app/icon.svg` (nový), `frontend/app/apple-icon.tsx` (nový),
`frontend/app/opengraph-image.tsx`, smazán `frontend/app/favicon.ico`
**Commit:** viz git

### Co bylo změněno
Nahrazena výchozí Next.js favicon (ze šablony, nebrandovaná) vlastní ikonou:
`app/icon.svg` = teplá hnědá dlaždice (`#2a1f18`) se čtyřcípou „jiskrou" (brandový
motiv ✦) v gradientu tyrkys→smaragd (`#00CED1`→`#00A86B`). `app/apple-icon.tsx`
generuje přes next/og 180×180 PNG pro iOS home screen ze stejného motivu. Výchozí
`favicon.ico` smazán (nahrazen `icon.svg`, který moderní prohlížeče preferují).
Dynamický OG náhled (`opengraph-image.tsx`) přepsán do **angličtiny** + přidán
brandový sparkle mark.

### Proč
Uživatelka chtěla „pěknou favicon" a anglický náhled pro sdílení. Favicon byla dosud
defaultní z Next šablony. OG je anglicky, protože **middleware nevpouští soubory
s příponou** (`middleware.ts` matcher `(?!…|.*\..*)`), takže `/opengraph-image.png`
nikdy nedostane jazyk z `/en` → CS/EN varianta přes URL nejde. Angličtina je
univerzální (názvy marketplaců jsou stejně EN) a míří i do zahraničí; české stránky
si v náhledu drží CS title/description z metadat.

### Způsob provedení
Konvence Next 16 pro ikony ověřeny v `node_modules/next/dist/docs/.../app-icons.md`
(AGENTS.md: tenhle Next má vlastní pravidla). `icon.svg` = statický vektor (crisp
všude, `sizes="any"`), `apple-icon.tsx` + OG = ImageResponse z next/og (Satori:
jen inline styly, žádné oklch/ozdobné glyphy; „jiskra" kreslena jako `<svg>` s
`<linearGradient>`). Build ověřen (`npx next build` → routes `/icon.svg`,
`/apple-icon`, `/opengraph-image` OK). GEO/AEO/SEO (seo.ts, robots, sitemap,
JSON-LD, llms.txt) beze změny — už existovalo.

## [2026-11-07] Amazon Handmade flat-file CSV export

**Typ:** feat
**Soubory:** `frontend/lib/export.ts`, `frontend/app/(app)/products/[id]/page.tsx`, `frontend/lib/i18n-dict.ts`
**Commit:** viz git

### Co bylo změněno
Přidán `exportAmazonCsv()` — stáhne optimalizaci jako CSV pod názvy sloupců, které
Amazon Handmade používá (`item_sku`, `item_name`, `brand_name`, `product_description`,
`bullet_point1-5`, `generic_keywords`, `standard_price`, `quantity`). Tlačítko
„Amazon CSV (do šablony)" se zobrazí na detailu produktu jen když je vybraná platforma
Amazon. Nový i18n klíč `exp.amazon` (CS/EN).

### Proč
Výrobce dnes vše kopíruje ručně. Amazon umí flat-file (Inventory File) upload, takže
CSV s jeho názvy sloupců odstraní přepisování — stačí vložit sloupce do oficiální šablony.
**Etsy záměrně vynecháno: Etsy žádný CSV/feed import listingů nemá** (pro Etsy je cesta
jen OAuth API — viz fáze 2). Uživatelka se ptala, zda CSV jde přímo do Etsy — nejde.

### Způsob provedení
Vše client-side (data už máme načtená, žádný backend call). Amazon limity ořezány v kódu:
`item_name` ≤200 znaků, `generic_keywords` ≤240 bajtů. `quantity` výchozí 1, `brand_name`
prázdné (výrobce doplní). SKU slugifikováno z názvu. UTF-8 s BOM + CRLF kvůli Excelu.

### Instrukce pro deploy (pokud potřeba)
Frontend-only, bez migrace. Nasadí se běžným `./deploy/deploy.sh`.

---

## [2026-11-07] Etsy OAuth push — backend (koncept listingu jedním tlačítkem)

**Typ:** feat
**Soubory:** `backend/src/etsy-connect/*` (entity, oauth/connect/listing service, controllery, modul),
`backend/src/common/crypto/token-cipher.ts` (+spec), `backend/src/migrations/1760000000000-CreateEtsyConnections.ts`,
`backend/src/app.module.ts`, `backend/src/data-source.ts`, `.env.example`,
`openspec/changes/etsy-oauth-push/*`
**Commit:** viz git

### Co bylo změněno
Backend pro přímé odeslání optimalizace na Etsy jako **koncept listingu**. OAuth 2.0
(Authorization Code + PKCE): `GET /etsy/oauth/start` → authorize URL, `GET /etsy/oauth/callback`
(veřejný, identita přes `state`) dokončí propojení. `GET/DELETE /etsy/connection` stav/zrušení.
`POST /products/:id/etsy-draft` založí koncept v obchodě tvůrce (`createDraftListing`).
Refresh token se ukládá **šifrovaně** (AES-256-GCM, `TokenCipher`); access token se neukládá,
obnovuje se za běhu (+ rotace refresh tokenu). Nová tabulka `etsy_connections` (migrace 1760).

### Proč
Etsy nemá CSV/feed import — jediná „jednotlačítková" cesta je OAuth API. Appka `handmadenet`
je u Etsy založená, čeká na schválení; backend stavíme teď, ať je hotovo, až schválení přijde.
Scope minimální `listings_r listings_w` (žádné tržby — viz handmade-qd1). Vzniká koncept, ne
publikace (dopravní profil/fotky doplní výrobce).

### Způsob provedení
Fail-safe: bez `ETSY_API_KEY`/`ETSY_TOKEN_KEY` je integrace vypnutá (503 „není nakonfigurováno"),
zbytek appky jede (jako konkurence v EtsyService). Vlastnictví ověřeno v dotazu (IDOR, 404),
`InFlightLock` proti dvojkliku, nikdy 401, tokeny se nelogují. Čisté mapování polí
(`buildDraftListingPayload`) s tvrdými limity Etsy (title 140, 13 tagů ≤20 znaků). OTEVŘENÁ
otázka: `taxonomy_id` (default z env, nutno ověřit při živém testu). `npm run check` zelený
(26 testů, z toho 10 nových).

### Instrukce pro deploy (pokud potřeba)
Zatím **nenasazovat kvůli Etsy** — čeká se na schválení appky. Až přijde: doplnit callback URL
v Etsy *Settings* (`<web>/api/etsy/oauth/callback`), do serverového `.env` přidat
`ETSY_TOKEN_KEY` (≥32 znaků, `openssl rand -base64 48`) a `ETSY_DEFAULT_TAXONOMY_ID`,
pak `./deploy/deploy.sh` (migrace 1760 proběhne automaticky). Frontend tlačítka — samostatně.

---

## [2026-11-07] Etsy OAuth push — frontend (tlačítka)

**Typ:** feat
**Soubory:** `frontend/lib/api.ts` (etsy klient), `frontend/app/(app)/profile/page.tsx`
(karta Propojení s Etsy), `frontend/app/(app)/products/[id]/page.tsx` (tlačítko Odeslat koncept),
`frontend/lib/i18n-dict.ts` (klíče `etsy.*` CS/EN)

### Co bylo změněno
Na profilu přibyla karta „Propojení s Etsy" (Propojit / Zrušit propojení + stav obchodu).
Na detailu produktu u Etsy optimalizace tlačítko „Odeslat koncept na Etsy" (propojeno → odešle,
nepropojeno → odkaz na profil, funkce vypnutá → nic). Návrat z OAuth (`?etsy=connected|error`)
dá toast a uklidí URL.

### Proč
Dokončení „jednotlačítkové" cesty na Etsy z frontendu. Backend už hotový (commit c12b847).

### Způsob provedení
Čte se `window.location.search` místo `useSearchParams` (bez Suspense boundary). Karta/tlačítko
se zobrazí jen když `/etsy/connection` vrátí stav (funkce zapnutá) — fail-safe i na UI. `tsc` čistý.

### Instrukce pro deploy (pokud potřeba)
Nasadit až s backendem po schválení Etsy appky (viz předchozí záznam). Jinak tlačítka zůstanou
skrytá (server vrátí 503 / status se nenačte).

---

## [2026-11-07] Oprava jazyka, „odhlašování" na veřejných stránkách, menu a hero

**Typ:** fix
**Soubory:** `frontend/lib/i18n.tsx`, `frontend/components/public-header.tsx`,
`frontend/components/nav.tsx`, `frontend/app/page.tsx`, `frontend/lib/i18n-dict.ts`

### Co bylo změněno
1. **Přepínání EN→CS na veřejných stránkách.** Na české URL (`/blog`, `/vyrobci`, `/`)
   teď o jazyku rozhoduje URL, ne uložená volba. Dřív uložené „en" přebilo URL a obsah
   zůstal anglicky (přepínač „nefungoval"). `isLocalizedPublicPath()` v `LocaleProvider`.
2. **Zdánlivé odhlašování.** Veřejná hlavička (`PublicHeader`) i landing hlavička ukazovaly
   přihlášenému jen „Přihlásit" → vypadalo to jako odhlášení (token se přitom nemaže,
   veřejné stránky nic ověřeného nevolají). Nově: přihlášený vidí „Do aplikace" → /dashboard.
3. **Menu.** „Tvůrci" (`/vyrobci`) přidáno jako normální položka do menu přihlášené aplikace,
   ne schované pod blogem.
4. **Hero nadpis.** Gradientový `background-clip:text` na kurzívě ořezával konce písmen —
   přidán `paddingInline` + `box-decoration-break: clone`.

### Proč
Zpětná vazba uživatelky po nasazení dvojjazyčného SEO: přepínač nepřepínal, browsing
veřejných stránek vypadal jako odhlášení, Tvůrci chyběli v menu, useklá písmena v nadpisu.

### Způsob provedení
URL jako zdroj pravdy jen pro veřejné lokalizované cesty (appka s vlastním přepínačem zůstává
na localStorage). `useAuth` v hlavičkách. `tsc` čistý.

### Instrukce pro deploy (pokud potřeba)
Frontend-only, bez migrace. `./deploy/deploy.sh`.

---

## [2026-11-07] Výloha: „Koupit na Etsy" jen u zveřejněných listingů (ne konceptů)

**Typ:** feat
**Soubory:** `backend/src/products/product.entity.ts`, `backend/src/migrations/1761000000000-AddEtsyListingActive.ts`,
`backend/src/etsy-connect/etsy-listing.service.ts`, `backend/src/etsy-connect/etsy-connect.controller.ts`,
`backend/src/public/public.service.ts`, `frontend/lib/api.ts`, `frontend/app/(app)/products/[id]/page.tsx`,
`frontend/lib/i18n-dict.ts`

### Co bylo změněno
Rozlišení Etsy **konceptu** vs. **zveřejněného** listingu. Nový `Product.etsyListingActive`
(bool, migrace 1761). Push nastaví false. `syncListingState()` ověří reálný stav přes token
tvůrce a příznak překlopí (`POST /products/:id/etsy-listing-state`). Výloha `/vyrobci` nabídne
„Koupit na Etsy" na konkrétní produkt **jen když je listing zveřejněný** (jinak null →
zůstane odkaz na obchod tvůrce). Na detailu produktu stav listingu: koncept → návod + tlačítko
„Už jsem zveřejnil — zkontrolovat" + auto-ověření po návratu; zveřejněno → potvrzení.

### Proč
`createDraftListing` vytváří koncept, který NENÍ veřejně koupitelný — odkaz `etsy.com/listing/{id}`
ožije až po zveřejnění tvůrcem. Bez tohoto rozlišení by výloha zákazníkům nabízela mrtvé
„Koupit" odkazy na koncepty. Ukládáme jen odvozený boolean, ne obsah z Etsy (Etsy API Terms).

### Instrukce pro deploy (pokud potřeba)
Součást Etsy OAuth dávky (nasadit až po schválení appky). Migrace 1761 proběhne automaticky.

---

## [2026-11-07] Self-hostované fonty (oprava padajícího Docker buildu)

**Typ:** fix
**Soubory:** `frontend/app/layout.tsx`, `frontend/app/globals.css`, `frontend/public/fonts/*.woff2`,
`.gitattributes`

### Co bylo změněno
Fonty Cormorant Garamond a DM Sans se už neberou přes `next/font/google`, ale jsou
**self-hostované** — woff2 v `frontend/public/fonts/`, načtené přes `@font-face` v `globals.css`
(proměnné `--font-heading`/`--font-body` na `:root`). Přidány subsety **latin i latin-ext**
(latin-ext je nutný pro české č/ř/ž/ě/š/ů). `.gitattributes`: woff2/ttf/otf jako binárky.

### Proč
`next/font/google` stahuje fonty **při buildu** z Google. Docker build na serveru na
`fonts.googleapis.com` občas nedosáhl → „Failed to fetch … from Google Fonts" a build spadl
(`npm run build` exit 1). Self-host build odřízne od sítě — je deterministický a offline.
Bonus: původní config měl jen `subsets:["latin"]`, teď je čeština krytá i přes latin-ext.

### Způsob provedení
Oba fonty jsou variabilní (jeden woff2 pokrývá řezy 300–600). `font-display: swap` zachován,
latin řezy se přednačítají (`<link rel="preload">`). Plný `next build` lokálně zelený (EXIT 0).

### Instrukce pro deploy (pokud potřeba)
Frontend-only, bez migrace. `./deploy/deploy.sh` — build teď projde bez závislosti na Google Fonts.

---

## [2026-11-07] Oddělení Přehledu a Produktů (vlastní stránka /products)

**Typ:** fix
**Soubory:** `frontend/app/(app)/products/page.tsx`, `frontend/app/(app)/dashboard/page.tsx`,
`frontend/lib/i18n-dict.ts`

### Co bylo změněno
`/products` je teď **samostatná stránka se seznamem produktů** (dřív jen `redirect("/dashboard")`).
Přehled (`/dashboard`) zůstává o předplatném/kvótě/statistikách a místo celého seznamu produktů
ukazuje jen vstupní kartu „Spravovat produkty" (s počtem) → `/products`. Prázdný stav
(0 produktů) + navádění „Přidat první produkt" je na obou místech.

### Proč
Produkty i Přehled vedly na tutéž stránku, takže klik na „Produkty" v menu jen přenačetl
Přehled a zvýraznění skočilo zpět na „Přehled" — vypadalo to nedodělaně. Uživatelka chtěla
produkty oddělit od přehledu předplatného a počtu optimalizací.

### Způsob provedení
Seznam produktů přesunut do `/products` (klient, `api.products.list`). Zvýraznění v menu funguje
(`pathname.startsWith`). `tsc` čistý.

### Instrukce pro deploy (pokud potřeba)
Frontend-only, bez migrace. `./deploy/deploy.sh`.

---

## [2026-11-13] Etsy createDraftListing — dopravní profil + taxonomy + čitelné chyby

**Typ:** fix
**Soubory:** `backend/src/etsy-connect/etsy-listing.service.ts`

### Co bylo změněno
Před živým testem napojení: `createDraft` teď před voláním Etsy **načte z obchodu tvůrce
první dopravní profil** (`shipping_profile_id` — u fyzického listingu povinné dle Etsy docs)
a **platné `taxonomy_id`** (z env `ETSY_DEFAULT_TAXONOMY_ID`, jinak si samo najde listový uzel
v taxonomii Etsy). Když tvůrce nemá dopravní profil, vrátí jasnou radu místo kryptické chyby.
Při odmítnutí Etsy se **reálná hláška z Etsy ukáže uživateli** (je to jeho obchod), ať je
živý test sebediagnostický.

### Proč
Dokumentace Etsy: fyzický listing u `createDraftListing` povinně vyžaduje `shipping_profile_id`
a validní `taxonomy_id`. Naše verze je neposílala → první test by spadl. Ověřeno proti
developers.etsy.com/documentation/tutorials/listings.

### Způsob provedení
Nové helpery `getFirstShippingProfileId`, `resolveTaxonomyId` (+ cache), `firstLeafId`,
`etsyErrorText`. `npm run check` zelený (26 testů). Pozn.: `readiness_state_id` zatím
neposíláme — pokud ho Etsy u testu vyžádá, uvidíme to z vrácené hlášky a doplníme.

### Instrukce pro deploy (pokud potřeba)
Součást Etsy dávky. Živý test: viz etsy-oauth-push task 9.

---

## Formát záznamu:

```
## [YYYY-MM-DD] Krátký název změny

**Typ:** feat | fix | refactor | docs | deploy | config
**Soubory:** seznam změněných souborů
**Commit:** hash nebo "nepushováno"

### Co bylo změněno
Popis změny.

### Proč
Důvod / problém který to řeší.

### Způsob provedení
Technický popis jak bylo řešení implementováno.

### Instrukce pro deploy (pokud potřeba)
Příkazy pro uživatele k provedení na serveru.
```

---

## [2026-11-08] Dvojjazyčné SEO: /en adresy + serverový render EN + hreflang

**Typ:** feat | seo
**Soubory:** `frontend/middleware.ts` (nový), `frontend/lib/i18n-server.ts` (nový), `frontend/lib/seo.ts`, `frontend/lib/i18n.tsx`, `frontend/app/providers.tsx`, `frontend/app/layout.tsx`, `frontend/components/public-header.tsx`, `frontend/app/vyrobci/page.tsx` + `[id]/page.tsx`, `frontend/app/blog/page.tsx` + `[slug]/page.tsx`
**Commit:** nepushováno

### Co bylo změněno
Angličtina má konečně **vlastní adresy a vlastní místo ve vyhledávání** (appka míří na Etsy = globální trh):
- **`middleware.ts`**: `/en/*` se interně přepíše na kanonickou cestu a jazyk se předá serveru
  (hlavičky `x-locale` + `x-pathname`). Jeden strom rout slouží oběma jazykům (žádné duplikování).
- **Server vykreslí správný jazyk**: root layout čte jazyk z URL → `LocaleProvider` se jím
  inicializuje → `/en/...` je anglicky UŽ v HTML (ne až po JS). `<html lang>` dle jazyka.
  `LocaleProvider` je navázaný na `usePathname` (reaguje i na klientskou navigaci).
- **hreflang + canonical centrálně**: root `generateMetadata` nastaví pro každou cestu
  `canonical` (v daném jazyce) a `alternates.languages` (`cs`, `en`, `x-default`). Google tak ví,
  že cs a en jsou tatáž stránka pro jiné lidi — síla se neštěpí. Default titulek/popis jsou
  jazykově citlivé (EN varianty).
- **Veřejná hlavička**: přepínač jazyka = navigace mezi `/` a `/en` (sdílitelné, indexovatelné),
  odkazy respektují aktuální jazyk.

### Proč
Dřív měla appka jednu adresu (cs) a EN se vůbec neindexovala → z anglického vyhledávání nechodil
nikdo. Teď má EN vlastní indexovatelné URL a hreflang je propojí s cs.

### Ověřeno
Disk se uvolnil, takže proběhl **plný `next build` (zelený)** — middleware aktivní, SSR i metadata OK.
Pozn.: čtení hlavičky v root layoutu dělá stránky dynamické (SSR na request) — pro tenhle
nízkotraffic web zanedbatelné.

### Beze změny vzhledu
i18n slovník i komponenty beze změny; první render sedí se serverem (bez hydration mismatch).
Přihlášená appka má dál klientský přepínač (localStorage), /en je pro veřejné SEO stránky.

### Deploy
`./deploy/deploy.sh` (jen frontend; žádná migrace).

## [2026-11-08] Serverový render veřejných stránek (SEO + rychlejší první vykreslení)

**Typ:** perf | seo
**Soubory:** `frontend/lib/server-api.ts` (nový), `frontend/app/vyrobci/page.tsx` + `makers-content.tsx`, `frontend/app/vyrobci/[id]/page.tsx` + `maker-content.tsx`, `frontend/app/blog/page.tsx` + `blog-content.tsx`, `frontend/app/blog/[slug]/page.tsx` + `post-content.tsx` (vše upraveno/rozděleno)
**Commit:** nepushováno

### Co bylo změněno
Veřejné stránky (`/vyrobci`, `/vyrobci/[id]`, `/blog`, `/blog/[slug]`) byly klientské —
data se stahovala až v prohlížeči, takže vyhledávač i první vykreslení viděly jen spinner.
Nově je každá **serverová obálka**, která data načte na serveru a předá je stávající vizuální
(klientské) komponentě jako prop:
- **Obsah je rovnou v HTML** (SEO/AI enginy ho vidí; zmizel „načítání" spinner → rychlejší první vykreslení).
- **Per-stránku metadata** přes `generateMetadata` — u profilu tvůrce (jméno + motto/bio + foto jako OG)
  i u článku (titulek + perex + úvodní obrázek jako OG), vč. `canonical`.
- Neexistující profil/článek → správná **404** (`notFound()`).

### Proč
SEO/GEO je u tržiště a hlavně blogu klíčové — obsah musí být v HTML, ne až po JS. A první
vykreslení je svižnější. Odpovídá na „co by obnášel serverový render".

### Beze změny vzhledu a i18n
Vizuální komponenty se jen přesunuly (`*-content.tsx`), JSX je totožné. První render je dál
česky (jako všude), labely řeší klientský `useT` po hydrataci — žádný hydration mismatch.
`force-dynamic` + `no-store` = SSR na request (ne při buildu, kdy backend neběží).

### Poznámka
`tsc --noEmit` zelený. Plný `next build` lokálně blokuje zahlcený disk — build proběhne
v Dockeru při deployi (standardní App Router vzory, async `params`).

## [2026-11-08] Behaviorální navádění + zrychlení načítání

**Typ:** feat | perf
**Soubory:** `.claude/skills/navadeni/SKILL.md` (nový), `frontend/lib/navadeni/*` (nový), `frontend/components/navadeni.tsx` (nový), `frontend/app/globals.css`, `frontend/app/(app)/dashboard/page.tsx`, `frontend/app/layout.tsx`, `frontend/components/maker-story.tsx`, `frontend/app/vyrobci/[id]/page.tsx`, `frontend/app/blog/page.tsx`, `frontend/app/blog/[slug]/page.tsx`
**Commit:** nepushováno

### Behaviorální navádění (dle návodu — uložen jako skill `navadeni`)
Tichá nápověda, která se ukáže, jen když návštěvník „hledá a nenachází", **sama zhasne,
nic nezakrývá, nebere kliknutí**:
- Čistý stavový automat (`lib/navadeni/automat.ts`: PŘÍCHOD→ROZHLÍŽÍ→HLEDÁ→ČTE) + všechna
  čísla v `pravidla.ts`. Žádné bannery/odpočty/naléhavost.
- `components/navadeni.tsx` napojí myš/čas/viditelnost na automat; signál „ticho po aktivitě".
  Při HLEDÁ přidá na cíl třídu `je-navedeno` — tenký jantarový prstenec (CSS `::after`,
  `pointer-events:none`, ~5,5 s a zhasne). Respektuje `prefers-reduced-motion` (bez animace),
  nevyrušuje při psaní do pole, časovač se staví v zavřené kartě, max 3× za návštěvu s klidem.
- Barva `--navadeni` (teplá jantarová) se nikde jinde nepoužívá — stává se „slovníkem" pro „tudy".
- První nasazení: dashboard → nenápadně ukáže na „Přidat první produkt", když nový uživatel
  (má profil, 0 produktů) chvíli váhá.
- **Cookiefree analytika** (měření, jestli navádění pomáhá) je samostatný úkol `handmade-zub`.

### Zrychlení načítání
- **Fonty:** Cormorant 5 vah + kurzíva → 4 váhy bez kurzívy; DM Sans 5 → 4 váhy (700 `font-bold`
  se nikde nepoužívá, kurzíva nadpisů taky ne). Ušetří ~7 font souborů při prvním načtení.
- **Obrázky:** `loading="lazy"` + `decoding="async"` na obrázky ve veřejných seznamech/galeriích
  (výloha, blog, příběh) — nestahují se všechny naráz.

### Perf — k dořešení (follow-up)
Veřejné stránky jsou klientské (fetch po mountu) — serverový render by zrychlil první vykreslení
i SEO. Zvážit `next/image` (potřebuje konfiguraci domén S3).

### Poznámka
`tsc --noEmit` zelený (plný `next build` lokálně blokuje zahlcený disk D:).

## [2026-11-08] Blog — frontend (admin editor + veřejné stránky)

**Typ:** feat
**Soubory:** `frontend/lib/api.ts`, `frontend/app/blog/page.tsx` (nový), `frontend/app/blog/[slug]/page.tsx` (nový), `frontend/app/(app)/admin/blog/page.tsx` (nový), `frontend/components/public-header.tsx`, `frontend/components/nav.tsx`, `frontend/app/page.tsx`, `frontend/app/sitemap.ts`, `frontend/lib/i18n-dict.ts`
**Commit:** nepushováno

### Co bylo změněno
- **Admin správa `/admin/blog`**: seznam článků + editor (název, slug, perex, úvodní obrázek,
  autor, **publikovat/koncept**, obsah přes **TipTap editor** — reuse). Vytvořit/upravit/smazat.
  Přístupné jen adminovi (backend to vynucuje, frontend skryje).
- **Veřejné `/blog`** (výpis publikovaných) a **`/blog/[slug]`** (detail — sanitizované HTML).
- Odkazy „Blog" ve veřejné hlavičce, nav (vč. „Blog (správa)" pro admina) a patičce landingu;
  `/blog` do sitemap.

### Proč
Dokončení blogu — autorka publikuje články sama přes editor, veřejnost je čte (SEO/obsah).

### Způsob provedení
Reuse `StoryEditor` (TipTap) pro obsah i úvodní obrázek (přes existující upload). Veřejné
stránky mimo `(app)` group, čtou `/api/public/blog`. `tsc --noEmit` zelený (plný build lokálně
blokuje zahlcený disk; build poběží v Dockeru).

### Deploy
`./deploy/deploy.sh` (migrace `1759000000000` z předchozího commitu vytvoří tabulku).

## [2026-11-08] Blog — backend (DB + admin CRUD + veřejné čtení)

**Typ:** feat
**Soubory:** `backend/src/blog/*` (nový), `backend/src/migrations/1759000000000-CreateBlogPosts.ts` (nový), `backend/src/app.module.ts`
**Commit:** nepushováno

### Co bylo změněno
Začátek komunity blogem (epic `handmade-xs1`), model DB + admin rozhraní (ne soubory v repu —
autorka publikuje sama). Backend:
- Entita `BlogPost` (slug, title, excerpt, contentHtml, coverImageUrl, authorName, published,
  publishedAt) + migrace `1759000000000`.
- `BlogController` (`/admin/blog`, jen ADMIN) — list/detail/create/update/delete, auto-slug
  (unikátní), HTML článku se **sanitizuje** stejně jako příběh profilu.
- `BlogPublicController` (`/public/blog`) — nepřihlášené čtení **jen publikovaných** (výpis
  bez celého HTML, detail dle slugu).

### Proč
Blog = obsahový marketing + silné SEO/GEO, přivádí návštěvnost. Zvolený model admin-CMS dělá
autorku soběstačnou a znovupoužívá TipTap editor + sanitizaci.

### Způsob provedení
`BlogService` sdílí sanitizér s profilem (`sanitizeStoryHtml`). tsc + 16 testů zelené.

### Další krok
Frontend: admin správa `/admin/blog` (editor) + veřejné `/blog` a `/blog/[slug]`.

### Deploy
`./deploy/deploy.sh` — migrace `1759000000000` vytvoří tabulku při startu.

## [2026-11-08] Tržiště (výloha) — veřejné stránky /vyrobci

**Typ:** feat
**Soubory:** `frontend/lib/api.ts`, `frontend/components/maker-story.tsx` (nový), `frontend/components/public-header.tsx` (nový), `frontend/app/vyrobci/page.tsx` (nový), `frontend/app/vyrobci/[id]/page.tsx` (nový), `frontend/app/(app)/profile/edit/page.tsx`, `frontend/app/sitemap.ts`, `frontend/app/page.tsx`, `frontend/lib/i18n-dict.ts`
**Commit:** nepushováno

### Co bylo změněno
Viditelná část tržiště (navazuje na backendový základ ze stejného dne):
- **`/vyrobci`** — veřejný adresář zveřejněných tvůrců (karty: foto, jméno, motto).
- **`/vyrobci/[id]`** — veřejný profil-příběh + hotové produkty + tlačítka **„Koupit na Etsy/
  Amazon/Fler"** (odkazy na obchod tvůrce; u Etsy deep-link na listing dle `etsyListingId`).
- **Přepínač „Zobrazit můj profil ve veřejné výloze"** v editaci profilu (opt-in `isPublic`).
- Sdílená komponenta `MakerStory` (příběh: šablona i sanitizované custom HTML) a `PublicHeader`.
- `/vyrobci` do sitemap, odkaz „Tvůrci" v patičce landingu.

### Proč
Dokončení první fáze tržiště — tvůrce se zviditelní a posílá zákazníky na svůj marketplace.

### Způsob provedení
Veřejné stránky jsou mimo `(app)` group (bez JWT), čtou nepřihlášené `/api/public/*`.
`tsc --noEmit` zelený (plný `next build` lokálně blokuje zahlcený disk; build poběží v Dockeru).

### Zbývá (follow-up)
Počítání kliků „Koupit" přes affiliate modul; metadata per-page veřejných stránek (chce
server komponenty); klientské i18n má stejné SEO omezení jako zbytek webu.

### Deploy
`./deploy/deploy.sh` (migrace `1758000000000` z předchozího commitu přidá `isPublic`).

## [2026-11-08] Tržiště (výloha) — backendový základ + OpenSpec návrh

**Typ:** feat
**Soubory:** `openspec/changes/marketplace-showcase/*` (nový), `backend/src/migrations/1758000000000-AddMakerPublicFlag.ts` (nový), `backend/src/makers/maker-profile.entity.ts`, `backend/src/makers/makers.service.ts`, `backend/src/public/*` (nový), `backend/src/app.module.ts`
**Commit:** nepushováno

### Co bylo změněno
Začátek epiku „vlastní tržiště" (`handmade-5mr`) — model výloha + affiliate (bez plateb u nás):
- **OpenSpec návrh** `marketplace-showcase` (proposal/design/tasks) — co/proč/jak + úkoly.
- **Opt-in `isPublic`** na profilu (migrace `1758000000000`, default false — GDPR souhlas).
- **`PublicModule`** s nepřihlášenými read-only endpointy:
  - `GET /api/public/makers` — seznam zveřejněných tvůrců.
  - `GET /api/public/makers/:id` — detail tvůrce (příběh) + jeho hotové produkty + odkazy na obchody.
  Ven jen **allowlistovaná bezpečná pole** (žádný e-mail/kvóta/interní stav), neveřejní tvůrci se nevrací.

### Proč
Priorita roadmapy. Veřejná vrstva, která zviditelní tvůrce a posílá zákazníky na jejich
Etsy/Amazon/Fler. Staví na profilu-příběhu, affiliate modulu a SEO.

### Způsob provedení
Samostatný `PublicController` bez `JwtAuthGuard`; data mapovaná explicitním allowlistem
v `PublicService`. Typecheck + 16 testů zelené (tsc nutno s větší pamětí a jest `--runInBand`
kvůli zahlcenému disku/RAM lokálně).

### Další krok
Frontend: přepínač zveřejnění v editaci profilu + veřejné stránky `/vyrobci` a `/vyrobci/[id]`
+ tlačítka „Koupit na …". Bez migrace. Deploy: `1758000000000` přidá sloupec při startu.

## [2026-11-07] Doladění optimalizace: pole „Upravit" (AI přepracuje jen zadané)

**Typ:** feat
**Soubory:** `backend/src/ai/ai.service.ts`, `backend/src/ai/ai.controller.ts`, `frontend/lib/api.ts`, `frontend/app/(app)/products/[id]/page.tsx`, `frontend/lib/i18n-dict.ts`
**Commit:** nepushováno

### Co bylo změněno
Pod hotovou optimalizací je pole „Upravit": uživatel napíše, co změnit (např. „ornament
je jen vepředu, ne na každé hraně"), a AI **zachová stávající text a upraví jen to**. Zvládne
velké opravy i drobnosti. Nový endpoint `POST /products/:id/refine` + klient + UI s loadingem.

### Proč
Dřív byla optimalizace „natvrdo" — když se AI v detailu netrefila, nešlo to doladit než
celou novou analýzou. Požadavek uživatelky.

### Způsob provedení
- `refine()` v AiService: ověření vlastnictví **v dotazu** (IDOR), kontrola kvóty (počítá se
  jako analýza — je to další volání Claude), in-flight zámek proti dvojkliku. Načte nejnovější
  optimalizaci pro platformu, pošle ji Claudovi s instrukcí „změň jen tohle", přepíše text.
  Skóre/konkurence se **nepřepočítává** (refine je o textu, ne o tržních datech).
- Parsing odpovědi AI vytažen do sdíleného `parseOptimizationResponse()` — analyze i refine
  parsují stejně (stejné limity tagů/materiálů/odrážek).
- `npm run check` zelený (tsc + 16 testů — jest nutno `--runInBand` kvůli plnému disku/RAM).
  Frontend `tsc --noEmit` zelený (plný build blokuje plný disk D:).

### Instrukce pro deploy
Standardní `./deploy/deploy.sh`. Bez migrace (refine přepisuje existující řádek optimalizace).

## [2026-11-07] Profil: automatické ukládání konceptu + oprava validační bubliny

**Typ:** feat | fix
**Soubory:** `frontend/app/(app)/profile/edit/page.tsx`, `frontend/lib/i18n-dict.ts`
**Soubory (využito):** `frontend/lib/safe-storage.ts`
**Commit:** nepushováno

### Co bylo změněno
- **Automatické ukládání rozpracovaného konceptu** (do localStorage, debounce 500 ms, klíč
  per uživatel). Přežije reload, pád i zavřenou záložku — text se neztratí. Při načtení se
  koncept obnoví (má přednost před serverem), po úspěšném uložení profilu se smaže. Viditelná
  poznámka to uživateli říká.
- **Oprava validační bubliny:** formulář má `noValidate`, takže nevyskakuje nativní bublina
  „Vyplňte prosím toto pole" mířící do horní lišty (když bylo pole názvu odscrollované). Místo
  toho jasný toast + doscrollování a zaostření na pole názvu.

### Proč
Uživatelka: „není nic víc rozčilujícího, než když se text smaže v polovině psaní." A nativní
validační bublina mířící do menu působila chaoticky.

### Poznámka k fotce profilu
U existujícího profilu se fotka ukládá hned při vložení (už dřív). U nového profilu se drží
s náhledem a nahraje se při prvním uložení — upload ji potřebuje připnout k existujícímu
profilu, takže dřív to nejde. `tsc --noEmit` zelený (plný build blokoval plný disk D:, ne kód).

## [2026-11-07] Export do marketplaců (CSV + copy-ready text)

**Typ:** feat
**Soubory:** `frontend/lib/export.ts` (nový), `frontend/app/(app)/dashboard/page.tsx`, `frontend/app/(app)/products/[id]/page.tsx`, `frontend/lib/i18n-dict.ts`
**Commit:** nepushováno

### Co bylo změněno
Výrobce si teď optimalizovaný obsah stáhne, místo ručního přepisování:
- **Dashboard → „Export do CSV"** — tabulka všech produktů × platforem (název, popis, klíčová
  slova, materiály, Amazon odrážky/search terms, cena, skóre). UTF-8 + BOM, ať Excel čte diakritiku.
- **Detail produktu → „Stáhnout CSV"** (tenhle produkt) + **„Stáhnout text"** — copy-ready blok
  na míru platformě (NÁZEV / POPIS / TAGY / MATERIÁLY / ODRÁŽKY / SEARCH TERMS / CENA).

### Proč
Priorita #3. „Export do marketplaců — ať výrobce nemusí nic přepisovat ručně." (Beads `handmade-1hy`.)

### Způsob provedení
Vše client-side (`lib/export.ts`) — data už frontend má načtená, žádný backend ani migrace.
Tlačítko exportu se na dashboardu ukáže jen když je co exportovat. `next build` zelený.

### Fáze 2 (follow-up)
Nativní formáty marketplaců (Amazon flat-file .xlsm/.txt po kategoriích, přímý push na Etsy
přes OAuth) jsou větší a specifické — založeno zvlášť.

## [2026-11-07] SEO / GEO / AEO — kompletní základ

**Typ:** feat
**Soubory:** `frontend/lib/seo.ts` (nový), `frontend/app/layout.tsx`, `frontend/app/robots.ts` (nový), `frontend/app/sitemap.ts` (nový), `frontend/app/opengraph-image.tsx` (nový), `frontend/public/llms.txt` (nový), `frontend/app/page.tsx`
**Commit:** nepushováno

### Co bylo změněno
- **Metadata** (root layout): `metadataBase`, titulek + šablona, popis, klíčová slova,
  Open Graph, Twitter card, robots index/follow.
- **robots.txt** (`app/robots.ts`) — povoluje veřejné stránky, zakazuje přihlášenou část a /api.
- **sitemap.xml** (`app/sitemap.ts`) — veřejné stránky s prioritami.
- **Strukturovaná data JSON-LD** (schema.org @graph): Organization, WebSite, SoftwareApplication,
  **FAQPage** — pomáhá vyhledávačům i AI odpovědním enginům (GEO/AEO).
- **Viditelná FAQ sekce** na landingu (CS/EN), obsahově shodná s FAQPage JSON-LD.
- **llms.txt** (`public/llms.txt`) — strojově čitelný popis webu pro LLM/AI enginy.
- **Dynamický OG obrázek** (`app/opengraph-image.tsx`, next/og) — branded náhled pro sdílení.

### Proč
Priorita #2. Aby web dobře fungoval v klasickém vyhledávání i v AI odpovědích (ChatGPT,
Perplexity). (Beads epic `handmade-3y5`.)

### Způsob provedení
Sdílený `lib/seo.ts` drží doménu, popis, FAQ (CS/EN) i generátor JSON-LD — jeden zdroj pravdy
pro metadata, strukturovaná data i viditelnou FAQ. Doména default `https://handmade.net`,
přebitelná přes `NEXT_PUBLIC_SITE_URL`. `next build` zelený (/robots.txt, /sitemap.xml,
/opengraph-image se generují).

### Známé omezení
i18n je klientské (první render CS), takže anglický obsah nemá vlastní indexovatelnou URL —
crawlery/enginy vidí CS. Plné vícejazyčné SEO (locale routy + hreflang) je větší věc, založeno
jako follow-up.

### Instrukce pro deploy
`./deploy/deploy.sh`. Po nasazení ověř `https://handmade.net/robots.txt`, `/sitemap.xml`,
`/llms.txt`. Pokud produkční URL není handmade.net, nastav `NEXT_PUBLIC_SITE_URL`.

## [2026-11-07] Bezpečnostní audit — opravy (mass assignment, JWT, helmet, heslo)

**Typ:** fix (security)
**Soubory:** `backend/src/products/products.service.ts`, `backend/src/products/products.controller.ts`, `backend/src/makers/makers.service.ts`, `backend/src/makers/makers.controller.ts`, `backend/src/main.ts`, `backend/src/auth/jwt.strategy.ts`, `backend/src/auth/auth.module.ts`, `backend/src/auth/dto/reset-password.dto.ts`, `backend/package.json` (+helmet)
**Commit:** nepushováno

### Co bylo změněno (nálezy z auditu, epic handmade-eis)
- **#3 Mass assignment (HIGH):** PATCH `/products/:id` a `/makers/profile` braly `@Body()
  Partial<Dto>`, což se za běhu smaže na `Object` → ValidationPipe přeskočil a neodfiltroval
  cizí klíče (`makerId`, `status`, obří `storyHtml`…). Zavedeny validované `UpdateProductDto`
  a `UpdateMakerProfileDto` (allowlist polí).
- **#4 JWT secret (HIGH):** odstraněn veřejně známý fallback `'dev-secret-change-in-production'`;
  `main.ts` nově spadne při startu, pokud `JWT_SECRET` chybí nebo má < 32 znaků.
- **#5 Helmet (MEDIUM):** přidány bezpečnostní hlavičky (`helmet`, CSP vypnutá — JSON API).
- **#6 Síla hesla (LOW):** reset hesla nově vyžaduje písmeno + číslici (jako registrace).

### Proč
Priorita #1 bezpečnost. Nálezy z důkladného auditu celého backendu.

### Způsob provedení
`npm run check` zelený (16 testů). Audit potvrdil jako v pořádku: ownership produktů, admin
RolesGuard, S3 klíče (bez path traversal), limity uploadů, Stripe webhook podpis, sanitizér
HTML, JWT obsah (jen identita). Drobné LOW zbytky jako follow-up (affiliate throttle, validace
query u analyze, externí img v příběhu).

### ⚠️ Instrukce pro deploy — DŮLEŽITÉ
Backend se nově **nespustí bez `JWT_SECRET` (≥32 znaků)** v serverovém `.env`. Před deployem ověř:
```bash
grep JWT_SECRET /opt/handmade/.env    # musí existovat a být dost dlouhý
# když chybí/krátký, vygeneruj a doplň:  openssl rand -base64 48
```
Pokud appka dosud běžela na starém fallbacku, **nastavení nového secretu odhlásí všechny**
(staré tokeny přestanou platit) — to je v pořádku, je to rotace pryč od nebezpečného klíče.

## [2026-11-07] Bezpečnost: oprava IDOR na AI endpointech + 404 u cizích produktů

**Typ:** fix (security)
**Soubory:** `backend/src/ai/ai.service.ts`, `backend/src/ai/ai.controller.ts`, `backend/src/products/products.service.ts`
**Commit:** nepushováno

### Co bylo změněno
- **IDOR `POST /products/:id/analyze`:** `performAnalysis` načítal produkt podle ID bez
  kontroly vlastníka → přihlášený uživatel mohl spustit analýzu na cizím produktu (čtení
  cizích dat, založení optimalizace). Nově se ověřuje vlastnictví V DOTAZU
  (`where: { id, maker: { userId } }`), cizí/neexistující → 404.
- **IDOR `GET /products/:id/optimizations`:** vracel optimalizace kohokoli podle productId
  (endpoint neměl ani `user`). Nově ověřuje vlastnictví produktu, jinak 404.
- **Info-leak:** `products.service.findOne` vracel u cizího produktu 403 (prozradilo
  existenci) → sjednoceno na 404. Zásada 15.3.

### Proč
Priorita #1 bezpečnost. Toto byly reálné IDOR díry (přístup k cizím zdrojům podle ID).
První nálezy; probíhá širší bezpečnostní audit (Beads epic `handmade-eis`).

### Způsob provedení
Vlastnictví se ověřuje v dotazu přes relaci `maker.userId`, ne až po načtení. `npm run
check` zelený (16 testů).

## [2026-11-06] Profil-příběh: custom bohatý editor (druhý režim)

**Typ:** feat
**Soubory:** `backend/src/migrations/1757000000000-AddProfileCustomStory.ts` (nový), `backend/src/makers/maker-profile.entity.ts`, `backend/src/makers/makers.service.ts`, `backend/package.json` (+sanitize-html), `frontend/components/story-editor.tsx` (nový), `frontend/app/(app)/profile/edit/page.tsx`, `frontend/app/(app)/profile/page.tsx`, `frontend/app/globals.css`, `frontend/lib/api.ts`, `frontend/lib/i18n-dict.ts`, `frontend/package.json` (+@tiptap/*, dompurify)
**Commit:** nepushováno

### Co bylo změněno
Druhý režim profilu vedle šablony — **volný bohatý editor** (TipTap): tučné/kurzíva/podtržení/
přeškrtnuté, nadpisy, odrážky/číslování, **zarovnání** (vlevo/střed/vpravo), **barva textu**,
**font**, **vkládání obrázků**. Přepínač „Šablona / Volný editor" v editaci. Nové sloupce
`storyMode` + `storyHtml` (migrace `1757000000000`). Veřejný profil renderuje podle režimu.

### Proč
Pokrývá původní vizi „velmi variabilně editovatelné" pro ty, kdo chtějí psát volně, ne přes
otázky. (Beads `handmade-adq.4`.)

### Bezpečnost (review — `handmade-adq.4` podúkol)
Ukládáme HTML od uživatele → riziko XSS. Obrana:
- **Server (primární):** `sanitizeStoryHtml()` v `makers.service` čistí HTML allowlistem
  (povolené tagy, styly color/text-align/font-family, obrázky jen http(s), `<a>` dostane
  rel/target). Běží PŘED uložením v create i update, nejde obejít (zásada 15.3). Zahazuje
  `<script>`, `on*` handlery, `javascript:` odkazy.
- **Klient (druhá obrana):** DOMPurify při zobrazení.
- Editor jen na klientovi (`next/dynamic` ssr:false) — bez hydration mismatche.

### Nové závislosti (bod 09)
Frontend: `@tiptap/*` (react, starter-kit, text-style, color, font-family, text-align, image)
+ `dompurify` (~54 balíčků, WYSIWYG je největší kus profilu). Backend: `sanitize-html`.

### Poznámka
Unit test sanitizéru odložen: Jest si u `sanitize-html` vybírá ESM variantu `htmlparser2`
a padá na „import outside a module"; runtime v Node/Dockeru je v pořádku (CJS). Doladit
Jest/ESM config později. `npm run check` zelený (16 testů), `next build` zelený.

### Instrukce pro deploy
`./deploy/deploy.sh` — migrace `1757000000000` přidá `storyMode`+`storyHtml` při startu backendu.

## [2026-11-06] Profil-příběh: obrázky proložené mezi odstavci

**Typ:** feat
**Soubory:** `backend/src/migrations/1756000000000-AddProfileStoryImages.ts` (nový), `backend/src/makers/maker-profile.entity.ts`, `backend/src/makers/makers.service.ts`, `backend/src/makers/makers.controller.ts`, `frontend/lib/api.ts`, `frontend/lib/story-template.ts`, `frontend/lib/i18n-dict.ts`, `frontend/app/(app)/profile/edit/page.tsx`, `frontend/app/(app)/profile/page.tsx`
**Commit:** nepushováno

### Co bylo změněno
Ke každé otázce příběhu lze přidat obrázek; na profilu se zobrazí pod daným odstavcem, takže
příběh je ilustrovaný. Model: `storyImages` = mapa { klíčOtázky: URL } (migrace `1756000000000`).
Nový endpoint `POST /makers/profile/story-image` nahraje obrázek do S3 a vrátí jen URL (profil
nemění → jde přidat i při zakládání). V editaci náhled + odebrání u každé otázky.

### Proč
Aby profil vypadal jako opravdová stránka s příběhem, ne jen bloky textu. (Beads `handmade-adq.6`.)

### Způsob provedení
`buildStoryBlocks()` složí odstavce + obrázky v pořadí otázek. Obrázky jedou přes existující
klientskou kompresi. `npm run check` zelený (16 testů), `next build` zelený.

### Instrukce pro deploy
`./deploy/deploy.sh` — migrace `1756000000000` přidá sloupec `storyImages` při startu backendu.

## [2026-11-06] Profil jako příběh — šablona, motto, nabídka citátů

**Typ:** feat
**Soubory:** `backend/src/migrations/1755000000000-AddProfileStory.ts` (nový), `backend/src/makers/maker-profile.entity.ts`, `backend/src/makers/makers.service.ts`, `frontend/lib/story-template.ts` (nový), `frontend/lib/api.ts`, `frontend/lib/i18n-dict.ts`, `frontend/app/(app)/profile/edit/page.tsx`, `frontend/app/(app)/profile/page.tsx`
**Commit:** nepushováno

### Co bylo změněno
První dávka funkce „profil jako příběh tvůrce":
- **Režim šablona:** 6 řízených otázek (jak jste začínal(a), co tvoříte, čím jste jedineční,
  inspirace, co má vědět zákazník, sen). Z odpovědí se na veřejném profilu složí souvislý
  příběh — bez zobrazení otázek. Prázdná šablona → padá se na staré `bio`.
- **Motto / citát** pod jménem tvůrce + **nabídka kurátorovaných citátů** na výběr (pro ty,
  kdo nevědí, co napsat).
- DB: nové sloupce `motto` (text) a `storyAnswers` (jsonb) na `maker_profiles` (migrace
  `1755000000000`, idempotentní).

### Proč
Profil byl jen krátký odstavec. Příběh prodává víc než popis; šablona s otázkami pomůže
i těm, kdo neví, jak o sobě psát. (Beads epic `handmade-adq`.)

### Způsob provedení
Šablona otázek sdílená mezi editací a zobrazením (`lib/story-template.ts`, `buildStory()`),
texty otázek v i18n (CS/EN). `npm run check` zelený (16 testů), `next build` zelený.
Custom bohatý editor a obrázky v příběhu jsou samostatné následné úkoly.

### Instrukce pro deploy
Standardní `./deploy/deploy.sh` — migrace `1755000000000` přidá sloupce při startu backendu.

## [2026-10-23] Zámek proti dvojkliku na „Spustit analýzu"

**Typ:** feat
**Soubory:** `backend/src/ai/in-flight-lock.ts` (nový), `backend/src/ai/in-flight-lock.spec.ts` (nový), `backend/src/ai/ai.service.ts`
**Commit:** nepushováno

### Co bylo změněno
Nová třída `InFlightLock` a zámek v `AiService.analyze` (klíč = uživatel+produkt+platforma).
Druhá souběžná analýza téhož produktu/platformy vrátí 409 „Analýza právě probíhá".

### Proč
Dvojklik / dvojí odeslání by spustilo dvě volání Claude (náš náklad) a založilo
duplicitní optimalizaci. Frontend sice tlačítko během běhu zakazuje, ale backend to
nekryl (retry, víc záložek, přímé API). (Beads `handmade-w6k`, zásada 15.4.)

### Způsob provedení
Rozhodnutí „pustit/nepustit" vytaženo do čisté třídy `InFlightLock` (4 testy). In-memory
(jedna instance backendu); při více instancích by bylo potřeba zamykat v DB/Redisu.
Etsy a Amazon téhož produktu můžou běžet souběžně (platforma je v klíči). `npm run check`
zelený (16 testů).

## [2026-10-23] KRITICKÉ: duplicitní AuthProvider rozbíjel přihlášení

**Typ:** fix
**Soubory:** `frontend/app/(auth)/layout.tsx`
**Commit:** nepushováno

### Co bylo změněno
Z `(auth)/layout.tsx` odebrán vlastní `<AuthProvider>` — root (`app/providers.tsx`)
ho už dodává celé aplikaci.

### Proč
Přihlášení „probliklo" zpět na login bez chybové hlášky; konzole hlásila 401 na
`/auth/me`. Příčina: `AuthProvider` byl instancovaný DVAKRÁT — jednou v rootu (obsluhuje
chráněné stránky `(app)`) a podruhé v `(auth)/layout` (obsluhuje login). Přihlášení
nastavilo uživatele do vnitřní (login) instance, ale `router.push('/dashboard')` ji
zahodil a chráněné stránky četly root instanci, která o přihlášení nevěděla → `user=null`
→ okamžitý redirect zpět na /login. 401 na `/auth/me` byl z marného dotazu root instance
starým/žádným tokenem. Login přitom proběhl úspěšně, proto žádná chybová hláška.

### Způsob provedení
Jeden provider = jeden sdílený stav. `next build` zelený. Audit zbytku auth části:
login/registrace/reset/ověření/zapomenuté heslo mají korektní chybové i úspěšné stavy;
backend vrací srozumitelné hlášky. Drobnost k dořešení: backendové hlášky a stránky
verify-email/forgot-password jsou jen česky (EN uživatel vidí češtinu).

## [2026-10-15] Zobrazení hesla (oko) na auth formulářích

**Typ:** fix
**Soubory:** `frontend/components/ui/password-input.tsx` (nový), `frontend/app/(auth)/login/page.tsx`, `frontend/app/(auth)/register/page.tsx`, `frontend/app/(auth)/reset-password/page.tsx`

### Co bylo změněno
Nová komponenta `PasswordInput` s přepínačem „zobrazit/skrýt" (oko) nasazena do login,
registrace i reset hesla.

### Proč
Uživatelka si při resetu nastavila jiné heslo, než si myslela: prohlížeč jí do skrytých
polí vecpal staré heslo (i s tečkou na konci), kvůli puntíkům to neviděla, a pak se tím
„svým" heslem nemohla přihlásit. Reset cesta v kódu byla přitom správná — problém byl
neviditelný vstup. S okem uživatel vidí přesně, co nastavuje a zadává. Doplňuje skryté
`username` pole na reset formuláři (viz commit d9d7e05), které bránilo tomu dosazování.

## [2026-10-15] Rate limiting na auth endpointech (ochrana proti botům)

**Typ:** feat
**Soubory:** `backend/package.json`, `backend/package-lock.json`, `backend/src/main.ts`, `backend/src/app.module.ts`, `backend/src/auth/auth.controller.ts`
**Commit:** nepushováno

### Co bylo změněno
Přidán `@nestjs/throttler` a limity na citlivé auth endpointy (klíč = IP klienta):
- `register` 10/hod, `login` 10/min, `forgot-password` 5/hod, `reset-password` 10/hod.
- `main.ts`: `app.set('trust proxy', 1)` — aby limiter viděl reálnou IP z X-Forwarded-For, ne IP nginx.
- Guard NEní globální — jen na těchto endpointech, ať rate limit neomezí běžný provoz.

### Proč
V DB bylo 441 neověřených účtů — nejspíš spam registrace. Registrace neměla žádnou
brzdu. Ověření e-mailu při loginu kryje zneužití AI, tohle kryje samotné hromadné
zakládání účtů a hádání hesel. (Beads `handmade-956`.)

### Způsob provedení
`npm run check` zelený (typecheck + 12 testů). Při překročení limitu vrací endpoint 429.

### ⚠️ Závislost na nginx
Aby se limit počítal per-IP a ne per-proxy, musí nginx v `/api` bloku posílat
`proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;` (a ideálně i
`proxy_set_header X-Real-IP $remote_addr;`). Bez toho by se všichni počítali jako jedna IP.

## [2026-10-15] AppController zaregistrován v AppModule (/api a /api/health fungují)

**Typ:** fix
**Soubory:** `backend/src/app.module.ts`
**Commit:** nepushováno

### Co bylo změněno
Do `AppModule` doplněno `controllers: [AppController]` + `providers: [AppService]`.

### Proč
Na produkci vracelo `/api/health` i `/api` NestJS 404 a deploy skript falešně hlásil
„backend neodpověděl". Logy ukázaly, že se `AppController` vůbec nemapuje — v `AppModule`
nebyl zaregistrovaný. Health endpoint tak byl mrtvý kód; přehlíželo se to, dokud ho
nezačal ověřovat deploy skript. (Nebyl to problém portu — port 3001 byl správně.)

### Způsob provedení
`npm run check` zelený. Po deployi `curl http://127.0.0.1:3001/api/health` → `{"status":"ok"}`
a deploy skript doběhne čistě.

## [2026-10-15] Oprava registrace a přihlašování (UX + ověření e-mailu + síla hesla)

**Typ:** fix
**Soubory:** `frontend/lib/api.ts`, `frontend/app/(auth)/register/page.tsx`, `frontend/lib/i18n-dict.ts`, `backend/src/auth/auth.service.ts`, `backend/src/auth/dto/register.dto.ts`
**Commit:** nepushováno

### Co bylo změněno
- **Bounce bez hlášky opraven:** `api.ts` už nepřesměrovává na /login při 401 z `/auth/*` —
  tam 401 znamená „špatné údaje" a patří k zobrazení hlášky, ne k odhlášení. Redirect
  zůstává jen pro přihlášené requesty (vypršelá session).
- **Jasná obrazovka po registraci:** místo bliknutí toastu + redirectu ukáže registrace
  trvalý stav „Zkontrolujte svůj e-mail" s adresou a odkazem na přihlášení.
- **Ověření e-mailu vynuceno při loginu:** backend `login()` vrací 403 se srozumitelnou
  hláškou, dokud není e-mail potvrzený (Google účty jsou ověřené automaticky).
- **Silnější heslo:** min 8 znaků + aspoň jedno písmeno a číslice (frontend hint i backend
  DTO `@Matches`). „helloworld" nově neprojde.

### Proč
Nový uživatel přes e-mail uvízl: po registraci netušil, že má ověřit e-mail, a přihlášení
se bez vysvětlení vracelo na /login. Hlášeno uživatelkou.

### Způsob provedení
Viz Beads epic `handmade-9gb`. `npm run check` zelený (typecheck + 12 testů), frontend
`next build` zelený. i18n klíče doplněny CS i EN.

### Instrukce pro deploy (pokud potřeba)
Po deployi: existující NEOVĚŘENÉ e-mailové účty se nově nepřihlásí. Pokud nějaké jsou
(testovací), označ je jako ověřené v DB:
`UPDATE users SET "emailVerified" = true WHERE "emailVerified" = false AND "googleId" IS NULL;`
(nebo jen pro konkrétní e-maily přidáním `AND email IN ('…')`). Follow-up `handmade-9gb.5`:
endpoint „znovu poslat ověřovací e-mail".

## [2026-10-14] Oprava buildu: Stripe apiVersion se neuvádí

**Typ:** fix
**Soubory:** `backend/src/billing/billing.service.ts`
**Commit:** nepushováno

### Co bylo změněno
Z konstruktoru Stripe odebrán `apiVersion`. (Opravuje předchozí záznam z 2026-09-22,
kde byl srovnán na `2026-06-24.dahlia` — to byla chyba.)

### Proč
Docker build na serveru spadl: `TS2322: Type '2026-06-24.dahlia' is not assignable to
type '2026-05-27.dahlia'`. Typ `apiVersion` je literálový union vázaný na přesnou verzi
balíčku stripe. Lokální `node_modules` měla stripe 22.3.2 (chce 06-24), ale
`package-lock.json` pinuje 22.2.0 (chce 05-27). Docker dělá `npm ci` z lockfile → jiná
verze → jiný očekávaný řetězec. Lokální typecheck proto klamal.

### Způsob provedení
`apiVersion` je v typu volitelný (`apiVersion?`), takže ho stačí vynechat — SDK použije
verzi, pro kterou je sestavené, a build projde na 22.2.0 i 22.3.2. `npm run check` zelený
(typecheck + 12 testů). Poznatek uložen přes `bd remember`. Billing stále není naživo; až
půjde do provozu, verzi připnout podle tehdy nainstalovaného SDK a sjednotit `npm ci`.

## [2026-09-22] Deploy skript s úklidem jen našeho projektu

**Typ:** feat | config
**Soubory:** `deploy/deploy.sh` (nový), `.gitattributes` (nový), `CLAUDE.md`
**Commit:** nepushováno

### Co bylo změněno
Nový `deploy/deploy.sh` — jednou příkazem nasadí novou verzi na serveru:
`git pull --ff-only` → build → `up -d` → počká na `/api/health` (až 60 s) →
uklidí staré images. Předloha z AlmostThere přizpůsobená našemu stacku.

### Proč
Aby se nasazovalo jedním krokem místo ručních `git pull` + docker příkazů, a
aby se serverový prostor sám udržoval uklizený — **ale jen pro tento projekt**.

### Způsob provedení
- **Úklid jen našeho projektu:** místo globálního `docker image prune` /
  `docker builder prune` (které by sáhly na almostthere/skrytokraj/familyfood)
  si skript zapamatuje ID images našich služeb PŘED buildem (`docker compose
  images -q`) a po nasazení smaže jen ty, které už nejsou aktuální. `docker
  image rm ... || true` nikdy nesmaže běžící ani cizí image.
- **Migrace:** nemáme samostatnou službu `migrate` (TypeORM `migrationsRun=true`
  spustí migrace při startu backendu). Ověření schématu zastane health check:
  když migrace spadne, backend nenaběhne a `/api/health` neodpoví → skript skončí
  chybou, nová verze nikdy nepojede nad starým schématem.
- **Úklid až po health checku** — kdyby nová verze byla rozbitá, staré images
  zůstanou pro rychlý ruční rollback.
- **`.gitattributes`** vynucuje LF u `*.sh`, aby CRLF z Windows nerozbil shebang
  na Linuxu. Skript je commitnutý s executable bitem. Ověřeno `bash -n`.

### Instrukce pro deploy (pokud potřeba)
Na serveru jednorázově: `chmod +x /opt/handmade/deploy/deploy.sh` (nebo se
přenese executable bit z gitu po `git pull`). Pak stačí `/opt/handmade/deploy/deploy.sh`.

## [2026-09-22] Zavedení osvědčených zásad z AlmostThere (bezpečné úložiště, health check, testy, pravidla)

**Typ:** feat | refactor | docs
**Soubory:** `frontend/lib/safe-storage.ts` (nový), `frontend/lib/api.ts`, `frontend/lib/auth-context.tsx`, `frontend/lib/i18n.tsx`, `frontend/components/cookie-consent.tsx`, `frontend/app/auth/callback/page.tsx`, `backend/src/app.controller.ts`, `backend/src/app.controller.spec.ts`, `backend/src/ai/market-score.spec.ts` (nový), `backend/src/billing/billing.service.ts`, `backend/package.json`, `docker-compose.prod.yml`, `CLAUDE.md`
**Commit:** nepushováno

### Co bylo změněno
Přenesli jsme do projektu užitečná pravidla z příručky projektu AlmostThere:
- **Bezpečné úložiště (bod 05):** nový `frontend/lib/safe-storage.ts` (getStored/setStored/removeStored, vše v try/catch). Všech 5 konzumentů `localStorage` (api, auth-context, i18n, cookie-consent, auth callback) napojeno přes něj — Firefox v přísném režimu jinak hodí výjimku i při čtení a shodí stránku.
- **Health check (bod 08):** `GET /api/health` v `app.controller.ts` se dotazuje i databáze (`SELECT 1`) a vrací 200/503. Pro externího hlídače.
- **První reálné testy (bod 07):** `market-score.spec.ts` (10 testů čisté rozhodovací logiky skóre) + přepsaný `app.controller.spec.ts` (health, obě větve). Nový skript `npm run check` = typecheck + testy (bez DB/internetu). Testy pojmenované jako popis chyby.
- **Pravidla (body 01–08):** nová sekce 15 v `CLAUDE.md` mapující zásady na náš stack, s odkazy na reálné soubory.
- **stop_grace_period 60s** na backend v `docker-compose.prod.yml` (bod 08 — analýza volá Claude, výchozích 10 s by ji při deployi utnulo).
- **ETSY_API_KEY** doplněn do `environment` backendu v compose — dosud chyběl, klíč z `.env` by se do kontejneru nepropsal.

### Proč
Ověřená pravidla, která v AlmostThere odhalila reálné chyby až u uživatelů. Bod 06 (JWT nese jen identitu) už jsme měli splněný. Doplnění ETSY_API_KEY do compose je zároveň nutná podmínka pro chystané zapnutí reálného skóre konkurence.

### Způsob provedení
Mechanické napojení úložiště přes helper; health endpoint injektuje `DataSource`; billing `apiVersion` srovnán na `2026-06-24.dahlia` (verze nainstalovaného SDK), aby byl typecheck zelený. Backend `npm run check`: typecheck 0 chyb, 12 testů zelených. Frontend `tsc --noEmit` čistý.

### Instrukce pro deploy (pokud potřeba)
Standardní `git pull && docker compose -f docker-compose.prod.yml up -d --build`. Health check po deployi ověříš: `curl -s http://127.0.0.1/api/health` → `{"status":"ok"}`.

## [2026-07-23] GDPR, cookie lišta a kontaktní e-mail

**Typ:** feat
**Soubory:** `frontend/app/gdpr/page.tsx` (nový), `frontend/components/cookie-consent.tsx` (nový), `frontend/app/layout.tsx`, `frontend/app/page.tsx`, `frontend/app/podminky/page.tsx`, `frontend/app/(auth)/register/page.tsx`

### Co bylo změněno
- **GDPR** — nová veřejná stránka `/gdpr` (zásady zpracování osobních údajů): jaké údaje, účel a právní základ, zpracovatelé (vč. předání do USA k Anthropic AI), doba uchování, práva subjektu + stížnost u ÚOOÚ, cookies, kontakt.
- **Cookie lišta** (`cookie-consent.tsx`) — v root layoutu, na všech stránkách. Poctivá: aplikace používá jen technicky nezbytné místní úložiště (přihlašovací token), žádné sledovací/analytické cookies — proto je to informace s potvrzením „Rozumím" (uloží se do localStorage), ne falešný accept/reject souhlas.
- **Kontaktní e-mail** sjednocen na `info@handmade.net` (patička, podmínky, GDPR).
- **Odkazy** GDPR doplněny do patičky, podmínek a k registraci („vytvořením účtu souhlasíte s…").

### Proč
Etsy i obecně EU provoz vyžadují zásady zpracování osobních údajů a informaci o cookies. Uživatelka dodala kontaktní e-mail `info@handmade.net`.

### Způsob provedení
Audit potvrdil, že appka ukládá jen `access_token` v localStorage (JWT), backend nenastavuje žádné cookies, žádná analytika — cookie lišta proto nelže a nenabízí odmítnutí něčeho, co neexistuje. GDPR text čerpá z reálného stavu zpracovatelů (Anthropic USA, Hetzner EU, Resend, Stripe, Etsy bez osobních údajů).

### ⚠️ Potřeba od uživatele
V `/gdpr` a `/podminky` doplnit `[DOPLŇTE …]` (správce: jméno/firma, IČO, sídlo) a u předání do USA nechat právně ověřit mechanismus (standardní smluvní doložky). Pak smazat žluté poznámky. Zprovoznit schránku `info@handmade.net`.

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```
Bez DB změn (jen frontend).

---

## [2026-08-07] Optimalizace na míru marketplacům (reálná pole platforem)

**Typ:** feat
**Soubory:** `backend/src/migrations/1754000000000-AddPlatformFields.ts` (nový), `backend/src/ai/ai-optimization.entity.ts`, `backend/src/ai/ai.service.ts`, `frontend/lib/api.ts`, `frontend/lib/i18n-dict.ts`, `frontend/app/(app)/products/[id]/page.tsx`, `frontend/app/(app)/napoveda/page.tsx`, `CLAUDE.md`

### Co bylo změněno
AI teď generuje **pole, která daná platforma reálně vyplňuje**, ne pořád stejnou strukturu:
- **Etsy** — název ≤140 znaků, **13 tagů (každý ≤20 znaků**, tvrdý limit Etsy — ořezáváme), **materiály**.
- **Amazon Handmade** — **5 bullet pointů** + **search terms** (skryté, ≤240 znaků), žádné tagy.
- **Fler** — české tagy + materiály, celý výstup česky.

Detail produktu zobrazuje pole popsaná názvy dané platformy, každé s kopírováním (bullet points se kopírují jako odrážkový seznam). Nápověda aktualizována.

### Proč
Uživatelé kopírují výstup do konkrétního marketplacu. Když dostanou přesně jeho pole (a v jeho limitech — např. Etsy tag ≤20 znaků), je to rovnou použitelné. Otevírá to i budoucí export.

### Způsob provedení
Prompt v `ai.service` se větví podle `platform` (struktura polí) × `lang` (české překlady u Etsy/Amazon v CS verzi). Extra pole (`materials`, `bulletPoints`, `searchTerms`) se ukládají do nového JSONB sloupce `platformFields` (migrace). `keywords` drží tagy. Konkurence/skóre používá tagy jako dřív (jen přejmenovaná proměnná).

### Instrukce pro deploy
```bash
cd /opt/handmade && git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```
Migrace `platformFields` proběhne sama.

---

## [2026-07-23] Etsy compliance: obchodní podmínky, doložka, neukládání dat konkurence

**Typ:** feat
**Soubory:** `frontend/app/podminky/page.tsx` (nový), `backend/src/migrations/1753300000000-SlimCompetitionStorage.ts` (nový), `backend/src/ai/ai-optimization.entity.ts`, `backend/src/ai/market-score.ts`, `backend/src/ai/ai.service.ts`, `backend/src/ai/ai.controller.ts`, `frontend/lib/api.ts`, `frontend/app/(app)/products/[id]/page.tsx`, `frontend/app/page.tsx`, `frontend/app/(app)/napoveda/page.tsx`, `CLAUDE.md`

### Co bylo změněno
- **Surová data konkurence se už neukládají.** Kvůli Etsy API Terms (zákaz skladovat obsah Etsy a zobrazovat data starší 6 h) se do DB ukládá jen odvozené skóre a nový **textový závěr** `marketConclusion` (`buildMarketConclusion()`). Konkrétní čísla (počty, ceny, tagy) se vrací přechodně v odpovědi na analýzu a uživateli se ukážou **jednou** s upozorněním „tato data neukládáme". Po reloadu zmizí, zůstane závěr.
- **Migrace** zrušila sloupce `competitorCount/priceMin/Median/Max/priceCurrency/competitorTags`, přidala `marketConclusion`.
- **Obchodní podmínky** — nová veřejná stránka `/podminky` (ToS + ochrana soukromí + tržiště třetích stran + kontakt). Místa s právními údaji provozovatele označena `[DOPLŇTE …]`.
- **Povinná doložka Etsy** („…not endorsed or certified by Etsy, Inc.") pod každou Etsy optimalizací, v patičce landing page a v podmínkách.
- Patička landing page doplněna o odkazy Obchodní podmínky + Kontakt.

### Proč
Etsy API Terms (přečteny na žádost uživatele) vyžadují: neukládat obsah Etsy natrvalo, uvádět atribuční doložku, mít viditelné ToS, privacy policy a kontaktní e-mail. Uživatelka zvolila řešení „data ukázat jednou + uložit jen závěr".

### Způsob provedení
Surová data cestují jako `competition` v odpovědi na `POST /analyze` (controller je přilepí k entitě v odpovědi, do DB se neukládají). Frontend je zobrazí jen z čerstvé odpovědi; uložený `marketConclusion` se ukazuje vždy.

### ⚠️ Potřeba od uživatele
1. V `/podminky` doplnit `[DOPLŇTE …]` — provozovatel (jméno/firma, IČO, sídlo) a skutečný kontaktní e-mail; pak smazat žlutou poznámku.
2. Zajistit funkční schránku `podpora@handmade.net` (nebo změnit e-mail v patičce, podmínkách a doložkách).

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```
Migrace proběhne sama.

---

## [2026-07-23] Analýzy zvlášť pro každou platformu + přidán český Fler

**Typ:** feat
**Soubory:** `backend/src/ai/ai.service.ts`, `backend/src/ai/ai.controller.ts`, `frontend/lib/api.ts`, `frontend/app/(app)/products/[id]/page.tsx`, `frontend/app/(app)/napoveda/page.tsx`

### Co bylo změněno
- **Analýzy pro různé platformy se už nepřekrývají v zobrazení.** Produkt může mít analýzu pro Etsy, Amazon i Fler zároveň a všechny zůstanou. Detail produktu zobrazuje analýzu pro právě vybranou platformu; u platforem s hotovou analýzou je na přepínači fajfka ✓.
- **Přidán český marketplace Fler** jako třetí platforma. Výstup analýzy je pro Fler **rovnou česky** (název, popis, klíčová slova i cenové doporučení) — bez anglického originálu a překladu.

### Proč
Data se ve skutečnosti nikdy nepřepisovala — `ai.service` vždy vytváří nový řádek. Problém byl jen v UI: `latestOpt` ukazoval poslední analýzu bez ohledu na platformu, takže po analýze pro Amazon „zmizela" ta pro Etsy. Uživatelé potřebují mít obě/všechny.

Fler byl přidán na zkoušku jako lokální varianta pro český trh.

### Způsob provedení
- Frontend drží **všechny** analýzy (`optimizations[]`) a odvozuje zobrazenou podle vybrané platformy (`displayedOpt = find(platform)`, seznam řazen od nejnovější). Backend se v ukládání neměnil.
- Prompt v `ai.service` se pro Fler větví: JSON schéma i jazyk jsou české, pole `title_czech`/`description_czech`/`pricing_recommendation_czech` zůstanou prázdná (frontend český blok zobrazuje jen když je neprázdný, takže žádná redundance).
- Nový typ `Platform = 'etsy' | 'amazon' | 'fler'` sdílený backend/frontend. Konkurence z Etsy zůstává jen pro Etsy (Fler i Amazon mají AI skóre).

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```
Bez DB změn (analýzy se ukládaly po řádcích už dřív).

---

## [2026-07-23] Přehled konkurence z Etsy + skóre z reálného trhu

**Typ:** feat
**Soubory:** `backend/src/common/etsy/etsy.service.ts` (nový), `backend/src/common/etsy/etsy.module.ts` (nový), `backend/src/ai/market-score.ts` (nový), `backend/src/migrations/1753200000000-AddCompetitionData.ts` (nový), `backend/src/ai/ai-optimization.entity.ts`, `backend/src/ai/ai.service.ts`, `backend/src/ai/ai.module.ts`, `frontend/lib/api.ts`, `frontend/app/(app)/products/[id]/page.tsx`, `frontend/app/(app)/napoveda/page.tsx`, `.env.example`, `CLAUDE.md`

### Co bylo změněno
- **`EtsyService`** — vyhledá aktivní konkurenční listingy na Etsy Open API v3 a vrátí snímek: počet nabídek, cenové rozpětí (min/medián/max) a nejčastější tagy.
- **`market-score.ts`** — spočítá skóre konkurenceschopnosti 0–100 z reálných dat: cenová pozice (0–40) + nasycenost trhu (0–30) + relevance klíčových slov vůči tagům konkurence (0–30).
- **`ai.service.ts`** — u Etsy analýz (a jen když je klíč) nahradí odhad AI skóre z trhu a uloží snímek konkurence. Pole `scoreSource` = `'market'` / `'ai'`.
- **Frontend** — u výsledku štítek zdroje skóre („★ z reálného trhu" / „odhad AI") a přehled konkurence (počet, ceny, porovnání vlastní ceny, tagy). Nápověda aktualizována.
- **Migrace** pro nové sloupce na `ai_optimizations`.

### Proč
Skóre bylo dosud jen subjektivní odhad AI bez reálných dat (viz předchozí diskuze). Výrobci potřebují skutečný přehled o konkurenci — kolik jí je a za kolik prodává — a skóre opřené o data.

### Způsob provedení
**Fail-safe a additivní.** Bez `ETSY_API_KEY` nebo při jakékoliv chybě Etsy API vrací `EtsyService` `null` a analýza proběhne se stávajícím AI skóre — nic se nerozbije. Veškerá znalost Etsy je izolovaná v `EtsyService`, zbytek aplikace pracuje s neutrálním `CompetitionSnapshot`.

**Amazon záměrně vynechán** — nemá veřejné vyhledávací API, takže tam zůstává odhad AI (v UI i nápovědě přiznáno).

Nová DB pole mají **migraci** (na rozdíl od minulé chyby s VIP).

### ⚠️ Potřeba od uživatele
1. Zaregistrovat aplikaci na https://www.etsy.com/developers a získat „Keystring".
2. Doplnit `ETSY_API_KEY=...` do `.env` na serveru.
3. **Ověřit proti reálnému API** (nešlo otestovat bez klíče): endpoint `/listings/active`, tvar ceny `{amount, divisor, currency_code}`, pole `count`/`results`/`tags`. Vše je v jediné metodě `EtsyService.searchCompetition()`, případná úprava je lokální.

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```
Migrace proběhne sama. Bez `ETSY_API_KEY` funguje vše jako dosud (AI skóre); po doplnění klíče se u Etsy analýz objeví reálný přehled.

---

## [2026-07-21] HOTFIX: chybějící migrace pro VIP sloupce shodila přihlášení

**Typ:** fix
**Soubory:** `backend/src/migrations/1753100000000-AddVipAccounts.ts` (nový)
**Commit:** nepushováno

### Co bylo změněno
Přidána migrace, která vytvoří sloupce `users.isVip` a `users.vipUntil`.

### Proč
Commit `94aca93` přidal tyto sloupce do entity `User`, **ale bez migrace**. Na produkci běží `NODE_ENV=production`, takže `synchronize` je vypnuté a sloupce se nevytvořily. TypeORM je přesto vkládal do každého SELECTu nad `users` — a protože přihlášení začíná načtením uživatele, **spadlo přihlášení včetně Google OAuth** na `column User.isVip does not exist` (HTTP 500 na `/api/auth/google/callback`).

Chyba vznikla tím, že CLAUDE.md (sekce 4 a bod 2 v TODO) uvádí `synchronize: true` a migrace jako nedodělek — ve skutečnosti už projekt migrace používá (`src/migrations/`, `migrationsRun: true`) a server na produkčním NODE_ENV běží. **Sekce 4 a bod 2 v CLAUDE.md je proto potřeba opravit**, jinak se to zopakuje.

### Způsob provedení
Raw SQL s `ADD COLUMN IF NOT EXISTS` místo `queryRunner.addColumns()` — sloupce mohly být doplněny ručně při hašení výpadku a `addColumns()` by pak selhalo. Migrace je tak idempotentní.

Ověřeno, že jiná drift neexistuje: od poslední migrace (`bd30275`) sahal do entit jen commit `94aca93`.

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```
Migrace se spustí sama při startu backendu (`migrationsRun: true`). Ověření:
```bash
docker compose -f docker-compose.prod.yml exec postgres \
  psql -U handmade -d handmade -c '\d users' | grep -i vip
```

---

## [2026-07-21] Srozumitelné chyby AI analýzy místo „Internal server error"

**Typ:** fix
**Soubory:** `backend/src/ai/ai.service.ts`
**Commit:** nepushováno

### Co bylo změněno
Volání Anthropic API je obalené v try/catch a chyby překládá nová metoda `translateAnthropicError()`:

| Příčina | HTTP | Co uvidí uživatel |
|---|---|---|
| Vyčerpaný kredit / neplatný API klíč | 503 | „AI analýza je dočasně nedostupná kvůli technickému problému na naší straně… Kvóta se vám nestrhla." |
| Rate limit (429) | 429 | „Právě teď probíhá hodně analýz naráz…" |
| Přetížení (500/529) | 503 | „AI služba je momentálně přetížená…" |
| Výpadek sítě | 503 | „Nepodařilo se spojit s AI službou…" |

Skutečná příčina jde přes `Logger` do server logu, uživateli se neukazuje.

### Proč
Když došel kredit na Anthropic API, SDK vyhodilo výjimku, kterou nikdo nechytal — NestJS ji převedl na **500 „Internal server error"**. Uživatel neměl šanci zjistit, co se děje, a klikal na „Spustit znovu" dokola (viz opakované 500 v konzoli).

### Způsob provedení
Použity typované třídy z `@anthropic-ai/sdk` (`APIError`, `RateLimitError`, `AuthenticationError`, `APIConnectionError`) místo porovnávání textu chyby.

Dvě věci, na kterých záleží:
- **Nikdy nevracíme 401.** Frontend na 401 maže token a odhlašuje (`lib/api.ts`), takže vypršelý API klíč *platformy* by uživatele vyhodil z jeho vlastního účtu. Auth chyby proto mapujeme na 503.
- **`APIConnectionError` se kontroluje před `APIError`** — v TS SDK je jeho podtřídou, při opačném pořadí by větev pro výpadek sítě byla mrtvý kód.

Kvóta se při selhání nestrhne — čítač zvyšuje až `ai.controller.ts` po úspěšném návratu, takže výjimka ho přeskočí. Hlášky to uživateli explicitně říkají.

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```

---

## [2026-07-21] Admin UI — správa uživatelů

**Typ:** feat
**Soubory:** `frontend/app/(app)/admin/page.tsx` (nový), `frontend/components/nav.tsx`, `frontend/lib/api.ts`, `backend/src/admin/admin.service.ts`
**Commit:** nepushováno

### Co bylo změněno
- **`/admin`** — nová stránka: statistiky (uživatelé, produkty, VIP účty, platící), rozpad tarifů, seznam uživatelů s vyhledáváním podle e-mailu
- Na každém uživateli lze měnit **tarif, roli, VIP (vč. data expirace) a Founding Member** — vše jedním kliknutím s optimistickým updatem
- **`nav.tsx`** — odkaz „Administrace" se zobrazí jen účtům s `role=admin`
- **`admin.service.ts`** — `updateUser` odmítne degradovat posledního administrátora

### Proč
VIP účty a tarify šlo dosud měnit jen curlem nebo přímo v DB. Projekt poroste, takže admin rozhraní bude potřeba tak jako tak.

### Způsob provedení
Stránka staví na existujícím admin API (`GET /admin/users`, `PATCH /admin/users/:id`, `GET /admin/stats`), backend se měnit nemusel — kromě pojistky níže.

**Ochrana proti vyzamčení:** admin si přes UI mohl odebrat vlastní roli a ztratit přístup. Řešeno dvěma vrstvami — v UI potvrzovací dialog (jiné znění, pokud jde o posledního admina), na backendu tvrdá kontrola, která degradaci posledního administrátora odmítne. Samotný UI dialog by nestačil, protože `PATCH` jde zavolat i curlem.

Přístup na stránku si hlídá komponenta sama podle `user.role`; odkaz v navigaci se běžným uživatelům jen skrývá. Autoritativní kontrola je na backendu (`RolesGuard` + `@Roles(ADMIN)`), takže skrytí odkazu není bezpečnostní opatření.

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```
Pokud ještě nemáte admin účet, povyšte se v DB:
```bash
docker compose -f docker-compose.prod.yml exec postgres \
  psql -U handmade -d handmade -c \
  "UPDATE users SET role = 'admin' WHERE email = 'vas@email.cz';"
```

---

## [2026-07-21] VIP účty — neomezené optimalizace zdarma

**Typ:** feat
**Soubory:** `backend/src/users/user.entity.ts`, `backend/src/ai/ai.service.ts`, `backend/src/auth/auth.service.ts`, `backend/src/admin/dto/update-user.dto.ts`, `backend/src/admin/admin.service.ts`, `frontend/lib/api.ts`, `frontend/app/(app)/dashboard/page.tsx`, `frontend/app/(app)/profile/page.tsx`
**Commit:** nepushováno

### Co bylo změněno
- **`user.entity.ts`** — nová pole `isVip: boolean` a `vipUntil: Date | null` (null = neomezeně) + exportovaná funkce `isVipActive(user)`
- **`ai.service.ts`** — aktivní VIP obchází kontrolu měsíční kvóty. Čítač `aiUsageThisMonth` se ale **počítá dál**, abychom věděli, kolik nás komplimentární účty stojí na Anthropic API.
- **`auth.service.ts`** — `isVip` a `vipUntil` přidány do odpovědí `login`, Google OAuth i `getMe` (všechny tři whitelistují pole ručně)
- **Admin** — `PATCH /api/admin/users/:id` umí nastavit `isVip` a `vipUntil`; `GET /api/admin/stats` vrací `vipCount`
- **Frontend** — odznak „★ VIP" na dashboardu, kvóta se zobrazí jako `∞`, v profilu i s datem expirace; VIP nevidí tlačítko „Upgradovat"

### Proč
Potřeba účtů s neomezenými optimalizacemi bez placení — interní testování a plánovaná soutěž o VIP účet pro uživatele.

### Způsob provedení
**Záměrně NENÍ řešeno přes `plan = max`.** `BillingService.handleSubscriptionDeleted` přepisuje `plan` na `free` u každého uživatele s odpovídajícím `stripeCustomerId` — VIP status by tak kdykoliv nenávratně zmizel. Navíc by komplimentární účty splynuly s platícími zákazníky v `getStats().planCounts` a rozbily přehled o tržbách. Samostatný příznak je na obojí imunní.

`vipUntil` pokrývá oba scénáře naráz: interní účty dostanou `null` (napořád), výhry v soutěži konkrétní datum.

### Instrukce pro deploy
Nová DB pole se vytvoří automaticky (`synchronize: true` na serveru). Po nasazení udělit VIP:
```bash
# přes API (vyžaduje účet s role=admin)
curl -X PATCH http://46.224.46.43/api/admin/users/<USER_ID> \
  -H "Authorization: Bearer <ADMIN_JWT>" \
  -H "Content-Type: application/json" \
  -d '{"isVip": true}'                                  # napořád
  # -d '{"isVip": true, "vipUntil": "2027-07-21T00:00:00Z"}'   # na rok

# nebo přímo v DB
docker compose -f docker-compose.prod.yml exec postgres \
  psql -U handmade -d handmade -c \
  "UPDATE users SET \"isVip\" = true WHERE email = 'test@handmade.net';"
```

---

## [2026-07-21] Fotky lze přidat už při zakládání produktu

**Typ:** feat
**Soubory:** `frontend/app/(app)/products/new/page.tsx`
**Commit:** nepushováno

### Co bylo změněno
Formulář nového produktu má sekci „Fotografie produktu" — výběr fotek, mřížka náhledů s tlačítkem pro odebrání, limit 10 fotek. Fotky se komprimují hned při výběru (viz `lib/image-upload.ts`), takže odeslání formuláře je rychlé.

### Proč
Fotky šlo dosud přidat až na detailu produktu po jeho uložení — zbytečný druhý krok. Uživatel navíc nemusel tušit, že AI analýza funguje lépe s fotkami.

### Způsob provedení
Klientsky dvoufázově, **beze změny API**: `POST /products` vytvoří produkt, hned nato `POST /products/:id/images` nahraje fotky. Upload endpoint potřebuje ID produktu, takže atomicky to jinak nejde.

Pokud upload fotek selže, produkt zůstane uložený a uživatel je přesměrován na detail s hláškou „Produkt byl uložen, ale fotky se nepodařilo nahrát… Zkuste je přidat na detailu produktu." Selhání fotek tedy neshodí celé uložení.

Zvažovanou alternativou bylo přijímat multipart přímo na `POST /products` — zamítnuto, znamenalo by změnu API kontraktu a jeden velký křehký request.

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```

---

## [2026-07-21] Automatická komprese fotek + limity a chybové hlášky uploadu

**Typ:** feat
**Soubory:** `frontend/lib/image-upload.ts` (nový), `frontend/lib/api.ts`, `frontend/app/(app)/products/[id]/page.tsx`, `frontend/app/(app)/profile/page.tsx`, `backend/src/common/upload/image-upload.options.ts` (nový), `backend/src/common/upload/upload-exception.filter.ts` (nový), `backend/src/products/products.controller.ts`, `backend/src/makers/makers.controller.ts`, `backend/src/main.ts`
**Commit:** nepushováno

### Co bylo změněno
- **`lib/image-upload.ts`** — klientská komprese: zmenšení na 2000 px delší strany + překódování do WebP q0.82 (fallback JPEG pro starší Safari). Respektuje EXIF rotaci (`imageOrientation: "from-image"`), GIF vynechává (canvas by zabil animaci), při zvětšení výsledku vrací originál. `ImageUploadError` nese hlášku i radu, co má uživatel udělat.
- **`common/upload/image-upload.options.ts`** — sdílené multer limity: 12 MB/soubor, 10 souborů, whitelist MIME typů.
- **`common/upload/upload-exception.filter.ts`** — překládá multer chyby (`File too large`, `Too many files`, `Unexpected field`) do češtiny včetně rady. Ostatní `BadRequestException` propouští beze změny, aby zůstaly validační chyby z `ValidationPipe`.
- **`api.ts`** — fallback hláška pro 413 bez JSON těla (odpověď od nginx).
- **Upload UI** — dávkový upload nepadá kvůli jedné vadné fotce; chybné se vypíšou jako toast, zbytek se nahraje. Doplněna nápověda o formátech a limitu.

### Proč
Uživatel dostával při nahrávání fotek **HTTP 413** — nginx má výchozí `client_max_body_size` 1 MB a fotka z mobilu má 3–8 MB. Backend navíc neměl **žádný** limit velikosti a soubory pufruje přes `memoryStorage()` do RAM, což na CX22 (2 GB) hrozilo pádem kontejneru. Chybové hlášky byly buď anglické (`File too large`), nebo holé `Chyba 413` bez rady.

### Způsob provedení
Komprese probíhá v prohlížeči přes `createImageBitmap` + `canvas.toBlob()`, takže na server jde ~400 kB místo ~6 MB. Server-side komprese (`sharp`) záměrně nepřidána — nativní závislost a těžší Docker build; klientská komprese pokrývá reálný tok, backend limity slouží jako pojistka.

### Instrukce pro deploy
**Nutný ruční zásah do nginx** — bez něj 413 přetrvá pro klienty mimo prohlížeč:
```bash
sudo nano /etc/nginx/sites-available/handmade
# do server { ... } bloku přidat:  client_max_body_size 25M;
sudo nginx -t && sudo systemctl reload nginx

cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```

---

## [2026-05-28] Frontend image upload + AI vision podpora

**Typ:** feat
**Soubory:** `frontend/lib/api.ts`, `frontend/app/(app)/products/[id]/page.tsx`, `backend/src/ai/ai.service.ts`
**Commit:** `d632ada`

### Co bylo změněno
- **`api.ts`** — přidán `requestFile` helper pro multipart upload; `products.uploadImages(id, files[])`, `makers.uploadProfileImage(file)`
- **`products/[id]/page.tsx`** — sekce "Fotografie produktu": grid zobrazení fotek, upload zona (prázdný stav + tlačítko "+ Přidat fotky"), badge "vidí N fotek" v AI sekci
- **`ai.service.ts`** — produkt načten s relací `images`; pokud existují fotky, sestaví se vision content (max 4 URL bloky) a předá se Claude — analýza je vizuální

### Proč
AI analýza probíhala "naslepo" bez fotek produktu. Claude nyní vidí skutečné fotografie a může detekovat materiály, barvy a styl.

### Instrukce pro deploy
```bash
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```

---

## [2026-05-15] Email service, S3 upload, Charity/Admin/Affiliate moduly

**Typ:** feat
**Soubory:** `backend/src/common/email/`, `backend/src/common/s3/`, `backend/src/charity/`, `backend/src/admin/`, `backend/src/affiliate/`, `backend/src/app.module.ts`, `backend/src/auth/auth.service.ts`, `backend/src/makers/makers.controller.ts`, `backend/src/products/products.controller.ts`, `.env.example`
**Commit:** `8e90d6d`

### Co bylo změněno
- **EmailService** (`common/email/`) — Resend.com integrace; posílá HTML emaily při registraci (ověření) a reset hesla. Bez `RESEND_API_KEY` fallback na console.log.
- **S3Service** (`common/s3/`) — upload/delete souborů na Hetzner Object Storage (S3-compatible)
- **POST /products/:id/images** — multer multi-file upload, ukládá URL do `product_images`
- **POST /makers/profile/image** — single file upload profilové fotky
- **CharityModule** — entita `charity_records`, public GET endpointy, admin-only POST
- **AdminModule** — GET/PATCH uživatelů, GET statistik (pouze role=admin)
- **AffiliateModule** — public GET + click tracking, admin CRUD (entita existovala, modul chyběl)
- **AppModule** — registrovány všechny nové moduly + `CharityRecord` entita
- **.env.example** — přidána sekce `RESEND_API_KEY`

### Proč
Kritické blokkery před launchem: registrace bez ověřovacího emailu a reset hesla bez emailu byly nefunkční. S3 upload je nutný pro produktové fotky. Charity/Admin/Affiliate moduly jsou požadavky ze specifikace.

### Instrukce pro deploy
```bash
# 1. Přidat RESEND_API_KEY do .env na serveru
# 2. Na serveru:
cd /opt/handmade
git pull origin master
docker compose -f docker-compose.prod.yml up -d --build
```

---

## [2026-05-14] Vytvoření CLAUDE.md a CHANGELOG.md

**Typ:** docs
**Soubory:** `CLAUDE.md`, `CHANGELOG.md`
**Commit:** (tento commit)

### Co bylo změněno
Vytvořena dokumentace pro AI agenty — kompletní popis projektu, stavu implementace, TODO listu a pravidel pro práci.

### Proč
Umožnit AI agentovi plynule navázat na předchozí práci bez nutnosti zjišťovat kontext.

---

## [2026-05-14] Fix: stripování markdown bloků z AI odpovědi

**Typ:** fix
**Soubory:** `backend/src/ai/ai.service.ts`
**Commit:** `84eff21`

### Co bylo změněno
Přidáno stripování markdown code fences (` ```json ... ``` `) z odpovědi Claude před JSON.parse().

### Proč
Claude Haiku někdy obaluje JSON odpověď do markdown bloků i přes instrukci "Respond ONLY with valid JSON". JSON.parse() pak selhal s chybou "AI vrátila neplatný formát odpovědi".

### Způsob provedení
```typescript
const jsonText = raw.replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/, '').trim();
parsed = JSON.parse(jsonText);
```

---

## [2026-05-14] Fix: class-validator dekorátory na DTOs

**Typ:** fix
**Soubory:** `backend/src/makers/makers.service.ts`, `backend/src/products/products.service.ts`
**Commit:** `50aa14a`

### Co bylo změněno
Přidány `@IsString()`, `@IsOptional()`, `@IsUrl()`, `@IsNumber()`, `@Min()`, `@Type()` dekorátory na všechna DTO pole.

### Proč
NestJS ValidationPipe s `forbidNonWhitelisted: true` odmítal requesty s chybou "property brandName should not exist" — pole bez dekorátorů jsou považována za nepovolená.

---

## [2026-05-14] Deploy: produkční konfigurace a oprava Nginx

**Typ:** deploy | config
**Soubory:** `docker-compose.prod.yml`, `frontend/next.config.ts`, Nginx config na serveru
**Commit:** `8aef5b6`

### Co bylo změněno
- `docker-compose.prod.yml` — produkční compose bez dev volumes, `restart: unless-stopped`
- `next.config.ts` — přidán `output: "standalone"` pro produkční Docker build
- Nginx nakonfigurován jako reverse proxy (`/api` → backend:3001, `/` → frontend:3000)
- Otevřeny porty 80 a 443 ve firewallu (`ufw allow 80/tcp`)

### Instrukce pro deploy
Nginx config upraven ručně na serveru v `/etc/nginx/sites-enabled/default`.

---

## [2026-05-14] Feat: landing page a stránka tarifů

**Typ:** feat
**Soubory:** `frontend/app/page.tsx`, `frontend/app/tarify/page.tsx`
**Commit:** `1379010`

### Co bylo změněno
- Landing page: hero sekce s gradientním titulkem, sekce platforem (Etsy/Amazon), "Jak to funguje" (3 kroky), "Co dostanete" (6 karet), bottom CTA, footer
- Stránka `/tarify`: 4 plány (Free/Mini/Midi/Max), Mini zvýrazněný jako "Nejoblíbenější"
- Navigace: logo + Jak to funguje | Funkce | Tarify + Přihlásit se | Začít zdarma

---

## [2026-05-13] Feat: kompletní frontend core UI

**Typ:** feat
**Soubory:** `frontend/app/`, `frontend/components/`, `frontend/lib/`
**Commit:** `9dd58a3`

### Co bylo změněno
- Design systém: Cormorant Garamond + DM Sans, slonovinová paleta s tyrkysovými/smaragdovými akcenty
- shadcn/ui (base-nova) inicializace + komponenty: button, input, label, card, badge, textarea, separator, avatar, sonner
- `lib/api.ts` — typovaný API klient, JWT v localStorage, automatický redirect na 401
- `lib/auth-context.tsx` — AuthProvider, useAuth hook
- `(auth)/layout.tsx` — dekorativní pozadí s glow efekty
- `(auth)/login/page.tsx` a `register/page.tsx`
- `(app)/layout.tsx` — chráněný layout, redirect na /login
- `(app)/dashboard/page.tsx` — přehled produktů, kvóta progress bar, stats
- `(app)/products/new/page.tsx` — formulář s výběrem kategorie
- `(app)/products/[id]/page.tsx` — detail + AI analýza (before/after, klíčová slova, skóre, kopírování)
- `(app)/profile/page.tsx` — maker profil + tarif info
- `components/nav.tsx` — navigace pro přihlášené

### Oprava: nested git repo
Frontend byl omylem vnořené git repo (gitlink 160000). Opraveno: odstraněn `frontend/.git`, soubory přidány přímo do hlavního repo.

---

## [2026-05-12] Feat: initial project scaffold

**Typ:** feat
**Soubory:** celý projekt
**Commit:** `dfcb506`

### Co bylo změněno
- NestJS backend se všemi moduly: auth, users, makers, products, ai, affiliate
- TypeORM entity: User, MakerProfile, Product, ProductImage, AiOptimization, AffiliateLink
- AI service: Claude Haiku 4.5, měsíční kvóty dle plánů, platform-specific prompty
- Docker Compose (dev + prod)
- Základní Next.js frontend (placeholder)
- `.env.example`, `.gitignore`, `HANDMADE_NET_SPEC.md`, `PROJECT_STATUS.md`
- GitHub repo: https://github.com/daasadr/handmade.git
- LICENSE: All rights reserved
