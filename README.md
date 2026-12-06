# Afya Njia app · Pharmacy v0.1 (iPhone)

Flutter app for the counter: PIN login and counter sale, talking to the Afya Njia API.

You need a Mac with **Xcode** installed (from the App Store) to build for iPhone. Apple only allows iPhone apps to be built on macOS.

## 1. Create the Flutter project

```bash
cd ~
flutter create --org tz.co.saola --platforms ios,android afya_njia_app
cd afya_njia_app
flutter pub add http flutter_secure_storage
```

## 2. Copy in the Afya Njia code

```bash
mkdir -p ~/afya-app-src
unzip ~/Downloads/afya_njia_app-v0.1.zip -d ~/afya-app-src
cp -R ~/afya-app-src/afya_njia_app/lib/. lib/
rm test/widget_test.dart     # Flutter's sample test refers to the demo app we replaced
flutter analyze              # should say "No issues found!"
```

## 3. Let the iPhone talk to your Mac over plain HTTP

iOS blocks unencrypted `http://` connections by default (App Transport Security). During development the server on your Mac has no HTTPS yet, so open `ios/Runner/Info.plist` and add these lines just before the final `</dict>`:

```xml
<!-- DEVELOPMENT ONLY: remove when the API has HTTPS -->
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
</dict>
<key>NSLocalNetworkUsageDescription</key>
<string>Afya Njia inaunganisha na seva ya duka kwenye mtandao huu.</string>
```

The second key is the sentence iOS shows when it asks permission to reach devices on the local Wi-Fi (your Mac). Tap **Allow** the first time.

**Before the real pilot**, the API must be on a server with HTTPS, and the `NSAppTransportSecurity` block must be removed. An app that allows arbitrary loads would also be questioned by App Store review.

## 4. Run in the iOS Simulator (quickest check)

Terminal 1, in `~/afya-api`:
```bash
php artisan serve
```

Terminal 2, in `~/afya_njia_app`:
```bash
open -a Simulator
flutter run
```

The Simulator shares your Mac's network, so the default address `http://127.0.0.1:8000/api` works. Sign in as the helper with PIN 5678.

## 5. Run on a real iPhone

1. **Start the API so other devices can reach it**: `php artisan serve --host=0.0.0.0 --port=8000`
2. **Find your Mac's Wi-Fi IP**: `ipconfig getifaddr en0` (e.g. `192.168.1.20`). The iPhone must be on the same Wi-Fi.
3. **Signing**: `open ios/Runner.xcworkspace`, select **Runner** › **Signing & Capabilities**, choose your Apple ID as **Team**. If Xcode complains the bundle identifier is taken, change it slightly (e.g. `tz.co.saola.afyanjia.dev`).
4. **On the iPhone**: plug it into the Mac, tap **Trust**, and turn on **Settings › Privacy & Security › Developer Mode** (it restarts).
5. **Run** from `~/afya_njia_app`:
   ```bash
   flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000/api
   ```
6. The first time, the iPhone may refuse to open the app. Go to **Settings › General › VPN & Device Management**, tap your Apple ID, and tap **Trust**.

**Free Apple ID limit:** apps installed this way stop opening after 7 days and must be re-installed from the Mac. That's fine for testing with your friend beside you. For a real pilot he can update himself, use the paid Apple Developer Program and **TestFlight**.

## How the app is built (read in this order)

