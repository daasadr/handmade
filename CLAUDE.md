# CLAUDE.md — Handmade.net: Instrukce pro AI agenta

> Tento soubor je primární zdroj pravdy pro každého AI agenta pracujícího na tomto projektu.
> Přečti ho celý před jakoukoliv akcí. Zaznamenávej veškerou práci do `CHANGELOG.md`.

---

## 1. Co je Handmade.net

**SaaS platforma (Launchpad model)** pro handmade výrobce.

**Hlavní flow:** výrobce přidá produkt (název, popis, cena, kategorie) → klikne "Spustit analýzu" → Claude AI vygeneruje optimalizovaný název, popis, 13 klíčových slov a cenové doporučení zvlášť pro Etsy a Amazon Handmade → výrobce výsledek zkopíruje na svůj marketplace účet.

**Klíčové:** platforma **NEPRODÁVÁ** produkty. Je to optimalizační nástroj. Výrobce prodává sám.

---

## 2. Tech Stack

| Vrstva | Technologie | Verze |
|--------|------------|-------|
| Backend | NestJS (REST API) | 11.x |
| Frontend | Next.js App Router | 16.5.3 |
| UI komponenty | shadcn/ui (base-nova, @base-ui/react) | — |
| Styling | Tailwind CSS | 4.x |
| Databáze | PostgreSQL | 16 |
| ORM | TypeORM | 0.3.x |
| AI | Anthropic API — Claude Haiku 4.5 | claude-haiku-4-5-20251001 |
| Konkurence | Etsy Open API v3 (volitelné, `ETSY_API_KEY`) | — |
| Storage | Hetzner Object Storage (S3-compatible) | — |
| Queue | Bull/BullMQ | v deps, zatím nepoužito |
| Auth | JWT (passport-jwt) | — |
| Validace | class-validator + class-transformer | — |
| Hosting | Hetzner Cloud CX22, Ubuntu 22.04 | IP: 46.224.46.43 |
| Reverse proxy | Nginx | — |
| Kontejnery | Docker + Docker Compose | — |
| Platby | Stripe | fáze 2, NENÍ implementováno |

**DŮLEŽITÉ:** AI model je Anthropic (Claude), ne OpenAI. Env var: `ANTHROPIC_API_KEY`.

---

## 3. Struktura projektu

