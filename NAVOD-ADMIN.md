# MH – Administrácia: návod na spustenie

Administrácia beží na službe **Supabase** (bezplatný plán stačí):

- **prihlásenie** e-mailom a heslom (Google voliteľne),
- **databáza** projektov, fotiek a textov,
- **úložisko** na fotografie,
- **zabezpečenie (RLS)**: zmeny smie robiť len administrátor.

Nastavenie zaberie asi 20 minút. Stačí to spraviť raz.

---

## Čo je v projekte

```
MH-web/
├── index.html              verejný web (DE / SK)
├── admin/
│   ├── login.html          prihlásenie (Google / e-mail)
│   └── index.html          administrácia
├── assets/
│   ├── mh-config.js        ← SEM doplníš údaje zo Supabase
│   └── img/                logá MH
├── supabase/schema.sql     databáza, zabezpečenie, úložisko, predvolené texty
├── fotky/                  lokálne fotky (len kým nie je Supabase pripojený)
└── NAVOD-ADMIN.md          tento návod
```

---

## 1. Vytvor projekt v Supabase

1. Choď na **supabase.com** a prihlás sa (dá sa aj Google účtom).
2. Klikni **New project**:
   - **Name:** `mh-web`
   - **Database password:** vygeneruj a ulož si ho
   - **Region:** `Central EU (Frankfurt)` – najbližšie k tebe aj k zákazníkom
3. Počkaj 1–2 minúty, kým sa projekt vytvorí.

## 2. Vytvor databázu (jedným klikom)

1. V Supabase otvor **SQL Editor → New query**.
2. Otvor súbor `supabase/schema.sql`, skopíruj **celý** obsah, vlož ho a klikni **Run**.
   Vytvoria sa tabuľky, zabezpečenie, úložisko „fotky“ a všetky texty webu.
3. V novom dotaze pridaj seba ako administrátora. Zadaj Gmail, ktorým sa budeš prihlasovať:

```sql
insert into public.admins (email) values ('tvoj.email@gmail.com');
```

Ďalšieho administrátora pridáš rovnakým príkazom s jeho e-mailom.

## 3. Vytvor si prihlasovacie meno a heslo (najjednoduchšie)

1. V Supabase: **Authentication → Users → Add user → Create new user**.
2. Zadaj svoj e-mail a heslo, zaškrtni **Auto Confirm User** → **Create user**.
3. Ten istý e-mail musí byť v tabuľke `admins` (krok 2.3).

Hotovo – v admine sa prihlásiš týmto e-mailom a heslom. Google nie je potrebný.

## 3b. (Nepovinné) Prihlásenie cez Google

Ak ho neskôr chceš, nastav ho podľa krokov nižšie a v `assets/mh-config.js` zmeň `GOOGLE_LOGIN: false` na `true`.


### Google Cloud – vytvor prihlasovací kľúč

1. Choď na **console.cloud.google.com** a prihlás sa svojím Gmailom.
2. Hore vľavo **Select a project → New project**, názov `MH Admin` → **Create**.
3. Menu **APIs & Services → OAuth consent screen**:
   - nastav **External**
   - App name: `MH Admin`
   - User support email a Developer email: tvoj Gmail
   - Ulož (Save and continue až do konca).
   - V časti **Audience / Test users** pridaj svoj Gmail.
     Kým aplikáciu nezverejníš, môžu sa prihlásiť len testovací používatelia, a to tebe stačí.
4. Menu **APIs & Services → Credentials → Create credentials → OAuth client ID**:
   - Application type: **Web application**
   - **Authorized redirect URIs → Add URI** – vlož adresu z kroku 3b, bod 2. Vyzerá napríklad takto:
     `https://abcdefgh.supabase.co/auth/v1/callback`
   - **Create** – skopíruj **Client ID** a **Client secret**.

### Supabase – zapni Google

1. V Supabase: **Authentication → Sign In / Providers → Google**.
2. Zapni **Enable**. Skopíruj **Callback URL** (tá ide do Google v kroku 3a).
3. Vlož **Client ID** a **Client secret** z Google → **Save**.
4. **Authentication → URL Configuration**:
   - **Site URL:** adresa tvojho webu, napr. `https://www.tvoj-web.sk`
   - **Redirect URLs → Add URL:** `https://www.tvoj-web.sk/admin/index.html`
   - (na testovanie v počítači pridaj aj `http://localhost:8000/admin/index.html`)

> Záložné prihlásenie e-mailom a heslom: **Authentication → Users → Add user → Create new user**.
> Zadaj e-mail a heslo, zaškrtni **Auto Confirm User**. E-mail musí byť aj v tabuľke `admins`.