| File | What it does | Why it's built this way |
|---|---|---|
| `lib/config.dart` | Server address, pharmacy id | Set with `--dart-define` at build time, so you never edit code to switch between Simulator, iPhone and the real server. |
| `lib/core/api_client.dart` | All HTTP calls | Headers, token, 15-second timeout and error handling written **once**. Screens get data or an `ApiException` with a ready-to-show Swahili message. |
| `lib/core/session.dart` | Who is signed in | A `ChangeNotifier`: when login state changes it notifies listeners and the app redraws. The token lives in the Keychain, not plain storage. |
| `lib/main.dart` | App start, theme, the "gate" | `ListenableBuilder` shows the PIN screen or the home screen depending on the session. Also closes open screens if the token expires. |
| `lib/core/ids.dart` | Random ids made on the phone | Used for the phone's id and each sale's id, so the server can recognise retries. |
| `lib/core/money.dart` | `formatTsh(12500)` → `TSh 12,500` | Money is an `int` everywhere, same as the server. No floating-point rounding. |
| `lib/models/` | `Staff`, `Product` | Turn JSON from the API into typed Dart objects, so typos become compile errors instead of crashes. |
| `lib/features/auth/pin_screen.dart` | Screen 5: pick person, 4-digit PIN | The 4th digit submits automatically, saving a tap many times a day. Wrong PIN clears and shows the server's message. |
| `lib/features/sale/cart.dart` | The basket's rules | Plain Dart, no widgets: each product sold in one unit (kidonge, kadi or boksi) with that unit's price; stock is checked in base units (2 kadi of 10 = 20 tablets); totals, the request body. Each basket carries a sale id made on the phone; if the network drops mid-sale the basket freezes and "Tuma tena" resends the same id, so a sale can never count twice. |
| `lib/features/sale/counter_screen.dart` | Screen 2: search and add | Results get the whole screen; the basket is one slim bar at the bottom ("Kikapu · 2 bidhaa · TSh 600 · Lipa"), and rows already in it show − 2 + right on the row (tap the number to type an exact amount, e.g. 21). The list never re-orders, so the next tap always lands on the same medicine. Search waits for a 300 ms pause in typing. A misspelled search shows the closest product under "Je, ulimaanisha…?" with an amber border; it is only added when tapped. Leaving with a full basket asks first. Items in the basket that sell in several units show chips (Kidonge · Kadi · Boksi) with each price. |
| `lib/features/sale/scan_screen.dart`, `sell_unit.dart` | Skani + Haraka (v0.8) | The counter shows up to 9 **Haraka** tiles while the search box is empty: what sells most at this time of day, in its usual unit (one tap = one; hold to type a number). The scan button opens the camera and **stays open**: scan, the unit is already chosen (a box barcode offers the kadi inside, because that's what is usually sold), add, scan the next. An unknown code asks once "Ni bidhaa gani?" and every phone knows it after. In Pokea mzigo, the scan button on the search learns the box's barcode for the counter. Needs `flutter pub add mobile_scanner` and a full rebuild. |
| `lib/features/orders/` | Agiza (v0.9) | **Zaidi › Agiza mzigo**: what runs out before the next delivery, grouped by supplier, each line saying why ("Itaisha baada ya siku 1!"), in that supplier's packs; 7/14/30 days; − / + per line. **Tuma** shows the message as the supplier will read it, the supplier's WhatsApp number (Weka/Badilisha, saved), then saves the order and opens WhatsApp (`wa.me`), or copies it for SMS. Needs `flutter pub add url_launcher`. |
| `lib/features/orders/` (v0.9.1), `lib/features/suppliers/` | Agiza + Wasambazaji | "Agiza kiasi cha kutosha kwa: Wiki 1 · Wiki 2 · Mwezi 1" (a labelled segmented choice). Each line says why it's there (Imeisha / Itaisha baada ya siku N / Chini ya kiwango). The **packaging is a button**: switch kadi → boksi (or a new one, e.g. katoni ya boksi 10) and the amount converts to about the same number of tablets. **+ Ongeza bidhaa** per supplier and **Agiza bidhaa nyingine yoyote** for anything else. "Maagizo N yanasubiriwa" lists sent orders, with "Funga: halitakuja". **Zaidi › Wasambazaji**: contact person, phone, WhatsApp, email, location, TIN, notes; tap to call / WhatsApp / email; deliveries, last delivery, open orders, TSh bought in 90 days. Pokea's "+ Mpya" supplier opens the same form. |
| `lib/features/bulk/bulk_entry_screen.dart` | Ingiza kwa wingi (v0.10, for a laptop) | One row per batch: Bidhaa (type → your products, this sheet's new ones, the catalogue "+ Mpya", or "Ongeza … kama bidhaa mpya") · Kifungashio (the product's units or a new one) · Idadi · Batch · EXP (06/2028) · Bei ya kununua · Bei ya kuuza. Tab moves on; Enter in the price cell = new row; Ctrl+N too. Rows show problems in red (blocks saving), warnings in amber (expiring soon, selling below cost), expired rows grey (left out). Two modes: **Hisa ya mwanzo** (no supplier) and **Mzigo wa msambazaji** (supplier, invoice number and total vs lines, "Jaza kutoka agizo"). **Bandika kutoka Excel** (Tab-separated: Bidhaa, Kifungashio, Ukubwa, Idadi, Batch, EXP, Bei; only exact names are matched). **Kagua** checks everything on the server without saving; **Hifadhi** saves through the same rules as Pokea mzigo. The app no longer uses `dart:io` (photo upload sends bytes), so it builds for the web. |
| `lib/features/auth/pin_screen.dart` (v0.11) | Kuingia | Depends on the device (the server decides): **personal** phone → "Karibu tena, Hamisi" + PIN, "Si wewe?" for anyone else; **shared** counter phone → round initials, most recent first, "Siko kwenye orodha"; **new** phone or browser → phone number + PIN, then the owner approves it. Phone-sized on wide screens; the PIN can be typed on a keyboard. Staff phone numbers: Wafanyakazi na ruhusa (list, ⋮ › Namba ya kuingia, and the owner's own at the top). Vifaa: a switch "Simu ya pamoja (kaunta)". |
| `lib/features/sale/quantity_dialog.dart` | "How many?" keypad | Type 21 instead of tapping + 20 times. Checks stock before closing; 0 removes the item. |
| `lib/features/sale/checkout_screen.dart` | Checkout | The full basket, quantities, discount, payment and "Kamilisha". Shares the same Cart object as the search screen. Network-uncertain sales freeze here with "Tuma tena". |
| `lib/features/home/home_screen.dart` | After login (v0.2 "Mint Laini") | Money hidden by default (TSh ••••••) because the phone faces customers; the eye shows it and the choice is remembered. Owner: today's sales with a ring for the daily goal (tap the ring to set it), payment split, four tiles (Uza, Zamu, Muda, Kuagiza), the week/month chart and the latest 4 sales. Alerts live behind the bell; rarely used screens behind **Zaidi**, including Toka. Helper: his own sales only, Uza and Zamu. |
| `lib/features/home/widgets/` | Home pieces | `target_ring.dart` (a CustomPainter: round-ended arc), `trend_card.dart` (loads `dashboard/trend` itself, caches week and month so switching is instant), `recent_sales_card.dart` (one card for the owner's and the helper's sales). |
| `lib/features/sales/sales_list_screen.dart` | Today's sales | Owner sees everyone's, a helper only his own (the server decides). Tap a sale for its lines; "Futa" cancels it with a required reason. Cancelled sales stay, crossed out. |
| `lib/features/shift/shift_screen.dart` | Shift and cash | Open with the cash in the drawer. While open: sales, payment split, cash expected in the drawer, and what needs attention. Close by counting the drawer; the gap shows live while typing and needs a reason if not zero. |
| `lib/features/expiry/expiry_screen.dart` | Expiry alerts | Groups that don't overlap: already expired, 1–30, 31–60, 61–90 days, each with a count, the money at risk and what to do. One request, grouped on the phone. Owner only. |
| `lib/features/stock/stock_screen.dart` | Hisa (owner, in the bottom bar) | Every product with what's on the shelf ("33 kadi + 6") and its value at cost. The green total follows the chosen chip. Two different problems, two chips: **Muda** = still sellable but expires within 30 days (sell first); **Zimeisha muda** (red, only when there is some) = expired stock still on record (can't be sold: take it off the selling shelf and write it off). The red **Hasara** card opens Zimeisha muda; there each row shows the expired amount and its cost. One request; search and the chips work on the phone. |
| `lib/features/stock/product_stock_screen.dart` | One product | On hand, reorder level (tap to change), units and prices, batches in selling order, and the history of every stock change with who and why. "Rekebisha hisa" removes damaged, lost, expired or returned stock, always with a reason. An expired batch has **Andika kama hasara**: the sheet opens on that batch, reason "Imeisha muda", whole quantity filled in, so writing off is check-and-save. |
| `lib/features/stock/units_editor_screen.dart` | Vipimo | How the product is sold: kidonge 1 · kadi 10 · boksi 100, each with its price. Names are **picked** from a standard list ("Nyingine…" for rare ones), never typed freely, so reports don't split "kadi" / "Kadi " / "strip". The first unit is what stock is counted in. |
| `lib/core/units.dart` | Units helpers | Swahili unit names (tablet → kidonge/vidonge), `describeStock` ("33 kadi + 6"), and joining a sale's batch pieces back into what was sold ("2 kadi"). |
| `lib/core/format.dart`, `lib/core/dialogs.dart` | Shared helpers | Times in local time, Swahili "time ago", dates and greetings, tolerant number reading; a text dialog that owns its controller (avoids the "used after disposed" crash). |

| `lib/features/purchases/receive_screen.dart` | Pokea mzigo | Supplier chips (+ Mpya), optional invoice number and photo, the items, and the total checked against the invoice's total. The owner's delivery counts at once; the helper's is sent for confirmation. A delivery id made on the phone means pressing save again after a network drop never records it twice. |
| `lib/features/purchases/receive_line_screen.dart` | One delivered item | Product, then the packaging this delivery came in (the product's units, last time's packaging, or "+ Nyingine"), how many, batch, expiry as month + year chips, and the price per pack. Pre-filled from what this supplier sent last time; warns on short expiry and on buying above the selling price. |
| `lib/features/purchases/purchases_screen.dart` | Mizigo | Owner: deliveries waiting for confirmation, each with lines, totals vs invoice, the invoice photo (pinch to zoom), and **Kataa** (reason) / **Thibitisha**. Helper: his own deliveries and their status. |
| `lib/features/purchases/new_product_screen.dart` | Bidhaa mpya (v0.7) | Reached from the delivery line's search: your products first, then the catalogue ("+ Mpya"), then "Ongeza … kama bidhaa mpya" for things outside it. The name comes from the catalogue and can't be edited. A yellow **"Je, ni hii unayo tayari?"** card (the server matches by ingredient, so the brand Amoxyl is caught) must be answered before going on: **Ndiyo, ni hiyo** uses the existing product and links the catalogue name to it. Units (base + kadi/boksi with sizes), prices only with edit_prices (otherwise a locked note: the owner sets them), reorder level. |
| `lib/features/purchases/new_product.dart` | The draft | Nothing is created on the phone: the draft travels in the delivery and the server creates the product. Two batches of one new product share one draft. On **Mizigo**, the confirmer sees each new product with price fields and the profit live; **Thibitisha** stays grey until every unit has a price. |

| `lib/features/staff/staff_permissions_screen.dart` | Wafanyakazi na ruhusa (owner) | Each staff member with their permissions. A switch per permission, grouped (Mauzo, Mizigo, Hisa, Fedha, Simu). Switching one on asks **"mpaka lini?"**: today, 3 days, a week, a month, or until changed. One-tap bundles (Msaidizi, Msimamizi) and the full history. **+ Ongeza mfanyakazi** (name + PIN twice); per person ⋮ › Badilisha PIN / Simamisha (signed out everywhere, permissions ended, chosen phones removed; the shop's shared phone is unticked) / Rudisha kazini. |
| `lib/core/permissions.dart`, `lib/models/staff.dart` | Who may do what | `session.user!.can(Perm.viewStock)` decides which tiles, menu items and buttons appear. The list is re-read from `GET me` on every home load. The server enforces everything; the app only hides. |

| `lib/features/auth/change_pin_screen.dart` | Chagua / Badilisha PIN | Forced right after signing in with a temporary PIN (set by the owner); there's no back button, only Toka. Otherwise reachable from Zaidi › Badilisha PIN yangu. Needs the current PIN. |

| `lib/features/staff/staff_profile.dart` | Taarifa binafsi | On each staff page (owner): phone, emergency contact, area, start date, NIDA masked with **Onyesha** (owner's PIN again; logged), consent, "Nani ameangalia?". Form with the consent checkbox; "Futa taarifa binafsi" after someone leaves. **Zaidi › Taarifa zangu** for staff: their own record and who accessed it. |
| `lib/core/pin_fields.dart` | PIN boxes | Max 4 digits, auto-advance, live ✓ Zinalingana / ✗ Hazilingani, easy-PIN warning; `askNewPin` for the owner's temporary PINs. |

### Invoice photo setup (once)
`flutter pub add image_picker`, then add the camera permission text to `ios/Runner/Info.plist` (see the v0.4 install notes).

## Next steps

1. Receive stock screen (supplier deliveries after the first import)
2. Server online with HTTPS, then TestFlight / APK for the pilot phones

## Web (browser) version

```bash
flutter create --platforms web .          # once: adds the web/ folder, keeps your code
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000/api
flutter build web --dart-define=API_BASE_URL=https://api.example.co.tz/api   # for the server
```
The browser signs in with a PIN like a phone; the first time, the owner approves it (Vifaa). In `.env` on the server set `CORS_ALLOWED_ORIGINS` to the web app's address.

## Shared colours (v0.12)
`lib/core/brand.dart` now holds the same named colours as the web pages (`public/css/afya.css` in the backend): `primaryStrong` for green text on mint, `primarySoft`, `infoBlue` for "waiting for you", `warnSoft` and `dangerSoft` chip backgrounds, `momoPurple` for mobile money, `barNormal` / `barBest` for charts and `chartPalette`. `dangerRed` is now #C2412D, as on the web. The Flutter web build is set aside: the laptop uses the Laravel pages.

## Umesahau PIN? (v0.16)
`lib/features/auth/forgot_pin_screen.dart`, opened from every mode of the PIN screen: phone number → 6-digit code by SMS → new PIN twice. The server decides everything (same answer for unknown numbers, 5 tries, sign-out everywhere); back on the PIN screen the phone number is filled in.

## Kiswahili / English (v0.17)
- `lib/core/i18n.dart`: `tr('Hifadhi')` gives the text in the chosen language; `T('Hifadhi')` is a `Text` that does the same and can stay `const`. Placeholders like the server: `tr('Bidhaa :n', {'n': 3})`. English lives in `lib/core/i18n_en.dart` (Kiswahili is the key; a missing text shows in Kiswahili).
- **Switch:** *Kiswahili | English* at the top of the PIN screen, and *Zaidi → Lugha*. Signed in, the choice is saved on the person's account (`PATCH me/locale`) so the web follows; on sign-in, and on every home load, the app takes the person's saved language. Before sign-in the phone remembers the last one (secure storage).
- **Switching redraws everything:** open screens close and home is drawn fresh (the home screen is keyed on the language), so no screen keeps old text.
- Every request sends `X-Lang`, so server messages (wrong PIN, not enough stock…) arrive in the same language.
- Lists kept as `const` (months, bands, statuses) stay Kiswahili in code and are translated where they're shown, e.g. `Text(tr(label))`.

## Msaada (v0.18)
`lib/features/support/support_screen.dart`, from *Zaidi → Msaada*: the shop's support requests (owner: all; staff: their own), *Omba msaada* to write to Saola, and each request as a conversation with a reply box and *Funga ombi*. Saola's replies also arrive by SMS. Uses `GET/POST support`, `GET support/{id}`, `POST support/{id}/reply|close`. A paused pharmacy gets `403 pharmacy_inactive` with a message the app shows as-is.

## Split payments (v0.20)
The customer pays part by M-Pesa and part in cash. On the Kamilisha screen, **Gawanya malipo** (split payment) shows one row per way of paying.
- **The rows:** you type every part except the last. The last row is always *kinachobaki* (the rest), so the parts add up to the total even if the discount or a quantity changes afterwards. Up to three ways (cash, mobile, insurance); **Njia moja** (one way) goes back to a single method.
- **Where the rules live:** in `Cart` (`split`, `payments`, `splitProblem`), not in the screen. Kamilisha stays disabled while a part has no amount, the parts exceed the total, or a method is used twice.
- **What's sent:** `POST sales` gets `payments: [{method, amount}]` instead of `payment_method`. The server checks the parts add up exactly, so a wrong sum is refused and nothing leaves the shelf.
- **Receipt and lists:** the receipt dialog shows each part. The sales list and home card show "Simu 15,000 + Taslimu 5,000" (`paymentText()` in `core/format.dart`).

## Madeni and Matumizi (v0.21)
- **Kamilisha:** **Deni** (credit) is a way to pay for someone with `sell_on_credit`, alone or in a split. "Deni la nani?" (`features/credit/customer_picker.dart`) chooses or adds the customer. `Cart.splitProblem` refuses until the customer is chosen, approved and within their limit; the server checks it all again. The sale sends `customer_id`, and the WhatsApp receipt names who took the credit.
- **Zaidi → Madeni** (`features/credit/madeni_screen.dart`): owing / waiting / all. Tap a customer for their history, **Pokea malipo** (receive payment), and, with `manage_credit`, approve, set a limit or block. Home has a Madeni tile with the total, or "wanasubiri" (waiting) for whoever approves.
- **Zaidi → Matumizi** (`features/expenses/matumizi_screen.dart`): today / this month / last month, totals by type, **Ongeza matumizi** (type chips plus "Aina mpya", amount, cash/mobile/bank, date, note). Long-press an entry to void it.
- **Permissions:** `Perm.sellOnCredit`, `Perm.manageCredit`, `Perm.recordExpenses`.


## Credit approved per request (v0.21.1)
- **Sending a request:** at Kamilisha, a seller without `manage_credit` who uses Deni sends a **request**. The app says "Ombi la deni limetumwa" (credit request sent), the basket clears, and the medicine stays set aside on the server.
- **Maombi ya deni (credit requests)**, at the top of **Zaidi → Madeni**:
  - **Approvers** see every waiting request, with **Kubali** (approve) / **Kataa** (decline).
  - **Sellers** see their own: waiting (with **Ondoa ombi**, withdraw), approved ("mpe mteja dawa", give the medicine) or declined. Answers stay visible for 24 hours.
- **Home:** the Madeni tile shows "Maombi ya deni · n" to approvers.
- **Customers:** no longer need approval; blocking (and the optional limit) stays.

## Aina (categories) (v0.22)
- **Counter:** with the search empty, a row of chips: Zote (all), then each category that has products (Dawa, Vipodozi…), then Haijapangwa (not sorted). A chip lists that category (`GET products?category=`) and hides Haraka; typing searches everything.
- **Product page:** "Aina: …" opens a picker (`PATCH products/{id}` with `category_id`), for whoever may change prices.
- **New product in a delivery:** optional category chips. Left empty, the server guesses from the catalogue: medicines → Dawa, supplies → Vifaa tiba / Mama na mtoto.

## Agiza, Maagizo, new products (v0.23)
- **Agiza views:** Pendekezo / Tahadhari / Zote (`GET reorder?view=`), each with its count. Only suggested lines start with an amount; in Zote there is a name filter.
  - Choices made in one view stay when switching views; changing "Wiki 1 / Wiki 2 / Mwezi 1" starts again.
- **Bidhaa mpya from Agiza:** the product picker has "Bidhaa mpya (haipo dukani)", which uses the new-product form and `POST products/new` (with *create_products*); the product is then added to the order.
- **Order screen (`OrderSendScreen`):** each line has −/+ (0 leaves it out). **Hifadhi rasimu** saves a draft; `orderId` reopens a draft (PATCH) to finish and send it.
- **Maagizo (`orders/orders_screen.dart`):** from Agiza's app bar, the "yametumwa" banner, or the "Rasimu n hazijatumwa" banner.
  - Status chips and a supplier filter (including "Bila msambazaji").
  - Each order opens to its lines and message. Drafts: Maliza na tuma / Futa. Sent orders: Fungua WhatsApp tena / Ghairi. Any order: Nakili ujumbe.
- **Units (`stock/unit_picker.dart`):** standard units, then the shop's own (`GET units`), then "+ Kipimo kingine…". Used by the new-product form, "+ Nyingine" packaging in a delivery line, and Agiza.
- **Delivery:** a "Bidhaa mpya (haipo dukani)" button at the top of the product search. It asks for the generic name, searches the shop and the catalogue with it, and opens the form straight away when nothing matches.
  - The form says "Jina la dawa (generic)" and "Jina la kampuni / brand", and sends `generic_name` for products that aren't in the catalogue.

### v0.23.1: a supplier per line
- In Agiza each product shows "Kutoka: <supplier> ▾". Tapping it chooses another supplier (or none yet), and the list regroups (`_supplierOf`), so each supplier gets its own order. After a list is sent, only that list's products are cleared.

### v0.23.2: list menu
- Each Agiza list has a ⋮ menu with three items. "Agiza zote kutoka kwa…" sets one supplier for every product in it (each can still be changed under its name). "Chagua zote" keeps amounts already set and puts 1 on the rest. "Ondoa zote" sets every amount to 0.

### v0.23.4: continue a draft
- `ReorderScreen(draftId:)`: loads `GET purchase-orders/{id}` and shows a "Rasimu" card on top. Its lines use the same amount/packaging controls; its products are left out of the lists below.
  - The card has: "Ongeza bidhaa", "Badilisha" (supplier), **Hifadhi rasimu** (`PATCH`, stays), and **Angalia na tuma** (`OrderSendScreen(orderId:)`; once sent, the screen closes).
  - The lists' ⋮ menu gains "Weka zilizochaguliwa kwenye rasimu". `PopScope` asks before leaving unsaved changes.
- Maagizo → draft: **Endelea kuandaa** (continue) or **Iko tayari: tuma** (send as it is).

### v0.23.5: a supplier per product in a draft
- Draft lines carry `supplier_id`. The draft card shows one section per supplier, each with **Tuma kwa …** (`_sendDraftPart`): it saves the draft first, then opens `OrderSendScreen(draftPart: true)`.
  - That screen posts `purchase-orders/{id}/send` with only those lines, and hides "Hifadhi rasimu" there.
- "Kutoka:" on a draft product changes only that product. "Zote: …" in the card's header sets every product.
- Maagizo → draft: **Endelea kuhariri** (continue editing).

### v0.23.6: floating drafts button
- `ReorderScreen` has a `FloatingActionButton.extended` "Rasimu n" (`_showDrafts`: `GET purchase-orders?status=draft`, each with **Endelea kuhariri** → `ReorderScreen(draftId:)`). It flashes "Rasimu imehifadhiwa ✓" when a new draft was saved. The old drafts banner is gone, and the list has bottom padding so the button never covers it.

### v0.23.7: loader
- `core/loader.dart`:
  - **`AfyaLoader`**: the green "A" mark breathing inside a turning ring. It is used for every screen's first load (it replaces the plain `CircularProgressIndicator()`).
  - **`ActivityLayer`**: over every screen. It shows a thin bar while any request is out, and a centred loader "Inashughulikia…" when a save (POST/PATCH/PUT/DELETE) takes more than ~0.9 s.
- `ApiClient` counts requests in `apiActivity` / `apiSaving` (ValueNotifiers).

## Futa hisa with approval; units (v0.24)
- `features/stock/deletions_screen.dart`:
  - `askDeleteStock()` asks for the reason; an approver's deletion happens at once.
  - `DeletionsScreen`: approvers see "Idhinisha / Kataa", others "Ghairi ombi". It opens from the Hisa app bar icon, whose badge shows the count.
- Product page: a 🗑 on each batch, and "Futa bidhaa hii" / "Omba kufuta bidhaa hii" at the bottom. History shows "Imefutwa".
- `Perm.approveDeletions`; `confirmDialog()` in `core/dialogs.dart`.
- Units editor: names come from `pickUnitName`: standard units, the shop's own, then "+ Kipimo kingine…".

## Uhamisho wa hisa and Maduka yangu (v0.25)
- `features/transfers/transfers_screen.dart` (Zaidi → Uhamisho wa hisa):
  - this shop's code (copy), linked shops, link requests (Kubali / Kataa) and "Unganisha na duka jingine";
  - incoming transfers: **Pokea** shows where each line goes, **Kataa** sends it back;
  - waiting for approval: **Idhinisha, tuma** / Ghairi;
  - the history.
- `new_transfer_screen.dart`: the shop, the products (search), the amount and its unit side by side, and a note.
- `my_shops_screen.dart` (Zaidi → Maduka yangu, owners): the shops, **Fungua** switches (`Session.switchShop`: a new token, back to home), and "Ongeza duka langu jingine" (code + that shop's owner PIN).
- `Perm.transferStock`, `Perm.approveTransfers`. Product history shows the transfer movements.

## Wateja: a customer on any sale, and refill reminders (v0.26)
- **Checkout** (`features/sale/checkout_screen.dart`): "Weka mteja (si lazima)" when the sale has no credit. Picking someone who hasn't agreed opens "Muulize mteja"; only a yes puts the customer on the sale (`Cart.toRequest` sends `customer_id` on credit, or when `consent` is true). After the sale, the receipt dialog offers **Mkumbushe kurudia dawa** for a customer who agreed and has a phone.
- `features/customers/customer_consent.dart`: `askCustomerConsent`, `askRefillReminder`, `customerAgreed`, `phoneText`, `dayText`.
- `features/customers/customers_screen.dart` (Zaidi → Wateja, `Perm.viewCustomers`): who to remind today (WhatsApp opens on their chat with the message; "Nimemtumia" marks it; SMS when the server has a provider), reminders coming up, reminded and not back, and the customers who agreed; tapping one shows what they bought and "Ondoa ridhaa".
- `pickCustomer(..., forCredit: false)` shows phones instead of debts.
- The reminder message is written by the server and never names the medicine.

## One person, many shops (v0.27)
- `Staff.otherShops` (from `other_shops`). Zaidi → **Maduka yangu** shows for owners and for anyone whose number is in more than one shop.
- `my_shops_screen.dart` lists every shop on this number; a shop where they work is marked "mfanyakazi". **Fungua** switches. A worker's phone may first need that shop's owner to approve it: the server's message says so, with the code.
- "Ongeza duka langu jingine" (owners only) is now for a shop of theirs registered under another number. A shop Saola registers on their number appears by itself.
- Adding a worker whose number already uses Afya Njia: the app shows the server's message (they sign in with their own PIN, not the one typed).

## New shop requests and subscriptions (v0.28)
- `Staff.subscription` / `Staff.readOnly` (from `GET me`). The home screen shows the payment banner: to owners near the end and in grace, to everyone once the shop is read-only. Saving anything while read-only gets the server's message (`402 subscription_expired`).
- **Maduka yangu:** shows the subscription line of each shop (owners), **Omba duka jipya** (name, location, licence number, note), the owner's requests with their status (Ghairi while waiting), and "Ongeza duka langu jingine" for a shop registered under another number.

## Mobile money payments: "Lipia kwa simu" (v0.30)
- `features/billing/pay_dialog.dart` (`payForShop`):
  - choose the period (chips with amounts), the network (pre-selected from the number) and the paying number;
  - then "Angalia simu yako" while it checks the status every 3 s;
  - then success (paid until …) or failure (with the reason, and "Jaribu tena").
- `Staff.canPayOnline` (from `GET me`). The home banner's button is **Lipia sasa** when online payment is available. **Maduka yangu** has **Lipia** on each shop the owner can pay for.

## Phone numbers (v0.31)
- `core/phone_field.dart`: `PhoneField(controller: …)`.
  - A country code dropdown, then **digits only, up to that country's length** (Tanzania +255: 9), grouped `712 345 678`.
  - The leading 0 is dropped, a pasted `+254…` switches the country, and there is a hint when the number is too short or isn't a mobile number.
  - The controller holds the whole number for the server (`255712345678`).
  - `phoneProblem(full)` reports what's wrong; `parsePhone(raw)` splits a number into country and digits.
- Used on: sign in (`pin_screen.dart`, white card), Umesahau PIN, the customer consent and new-customer forms, suppliers (phone and WhatsApp), staff profiles (own and emergency phone), and the Lipia dialog.
- Shop location from the phone's GPS is not in the app yet (it needs the `geolocator` package and location permissions). For now owners set it on the web, and Saola sets it on its visit.

## v0.32 (web only)
The stock hub, Rafu, required-field marking, the empty-stock till and GPS region/place are web changes. The app is unchanged in v0.32.
- The server now refuses selling a product marked `needs_price` (`price_required`), and the app shows the server's message.
- The Rafu view, field highlighting and GPS in the app are still to come.

## v0.33 (web only)
Rafu (aisles), stock-taking and the Saola map are on the web. The app is unchanged, except:
- `Perm.countStock` (`count_stock`) has been added to `core/permissions.dart`; the owner's permission screen lists it from the server.
- The stock-take API (`/api/stock-counts…`) is ready for an app screen later.

## Hesabu ya hisa on the phone (v0.34)
- `features/stock/stock_count_screen.dart`. Open it from Hisa (the ✓ clipboard icon in the top bar) or from Zaidi → Hesabu ya hisa. You need `count_stock` or `adjust_stock`.
- **No open count:** an explanation and **Anza hesabu ya hisa**.
- **Counting:**
  - a progress card;
  - search, and the filters Zote / Bado / Zenye tofauti;
  - products grouped by aisle (category), with "d / n" per aisle;
  - each product has a small pack icon and a badge: dashed circle = not counted, ✓, −9, +2 (it pops when it changes).
- **Skani (scan):** scan a barcode to open that product (`products/barcode/{code}`).
- **Counting one product (bottom sheet):**
  - type packs plus loose units, or count batch by batch;
  - the system's number shows only after **Hifadhi** (save);
  - the result is ✓ (it moves on by itself) or Pungufu / Ziada with the TSh value;
  - **Hesabu tena** (count again) or **Inayofuata →** (next) walks to the next product not yet counted;
  - the phone gives a short vibration on each save.
- **Maliza na tuma** sends the count; **Historia** lists past counts.
- **Review:** the totals, the differences with value, and for approvers a checkbox per product, plus **Idhinisha marekebisho** (approve) / **Kataa** (reject, with a reason).
- English strings are added in `i18n_en.dart`. Checked with the Dart analyzer only.

## Sajili mteja (v0.36)
- The Wateja screen has a **Sajili mteja** button: name, `PhoneField`, an optional note, and a consent tick (required).
- When the number is already known (server answers 409 `customer_exists`), it offers to record consent on that customer.
- Checked with the Dart analyzer only.

## v0.37: sign-in fixed, Zaidi in groups, customers' reminders optional
- **Sign-in by phone number is now two steps:**
  1. the number, with an **Endelea** button. The iPhone number keyboard has no Done key; before this, the keyboard covered the PIN pad and there was no way forward, which looked like a freeze.
  2. the PIN: the number shows as a chip (tap it to change), then the keypad, plus a visible **Ingia** button (the 4th digit still signs in by itself).
  - The keys are a fixed size, and the page scrolls instead of squeezing on small screens or with the keyboard open.
  - The hint is an example number (712 345 678), not XXXXXXXXX.
- **LanguageSwitch** is drawn by hand: the language not chosen is outlined and readable on the green sign-in screen (it was white on white) and in the menu.
- **Zaidi** is a full page instead of a long sheet:
  - who is signed in, with Toka (sign out);
  - a search box;
  - four groups of tiles: Kila siku / Hisa na mizigo / Duka na watu / Mimi;
  - the language at the end;
  - 3 to 5 tiles per row depending on the screen width.
- **Customers:** reminders are a separate, optional tick when registering (Sajili mteja) and when agreeing at the till.
- Checked with the Dart analyzer only: no Flutter SDK can be downloaded in this environment, so it couldn't be run here. Test on the iPhone and iPad.

## v0.41: sign-in redesigned (app only)
Built from the approved design canvas "Afya Njia sign-in redesign" (4 boards). Only the look changed; the sign-in steps, device approval and Umesahau PIN work as before.
- **Phone:** a deep green top (logo, compact SW/EN switch, the title) and a white sheet below with the one thing to do.
  - **Step 1, Namba ya simu:** a "1 · Namba ya simu — 2 · PIN" step line, a large bordered number field, the example hint, then **Endelea** at the bottom, Umesahau PIN? and a footnote.
  - **Step 2, PIN:** a back button, "Weka PIN yako" and the number as a chip (**Badili** goes back). Four PIN boxes (the next one outlined in green, red after a wrong PIN), the error in a red banner, flat keys (Umesahau PIN? bottom left, delete bottom right), and **Ingia** (grey until 4 digits, "Inaingia…" with a spinner while signing in).
  - **Shared counter phone:** "Nani anaingia?" with a card per person (initials, name, role; scrolls sideways when there are many), "PIN ya {name}" in the sheet, and "Siko kwenye orodha: ingia kwa namba".
  - **Personal phone:** "Karibu tena, {name}" and "Si wewe? Ingia kwa namba".
  - Device approval (the 6-digit number) and the "couldn't load" message use the same sheet.
- **iPad / computer (900px wide or more):** the brand on a green panel on the left (three lines on what the app does), the form in a centred 380px column on the right. The computer keyboard types the PIN.
- `LanguageSwitch(compact: true)` shows SW / EN instead of the full names.
- Checked with the Dart analyzer only: no Flutter SDK can be downloaded in this environment, so it couldn't be run here. Test on the iPhone and the iPad (phone step, PIN step, a wrong PIN, a shared phone with 4+ people, and the iPad side by side).

### v0.41.1: "Siko kwenye orodha" always in view
- On the shared counter phone, **"Siko kwenye orodha? Ingia kwa namba"** now sits in the green header, right under the people cards. Someone whose name isn't there looks exactly there. Before, it was at the bottom under the keypad, below the fold on an iPhone. On a personal phone, **"Si wewe? Ingia kwa namba"** sits under "Karibu tena, {name}". iPad: the same, under the names.
- **Key height follows the screen:** 60 on tall screens, 54 on most iPhones, 48 on small ones. The PIN boxes follow too. So the shared screen (names, boxes, keypad, Ingia) fits without scrolling; scrolling stays only as a fallback.
- The PIN hint line is shown only on the phone-number route, to save room on the shared screen.
- Lint fixes in `customers_screen.dart`: `this.context` after the await; braces on a multi-line `if`.

### v0.41.2: one clean number box, keys that look like keys
- **Number box:** `PhoneField(bare: true)` draws no border of its own. The sign-in screen draws one box: a grey country segment, a divider, then the number. Before, `PhoneField`'s own outlined field sat inside the screen's border (a box in a box, with a grey wash).
- **Keys:** each digit now has a faint fill (#F5F8F7) with small gaps between keys. Flat keys only show their background on hover, and phones have no hover, so the digits looked like text. "Umesahau PIN?" and delete stay unfilled.
- The logo is the same size on every sign-in screen (it changed between steps). Key heights are now 58 / 52 / 46 by screen height.

## The app talks to the live server by default (v0.41.3)
- `lib/config.dart`: `API_BASE_URL` now defaults to **`https://afyanjia.saola.co.tz/api`**. A plain `flutter run`, and any build for the pilot phones or TestFlight, uses the real server; nobody needs to remember a `--dart-define`.
- **To test against the Laravel on the Mac:** `flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000/api` (Simulator), or the Mac's Wi-Fi IP for a real iPhone.
- **It must be the domain, not `185.174.252.254`:** nginx chooses the site by name, so the bare IP gets the default site and a 404. It must also be **https**, because iOS refuses plain http to internet servers.
- Before the pilot, remove the development `NSAllowsArbitraryLoads` block from `ios/Runner/Info.plist` (step 3 at the top). The live server is https, so the app no longer needs it, and App Store review questions it.
- **When it can't connect** (v0.41.4): the sign-in screen's error shows the server address the build uses. The `flutter run` terminal prints the real reason: `Afya API: could not reach https://…: <DNS / refused / TLS …>`. Any low-level failure (a TLS handshake included) now shows the same "Hakuna mtandao au seva haipatikani" message instead of a raw error.

### v0.41.5: the keyboard closes properly
- **Bug:** after sign-in, the iPhone's number keyboard could stay open over the home screen, covering the bottom tabs. Focus left the number box at the same moment the box was removed for the PIN pad, and iOS kept the keyboard up with nothing attached.
- **Fix:** `_closeKeyboard()` unfocuses **and** sends `TextInput.hide` on Endelea and on every sign-in attempt. The home screen also hides any leftover keyboard when it opens.
- Tapping anywhere outside the number box closes the keyboard (iOS's number pad has no Done key).
- The footnote "Kila mauzo yanahifadhiwa…" is hidden while the keyboard is open; it used to peek out from behind it, cut in half.
- **v0.41.6 lint tidy-up** (your Flutter is Dart 3.8+, so the newer rules apply): null-aware list elements (`?_billingBanner()`) in home and Maduka yangu, interpolation instead of `+` in the counter and product screens, `_` wildcards in the stock-take screen. `flutter analyze` is clean under the full rule set.

## Stock screens on the phone, built to feel smooth (v0.44)
Drawn first on the "Afya Njia app stock screens" canvas, then built.

**How it feels (`lib/core/smooth.dart`).** The things that make many apps feel slow or clumsy, handled once for every screen:
- **Opens instantly:** `ApiCache` keeps the last answer per request, for this person and shop (the key includes the token), and shows it at once. The fresh answer replaces it quietly; the thin bar at the top shows it's checking. Sign-out clears it.
- **Never blank:** a filter change keeps the old results on screen, dimmed, until the new ones arrive. Each request has a number and only the latest is used, so a slow old answer can't overwrite a newer one.
- **Remembers you:** `UiMemory` keeps the view (Orodha / Rafu), the filter, the sort, Rafu's colour mode, the movers period and the Mizigo period while the app is open.
- **Feels physical:** `Pressable` shrinks a little while pressed. `tick()` gives a light haptic on choices (chips, switches), not on every tap. `SlidingSegments` has a thumb that slides to the chosen option.
- **Skeletons, not spinners,** on a first load: grey shapes of what's coming, breathing gently.
- **Respects "Reduce Motion":** `Motion.of(context, …)` turns animation off when the phone's accessibility setting asks for less motion.
- Search waits for a pause in typing (350 ms), the keyboard closes when you scroll, and pull-to-refresh works everywhere.

**Hisa (`features/stock/stock_screen.dart`)**: one screen, two views of the same `GET stock` answer, sliding between them with no reload.
- **Orodha (the list):**
  - Summary tiles: value, to reorder, expiring. Tapping a tile filters the list.
  - The search box and filter chips stay pinned while the list scrolls. Chips show counts: Zote, Za kuagiza, Zimeisha, Muda, plus Zimeisha muda / Haina bei / Mpya when there are any.
  - Sorting from a sheet: Hali (worst first), Jina, Hisa, Muda, and Thamani with `view_costs`.
  - The scan button opens a product by its barcode.
  - Each row: the pack drawn in its form (dashed when out), the aisle pill, tags (Mpya · inasubiri mzigo, imeagizwa, Haina bei), "inaisha miezi 7", a level bar that fills in, stock as "33 kadi + 6", and the price per kadi. Rows that need something have a coloured left edge.
  - Rows settle in with a short fade when the filter changes.
  - "Pokea mzigo" shrinks to its icon while you scroll down, so it never hides a row.
- **Rafu (`rafu_view.dart`, the shelves):**
  - A strip of aisle cards (products, gaps, how full); tapping one jumps to that aisle.
  - Search keeps only the matches: "Imepatikana 3 kwenye rafu 2".
  - A Hisa / Muda switch recolours the packs by stock level or by expiry.
  - Each aisle shows 2 rows of 3 bays, with "Onyesha zote" to open it. Packs drop onto wooden planks. Bays show TUPU when out, MPYA when never stocked.
  - Tapping a bay opens a sheet with the reorder level, expiry, price and status, plus Fungua / Pokea / Agiza.
- `stock_look.dart`: the five states (`expired, out, low, expiring, ok`) with one colour each, `PackIcon` (box, jar, bottle, vial, tube or carton, by form), and the expiry wording ("siku 21", "miezi 7", "mwaka 1.5").

**Home (`home/widgets/stock_insight_card.dart`)**: **Hali ya hisa** for whoever may see stock, from `GET stock/insight`.
- The ring draws itself in. Tap a piece, or its legend line, to focus it; the button then opens the list on exactly that filter.
- Four money tiles, hidden with the home's eye like every amount there.
- **Zinazosonga zaidi** (Leo / Wiki / Mwezi) with a "siku N" badge for how long the stock will last (red under 7 days, amber under 14).
- The latest stock events.
- Pull-to-refresh on home reloads it too.

**Mizigo (`purchases/purchases_screen.dart`):**
- Deliveries waiting for a decision come first (blue cards, the gap from the invoice).
- Then the history from `GET purchases/history`:
  - period chips (Leo, Wiki hii, Mwezi huu, Mwezi uliopita, Miezi 3, Zote, or Tarehe… with a date-range picker);
  - a supplier sheet, a status switch, and invoice or product search;
  - a dark total card;
  - rows grouped by day, with rejected deliveries crossed out and their reason;
  - more loads as you scroll, with "Hiyo ndiyo yote." at the end.
- The review / confirm screen is unchanged.

Checked with the Dart analyzer only: no Flutter SDK can be downloaded in this environment. Test on the iPhone, and with Settings → Accessibility → Motion → Reduce Motion on as well.

### v0.44.1: filters that fit, by aisle; no keyboard notches
- **Hisa filters:** the chip row that ran off the screen's edge is now two half-width buttons that always fit: **Aina** (product category, new) and **Hali** (status).
  - Each opens a sheet with counts (`pickOne` in `smooth.dart`). The counts follow each other: statuses within the chosen aisle, aisles within the chosen status.
  - The rare statuses (expired, no price, new) appear only when there are some.
  - "Ondoa vichujio" clears both. The aisle choice is remembered like the rest.
- **Mizigo:** the period chips became **Kipindi ▾** next to **Msambazaji ▾**, with the status switch at full width below.
- **Rafu:** the aisle strip still scrolls, but its right edge fades out instead of slicing a card.
- **Sign-in:** the background is white, with green painted only behind the header. The iPhone keyboard's rounded corners used to show two dark-green notches.
- `DropPill` / `PickOption` / `pickOne` in `lib/core/smooth.dart`, for any filter that must fit the width.

## New home, Fedha, Matumizi, Utabiri, folding filters (v0.45)
Built from canvas screens 5–9. Each screen reads one endpoint (see the backend README, v0.45). Each opens on its last answer (`ApiCache`) and refreshes quietly.

- **Home (owner), `features/home/widgets/owner_home.dart`:**
  - **Header:** smaller than before. Initials, a small greeting, the name at 17 px, then search and the bell. Under it, the shop as a pill (`Staff.shopName`); tap it to switch shops.
  - **One Leo / Wiki / Mwezi switch** drives the whole page and is remembered.
  - **Dark sales card:** the total, how it moved (`DeltaBadge`), a goal gauge (tap it to set the goal), and the payment split.
  - **Quick actions:** four round buttons: Uza, Pokea, Agiza, Skani. Skani opens Hisa with the camera already on.
  - **The day's tip** opens the screen it is about.
  - **Below:** 2×2 KPIs with deltas; the week's bars (tap a day); the busy-hours grid with its peak; top sellers; Hali ya hisa in one line.
  - **Helpers** keep their own simple home.
- **Bottom bar:** a dark floating pill: Nyumbani · Mauzo · Hisa · Fedha · Zaidi. The current tab is a mint capsule with its name.
- **Fedha, `features/insights/finance_screen.dart`:**
  - Pick the month with arrows.
  - Profit after expenses, this month's line against last month's (Mauzo / Faida), and the monthly goal with what's needed per day.
  - Expenses by type (a ring; tap a type), sales by category, and the money in and out, filtered by kind.
  - The Zaidi item "Ripoti" became **Fedha**. **Utabiri na watu** was added next to it.
- **Matumizi, `features/insights/expenses_insight_screen.dart`:**
  - Wiki / Mwezi / Miezi 6.
  - A half ring by type; expenses as a share of sales; the average a day.
  - Upcoming regular costs ("Kodi ya pango · siku 11 zimebaki").
  - Six months of money in against out.
  - Types fold open to their latest entries.
  - The **Ongeza matumizi** button opens the existing Matumizi screen. Zaidi → Matumizi now opens this screen.
- **Utabiri, `features/insights/forecast_screen.dart`:**
  - Where the month lands at this pace, with time gone against goal reached.
  - The running line with the forecast and the goal, and one sentence on what it takes.
  - Activity: sales a day, items per sale, best day.
  - Sellers (tap one to see their average and voids).
  - Top sellers / slow stock.
- **Hisa filters fold:**
  - **Vichujio (n) ▾** opens a panel with:
    - **Aina**: pick several at once;
    - **Hali**;
    - **Bei**: a price range on the row's price;
    - **Panga**: sort.
  - The panel ends with **Futa vyote** and **Onyesha bidhaa N**.
  - Folded, each choice stays visible as a token with ×.
  - **Skani** is now a labelled pill inside the search box.
  - Choices are remembered (`stock.cats`, `stock.price`).
- Shared parts: `features/insights/insight_parts.dart` (`CachedJson`, `DeltaBadge`, `SemiGauge`, `ShareRing`, `MonthLines`, colours). Every chart respects reduce-motion.

### v0.45.1: first fixes from the phone
- **"The route api/insights/home could not be found"** means the app is newer than the server: v0.45's server part wasn't deployed yet. A 404 like that now reads "Sehemu hii bado haipo kwenye seva…" instead of Laravel's developer sentence (`api_client.dart`).
- **Rafu aisle cards overflowed by 1 px** with the phone's larger text. The strip's height now grows with the text size, and the cards are a little wider.
- **Header as drawn on the canvas:** a mint avatar, the greeting and the name. For the owner, the shop pill sits beside a compact **Leo / Wiki / Mwezi** switch; the date line is gone.
- **Tap the avatar (or the name)** to open **Akaunti yangu**: who you are and where, Maduka yangu, Badilisha PIN, Taarifa zangu, Vifaa, Msaada, Lugha and **Toka**.
- **Hali ya hisa is informative now:**
  - a ring with the % of products that are fine;
  - one tappable line per problem (out, expired, low, expiring), each with its count and value, opening the list on that filter;
  - value at cost, the profit inside it and the money at risk (with `view_costs`).
- **The owner's home has no "recent sales" list** (it wasn't on the canvas); it ends with top sellers and stock, and every sale is under **Mauzo**. Helpers keep their list.
- **Bottom bar:** the open tab's capsule is wide enough for its name ("Home" was cut to "Ho…").

### v0.45.2: stock-take fixed, Mauzo redesigned, Zaidi tidied, motion
- **Hesabu ya hisa showed a blank page.** Two layout errors broke the list:
  - each product's ✓ / −9 badge was a `Container` with `alignment`, which grows to all the width it's given, so as a ListTile `trailing` it took the whole row;
  - the ListTiles sat on a coloured `Container` instead of a `Material`, which Flutter reports as "ink splashes may be invisible".
  - The badge now sizes to its text, and the aisle cards and review rows are `Material`.
- **Rafu product sheet overflowed** with long names (herbal remedies list every ingredient). The sheet now grows to 85% of the screen and scrolls; the name stops at 3 lines.
- **"Muda" explained:** the unclear Hisa / Muda switch in the top bar moved into Rafu as **Rangi: Kiasi | Muda wa kuisha**, with a legend for the colours (enough / low / out, or > 3 months / ≤ 3 months / ≤ 30 days / expired).
- **Mauzo, redesigned** (`sales_list_screen.dart`):
  - any day: Leo, Jana and the week as chips, plus a calendar for older days (`GET sales?date=`);
  - a dark summary: the total counting up, the number of sales and the average, and how it was paid;
  - the day by hour, with the peak hour;
  - search (medicine, receipt or seller) and payment chips with counts, including Yaliyofutwa;
  - sales grouped by hour; a sale opens as a receipt, with Futa.
- **Zaidi:** no more sign-out or language there (they're in the avatar sheet). There is a new title bar, three groups as cards with 4 small tiles a row, and a note pointing to the avatar for PIN, language and sign out. Msaada moved into "Duka na watu".
- **Fedha:** tap the month to pick any month and year from a grid (months to come are greyed out). The arrows still step one month.
- **Motion** (`smooth.dart`):
  - `Appear` fades and lifts content in, one card after another;
  - `CountUp` counts totals up (home, Mauzo, Fedha, Utabiri);
  - `staggered()` applies Appear to a column.
  - Used on home, Zaidi, Mauzo, Fedha, Matumizi and Utabiri; off with Reduce Motion.
- `CachedJson` also takes list answers (as `{"items": [...]}`).

### v0.45.3: periods, counter, bulk entry on a phone, commas everywhere
- **Mauzo:**
  - The date button opens a calendar where you tap one day or a first and last day (e.g. 10 Oct – 2 Nov; at most 93 days).
  - A period shows one bar per day with the best day and the daily average, and the list is grouped by day.
- **Rafu:** tapping an aisle card shows only that aisle, opened in full. Tapping it again shows them all. The counter's Aina chips work the same way.
- **Counter (Mauzo mapya):**
  - **One scroll:** the Aina chips, the Haraka tiles and the products move together. Once the tiles are out of sight, a slim Haraka strip appears under the search (↑ jumps back up).
  - **Ficha / Onyesha** folds the tiles away; the choice is remembered.
  - **The basket floats:** a dark pill with the count, the total counting up, and **Lipa**.
  - **Checkout opens as a sheet:** **⌄** or **Ongeza bidhaa** slides it down to keep choosing, and the basket stays.
  - **Payment:** four equal tiles with icons (Taslimu, Simu, Bima, Deni), so "Insurance" no longer wraps. The total sits under its label.
- **Amounts:**
  - Every money box shows thousands commas as you type: prices, costs, invoice totals, expenses, the float, counted cash, discount, split parts, the daily goal.
  - `MoneyInput` in `core/money.dart` formats; `moneyValue()` reads the number back.
- **Ingiza kwa wingi on a phone:**
  - Each line is a card (product; pack + quantity; batch + EXP; buying price with the line total), with no sideways scrolling.
  - **EXP is picked:** year, then month (`core/month_picker.dart`). On a laptop it can still be typed, with a calendar button.
  - "Haina batch kwenye boksi" on each card.
  - Choosing a pack closes the keyboard first, and "another pack" uses chips instead of a list that opened under the keyboard.
  - **Pakua kiolezo (Excel)** opens a 10-minute link in the browser. **Pakia kiolezo kilichojazwa** reads the filled file back onto the sheet; nothing is saved until Hifadhi.
  - Needs `flutter pub add file_picker` (13.x — `FilePicker.pickFile()` + `readAsBytes()`; 10.x clashes with flutter_secure_storage 11 over win32). iOS minimum is 14.0.
- **Zaidi:** a tile now opens its screen on top of Zaidi, so Back returns to Zaidi, not home.

## Ripoti, Wasambazaji, Pokea mzigo redesigned (v0.46)
Built from canvas boards 10–14.
- **Ripoti** (`features/insights/report_screen.dart`; Zaidi → Ripoti, and a link in Fedha):
  - Wiki / Mwezi / Miezi 3 / Mwaka.
  - A dark verdict card: one sentence and four vitals (sales and net profit count up).
  - **Mambo ya kufanya sasa:** each action opens where it's fixed (Agiza, Madeni, the product, the stock list on its filter).
  - Where the profit goes (animated bars) and the 80/20 rule, with low top sellers in red.
  - Profit by category, with the best one named.
  - Money resting on shelves: value, turnover, days of cover, stock age.
  - Losses and debts, customers, and buying prices that moved.
  - **Share** sends a short summary to WhatsApp.
- **Wasambazaji** (`features/suppliers/suppliers_screen.dart`):
  - A dark card with the 90-day spend split by supplier, then search and sorting (by money, latest delivery, name).
  - **Cards:** initials, contact, 90-day spend, last delivery, rhythm, orders waiting and when expected, with call, WhatsApp and **Agiza**.
  - **One supplier:**
    - Piga / WhatsApp / Agiza / **Pokea**, where Pokea opens a delivery with that supplier already chosen.
    - Four numbers, and waiting orders.
    - "Bidhaa na bei", with the last price and ↑/↓ change, and "Mizigo".
    - Contacts you can tap.
- **Pokea mzigo:**
  - Three numbered steps:
    1. the supplier, as avatars (tap again to clear);
    2. the invoice: number, total with commas, and photo;
    3. the products as cards, with EXP in amber under 6 months (swipe to delete).
  - A dark bar at the bottom shows the total counting up, **Inalingana na ankara** or **Tofauti …**, and the one button.
- **One product in a delivery:** packs are equal tiles with what's inside. A BEI box compares last time's price (↑/↓ %), the selling price and the profit per smallest unit. A dark bar shows "boksi 5 × TSh 18,200" with **Weka kwenye mzigo**.

## Keyboard, calendar, Bima, photos, Madeni, Saola home (v0.46.1)
- **Keyboard** (`core/keyboard.dart`):
  - A short tap anywhere outside a text box closes it, even on buttons and rows.
  - Coming back to a screen never reopens it, because `KeyboardObserver` is in `MaterialApp.navigatorObservers`.
- **Dates are tapped, never typed:**
  - `core/range_picker.dart` opens a dark month calendar with quick choices (Leo, Jana, Wiki hii, Mwezi huu, Mwezi uliopita, Siku 30). Tap the first and last day.
  - It is used in Mauzo and Mizigo. Other date pickers open in calendar-only mode.
- **Quantity dialog:** the name takes two small lines, and − / number / + sit in a row. Every dialog title is 18pt.
- **Agiza → "Agiza bidhaa gani?":**
  - Shows the shop's whole list A–Z with letter headers, stock dots, and a "Zinaisha tu" filter.
  - Typing filters it. Tap several products, then **Ongeza n kwenye oda**.
- **Empty shelves:** `core/empty_shelves.dart` draws the shelf with a box falling onto it, plus Pokea mzigo and Ingiza hisa ya mwanzo buttons.
- **Uza:** a wide green button with a slow glow (`UzaButton` in `owner_home.dart`), full width on the helper's home.
- **Saola workspace** (`widgets/saola_home.dart`): instead of shop sales, it shows the shops using Afya Njia, the ones to call this week, waiting requests and help (each opens the web panel), and "Maduka yangu". There is no bottom bar.
- **Ingiza kwa wingi:** cards are labelled like the web sheet's columns (Kifungashio na idadi, Batch na EXP, Bei ya kununua kwa kifungashio) and show **Jumla** on each line.
- **Ripoti → Chapisha au shiriki:**
  - Open the A4 page to print or save as a PDF.
  - Send to WhatsApp (a summary plus the link).
  - Copy the link (it works for 3 days).
- **Madeni redesigned:**
  - A total card and two coloured tiles (new credit / paid back this month, compared with last month).
  - An animated ring of how old the debts are, and the biggest debtors as swipe cards.
  - Search and filters (Wanaodaiwa, Siku 30+, Wanasubiri idhini, Wote), with a ring on each row for the limit used.
  - **One customer:** a dark card with Pokea malipo and **Kumbusha** (SMS, WhatsApp, call), took/paid tiles, and a history of cards.
- **Bima** (`features/insurance/`):
  - At checkout, any insurance payment asks for the insurer (chips), card number and patient. More fields (card holder, plan, expiry, authorization, doctor, facility, prescription number, diagnosis) sit under "Zaidi". You can skip and fill them later.
  - **Zaidi → Madai ya bima** shows what insurers owe (by insurer), claims by status, Jaza/Hariri, and Imetumwa → Imelipwa (with the amount) or Imekataliwa.
- **Product photos** (`core/product_photo.dart`, needs `image_picker`):
  - Take or pick a photo from the product screen, or from the count sheet while stock-taking (one pass does both).
  - Photos show in the stock list and the count list.
- **Stock-take types** (`features/stock/count_plan_sheet.dart`): Kwa rafu (the aisle counted longest ago comes ticked), Zinazoleta pesa (A), Zinazoisha muda, Ukaguzi wa ghafla, Hesabu kamili. The count shows its type.
- **`file_picker` 13:** `FilePicker.pickFile()` + `readAsBytes()`. 10.x clashes with flutter_secure_storage 11 over win32. The iOS minimum is 14.0.
- **New packages:** `flutter pub add image_picker`. In `ios/Runner/Info.plist`, add `NSCameraUsageDescription` and `NSPhotoLibraryUsageDescription`.

### v0.46.2: Uza row, layout A
- On the owner's home, **Uza** now spans the full width (68 px, with the glow). **Pokea · Agiza · Skani** sit under it as three equal white tiles with even 10 px gaps, so they no longer hang beside Uza (`_actions` in `owner_home.dart`).

## Wateja redesigned, sharing sales and stock, receipts again (v0.47)
- **Wateja** (`customers_screen.dart`, layout A):
  - **One white card:** customers, % who come back, and how many to remind today. Under the counts, in an amber band, today's reminders: name, when the medicine runs out, ⋮ to remove a medicine, SMS, and **Tuma** (WhatsApp). The band shows 3 people, then "Ona wote n".
  - **The list:** search, then chips with counts (Wote / Vikumbusho / Kumbusha leo / Wenye deni / Wapya), then rows in one card:
    - initials avatar, phone and number of visits;
    - coloured pills (Vikumbusho, Kumbusha leo, Bila vikumbusho, Deni …);
    - total spent and days since the last visit.
  - Upcoming and already-sent reminders fold into one card below the list.
- **Sajili mteja** (`register_customer.dart`): a full sheet with labels above the fields and the +255 joined to the number. The required "yes" is a card to tick; reminders are a separate switch. Ghairi / Sajili mteja sit at the bottom.
- **Sharing** (`core/share_export.dart`):
  - **Mauzo → share button:** the period (calendar), categories, payment and seller, with the live count and total, then PDF or Excel. **Fungua** opens the page to print or save as PDF, or downloads the Excel. **WhatsApp** sends the summary plus the link. **Nakili kiungo** copies the link (3 days).
  - **Hisa → share button:** the stock as the list is filtered now, or all of it, as PDF or Excel.
  - **Any sale → Chapisha / PDF · WhatsApp · Kiungo:** the receipt again, any day later.

### v0.47.1: deleting a draft
- **The bug:** a draft deleted somewhere else (in Maagizo, or the drafts list) stayed on Agiza as "Rasimu: endelea kuhariri", because the screen loaded it once and kept it.
- **The fix:** every reload now checks the draft still exists. If it was deleted (404) or already sent, the card disappears with a message.
- **Futa rasimu is easier to reach:**
  - a 🗑 on the draft card itself (asks first, then the card goes);
  - a 🗑 on each draft in the floating **Rasimu** list.

### v0.47.2: a quieter share button
- **Mauzo:** the share button is now white with a green icon, like the squares on Hisa's top bar. The dark one drew more attention than the date beside it.

### v0.47.3: sign-in proportions and small layout fixes
- **Sign-in:**
  - The screen no longer shrinks above the keyboard (`resizeToAvoidBottomInset: false`). The white sheet now runs under the keyboard, and its padding grows by the keyboard's height. The green header no longer shows in the keyboard's rounded corners, and the gap between the sheet and the keys is gone.
  - The title is 26 instead of 30 and the subtitle 14 instead of 15. With the keyboard up, the line under "Karibu tena" is hidden.
- **Checkout sheet:** the title is smaller and the "Ongeza" button compact, so "Kikapu · 1 bidhaa" isn't cut off.
- **Sajili mteja:** "Ghairi" no longer wraps into "Canc / el".
- **Wateja:** the empty state no longer repeats the Register button; the one in the header is enough.
- **Ripoti:** the four vitals tiles all have the same height (it scales with text size), so the pairs line up.

### v0.48: a new Agiza, the buying trip, Wanaouliza, staff search
- **Agiza** (`orders/reorder_screen.dart`), rebuilt:
  - **Summary bar:** how many are chosen and what they cost, "Kwa wiki 2 ▾" (how far ahead), and **Bajeti**. A budget keeps, in this order, what's out, runs out, is asked for, then is low, and within each the most sold by value. The rest goes to 0, marked "bajeti".
  - **Tabs:** Zinahitajika (out, low, running out and asked for, in one list), Wanaouliza (customer requests), Zote (search everything).
  - **Supplier cards** fold (tap the header). Each line is one compact row: name, a reason badge, "wateja n", packaging and stock (tap to change the packaging), a − n + stepper with the line's cost, and a faint ×.
  - **Removing:** × or swipe left. It goes at once, with **"Imeondolewa · Rudisha"** for 5 seconds. The server keeps it off the needed list for 7 days, unless it runs out or a delivery brings it.
  - **⋮ on a card:** Tuma kwa …, Agiza zote kutoka kwa…, Chagua zote, Weka 0 kwa zote, **Ondoa zote**.
  - **Bottom bar:** **Kununua** (makes a buying trip of everything chosen) and **Tuma · n**. With one supplier, Tuma sends straight away; with several, you pick which one each time.
  - **Imefika** cards: a requested product came in. Call or WhatsApp each customer, then "Nimewajulisha".
  - **Drafts** are now "saved lists": a 🔖 in the top bar (with the count), and the card has ⋮ for supplier and delete.
- **Orodha ya kununua** (`orders/shopping_list_screen.dart`):
  - Tick each item as you buy it, then tap the price to enter what you paid. It shows the last price, and +% or −%.
  - ⋮ on an item: how many you bought, or **Haikupatikana** (it stays on the list for the next trip).
  - Share the list on WhatsApp for a rep.
  - **Weka kama mzigo · n** opens Pokea with the bought items filled in (packaging, count, price paid). Each line says "Gusa: jaza batch na EXP", and saving waits until all are filled. After saving, the list keeps only what's left.
  - `ReceiveScreen(initialLines:)`, `ReceiveLine.unfinished`.
- **Uza:**
  - A product that's out says "Zimeisha · gusa: mteja ameulizia". Tapping it, or "Mteja ameulizia "…"" under results that don't match, records the request, with a phone and name only if the customer wants a call.
- **Wafanyakazi na ruhusa:**
  - Search by name, phone or permission (once there are more than 3 staff).
  - Chips: Wote, Kazini, Wameacha, Ruhusa za muda.
  - 🖨 opens the staff list on A4 (print / PDF, WhatsApp or link). It has no NIDA and no personal details. The code is `shareStaffList` in `share_export.dart`.
- This package also contains the **v0.47.3** files, for anyone who hadn't installed it.

### v0.48.1: Agiza as a basket, hold to select, Ripoti fix
- **Ripoti:** the four vitals tiles overflowed by 2 px when the ↑/↓ badge was showing. Each pair is now a row as tall as its taller tile (`IntrinsicHeight`), so the tiles still line up and grow with the text size instead of being cut off.
- **Agiza works like the till:** the list is the shelf, and the order is a basket you fill.
  - **Rows:** a product starts with **+ Weka · n** (the suggested amount). Once it's in the basket, that becomes − n +; going to 0 takes it out.
  - **The ×** is a small pale-red circle. Swipe left still works.
  - **Empty basket:** two cards at the top. **Anza na pendekezo** puts everything needed (out, running out, asked for, low) in at once. **Chagua mwenyewe** means one by one, with + Weka.
  - **Hold a row** to select several. Tick boxes appear, with **Chagua zote** at the top. One action for all: **Ondoa n**, **Msambazaji…**, or **Weka kikapuni n**. ⋮ on a supplier card has "Chagua kadhaa" too.
  - **The basket pill** at the bottom shows the count and total. It opens **Kikapu cha agizo**, by supplier, with steppers, "Chagua msambazaji" for products with none, and Futa vyote. Three ways out: **Hifadhi** (a saved list), **Kununua** (a buying list) and **Tuma** (one WhatsApp order per supplier).
  - **The basket is kept on the phone** (secure storage, per person), so it's still there after leaving the screen or closing the app.
  - **Bajeti** now trims the basket: what doesn't fit steps out, and comes back when the budget is removed.

### v0.48.2: sign-in "mix", Msaada with Mwongozo, Uhamisho, sharing deliveries, Agiza fixes
- **Sign-in** (`auth/pin_screen.dart`). Three looks, each where it fits:
  - **Glass:** your own phone ("Karibu tena, Hamisi"). Deep green with two soft lights, glassy PIN boxes and keys, and a white pill **Ingia**.
  - **Calm:** the shared counter phone, on white. People are cards with initials, with "Kwa namba" at the end, and the PIN pad sits in one white card.
  - **Sheet:** a new phone, or signing in by number. A painted shelf behind the header, then a white sheet. The number field is a soft grey box.
  - Type is smaller everywhere: titles 20–22 (were 26), keys 23 (were 27), buttons 52 high.
  - The iPad layout is unchanged.
- **Msaada** (`support/support_screen.dart`, `support/help_content.dart`):
  - A dark card asks "Tukusaidie nini leo?", with a search across every question and guide.
  - **Maswali:** 16 questions in 6 topics, folding open.
  - **Mwongozo:** 11 step-by-step guides on how to use the app (selling, receiving, ordering, stock-take, credit, expenses, staff, new phones, transfers, customers, sharing). There's also a new **Zaidi → Mwongozo** tile.
  - **Wasiliana:** in the app, WhatsApp, phone and email, from the server's `contact`.
  - **Maombi:** your requests.
  - A request is a chat: your messages are on the right in dark, Saola's on the left in white, grouped by day. You can attach a **screenshot** (picture icon); tap a photo to zoom.
  - The content is in the app, so it opens without a connection.
- **Uhamisho wa hisa:**
  - The shop code is a chip in the top bar: tap to copy, ↗ to share on WhatsApp.
  - Linked shops are a row of chips (tap one to unlink), with **+ Unganisha** at the end.
  - Tabs: **Zinanisubiri** (receive, approve, link requests) and **Historia** (cards with a status pill).
- **Uhamisho mpya:**
  - Shops are cards, not a dropdown, which fixes the overflow with long names.
  - Products have − n + (tap the number to type it) and a pale-red ×.
  - A dark send bar stays at the bottom.
- **Mizigo:** a share button (PDF / Excel, WhatsApp or link) for the list as filtered. One delivery has ↗ for its receiving note (print / PDF, WhatsApp, link).
- **Photo in Pokea:** the product's photo square sits on the delivery line; tap it to take or change the photo. A brand-new product gets its photo once the delivery has created it.
- **Agiza fixes:**
  - "Chagua mwenyewe" now works: the cards step aside, with a hint.
  - Tap the number in any stepper to type it.
  - The basket has a pale-red × on each product, and swipe to take one out.
  - Hifadhi kwa baadaye and Orodha ya kununua sit side by side, with a full-width **Tuma kwa WhatsApp** under them ("Sav" was cut off).
- **Undo bars** ("Imeondolewa · Rudisha") close by themselves after 4 seconds (`showUndoSnack` in `smooth.dart`). Since Flutter 3.29, a snack bar with a button stays until tapped.
- `ApiClient.upload(fields:)`; `Product.photoUrl`.

## v0.48.3: smoother sign-in, staff redesign, ordering from Hisa, Saola console
- **Sign-in:**
  - The phone field is a frosted glass box, with a ✓ that pops in once the number is valid.
  - **Endelea** is a soft pill: pale mint until the number is ready, then #2F8A6C.
  - The sheet is mint-white and joins the header smoothly, with smaller type.
  - **"Si wewe? Ingia hapa kwa namba"** is a clear outlined button with an arrow, so it reads as something to tap.
- **Agiza:**
  - In the basket, the line cost sits on the info line, so the stepper and × line up.
  - **Chagua mwenyewe** opens *Zote* with the search box focused.
- **Order from Hisa** (`stock/stock_screen.dart`, `core/order_basket.dart`):
  - Rows that are out or low carry **Agiza**, which turns into **✓ Kikapuni**.
  - Swipe a row right to put it in (or take it out), or hold to select several, then **Weka kikapuni**.
  - A dark basket pill, **Kikapu cha kuagiza · bidhaa n · Fungua Agiza**, slides up at the bottom.
  - It is the same basket Agiza uses (`agiza.cart.<userId>`, now read and written through `OrderBasket`). When Agiza opens, a product put in from Hisa picks up its supplier and last price.
  - Needs `prepare_orders`.
- **Staff** (`staff/staff_permissions_screen.dart`, `core/form_style.dart`):
  - **Ongeza mfanyakazi** is a full sheet like Sajili mteja: name, phone, role cards, and a PIN with **Tengeneza**.
  - List cards show the role and each area as "Mauzo 3/4", plus timed grants in amber.
  - The detail page has a dark header with quick actions (Piga, PIN mpya, Namba), role cards, foldable permission areas, and private details folded away.
  - The profile form is in sections, with a sticky Hifadhi.
- **Msaada:**
  - Guide tiles are all the same height.
  - Tabs fade and slide, and items and guide steps arrive one after another.
  - **Omba msaada:** pick what it's about (8 categories) and how urgent it is (**Dharura / Muhimu / Kawaida**), then the subject and details. The send button turns red-brown for urgent.
  - Requests show a priority pill, and the FAQ explains the order.
- **Saola console** (`features/saola/`, `home/widgets/saola_home.dart`): everything now opens in the app, not the browser.
  - **Home:**
    - A dark card shows the shops plus a live "today" row (shops, people, sales).
    - **Afya ya mfumo** shows requests and errors today, the 7-day error rate and failed jobs.
    - A 14-day chart toggles Mauzo / Matumizi; tap a bar to read that day.
    - Four task tiles: Msaada (urgent count first), Maduka mapya, Ya kufuatilia, Malipo.
    - The calls to make this week.
    - The catalogue and the map are still on the web and are labelled that way.
  - **Maduka:** search, plus filter chips with counts (Ya kufuatilia, Hai, Inaanza, Inapoa, Imelala, Malipo, Imesimamishwa).
  - **One shop:**
    - A dark header with the state, payment line and quick actions (Piga mmiliki, PIN mpya, Simamisha/Rudisha, Malipo).
    - Stats, a 14-day chart, the setup checklist, people, devices (approve the owner's phone with his 6-digit code), and payments (record with months, amount and reference; void the latest).
    - Its support tickets.
  - **Maombi ya maduka:** licence (copy), call the requester, then **Kubali na fungua** or **Kataa** with a reason.
  - **Msaada:** Inasubiri / Wamejibiwa / Imefungwa, urgent first. Opening one goes to the ordinary chat, which shows the shop's name.
  - Counts only, as on the web: a shop's money, customers and stock never show.
- Checked with the Dart analyzer only (no device build here).

### v0.48.4: Agiza start cards, support subject, transfers link, Vifaa and Forgot PIN redesigned
- **Agiza:**
  - The two start cards no longer just vanish. After **Anza na pendekezo** they become a mint strip, "Pendekezo liko kikapuni", with **Anza upya** (empties the basket, with Rudisha).
  - After **Chagua mwenyewe** the strip reads "Unachagua mwenyewe", with **Tumia pendekezo**. The swap fades and slides.
  - While selecting, Ondoa and Msambazaji are round icons with their word underneath, so they no longer squeeze into "Re…" / "Su…".
- **Omba msaada:** choosing a category fills the subject. You only type the description; the subject sits under it, small and editable.
- **Uhamisho wa hisa:**
  - "Maduka yaliyounganishwa · n" with a green **Unganisha duka** pill that's always visible, and a round **+** tile first in the shop row (before, the link button scrolled off screen).
  - The empty-state line is now translated.
- **Vifaa** (`devices/devices_screen.dart`):
  - A dark card for this device, with a **Binafsi | Kaunta** switch and counts of approved and waiting devices.
  - Waiting devices show their 6 digits as boxes, with Kataa / Ruhusu.
  - Approved ones are cards with an icon (phone, counter, browser), who used them last and when, the Binafsi | Kaunta switch, and ⋮ → Ondoa kifaa.
  - Removed devices fold away at the bottom.
- **Umesahau PIN?** (`auth/forgot_pin_screen.dart`):
  - Three steps with progress dots and a picture each (lock with ?, SMS, new PIN), sliding between them.
  - The 6-digit code is six boxes (`core/code_boxes.dart`). Paste and the iPhone's "from Messages" suggestion both work, and it checks by itself when full.
  - "Tuma tena" waits 45 seconds.
  - The new PIN is 4 boxes, typed twice, with live "Sawa / Rahisi / Zinalingana" and saving by itself.
  - A done screen leads back to sign-in with the number filled in.
- **English check widened:** texts written as `T(a ? '…' : '…')` are now caught, which found and fixed 6 untranslated texts (including "Chagua zote").
- Checked with the Dart analyzer only. No server changes.

### v0.48.5: product photos you can change or remove; fixing wrong barcodes
- **Photo sheet** (`core/product_photo.dart`):
  - **The bug:** the sheet opened at the default 9/16 of the screen, and the large preview pushed **Ondoa picha** below the edge on most iPhones.
  - **Now:** it is scroll-controlled, with a smaller preview (tap to zoom and pinch) and three clear tiles: **Piga picha / Piga mpya**, **Chagua picha** and **Ondoa** (red).
  - Removing asks first, then shows "Picha imeondolewa".
  - It's the same sheet everywhere: the product page, stock-take, and a delivery line.
- **Barcodes:**
  - **The product page has a Barcode card.** Each code shows the pack it's printed on and who added it and when. A pale-red × removes it, for whoever may, with an optional reason. **+ Skani** scans the box, asks which pack the code is on, and links it. "Zilizoondolewa" shows the history.
  - **At the counter:** after a scan, the sell sheet has **"Si bidhaa hii? Rekebisha barcode"**. Pick the right product and the code moves there (`POST barcodes/move`), then the sell sheet opens on the right product.
  - **When a code already belongs to another product** (counter, product page): the app says whose it is. If you may fix it, it offers **Hamisha hapa**; otherwise it says who can.
  - `core/barcode_tools.dart`: `scanOneCode()` and `linkOrMoveBarcode()`. `ApiClient.delete` now takes an optional body.
- Checked with the Dart analyzer only. For TestFlight, raise the build number (e.g. `0.48.5+<last+1>`).

## v0.49: buying cost with one decimal; a new basket
- **Buying price, one decimal** (`core/money.dart`):
  - `CostInput` (commas, and one digit after the point), `costValue()`, `costText()`, `formatCost()` and `asCost()`.
  - Used in a delivery line's BEI (the iPhone shows the decimal keypad), Ingiza kwa wingi, a buying trip's "bei uliyolipa", a product's margins, and Agiza's line costs.
  - `ReceiveLine.packCost` is a `num`; its `total` is rounded to whole shillings. Selling prices stay whole.
- **Basket at Kamilisha** (`sale/checkout_screen.dart`), as drawn:
  - "Bidhaa 3 · vipande 14" and **Futa zote** above the lines.
  - Each line is a card:
    - the photo (or a pill icon) and the name;
    - a pale-red **×** in a circle;
    - the units as chips with their prices (tap to switch kidonge ↔ kadi ↔ boksi; a unit the shelf can't fill is struck through);
    - **"zimebaki 2 tu"** in amber when the shelf is nearly out;
    - a **− n +** pill (tap n to type it; − on 1 removes the line);
    - "kadi 2 × 500" and the line total.
  - Swipe left to remove too. × , swipe and Futa zote all offer **Rudisha** for 4 seconds (`Cart.takeAllLines()` / `restoreLines()`).
  - The payment panel below is unchanged.
- Checked with the Dart analyzer only.

### v0.54: Njia za malipo
- **Mipangilio → Njia za malipo** (`_PaymentsScreen` in `settings_screen.dart`):
  - Drag to order. Each way has a switch; Taslimu is "daima".
  - The shop's own ways have ⋮ Badilisha / Ondoa. **Ongeza njia ya malipo** opens a sheet with name, Lipa number, Simu or Benki / kadi (locked once the way has sales) and "Onyesha namba kwenye risiti".
  - Removed ways sit under Zilizoondolewa with **Rudisha**.
- **Checkout:** the tiles follow the shop's order, four to a row, with an icon for each kind (a card icon for bank). Choosing a way with a number shows "Mteja alipe namba 512345". Split pay offers the same ways, up to 3 parts.
  - The list comes from `GET me` → `payment_modes` (`Staff.paymentModes` → `setShopPaymentModes` in `core/format.dart`). An older server sends none, and the four built-in ways stay.
- **Labels:** `partLabel()` names a sale part by its way ("M-Pesa"), and `paymentText()` uses it. The receipt dialog and WhatsApp text add "Lipa kwa: M-Pesa 512345" from `receipt.pay_numbers`. Mauzo and home count `bank` too.
- Needs server v0.54. Checked with the Dart analyzer only.

### v0.57: how to take a medicine, and the prescription
**Why:**
- The dose written on the box is lost with the box.
- Prescription medicines were sold on memory.

**Basket (`features/sale/medicine_row.dart`, `dose.dart`):** each medicine line (anything with a medicine form, a prescription class or a learned dose) gets a dose row.
- **Folded** when the shop's usual dose is already there: "1×3 · siku 5 · baada ya kula · kawaida · Badilisha". Most sales need no tap.
- **Open:** chips for 1×1 … ½×2 and inapohitajika, days (3–30), before or after food, and "+ maelezo".
- Doses are kept by product in the `Cart` (`LineMed`), so changing the unit or quantity, or Rudisha, keeps them.

**Prescription medicine:** an amber box (red for controlled) with three choices:
- **Piga picha:** the camera. The photo is sent to the sale's medicine after the sale (`sale-medicines/{id}/photo`).
- **Andika cheti:** doctor, facility, number.
- **Bila cheti:** reason chips or your own words.

Kamilisha waits for that box and says why underneath. A controlled medicine has no "Bila cheti".

**Receipt and stickers:**
- `ReceiptPaper` and the offline temporary receipt show the dose under each medicine, and the SMS carries it.
- The share sheet gets a **Lebo** tile that opens the stickers to print.

**Refill reminder:** for an ongoing medicine (a dose with no "siku N"), the days are filled in from the dose: 60 tablets at 1×2 = 30 days.

**Product page:** "Cheti cha daktari: …" lets you choose Haihitaji / Inahitaji cheti / Inadhibitiwa, with "kisio, thibitisha" while it's still the catalogue's guess.

**Offline:** dose and prescription details are kept with the queued sale. A photo can't be sent offline, so only the written details go.

Version `0.57.0+12`. Needs server v0.57. No new packages (`image_picker` was already there). Checked with the Dart analyzer here (packages that couldn't be downloaded were stand-ins), so run `flutter analyze` on the Mac.

### v0.57.1: directions you can take back, any number of days, printing on A4, no overflow
First fixes from the phone after v0.57.

- **"Expenses" over the dose chips.** The box was titled `Matumizi`, which is already the key for Expenses, so English showed "Expenses". It's now **Jinsi ya kutumia** (How to take).
- **Directions (`medicine_row.dart`, `dose.dart`):**
  - **Before:** one typed note, shown as a selected chip that a tap couldn't turn off. Typing "after food" printed it twice, beside the food chip.
  - **Now:** each direction is its own chip, and a tap turns it on or off. You can choose several.
  - **Common directions, one tap each:** maliza dozi yote, meza bila kutafuna, tafuna kabla ya kumeza, tikisa kabla ya kutumia, usinywe pombe, inaweza kuleta usingizi. They stay in Kiswahili on the receipt, because it's for the patient, and the chip shows them in the staff's language.
  - **+ maelezo** adds your own. A comma separates two directions ("paka mara 2, usiku" makes two chips). The phone keeps the last 8 typed (`DoseNotes`, secure storage) and offers them on every medicine. Hold one that isn't selected to take it off the list (with **Rudisha**).
  - Typing "after food" / "baada ya kula" (or before) selects the food chip instead. Typing a common direction in English selects its chip.
  - **On the wire:** the directions still go as one `note`, joined with ", ", so the server, the web and older phones need no change. Capped at 80 characters so it fits a 58 mm sticker (v0.57.2; it was 160).
- **Days:**
  - The chips wrap instead of scrolling sideways. Before, 14 and 30 were off the screen's edge.
  - **Siku…** takes any number from 1 to 30.
  - Longer than a month is an ongoing medicine: choose no days, and the refill reminder works out when it runs out from the quantity sold. (Days must stay a number, never typed into the directions, because the reminder does arithmetic with it.)
- **Printing (`receipt_share.dart`):**
  - **Before:** the 80 mm receipt page was handed to any printer. On A4 (iOS's paper before a printer is chosen), it sat in the bottom-left corner, because a PDF page is measured from its bottom-left.
  - **Now:** `Printing.layoutPdf` lays out for the paper chosen. A roll printer (≤ 112 mm) gets a page as wide as its roll. A sheet gets the receipt at its real width, centred at the top with 12 mm margins, and shrunk only if it's longer than one page.
- **Checkout overflow (`checkout_screen.dart`):** with a keyboard up (the "how many?" dialog, a split-payment part), the basket ran 43 px past the bottom. The pay panel's limit was 60% of the whole screen; it's now 62% of the space the sheet actually has (`LayoutBuilder`), and it scrolls.
- No server change. No new packages. Version `0.57.1+13`. No Flutter SDK could be downloaded here, so this was checked by reading, not by the analyzer: run `flutter analyze` on the Mac.

### v0.57.2: directions capped at 80 characters, the web till matches
- `Dose.maxNoteLength` is **80**, not 160. 80 is what the web till's box has always allowed, so the server is known to take it. Choosing a direction that would pass it says "Maelezo ni mengi mno kwa lebo" and leaves the rest as it was.
- The web till (backend v0.57.2, `public/js/uza.js`) now works like this app: "Jinsi ya kutumia", one chip per direction (on / off), the six common ones, this browser's own (with × to forget), typed "after food" selecting the food chip, and **Siku nyingine…** for 1–30 days.
- Version `0.57.2+14`.

### v0.57.3: a basket of 50, and the same directions on many medicines
**Why:** every medicine showed five rows of chips, so five medicines filled the basket and fifty would bury it. A 30–50 line basket is almost always a clinic or another shop, who need no directions; a patient buys one to six.

- **One line per medicine** (`medicine_row.dart`, `Cart.openMed`):
  - Folded, a medicine shows what will print ("1×2 · siku 5 · baada ya kula · Badilisha"), or **+ Jinsi ya kutumia** when nothing is chosen.
  - Only one is open at a time: opening another folds the first, and **Sawa** folds it.
  - A medicine just added with no usual dose opens by itself (it's the one being worked on); one with the shop's usual dose arrives folded.
- **Maelekezo ✓ / ✕** in the basket header, kept on this phone (`TillDirections`, secure storage `till.directions`):
  - Off: no direction rows, and no `dose` is sent, so the receipt, SMS, labels and the refill suggestion carry none. For bulk sales.
  - **The prescription box never hides.** Whether a prescription medicine went with or without a prescription is a record the owner relies on.
  - At 10 lines or more, an amber strip asks "Mauzo ya jumla? Maelekezo ya dawa hayahitajiki." with **Zima** and ×. It never switches anything by itself.
- **Nakili kwa nyingine…** in an open medicine (`_CopySheet`, `Cart.copyDose`):
  - The other medicines as a ticked list. Those without directions start ticked; those with their own start unticked ("ina yake: …", in amber).
  - **Dozi yote:** the same dose exactly (amount, times, days, food, directions; no unit, so each prints its own: kidonge, ml).
  - **Maelekezo tu:** the food choice and the directions added to theirs; each medicine keeps its own amount.
  - A medicine whose directions would pass 80 characters is left as it was, and the message says how many.
- Web till (backend v0.57.3) works the same, with **Alt+D** to open or fold the green line's directions.
- No server change. Version `0.57.3+15`. Checked by reading here (no Flutter SDK); run `flutter analyze` on the Mac.

### v0.57.4: "Jinsi ya kutumia" for every medicine, whatever its units
- **The bug:** the till offered directions only when it guessed a product was a medicine. It guessed from `form`, and a product the shop typed itself got its form from its smallest unit, out of only four names. A syrup counted in "bottle", or a medicine counted in boksi or kipande, got no directions.
- **Now the server decides.** Every product carries `takes_dose` (category first, then form, then a wide list of unit names, then the product's own switch). `isMedicine()` in `dose.dart` uses it, and falls back to its own guess on an older server.
- **Product page:** "Jinsi ya kutumia kaunta: inaonyesha / haionyeshi" opens **Kawaida / Onyesha daima / Usionyeshe** (`PATCH products/{id}` with `dose_mode`, for `edit_prices`).
- `Product.takesDose` and `Product.doseMode` were added.
- Debt reminder SMS are switched on from the web's Madeni page, and the app needs no change for them.
- Applied with `patch.py`, which changes only the few lines involved, so v0.57.1–v0.57.3 stay as they are. Checked with the Dart analyzer here.

### v0.59.3: small text by default; Android looks like iPhone
- **Defaults** (`Appearance`): text size **Ndogo** and font **Laini (Nunito)**. A size or font someone already chose on that phone is kept.
- **Nunito is bundled** (`assets/fonts`, pubspec `fonts:`, weights 400 to 800, SIL OFL), not downloaded, so it shows offline too. Android used the phone's own font (Roboto), which is the biggest reason it looked less clean than the iPhone.
- **The theme on Android** (`main.dart`):
  - pages slide in like iPhone, with swipe back (`CupertinoPageTransitionsBuilder`);
  - a soft plain ripple instead of the sparkle (`InkRipple`);
  - bars, sheets, cards, dialogs and menus no longer turn green when scrolled under (`surfaceTint` transparent, `scrolledUnderElevation: 0`);
  - titles are centred;
  - snack bars float;
  - lists bounce at the ends on every phone (`_CalmScroll`).
- **Android draws edge to edge** behind clear status and navigation bars (`SystemUiMode.edgeToEdge`), so there are no grey strips at the top and bottom.
- Version `0.59.3+23`.

### v0.59.2: "Maduka yanayotumia mfumo" on one scale
- **One scale:** the used (blue) and sold (green) lines share one scale, 0 to the number of shops (`Sparkline(max:)`). Each was scaled to its own highest day, so "sold" could look higher than "used", which can't happen.
- **Clearer reading:** a coloured key with today's numbers, the 0 and top marks, and one line saying what each line counts.
- **Shops tile:** "sawa 13 · angalia 0 · mabaya 0" instead of three grey dots.
- Version `0.59.2+22`.

### v0.59.1: health screens fit any text size
- **Trend tiles** sit in rows that grow with their text (`tileGrid`) instead of a fixed-height grid. Large text overflowed one tile by 4.9 px.
- **Server requests** show yesterday's whole day, not a guessed %.
- **The disk tile** shows the percentage used and the GB free.
- **A week with no errors** shows ✓ instead of empty bars.
- **The jobs grid** heads its columns with the day of the month (01…07; today in bold), so nothing is cut.
- Version `0.59.1+21`.

### v0.59: Afya ya mfumo redone, Afya ya maduka, Afya ya duka
- **`features/health/`:** `ScoreRing`, `Sparkline`, `SimpleBars`, `ReasonList`, `ExplainBox` and `TrendTile`; `shopHealthBody()` is shared by the Saola drill-down and the owner's screen.
- **Saola → Afya ya mfumo:**
  - the score ring with what needs a look;
  - four trend tiles (requests, errors, SMS with the balance as "TZS 29,169", and server disk **used**);
  - 7 days of errors, and the daily-jobs grid;
  - errors with the explanation (why, what to do) and the shops they hit.
- **Saola → Afya ya maduka** (a new card on the Saola home): summary tiles, active and selling shops over 30 days, new shops per week, quiet shops, and every shop worst first with search. Tapping a shop opens its drill-down.
- **Owner → Zaidi → Afya ya duka:** score and reasons, phones, offline, 14 days, staff, errors explained, and **Nani alifanya nini** (choose a day, filter by kind).
- **Every request sends `X-Offline-Pending`:** the number of sales still queued on the phone.
- Version `0.59.0+20` (`appVersion` 0.59.0). Needs server v0.59.

### v0.58.2: the checkout's top 3 ways of paying
- **Why:** the payment part took about 42% of the screen and the basket showed 1½ medicines. Now it's about 20%, and the basket shows about 4.
- **Total:** `Jumla` and the total sit on one slim line, with the discount shown small under the total.
- **Ways of paying:** one row with the shop's three most used ways in the last 30 days (`uses_30d` from `GET me`; Taslimu always in, and first), then **Zaidi**.
  - Zaidi opens a sheet with every other way (and its Lipa number) and **Gawanya malipo**.
  - A way chosen there shows in the Zaidi slot with its ✓.
  - Each choice is at least 48 tall, the chosen one has a ✓ as well as the green border, and long names go to two lines instead of being cut.
- **Lipa number:** "Mteja alipe namba 512345" is a small line under the row.
- **Rare actions:** Punguzo and Weka mteja are small links side by side. A chosen customer, credit and Bima still show their cards.
- Older servers send no counts: the row then shows the first three in the shop's own order.
- Version `0.58.2+19` (`appVersion` 0.58.2). Needs server v0.58.2 for the order.

### v0.58: update floor, Afya ya mfumo, levels on tickets, the licence by photo
- **`core/app_release.dart`:**
  - `appVersion` (keep it the same as pubspec) is sent as `X-App-Version` on every request.
  - A 426 answer, or `me.app.required`, sets `appUpdate`. `UpdateGate` (in `MaterialApp.builder`) then shows **Sasisha Afya Njia** with the store link over everything.
- **Saola home:** the Afya ya mfumo card shows the server's own verdict, and tapping it opens **`SaolaHealthScreen`**: problems, errors by kind with **Nimeirekebisha**, jobs and backup, SMS, payments, app versions, server.
- **Saola tickets:** each row shows the system's level (Dharura or Juu) and "imesubiri dk 50 · lengo dk 30", in red when it's late.
- **Omba duka jipya:** `LicencePicker` (`features/transfers/licence_picker.dart`): **Piga picha ya leseni** or **Picha au PDF**. The number read from it fills the field, which stays editable, and other numbers found are offered as chips. The form sends `licence_token`.
- **Saola:** a shop request and a shop's page show the licence number, with **Angalia leseni** when a file was attached.
- Version `0.58.0+18`. Needs server v0.58.

### v0.57.7: "tone 1"
- One drop shows as "tone 1" ("1 drop" in English) on the chips, the folded line and the printed dose. Version `0.57.7+17`.

### v0.57.6: a dose in the patient's words (ml, matone, paka)
- `Product.doseKind` comes from the server's `dose_kind`. `Dose.kinds` gives each kind its chips and unit:
  - syrup: 2.5 · 5 · 10 ml;
  - drops: matone 1 · 2 · 3;
  - cream: mara 1 · 2 · 3, with no amount and no food chips;
  - injection: no amount chips;
  - everything else: the old 1×1 … chips.
- **What prints:** `Dose.text()` writes "5 ml mara 3 kwa siku", "matone 2 mara 3 kwa siku" or "paka mara 2 kwa siku", and `Dose.amountLabel()` labels the chips and the folded line.
- **Refill days:** they aren't worked out from a dose in ml, drops or a cream, because it can't be counted against the bottles or tubes sold.
- **Copying a dose:** `Cart.copyDose` copies the amount only between medicines counted the same way.
- Version `0.57.6+16`. Needs server v0.57.6. Checked with the Dart analyzer here (packages that couldn't be downloaded were stand-ins), so run `flutter analyze` on the Mac.

### v0.56: selling without network
**Why:** a till that stops when the network drops sends the shop back to the notebook. Now the phone keeps selling and sends the sales when the network is back.

- **What the phone keeps** (`core/offline_sales.dart`, `OfflineSales`): the shop's whole product list (prices, units, barcodes, last known stock), refreshed after sign-in and after each send. It also keeps the queue of unsent sales. These are two small files per shop in the app's private folder (`path_provider`).
- **At the counter:**
  - Search and scanning fall back to the phone's list when the server can't be reached.
  - A strip above the search says what's happening (`core/offline_banner.dart`): "Hakuna mtandao · unauza kutoka kwenye simu", or "Mauzo 3 yanasubiri kutumwa". Tapping it shows the list, with **Tuma sasa**.
- **Kamilisha** with no network keeps the sale on the phone straight away (no 15-second wait). A send that times out is kept too, with the same sale id.
  - The customer gets a temporary receipt, M-0001, as SMS, picture, PDF or print (no link: it doesn't exist yet). The official R number comes once it's sent.
- **Rules:**
  - Each sale is sent under the person who made it, only while they're signed in on this phone.
  - Sales are sent every 30 seconds while any wait.
  - Signing out with unsent sales asks first.
  - **Credit isn't sold offline**: checkout says so and offers "Tuma tena" or cash.
  - After 3 days or 300 unsent sales, the till asks for the network first, since prices and stock may be too far off.
  - A sale the server refuses shows why, and can be removed.
- **Owner** (`features/sales/offline_issues.dart`): a red card on home, "Mauzo ya bila mtandao: mambo 2 ya kuangalia", opens the list: what was sold without stock, at an old price, or with too big a discount. **Nimeshughulikia** closes each one, with a note.
- `Staff.pharmacyId`, `apiOnline` (in `api_client.dart`), and `Cart.toRequest(withPrices:)` were added.
- **New package:** `path_provider`. `share_plus` is now `^13.3.1`. Run `flutter pub get`, then `cd ios && pod install`.
- Version `0.56.0+11`. Needs server v0.56. Checked with the Dart analyzer here (packages that couldn't be downloaded were stand-ins), so run `flutter analyze` on the Mac.

### v0.55: share receipts as a picture, PDF or SMS; orders by SMS; photos that load gently
- **Receipts** (`core/receipt_share.dart`, `shareReceiptSheet`): after a sale (**Tuma risiti**) and from any sale in Mauzo (**Tuma au chapisha risiti**).
  - **Picha | PDF | Kiungo**, with the receipt drawn as it will look (`ReceiptPaper`, from the server's `receipt`).
  - Picha is that drawing as a PNG (3×). The PDF is the same picture on a page as wide as the shop's paper (80 or 58 mm), made with `pdf`.
  - **WhatsApp:** with Kiungo, the text receipt plus its link go straight to the customer's chat. With Picha or PDF, the phone's share sheet opens (a file can't be pushed into one chat by a link), and the tile says "chagua WhatsApp".
  - **SMS:** always the short text receipt (`receipt.sms`), opened in Messages with the customer's number. It works on a basic phone.
  - **Chapisha:** `printing` (AirPrint on iPhone, Android's print service).
  - **Nyingine:** the phone's own share sheet (`share_plus`).
  - A server older than v0.55 sends no receipt data: after a sale, WhatsApp with the text works as before.
- **Orders** (`core/send_sheet.dart`, `sendMessageSheet`): Agiza → **Hifadhi na tuma**, Maagizo → **Tuma tena**, and the buying list share. The choices are WhatsApp, **SMS** (with how many messages it costs), Nakili and Nyingine, plus an optional number. "Imefika" has an SMS button next to WhatsApp.
- **Photos** (`core/net_image.dart`, `NetImage`): every product photo, the shop logo and support screenshots.
  - While a photo loads, a light passes over its space, with a small spinner when there's room. It fades in when it arrives, and shows the product's pack if it fails.
  - Photos are kept on the phone (`cached_network_image`), so they aren't downloaded twice.
  - It's still (no animation) with Reduce Motion.
- **New packages:** `share_plus`, `pdf`, `printing`, `cached_network_image`. Run `flutter pub get`, then `cd ios && pod install`, and do a full rebuild.
- `pubspec.yaml` version was `0.53.1+N` (a literal N); it's now `0.55.0+10`. Raise the number after `+` above your last TestFlight build if needed.
- Checked with the Dart analyzer against Flutter 3.44.4 here. Packages that couldn't be downloaded here were stand-ins, so run `flutter analyze` on the Mac.

### v0.53: Faida na hasara, Daftari, "Ulilipa vipi?", Lipa msambazaji
- **Fedha → Faida na hasara** (`insights/pnl_screen.dart`, needs `view_costs`):
  - month arrows; a dark card with net profit (red if a loss), its margin, and last month;
  - the statement: sales, discounts, cost of goods, gross profit, each expense type, losses and net profit, beside the same days last month;
  - **share** opens the A4 page or the Excel book, or sends the link by WhatsApp, for the accountant.
- **Fedha → Daftari** (`LedgerScreen`): whether the books balance (debit = credit), account chips (tap one for its statement with a running balance), and each entry with its debit and credit lines, plus **Pakia zaidi**.
- **Pokea mzigo:** with a supplier chosen, "Ulilipa vipi?" chips: Taslimu, Simu, Benki, **Deni**. Deni means you owe the supplier, and it's sent as `payment_method`.
- **Wasambazaji:** the list shows **Unadaiwa**. A supplier's page has a card (`suppliers/supplier_account.dart`) with what you owe, **Lipa** (amount, cash/mobile/bank, note), and the recent payments with ↺ to undo one with a reason.
- **Omba msaada:** the subject (Kichwa) comes first, always shown. Choosing a category always writes its subject, and **Rudisha** brings back what you typed.
- Needs server v0.53.
- **v0.53.1, easier to find:** Faida na hasara and Daftari were two buttons at the very bottom of Fedha. Now:
  - **Fedha:** the dark profit card opens the full statement ("Taarifa kamili ya faida na hasara →"), and two tiles sit right under it (`BooksTiles` in `pnl_screen.dart`). The bottom buttons are gone.
  - **Ripoti:** the same two tiles, under the verdict.
  - **Zaidi:** a new group **Fedha na ripoti** with Fedha, Ripoti, Faida na hasara, Daftari and Utabiri na watu. Search finds "faida" and "daftari" too.
  - Only for someone who sees costs. No server change.

### v0.52: Mipangilio, Kuanza, Kipya

- **Mipangilio** (avatar menu, `features/settings/settings_screen.dart`): Duka, Risiti, Sheria za kuuza, Aina za bidhaa, Aina za matumizi, Vipimo, Bima, Kuagiza, Ruhusa zangu, Kipya.
  - One `SettingsStore` holds `GET settings`; every section listens to it, so a change shows everywhere at once.
  - The server decides who may change what. Sections a person can't change are left out, or shown read-only with a note saying who can change them.
- **Risiti:**
  - The logo is picked from the gallery (image_picker) and uploaded to `settings/logo`.
  - Switches for logo, phone and seller.
  - TIN and the closing words, with a receipt sample below that follows the typing.
  - The WhatsApp receipt after a sale uses the shop's phone, TIN, seller choice and closing words (`checkout_screen.dart`).
- **Types:** drag ⠿ to put them in order, ⋮ to rename or hide, and the hidden ones can be brought back.
- **Bima:** `kInsurers` now comes from `GET me` (`setShopInsurers` in `Session`), so the till offers the insurers the shop takes.
- **Home** (`features/settings/home_notes.dart`):
  - A **Kipya** card after an update; × marks it seen.
  - The owner's **Kuanza** card, a ring with the next step. Each step opens its screen (receive, stock, staff, the till) through `HomeScreen._openFromSettings`.
- **Ruhusa zangu:** what you may do. For each missing permission, **Omba** opens WhatsApp to the owner with the request written.
- `Perm.manageSettings`; `Staff` gains `insurers` and `receipt`.
- Needs server v0.52.
- **v0.52.1:**
  - **Duka** opens read-only with **Badilisha**. Saving returns to it, with a green "saved at 15:48" note.
  - **Risiti:**
    - three designs as tappable cards with a small drawing each (Kawaida, Kisasa, Fupi), and 80 / 58 mm paper;
    - the sample redraws in the chosen design and width.
  - **Vipimo:** the shop's own units have ⋮ → rename / remove. Add a new one at the bottom, and bring a removed one back under "Zilizoondolewa".
  - **Bima:** the shop's own insurers work the same way: rename (claims follow), remove (kept, can come back) and add.
  - **Aina:** built-in types can't be renamed (⋮ only offers Ficha); the shop's own can.
  - Needs server v0.52.1.

### v0.51: Uza kwanza and Iliyokaa muda mrefu in Hisa
- **Why:** sales already take the soonest-expiring batch first (FEFO), and that stays. What was missing was seeing what has **sat longest** (FIFO as a view): money not moving, even when its expiry is far off.
- **Panga** (in Vichujio) has **Uza kwanza** (it was "Muda": soonest expiry first, the order sales use) and **Iliyokaa muda mrefu** (the oldest batch still holding stock first; products that are out go last).
- Each row shows **"rafuni siku 94"** as a small pill under the name, always when sorting by it and otherwise once a product has sat 60+ days: blue, amber from 90, red from 180. It reads `shelf_days` from `GET stock` (server v0.51).
- Checked with the Dart analyzer only.

### v0.50: Maandishi (text size and font), quieter counter rows
- **Why:** the app followed the phone's own text size (iPhone Settings → Display → Text Size). On a phone set large, every screen shouted, and on the counter a long medicine name stacked into five lines beside its price.
- **Maandishi** (avatar → Maandishi; `core/appearance.dart`):
  - **Size:** Ndogo (90%) · **Kawaida** (100%, the new default) · Kubwa (112%) · **Fuata simu** (the phone's own size, capped at 130% so rows and buttons can still hold their words).
  - **Style:** Ya simu (San Francisco on iPhone) · Laini (Nunito) · Wazi (Inter).
  - A preview counter row changes as you choose. The choice is kept on the phone (secure storage) and applies to every screen at once, with no restart (`MaterialApp.builder` sets the `textScaler`; the theme sets `fontFamily`).
  - **New package:** `flutter pub add google_fonts`. Nunito and Inter download once and are then kept on the phone; with no internet the first time, the phone's own font shows until they arrive.
- **Counter rows:** the name gets the full width, 15pt, two lines at most. Under it, stock (12.5pt, muted) sits on the left and the price on the right (green, 14pt, "/ kidonge" small).
- Checked with the Dart analyzer only.

### v0.49.2: the grid switch fixed and moved
- **Crash fixed:** opening the photo grid failed an assertion (a card had both `shape` and `borderRadius`). The card now has only `shape`.
- **The switch is in the list header,** not beside the search box:
  - "Bidhaa 12" (or "Imepatikana 5" while searching), with a small ☰ | ▦ pill on the right.
  - The search box is full width again.
  - Hidden for "Je, ulimaanisha…?" suggestions.
- No server changes needed.

### v0.49.1: the counter shows product photos
- **List (the default):**
  - Every product row has its photo on the left (52 px). With no photo it shows the pack drawn in its form (box, jar, bottle…), outlined when the product is out of stock.
  - The Haraka tiles have the photo on top, and the price reads "100 / kidonge".
- **Photo grid:** a switch next to the search box (☰ | ▦), remembered as `counter.grid`.
  - Two photo cards a row (four on an iPad), each with a **+**.
  - The stock count sits on the photo ("1 tu" in amber when nearly out), with "×n" once it's in the basket.
  - Tap = add one; hold = type an amount; out of stock = "mteja ameulizia".
  - "Je, ulimaanisha…?" suggestions always stay a list, so a look-alike name is read before it's tapped.
- **Photos while selling:** a product with no photo shows a small camera mark (on the grid, "Weka picha"). Whoever may photograph products (prices, new products, receiving or stock-taking) can tap it and photograph the box right at the counter.
- `Product.form` is read from the API (already sent). No server changes.