```
handmade/
├── backend/                          # NestJS (port 3001)
│   └── src/
│       ├── auth/                     # JWT auth, registrace, login, reset hesla
│       │   ├── auth.controller.ts
│       │   ├── auth.service.ts
│       │   ├── auth.module.ts
│       │   ├── jwt.strategy.ts
│       │   └── dto/                  # login.dto, register.dto, reset-password.dto
│       ├── users/
│       │   └── user.entity.ts        # Role (admin/maker), Plan (free/mini/midi/max), AI kvóta
│       ├── makers/
│       │   ├── maker-profile.entity.ts
│       │   ├── makers.controller.ts
│       │   └── makers.service.ts     # CreateMakerProfileDto s class-validator dekorátory
│       ├── products/
│       │   ├── product.entity.ts     # Status: draft/analyzed/completed
│       │   ├── product-image.entity.ts
│       │   ├── products.controller.ts
│       │   └── products.service.ts   # CreateProductDto s class-validator dekorátory
│       ├── ai/
│       │   ├── ai-optimization.entity.ts
│       │   ├── ai.controller.ts      # Prefix: /api/products/:id/analyze
│       │   └── ai.service.ts         # Claude Haiku 4.5, měsíční kvóta, stripuje markdown z JSON
│       ├── affiliate/
│       │   └── affiliate-link.entity.ts  # Entita existuje, AffiliateModule NENÍ
│       └── common/
│           ├── decorators/           # CurrentUser, Roles
│           └── guards/               # JwtAuthGuard, RolesGuard
├── frontend/                         # Next.js (port 3000)
│   ├── app/
│   │   ├── page.tsx                  # Landing page (marketing)
│   │   ├── layout.tsx                # Root layout: Cormorant Garamond + DM Sans fonty
│   │   ├── globals.css               # Vlastní CSS proměnné, barevná paleta
│   │   ├── tarify/page.tsx           # Stránka tarifů (4 plány)
│   │   ├── (auth)/                   # Login, register — bez navigace
│   │   │   ├── layout.tsx            # Dekorativní pozadí s glow efekty
│   │   │   ├── login/page.tsx
│   │   │   └── register/page.tsx
│   │   └── (app)/                    # Chráněné stránky — vyžaduje JWT
│   │       ├── layout.tsx            # AuthProvider + redirect na /login
│   │       ├── dashboard/page.tsx    # Přehled produktů, kvóta, stats
│   │       ├── products/
│   │       │   ├── page.tsx          # Redirect na /dashboard
│   │       │   ├── new/page.tsx      # Formulář nového produktu
│   │       │   └── [id]/page.tsx     # Detail + AI analýza (before/after)
│   │       └── profile/page.tsx      # Maker profil + info o tarifu
│   ├── components/
│   │   ├── nav.tsx                   # Navigace pro přihlášené uživatele
│   │   └── ui/                       # shadcn/ui komponenty
│   └── lib/
│       ├── api.ts                    # Typovaný API klient (JWT v localStorage)
│       ├── auth-context.tsx          # AuthProvider, useAuth hook
│       └── utils.ts                  # cn() helper
├── docker-compose.yml                # Dev prostředí (s volumes)
├── docker-compose.prod.yml           # Produkce (build z Dockerfile)
├── .env.example                      # Šablona env proměnných
├── CLAUDE.md                         # Tento soubor
├── CHANGELOG.md                      # Historie změn
├── HANDMADE_NET_SPEC.md              # Původní produktová specifikace
└── PROJECT_STATUS.md                 # Detailní stav projektu
```

---

## 4. Databázové entity a vztahy

```
users (1) ─── (1) maker_profiles (1) ─── (N) products (1) ─── (N) product_images
                                                           └── (N) ai_optimizations
affiliate_links (samostatná tabulka)
```

**users:** id, email, passwordHash, role (admin/maker), plan (free/mini/midi/max),
isFoundingMember, emailVerified, emailVerificationToken, passwordResetToken,
passwordResetExpires, aiUsageThisMonth, aiUsageResetAt

**maker_profiles:** id, userId, brandName, bio, profileImageUrl, videoUrl, marketplaceLinks (JSONB)

**products:** id, makerId, titleOriginal, descriptionOriginal, priceOriginal, category,
status (draft/analyzed/completed), etsyListingId

**ai_optimizations:** id, productId, titleOptimized, descriptionOptimized, keywords (JSONB),
pricingRecommendation, competitivenessScore (0-100), aiModelUsed, platform (etsy/amazon)

**TypeORM synchronize:** `true` pro development, `false` pro production.

⚠️ **Na produkci běží `NODE_ENV=production`, takže `synchronize` je VYPNUTÉ.**
Schéma se mění výhradně **migracemi** v `backend/src/migrations/`, které se spouští
automaticky při startu backendu (`migrationsRun: true`).

**Přidáš-li sloupec do entity, MUSÍŠ k němu napsat migraci.** Bez ní se sloupec
na produkci nevytvoří, ale TypeORM ho stejně vloží do každého SELECTu — dotaz
spadne na `column X does not exist`. U entity `User` to shodí i přihlášení.
(Stalo se 2026-07-21 u VIP sloupců, viz CHANGELOG.)

Formát migrace: okopíruj `1752401000000-AddCzechTranslations.ts`. Timestamp
v názvu musí být vyšší než u poslední existující migrace.

---

## 5. API Endpointy (vše s prefixem `/api`)