## 4. Prepoj web so Supabase

1. V Supabase: **Project Settings → API**. Prípadne tlačidlo **Connect** hore.
2. Otvor súbor `assets/mh-config.js` a doplň:

```js
window.MH_CONFIG = {
  SUPABASE_URL: 'https://abcdefgh.supabase.co',
  SUPABASE_ANON_KEY: 'eyJhbGciOi…',   // „anon public“ (alebo „publishable“) kľúč
  BUCKET: 'fotky'
};
```

> ⚠️ Použi **iba anon / publishable** kľúč. Kľúč **service_role** (secret) **nikdy** nedávaj na web.

## 5. Nahraj web na hosting

Nahraj **celý priečinok `MH-web`** na svoj hosting. Musí bežať na **https**.

- Verejný web: `https://www.tvoj-web.sk/`
- Administrácia: `https://www.tvoj-web.sk/admin/`

Prihlásenie cez Google **nefunguje pri otvorení súboru z disku** (file://). Funguje len na webe alebo na lokálnom serveri.

**Testovanie v počítači:** v priečinku `MH-web` spusti

```
python -m http.server 8000
```

a otvor `http://localhost:8000/admin/`.

---

## Ako sa admin používa

| Sekcia | Čo tam robíš |
|---|---|
| **Prehľad** | počty projektov a fotiek, publikované a skryté projekty, posledná aktivita, rýchle akcie, posledné projekty |
| **Projekty** | nový projekt, úprava, mazanie, prepínač **Na webe / Skrytý**, poradie (potiahnutím alebo šípkami), filter, hľadanie |
| **Projekt (úprava)** | názov a popis **SK + DE**, kategória, miesto, nahrávanie fotiek (z galérie aj fotoaparátom telefónu), titulná fotka ★, poradie fotiek, odobratie, mazanie, „Pridať z knižnice“ |
| **Fotografie** | celá knižnica, nahrávanie viacerých fotiek naraz, filter podľa projektu, hromadné priradenie k projektu, presun do knižnice, mazanie, poradie v rámci projektu |
| **Texty a kontakt** | všetky nadpisy, popisy a tlačidlá webu po slovensky a nemecky, telefón, e-mail pre formulár, meno a IČO v pätičke |

- Fotky sa pred nahratím **automaticky zmenšia**: na 2000 px a náhľad na 900 px. Web je tak rýchly aj na mobile.
- Na verejnom webe sa zobrazujú len **publikované** projekty, v poradí ako v admine.
- Zmeny sa na webe prejavia **hneď** po obnovení stránky.
- Prvá fotka v poradí na webe je najväčšia. Hore teda daj najlepší projekt.

---

## Bezpečnosť – ako to funguje

- **Row Level Security** je zapnutá na všetkých tabuľkách.
  Verejnosť smie len **čítať** publikované projekty, ich fotky a texty.
  Zapisovať, meniť a mazať môže **len e-mail zapísaný v tabuľke `admins`**.
- Do fotiek v úložisku smie nahrávať a mazať tiež len administrátor.
- Google účtom sa môže pokúsiť prihlásiť ktokoľvek. Kto nie je v `admins`, admin ho hneď odhlási a databáza mu nič nedovolí zmeniť.
- Administrácia má `noindex`, takže ju Google nebude zobrazovať vo výsledkoch hľadania.
- Fotky v úložisku majú náhodné názvy. Fotka skrytého projektu nie je nikde na webe zobrazená, ale kto by poznal jej presnú adresu, mohol by ju otvoriť.

## Keď niečo nefunguje

| Problém | Riešenie |
|---|---|
| „Tento účet nemá prístup…“ | e-mail nie je v tabuľke `admins` – pridaj ho (krok 2.3), pozor na preklep |
| Google hlási `redirect_uri_mismatch` | v Google Cloud nie je správna Callback URL zo Supabase (krok 3a) |
| Po prihlásení skočí naspäť na login | v Supabase **URL Configuration** chýba adresa `…/admin/index.html` (krok 3b) |
| „Supabase ešte nie je nastavený“ | doplň `assets/mh-config.js` (krok 4) |
| Web ukazuje staré texty alebo „Foto folgt“ | projekt nie je publikovaný alebo nemá fotky; skontroluj v admine |
| Web nič nenačíta | na bezplatnom pláne môže Supabase projekt po dlhšej nečinnosti pozastaviť – v dashboarde ho obnovíš (Restore). Web medzitým ukáže lokálny obsah. |

Bez nastaveného Supabase web funguje ďalej po starom: fotky z priečinka `fotky` a zoznam v `index.html`.