```
POST /auth/register          Registrace (emailVerificationToken jen logován do konzole)
POST /auth/login             → { access_token, user }
POST /auth/verify-email      ?token=xxx
POST /auth/forgot-password   (token jen do konzole)
POST /auth/reset-password
GET  /auth/me                JWT required

GET    /makers/profile       JWT required
POST   /makers/profile       JWT required, body: { brandName, bio?, videoUrl? }
PATCH  /makers/profile       JWT required

GET    /products             JWT required (jen vlastní produkty)
POST   /products             JWT required
GET    /products/:id         JWT required
PATCH  /products/:id         JWT required
DELETE /products/:id         JWT required

POST   /products/:id/analyze         JWT required, ?platform=etsy|amazon
GET    /products/:id/optimizations   JWT required
```

---

## 6. AI Service — jak funguje

**Soubor:** `backend/src/ai/ai.service.ts`

1. Zkontroluje měsíční kvótu uživatele (dle plánu: free=5, mini=30, midi=150, max=∞)
2. Pokud nový měsíc → resetuje čítač
3. Zavolá `claude-haiku-4-5-20251001` s promptem obsahujícím produkt + platform
4. **Stripuje markdown** z odpovědi (Claude někdy vrací ```json...```)
5. Parsuje JSON
6. Uloží do `ai_optimizations`, aktualizuje `products.status = analyzed`
7. Aktualizuje `aiUsageThisMonth` v DB

**Výstup AI — pole na míru platformě.** Sdílená pole (název, popis, cena, skóre)
má každá platforma; navíc pole specifická pro daný marketplace:
- **Etsy:** `tags` (13, každý ≤20 znaků — tvrdý limit Etsy, ořezáváme v kódu), `materials`.
- **Amazon Handmade:** `bullet_points` (5), `search_terms` (skryté, ≤240 znaků). Žádné tagy.
- **Fler:** české `tags` + `materials`, celý výstup česky.

Extra pole (`materials`, `bulletPoints`, `searchTerms`) se ukládají do jednoho
JSONB sloupce `platformFields`. `keywords` drží tagy (Etsy/Fler); u Amazonu prázdné.
Prompt se větví podle `platform` (struktura polí) × `lang` (české překlady u Etsy/Amazon
v CS verzi). Viz `ai/ai.service.ts`.

**Skóre konkurenceschopnosti — dva zdroje (`scoreSource`):**
- `market` — spočítáno z REÁLNÉ konkurence na Etsy (`ai/market-score.ts`) z dat
  `common/etsy/etsy.service.ts`. Jen když je `ETSY_API_KEY` v env **a** `platform=etsy`.
- `ai` — odhad AI z JSON výstupu (fallback). Amazon nemá veřejné vyhledávací API,
  takže tam je vždy `ai`. Etsy bez klíče nebo při chybě API taky spadne na `ai`.

**⚠️ Etsy Terms — surová data konkurence se NEUKLÁDAJÍ.** Etsy API Terms zakazují
skladovat obsah Etsy a zobrazovat produktová data starší než 6 h. Proto:
- Do DB se ukládá jen `competitivenessScore` (odvozené číslo) a `marketConclusion`
  (náš textový závěr, `buildMarketConclusion()`).
- Surová data (ceny, tagy, počty) se vrací **přechodně** v odpovědi na analýzu
  (`analyze()` → `competition`, controller je přilepí k odpovědi) a zobrazí uživateli
  jednou s upozorněním „neukládáme". Po reloadu stránky zmizí.
- Povinná doložka Etsy je pod Etsy optimalizací, v patičce landing page a v `/podminky`.

`EtsyService` je fail-safe: bez klíče / při jakékoliv chybě vrací `null` a analýza
proběhne s AI skóre. Konkurence je bonus, ne blokující závislost.

---

## 7. Design systém (frontend)

**Barevná paleta (oklch):**
- Background: `oklch(0.973 0.008 80)` — teplá slonová kost
- Card: `oklch(0.94 0.012 75)` — písečná
- Foreground: `oklch(0.22 0.04 48)` — hluboká teplá hnědá
- Muted: `oklch(0.52 0.04 50)` — střední hnědá
- Accent (tyrkysová): `oklch(0.78 0.11 196)` — `#00CED1`
- Emerald: `oklch(0.65 0.15 155)` — `#00A86B`
- Border: `oklch(0.85 0.02 72)` — písečná

**Fonty:**
- Nadpisy: `Cormorant Garamond` (CSS var: `--font-heading`) — elegantní serif
- Tělo: `DM Sans` (CSS var: `--font-body`) — čistý sans-serif

**shadcn/ui verze:** base-nova (používá `@base-ui/react`, NE Radix UI)
- **POZOR:** `asChild` prop neexistuje. Místo `<Button asChild><Link>` použij:
  ```tsx
  import { buttonVariants } from "@/components/ui/button"
  import { cn } from "@/lib/utils"
  <Link href="..." className={cn(buttonVariants({ variant: "outline" }))}>text</Link>
  ```

**Dekorativní třídy** (v globals.css):
- `.heading-accent` — přidá tyrkysovo-smaragdovou čáru pod nadpis
- `.card-mystical` — jemný glow efekt v pravém horním rohu karty

---

## 8. Auth flow (frontend)

- JWT token uložen v `localStorage` jako `access_token`
- `lib/api.ts` — přidává `Authorization: Bearer <token>` ke každému requestu
- Na 401 → smaže token, přesměruje na `/login`
- `lib/auth-context.tsx` — `AuthProvider` + `useAuth()` hook
- Chráněné stránky jsou v `(app)/` route group, layout.tsx redirectuje na `/login` pokud není token

---

## 9. Infrastruktura a deploy

**Server:** Hetzner Cloud CX22, Ubuntu 22.04, IP: `46.224.46.43`
**Nginx:** reverse proxy `/` → frontend:3000, `/api` → backend:3001
**Object Storage:** bucket `handmade-media`, Hetzner FSN1, endpoint: `https://fsn1.your-objectstorage.com`
**Firewall:** porty 22, 80, 443, 2222 otevřeny

**Produkční deploy na serveru:** jedním skriptem
```bash
/opt/handmade/deploy/deploy.sh
```
Skript udělá: `git pull --ff-only` → označí běžící verzi jako `previous` → build
(`--pull`) → záloha databáze do `.deploy/backups` (posledních 5) → `up -d` →
počká, až třikrát po sobě odpoví `/api/health` i frontend → teprve pak úklid,
**jen images tohoto projektu** (žádný globální prune, aby nesáhl na almostthere/
skrytokraj/familyfood). Když nová verze do 90 s neodpoví, skript sám vrátí
předchozí; **pokud ale mezitím proběhla migrace, nevrátí ji** a vypíše, kde je
záloha. Ručně: `deploy/deploy.sh rollback`. Bez `NODE_ENV=production` v `.env`
skript nenasadí.

**GitHub repo:** https://github.com/daasadr/handmade.git, větev `master`

**DŮLEŽITÉ pro deploy:**
- Agent vytváří kód lokálně a pushuje na GitHub
- Na server nasazuje **uživatel ručně** (server je zaheslovaný, citlivý)
- Agent připraví instrukce co přesně spustit na serveru

---

## 10. Tarify a měsíční kvóty

| Plán | Optimalizací/měsíc | Cena (plánovaná) |
|------|-------------------|-----------------|
| free | 5 | zdarma |
| mini | 30 | 9 € |
| midi | 150 | 24 € |
| max | ∞ (99999) | 59 € |

Stripe platby jsou **fáze 2** — zatím neimplementováno. Plán se mění ručně v DB.

---

## 11. Co chybí — prioritní TODO

### Kritické (implementovat jako první):
1. **S3 upload obrázků produktů** — `POST /products/:id/images`
   - Použít `multer` (v deps) + `@aws-sdk/client-s3` (v deps)
   - Uložit URL do `product_images` tabulky
   - Zobrazit fotky v `products/[id]/page.tsx`
   - Přidat fotky do AI promptu (Claude vision — base64 nebo URL)

2. ~~**TypeORM migrace** místo `synchronize: development`~~ — ✅ **HOTOVO.**
   Server běží na `NODE_ENV=production`, migrace v `backend/src/migrations/`
   se spouští automaticky při startu. Viz varování v sekci 4 — každá změna
   entity potřebuje migraci.

3. **SMTP email odesílání**
   - Implementovat `@nestjs/mailer` nebo `nodemailer`
   - Odeslat ověřovací email při registraci
   - Odeslat reset-password email
   - Doporučeno: Resend.com (jednoduché API, free tier)

4. **S3 upload profilové fotky** — `POST /makers/profile/image`

### Důležité (před veřejným launchem):
5. **Admin modul** — správa uživatelů, nastavení plánů, statistiky
6. **Charity modul** — backend + frontend stránka (dle specifikace)
7. **Affiliate modul** — AffiliateModule, controller, service (entita existuje)
8. **Founding Member** — feature flag systém
9. **DNS přesměrování** — handmade.net → 46.224.46.43 (uživatel to udělá ručně na weby.cz)

### Fáze 2:
10. **Stripe platby** — předplatné, webhook, aktualizace plánů
11. **Etsy OAuth 2.0** — přímý push listingů přes Etsy v3 API
12. **Amazon CSV export** — Amazon flat-file formát ke stažení
13. **Bulk import** — CSV feed + BullMQ fronta

---

## 12. Známé bugy a jejich stav

| Bug | Stav | Soubor |
|-----|------|--------|
| AI vrací JSON v markdown blocích | ✅ Opraveno | `ai/ai.service.ts` |
| DTO bez class-validator dekorátorů | ✅ Opraveno | `makers/makers.service.ts`, `products/products.service.ts` |
| NODE_ENV natvrdo v docker-compose.prod.yml | ✅ Opraveno | výchozí je production, `deploy.sh` jiný režim odmítne |
| AI usage counter — nutno ověřit ukládání do DB | 🔍 Neověřeno | `ai/ai.service.ts`, `ai.controller.ts` |
| MakersService.findById zbytečné volání | 🔍 Minor | `products/products.service.ts:24` |

---

## 13. Pravidla pro práci agenta

1. **Před každou prací** přečti `CHANGELOG.md` a `PROJECT_STATUS.md`
2. **Po každé změně** zapiš záznam do `CHANGELOG.md` dle formátu v tom souboru
3. **Commituj** po každé smysluplné změně s výstižnou commit zprávou v angličtině
4. **Push na GitHub** po každém commitu (větev `master`)
5. **Na server nenasazuj** — připrav instrukce pro uživatele co má spustit
6. **Konzultuj s uživatelem** pouze skutečně důležitá architektonická rozhodnutí
7. **Neměň** barevnou paletu, fonty ani design systém bez výslovného souhlasu
8. **DTO vždy** opatři class-validator dekorátory (`@IsString()`, `@IsOptional()`, atd.)
9. **shadcn/ui** — nepoužívej `asChild`, použij `buttonVariants` + `Link` (viz sekce 7)
10. **Testuj build** před pushnutím: `cd frontend && npx next build`
11. **Před commitem backendu** spusť `cd backend && npm run check` (typecheck + testy, běží bez DB a internetu). Dodržuj zásady ze sekce 15.

---

## 14. Env proměnné (přehled)

```env
# Databáze
POSTGRES_PASSWORD=...           # silné heslo
DATABASE_URL=...                # automaticky sestaveno v docker-compose

# JWT
JWT_SECRET=...                  # min 32 znaků
JWT_EXPIRES_IN=7d

# AI
ANTHROPIC_API_KEY=sk-ant-...   # Claude API

# Konkurence (volitelné — bez klíče jede AI skóre)
ETSY_API_KEY=...               # Etsy Open API v3 keystring; jen na serveru, nikdy do gitu

# S3 (Hetzner Object Storage)
S3_ENDPOINT=https://fsn1.your-objectstorage.com
S3_BUCKET=handmade-media
S3_ACCESS_KEY=...
S3_SECRET_KEY=...
S3_REGION=eu-central

# Email (zatím neimplementováno)
# SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS, SMTP_FROM

# App
NODE_ENV=development            # lokálně; na serveru VŽDY production (jinak deploy.sh odmítne nasadit)
PORT=3001
FRONTEND_URL=http://46.224.46.43
NEXT_PUBLIC_API_URL=http://46.224.46.43/api
```

---

## 15. Zásady z praxe (osvědčené za rok stavění, převzato z AlmostThere)

Pravidlo je to podstatné. Odkaz vedle je, kde to u nás žije. Když něco zjednodušuješ,
napřed si přečti, proč to tam je.

**15.1 Komentář říká PROČ, ne CO.** U každého neobvyklého rozhodnutí napiš, jaká chyba
ho způsobila. Kód říká, co se děje; komentář musí říct, co se rozbije, když to někdo
zjednoduší. Je to zároveň nejlepší zadání pro AI — s „proč" to model nepředělá.
Vzor: `frontend/lib/image-upload.ts`, `frontend/lib/safe-storage.ts`, `ai/market-score.ts`.

**15.2 Jmenovatel nesmí vznikat až akcí uživatele.** Když píšeš „X z Y" nebo kreslíš
pruh postupu, ptej se: kdy vznikne Y? Musí existovat od začátku, ne až tím, že uživatel
něco udělá — jinak chybějící data zmizí z čitatele i jmenovatele a podíl vyjde 100 %.
U nás: měsíční kvótu ber z **plánu** (existuje od začátku), ne z počtu provedených analýz.

**15.3 Za hranicí serveru nevěř ničemu.** Každý endpoint v pořadí: ověř přihlášení →
ověř oprávnění → ověř tvar dat (DTO + `ValidationPipe`, už globálně v `main.ts`). Že
uživatel neviděl tlačítko, není ochrana. Vlastnictví ověřuj **v dotazu**
(`where: { id, maker: { userId } }`), ne až po něm, a vracej **404 místo 403** (neprozradí,
že záznam existuje). Chybová hláška, se kterou uživatel nic nezmůže, je chyba v hlášce —
pro čekatelný stav udělej vlastní výjimku + vlastní HTTP kód + větu „co dělat".
Vzor: `ai/ai.service.ts translateAnthropicError()` (nikdy nevrací 401), `ImageUploadError`.

**15.4 Dlouhá operace zamkne, čeho se dotkne.** `analyze` (volá Claude vteřiny) a platby
čtou stav a pak ho přepisují — mezi tím je díra. Čti co nejpozději, zapisuj v jedné
transakci. Rename sloupce = expand-contract: přidat → zapisovat do obou → dopsat data →
přepnout čtení → teprve pak zahodit (migrace běží, zatímco stará verze obsluhuje uživatele).
⚠️ Dosud NEZAMČENO: dvojklik na „Spustit analýzu" — kandidát na `replanningAt`-styl zámek.

**15.5 Prohlížeč je cizí prostředí.** Na `localStorage` se sahá **jen přes
`frontend/lib/safe-storage.ts`** (getStored/setStored/removeStored). Firefox v přísném
režimu hodí výjimku i při čtení a shodí stránku dřív, než se vykreslí („nefungují tlačítka").

**15.6 JWT nese jen to, co se mezi přihlášeními nemění.** Token = identita (`sub`, `email`).
Plán, VIP, role se čtou z DB při každém requestu (`auth/jwt.strategy.ts`). ✅ Už tak je —
nikdy do tokenu nedávej předplatné ani přístup, platilo by dlouho poté, co přestalo platit.

**15.7 Testy: testuj rozhodnutí, ne dráty.** Nemá smysl testovat, že TypeORM uloží řádek.
Smysl má úsudek — skóre, limity, kvóta. Vytáhni rozhodnutí do čisté funkce a otestuj ji
(`ai/market-score.ts` → `market-score.spec.ts`). Test pojmenuj jako popis chyby
(`it('nespadne na nulu, když chybí cena')`), ne `it('works')`. Před commitem `npm run check`.

**15.8 Provoz a tajemství.**
- Health check se ptá i DB: `GET /api/health` (`app.controller.ts`) — vrací 200/503. Napoj
  na něj externího hlídače, ať se o výpadku dozvíš dřív než uživatel.
- **Tajemství (klíče, hesla) NIKDY do chatu, gitu ani do AI.** Ve výpisech je přepiš na `XXX`.
  Co jednou projde chatem, je potřeba rotovat. Klíče patří jen do serverového `.env`.
- `stop_grace_period` v compose musí být delší než nejdelší request (analyze), ať Docker
  neutne uživateli operaci uprostřed. Build patří mimo produkční stroj.

---

## 16. Pracovní postup (OpenSpec + Beads)

Zavedeno 2026-10-12, aby práce přežila pauzy a bylo jasné, čím pokračovat.

- **Práce = Beads (`bd`).** Úkoly žijí v lokální Dolt DB (`.beads/`), ne v markdownu
  ani v hlavě. Po pauze `bd ready` ukáže, co je na řadě. **Místo TodoWrite používej `bd`.**
  Podrobnosti v bloku „Beads Issue Tracker" níže (spravuje ho `bd`, needituj ho ručně).
- **Co a proč = OpenSpec.** Každá větší změna → `openspec/changes/<název>/`
  (`proposal.md`, `specs/`, `design.md`, `tasks.md`). Příkazy `/opsx:*`. Design a tasks
  píšeme **just-in-time** až před začátkem změny, ne dopředu pro všechno. Hotový projekt
  **nespecifikujeme zpětně** — specs jen pro to, na čem zrovna děláme; kód je zdroj pravdy.
  Po dokončení změnu archivuj (`/opsx:archive`) a shrnutí zapiš do `CHANGELOG.md`.
- **Smyčka úkolu:** `bd ready` → `bd update <id> --claim` → přečti změnu → implementuj
  (testy a dokumentace patří k úkolu, ne na konec) → `npm run check` + build → zaškrtni
  task → `bd close <id>`. Nová práce, na kterou narazíš = nový `bd` úkol, ne poznámka v textu.
- **Review bezpečnosti** jako samostatný úkol na konci změny dotýkající se autentizace,
  plateb, licencí, vstupů od uživatele nebo nové závislosti (nálezy do `design.md`).
- **Koexistence:** `CHANGELOG.md` (historie) a sekce 15 (zásady) platí dál. OpenSpec/Beads
  jsou navíc, pro řízení rozpracované práce. Poznatky mezi sezeními: `bd remember`.
- **Git beze změny pravidel:** commit a push jen se souhlasem uživatelky (sekce 13).

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:46cd31e7 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md for details and anti-patterns.

## Agent Context Profiles

The managed Beads block is task-tracking guidance, not permission to override repository, user, or orchestrator instructions.

- **Conservative (default)**: Use `bd` for task tracking. Do not run git commits, git pushes, or Dolt remote sync unless explicitly asked. At handoff, report changed files, validation, and suggested next commands.
- **Minimal**: Keep tool instruction files as pointers to `bd prime`; use the same conservative git policy unless active instructions say otherwise.
- **Team-maintainer**: Only when the repository explicitly opts in, agents may close beads, run quality gates, commit, and push as part of session close. A current "do not commit" or "do not push" instruction still wins.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```bash
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   bd dolt push
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- Do not commit or push without clear authority from the active profile or the current user request.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->
