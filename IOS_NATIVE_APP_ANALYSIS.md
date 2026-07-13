# CCNotify na iOS — analiza i plan implementacji aplikacji natywnej

> Status dokumentu: propozycja architektury / materiał wejściowy do implementacji  
> Data weryfikacji: 7 lipca 2026  
> Zakres: zastąpienie PWA aplikacją SwiftUI, Live Activities, powiadomienia, połączenie z jednym konkretnym komputerem i zdarzenia z hooków Claude Code

## 1. Streszczenie decyzyjne

Rekomendowany kierunek to **natywna aplikacja SwiftUI + ActivityKit + WidgetKit**, z zachowaniem istniejącej aplikacji desktopowej jako lokalnego odbiorcy hooków i rozbudowaniem obecnego relayu o:

- stan sesji zamiast pojedynczych alertów,
- osobne uwierzytelnienie komputera i telefonu,
- przechowywanie bieżących sesji,
- wysyłkę ActivityKit Push przez APNs,
- zwykłe powiadomienia push dla zdarzeń wymagających reakcji.

Swift jest tu lepszym wyborem niż React Native. Najtrudniejsze i najbardziej wartościowe elementy produktu — Live Activities, Dynamic Island, push-to-start, App Intents, cykl życia aplikacji w tle i integracja z ustawieniami systemowymi — są natywnymi API Apple. React Native nie usuwa konieczności napisania i utrzymywania natywnego rozszerzenia WidgetKit ani warstwy ActivityKit, a dokłada dodatkowy runtime i most między dwiema warstwami stanu.

Najważniejsze ustalenia:

1. `session_id` jest już odbierane przez obecną aplikację desktopową. Obecny relay nie przesyła go jednak dalej i zna tylko `permission_prompt`, `idle_prompt` oraz `unknown`.
2. Same hooki `Notification` nie wystarczą do pokazania faz „Trwa analiza” i „Trwa implementacja”. Trzeba zainstalować dodatkowe hooki cyklu życia i narzędzi, a fazę wyliczać heurystycznie na komputerze.
3. Live Activity powinna odpowiadać raczej **jednemu aktywnemu przebiegowi/turnowi** w sesji Claude niż całemu, potencjalnie wielodniowemu wątkowi. Rekord sesji zachowuje `session_id`, natomiast kolejne przebiegi dostają `run_id`. Wynika to również z limitu czasu Live Activity.
4. Aby komputer mógł rozpocząć i aktualizować Live Activity, kiedy aplikacja iOS jest zamknięta, potrzebny jest **APNs i płatne Apple Developer Program**. Połączenie bezpośrednie po LAN/WebSocket nie jest wiarygodnym zamiennikiem w tle.
5. Bez płatnego programu można zbudować bardzo dobry prototyp: aplikację, UI, listę sesji, widget extension i lokalnie uruchamiane/aktualizowane Live Activities. Nie da się jednak rzetelnie przetestować docelowego zdalnego przepływu APNs.
6. Unijne mechanizmy alternatywnej dystrybucji **nie znoszą wymogu członkostwa w Apple Developer Program**. Dla małego, nowego projektu dystrybucja przez App Store (ewentualnie jako aplikacja unlisted) jest prostsza niż Web Distribution lub własny marketplace.

### 1.1. SwiftUI a React Native

| Kryterium | SwiftUI | React Native | Znaczenie dla CCNotify |
|---|---|---|---|
| Live Activities / Dynamic Island | bezpośrednie API, wspólne modele Swift | natywne extension w Swift i most do JS | kluczowa funkcja i tak pozostaje natywna |
| start i aktualizacja w tle | bezpośredni ActivityKit/APNs lifecycle | część natywna plus synchronizacja z runtime JS | dodatkowe miejsca utraty lub rozjazdu stanu |
| App Intents, deep links, Settings | naturalna integracja | wrappery lub własne moduły | większa swoboda rozwoju po MVP |
| wieloplatformowość | osobny klient Android | współdzielona część UI/logiki | dziś zakres obejmuje wyłącznie iOS |
| wielkość i zależności | mała, systemowe frameworki | runtime RN i zależności npm | produkt jest niewielki i systemowy |
| kompetencje i szybkość prostego UI | wymaga Swift/SwiftUI | zaleta przy silnym zespole React | obecny projekt już zawiera Swift na macOS |
| ryzyko zmian platformy | Apple aktualizuje jeden natywny stos | Apple + RN + biblioteki pośrednie | natywny stos ma mniej punktów awarii |

React Native miałby przewagę dopiero przy potwierdzonym planie szybkiego klienta Android i dużej ilości wspólnego, rozbudowanego UI. Dla obecnego zakresu ta korzyść nie równoważy natywnej części, której nie da się wyeliminować. Rekomendacja pozostaje więc jednoznaczna: SwiftUI.

## 2. Stan obecny w repozytorium

### 2.1. Przepływ danych dziś

```mermaid
sequenceDiagram
    participant C as Claude Code
    participant D as CCNotify macOS/Windows
    participant R as Relay Next.js/Upstash
    participant W as Web Push
    participant P as PWA na iPhonie

    C->>D: Notification hook (stdin JSON)
    D->>D: banner lokalny
    D->>R: POST /api/channels/{id}/notify
    R->>W: Web Push (VAPID)
    W-->>P: alert permission/idle
```

Istniejące elementy, które warto zachować:

- `HookEvent` w macOS i Windows już odczytuje `session_id`, `cwd`, typ i treść zdarzenia;
- desktop potrafi uruchomić się w tle i odebrać hook;
- istnieje parowanie ośmioznakowym kodem, kanał, bearer token i rate limiting;
- sekrety desktopowe są chronione przez Keychain na macOS i DPAPI na Windows;
- relay minimalizuje dane i nie wysyła transkryptów, promptów ani plików;
- mechanizm wstrzymania alertu przez 15 sekund, gdy użytkownik aktywnie korzysta z komputera, można zachować dla głośnych powiadomień.

Główne ograniczenia obecnej wersji:

- schema relayu nie zawiera `sessionId`, `runId`, `machineId`, wersji ani numeru sekwencji;
- stan nie jest zapisywany jako model sesji — relay jedynie przekazuje alert;
- tag Web Push jest oparty o nazwę projektu, więc dwie sesje tego samego projektu mogą się nadpisywać;
- telefon nie ma własnego bezpiecznego tokenu do odczytu listy sesji;
- instalowane są tylko hooki `Notification` dla `permission_prompt` i `idle_prompt`;
- nie ma informacji o początku sesji, nowym prompcie, używaniu narzędzi, końcu odpowiedzi ani końcu sesji;
- filtrowanie po bezczynności komputera jest właściwe dla alertów, ale nie dla synchronizacji stanu — stan powinien być wysyłany od razu.

## 3. Co dokładnie może pokazać natywne iOS

### 3.1. Live Activities

ActivityKit pozwala pokazywać stan na ekranie blokady, w Dynamic Island, StandBy, a na wspieranych wersjach systemu również w Smart Stack Apple Watch, CarPlay i na Macu. Interfejs tworzy się w SwiftUI w rozszerzeniu WidgetKit. Aktualizacje mogą pochodzić z aplikacji lub z serwera przez ActivityKit Push. [ActivityKit — Apple](https://developer.apple.com/documentation/ActivityKit)

Proponowany zakres prezentacji:

| Miejsce | Zawartość |
|---|---|
| Dynamic Island — compact | ikona fazy + skrócona nazwa projektu lub czas trwania |
| Dynamic Island — minimal | kolorowy symbol fazy; system może pokazać tylko część aktywności |
| Dynamic Island — expanded | projekt, faza, czas, komputer, krótki komunikat |
| ekran blokady | pełna karta sesji z osią faz, czasem i informacją „wymaga działania” |
| aplikacja | wszystkie aktywne i ostatnie sesje, filtrowanie, szczegóły i historia zmian |

Ograniczenia platformy, które muszą wejść do projektu:

- Live Activity działa aktywnie maksymalnie 8 godzin; potem znika z Dynamic Island, a na ekranie blokady może pozostać jeszcze do 4 godzin. [Displaying live data with Live Activities — Apple](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
- rozszerzenie Live Activity nie może samodzielnie korzystać z sieci;
- łączny statyczny i dynamiczny payload nie może przekroczyć 4 KB;
- użytkownik może wyłączyć Live Activities oraz częste aktualizacje;
- system decyduje, które aktywności są widoczne, kiedy jest ich wiele; aplikacja może podać `relevanceScore`, ale nie kontroluje całego układu;
- Live Activity nie jest trwałym archiwum. Pełna historia należy do aplikacji i backendu;
- aktualizacje APNs podlegają budżetowi i throttlingowi. Dla zwykłych zmian należy stosować priorytet `5`, a `10` tylko dla „Potrzebne działanie” i ważnych zakończeń. Apple zaleca mieszanie priorytetów i umożliwia osobne włączenie częstych aktualizacji. [ActivityKit push notifications — Apple](https://developer.apple.com/documentation/ActivityKit/starting-and-updating-live-activities-with-activitykit-push-notifications)

### 3.2. Rozpoczynanie aktywności z komputera

Docelowo aplikacja powinna obsłużyć **push-to-start token**. Telefon przekazuje taki token relayowi, a relay może rozpocząć nową Live Activity po otrzymaniu pierwszego zdarzenia aktywnego przebiegu z komputera — nawet jeśli aplikacja nie jest otwarta. Ta ścieżka wymaga iOS 17.2 lub nowszego i APNs.

Rekomendowany minimalny system to **iOS 17.2**. Obniżenie deployment target do iOS 16.1 jest technicznie możliwe, ale na starszych systemach aktywność musiałaby zostać wcześniej uruchomiona z aplikacji. To komplikuje produkt i osłabia główną obietnicę automatycznego monitorowania sesji.

### 3.3. Powiadomienia a Live Activities

Nie należy wysyłać zwykłego powiadomienia dla każdej zmiany fazy. Proponowana polityka:

- `analyzing`, `implementing`, `verifying`: cicha aktualizacja Live Activity;
- `needsAction`: aktualizacja Live Activity z alert configuration oraz zwykły push z dźwiękiem, zależnie od ustawień użytkownika;
- `completed`: aktualizacja końcowa; opcjonalny alert tylko wtedy, gdy komputer jest bezczynny;
- `failed`: alert o wysokim priorytecie;
- powtarzające się zdarzenie o tej samej fazie: brak push, jedynie aktualizacja `lastEventAt` w backendzie.

W aplikacji powinny być osobne przełączniki:

- Live Activities,
- „Powiadamiaj, gdy potrzebne jest działanie”,
- „Powiadamiaj o zakończeniu”,
- „Nie powiadamiaj, gdy komputer jest aktywny”,
- dźwięk i poziom pilności.

## 4. Model domenowy i znaczenie „sesji”

### 4.1. Dwa identyfikatory, nie jeden

`Claude session_id` identyfikuje rozmowę/wątek, ale Live Activity ma skończony cykl życia. Dlatego rekomendowane są dwa poziomy:

- `sessionId` — identyfikator przekazany przez Claude Code, stabilny dla wznowionej sesji;
- `runId` — UUID generowane przez CCNotify dla jednego aktywnego przebiegu od `UserPromptSubmit`/startu pracy do `Stop`, błędu lub jawnego zakończenia.

Przykład:

```text
sessionId = abc123 (projekt CCNotify, rozmowa istniejąca od kilku dni)
  runId = 01J...A  -> analiza -> implementacja -> wymagane działanie -> zakończono
  runId = 01J...B  -> analiza -> weryfikacja -> zakończono
```

W aplikacji oba przebiegi są częścią jednej sesji. Dla systemu są to osobne Live Activities. `runId` zapobiega też sytuacji, w której spóźniony push ze starego przebiegu nadpisze nowy.

### 4.2. Proponowane stany

```swift
enum SessionPhase: String, Codable {
    case analyzing
    case implementing
    case verifying
    case needsAction
    case waiting
    case completed
    case failed
    case stale
}
```

Znaczenie i tekst UI:

| Stan | Tekst główny | Czy terminalny dla Live Activity? | Priorytet |
|---|---|---:|---:|
| `analyzing` | Trwa analiza | nie | niski |
| `implementing` | Trwa implementacja | nie | niski |
| `verifying` | Trwa weryfikacja | nie | niski |
| `needsAction` | Potrzebne działanie | nie | najwyższy |
| `waiting` | Czeka na odpowiedź | zależnie od semantyki przebiegu | wysoki |
| `completed` | Aktywność zakończona | tak | średni |
| `failed` | Aktywność przerwana | tak | najwyższy |
| `stale` | Brak aktualnych danych | nie/awaryjny | średni |

Nie należy utożsamiać `Stop` z końcem całej sesji Claude. `Stop` oznacza koniec bieżącej odpowiedzi agenta. `SessionEnd` oznacza zakończenie sesji procesu. W UI można mówić „Aktywność zakończona”, zachowując w historii nadal otwartą sesję, którą użytkownik może później wznowić.

### 4.3. Wnioskowanie faz z hooków

Claude Code udostępnia m.in. `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `PermissionRequest`, `Notification`, `Stop` i `SessionEnd`, a każde zdarzenie ma wspólne `session_id` oraz `cwd`. [Hooks reference — Claude Code](https://code.claude.com/docs/en/hooks)

Proponowana mapa dla pierwszej wersji:

| Hook / warunek | Faza |
|---|---|
| `SessionStart(startup/resume)` | `analyzing` albo tylko utworzenie rekordu oczekującego |
| `UserPromptSubmit` | nowy `runId`, `analyzing` |
| `PreToolUse(Read, Glob, Grep, WebSearch, WebFetch, Explore)` | `analyzing` |
| `PreToolUse(Edit, Write, NotebookEdit)` | `implementing` |
| `PreToolUse(Bash)` z komendą test/build/lint/typecheck | `verifying` |
| `PreToolUse(Bash)` z komendą zmieniającą pliki/deploy | `implementing` |
| pozostały `PreToolUse(Bash)` | zachowaj poprzednią fazę lub `analyzing` |
| `PermissionRequest` albo `Notification(permission_prompt)` | `needsAction` |
| `Notification(idle_prompt)` | `waiting` |
| `PostToolUseFailure` | zachowaj fazę, zwiększ licznik błędów; `failed` dopiero po zakończeniu przebiegu lub błędzie krytycznym |
| `Stop` | `completed` i zakończ Live Activity |
| `SessionEnd` | zamknij wszystkie niezakończone przebiegi tej sesji |

Ważne: rozróżnienie „analiza”/„implementacja” jest **heurystyką**, a nie informacją semantyczną gwarantowaną przez Claude Code. Narzędzie Bash może zarówno czytać, jak i zmieniać projekt. Z tego powodu:

- klasyfikator powinien działać na komputerze, zanim dane trafią do chmury;
- nie należy wysyłać do relayu pełnego `tool_input` ani komend;
- zmiana fazy powinna być debounce'owana, np. 1–2 sekundy;
- identyczne fazy należy agregować;
- `needsAction` ma zawsze pierwszeństwo aż do nowego zdarzenia wskazującego wznowienie pracy;
- reguły klasyfikacji powinny być testowalne i wersjonowane.

## 5. Rekomendowana architektura

```mermaid
flowchart LR
    Claude["Claude Code hooks"] --> Agent["CCNotify Desktop\nmacOS / Windows"]
    Agent --> Mapper["Phase Mapper + deduplikacja\nrunId / sequence"]
    Mapper -->|HTTPS + desktop token| Relay["CCNotify Relay API"]
    Relay --> Store["Upstash Redis\nstan i krótka historia"]
    Relay --> APNs["Apple Push Notification service"]
    APNs --> Activity["ActivityKit\npush-to-start / update / end"]
    APNs --> Notify["Zwykłe powiadomienia"]
    Phone["CCNotify iOS SwiftUI"] -->|HTTPS + device token| Relay
    Phone --> Activity
```

### 5.1. Odpowiedzialności komponentów

#### CCNotify Desktop

- instaluje rozszerzony zestaw hooków bez niszczenia istniejących ustawień;
- normalizuje zdarzenia macOS i Windows do wspólnego `SessionEvent`;
- wylicza fazę bez wysyłania wrażliwego wejścia narzędzi;
- generuje `runId`, `eventId` i monotoniczne `sequence` per run;
- wysyła wszystkie istotne zmiany stanu natychmiast;
- stosuje regułę 15 sekund bezczynności tylko do flagi `shouldAlert`, nie do synchronizacji;
- buforuje ostatnie zdarzenia w przypadku chwilowego braku sieci i wysyła je ponownie idempotentnie.

#### Relay

- weryfikuje desktop write token;
- odrzuca stare lub powtórzone zdarzenia po `eventId`/`sequence`;
- zapisuje snapshot sesji i ograniczoną historię;
- mapuje sparowane urządzenia oraz tokeny APNs/push-to-start/update;
- wysyła `start`, `update` albo `end` do APNs;
- wysyła standardowy push tylko według preferencji urządzenia;
- usuwa nieważne tokeny po odpowiedziach APNs;
- udostępnia telefonowi listę i szczegóły sesji;
- nie przechowuje transkryptów, promptów, treści plików ani komend.

#### Aplikacja iOS

- przeprowadza parowanie;
- bezpiecznie przechowuje device token w Keychain;
- rejestruje zwykły token APNs i ActivityKit push-to-start token;
- obserwuje zmiany tokenów, ponieważ Apple może je rotować;
- synchronizuje snapshoty sesji przy uruchomieniu, powrocie na pierwszy plan i po pushu;
- pokazuje listę wszystkich sesji niezależnie od tego, ile Live Activities pokazuje system;
- otwiera właściwy szczegół przez deep link `ccnotify://session/{sessionId}?run={runId}`;
- odtwarza mapowanie aktywnych `Activity<SessionAttributes>.activities` po restarcie procesu.

#### Widget extension

- renderuje Lock Screen i wszystkie warianty Dynamic Island;
- nie wykonuje requestów sieciowych;
- nie zawiera sekretów;
- korzysta wyłącznie z `ActivityAttributes` i `ContentState` o rozmiarze znacznie poniżej 4 KB.

### 5.2. Dlaczego relay nadal jest potrzebny

iOS nie pozwala zwykłej aplikacji utrzymywać stale działającego połączenia WebSocket w tle. Lokalny WebSocket/Bonjour jest atrakcyjny dla trybu „telefon i komputer w jednej sieci”, ale po uśpieniu aplikacji nie daje gwarancji odebrania zdarzenia i rozpoczęcia Live Activity.

APNs rozwiązuje dokładnie ten problem: Apple utrzymuje systemowe połączenie z urządzeniem, a relay jest providerem push. Relay może pozostać bardzo mały i prywatnościowy — otrzymuje tylko fazę i metadane widoczne w UI.

Opcjonalny transport LAN można później dodać jako szybką ścieżkę dla otwartej aplikacji, ale APNs pozostaje źródłem niezawodnych zdarzeń w tle.

## 6. Kontrakty danych i API

### 6.1. Zdarzenie wysyłane z komputera

```json
{
  "schemaVersion": 1,
  "eventId": "0190...",
  "channelId": "...",
  "machineId": "01J...",
  "sessionId": "claude-session-id",
  "runId": "01J...",
  "sequence": 7,
  "projectName": "CCNotify",
  "phase": "implementing",
  "messageCode": "editing_files",
  "occurredAt": "2026-07-07T08:00:00Z",
  "shouldAlert": false
}
```

`messageCode` powinno pochodzić ze skończonego słownika i być lokalizowane na telefonie. Swobodny `message` jest opcjonalny i powinien być ograniczony do niesensytywnych tekstów generowanych przez CCNotify, nie przez hook payload.

### 6.2. ActivityAttributes

```swift
struct SessionActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let phase: SessionPhase
        let messageCode: String
        let updatedAt: Date
        let startedAt: Date
        let sequence: Int
        let isComputerActive: Bool
    }

    let sessionId: String
    let runId: String
    let machineId: String
    let projectName: String
}
```

Stałe informacje trafiają do attributes, zmienne do `ContentState`. Payload kończący musi zawierać finalny stan.

### 6.3. Proponowane endpointy

| Metoda | Endpoint | Klient | Cel |
|---|---|---|---|
| `POST` | `/api/v1/pairings` | iOS | rozpoczęcie parowania i wydanie kodu |
| `POST` | `/api/v1/pairings/complete` | desktop | wymiana kodu na desktop write token |
| `POST` | `/api/v1/pairings/{id}/claim` | iOS | jednorazowe odebranie channel ID i device read token |
| `POST` | `/api/v1/devices/register` | iOS | rejestracja APNs i push-to-start tokenu + preferencji |
| `DELETE` | `/api/v1/devices/{id}` | iOS | odparowanie telefonu |
| `POST` | `/api/v1/channels/{id}/events` | desktop | zapis stanu/idempotentne zdarzenie |
| `GET` | `/api/v1/channels/{id}/sessions` | iOS | snapshot aktywnych i ostatnich sesji |
| `GET` | `/api/v1/channels/{id}/sessions/{sessionId}` | iOS | szczegóły i krótka historia |
| `PATCH` | `/api/v1/devices/{id}/preferences` | iOS | ustawienia alertów |

Desktop write token i iOS read/device token muszą być różne, mieć różne uprawnienia i dać się odwoływać niezależnie. Obecny model przekazuje sekret tylko desktopowi; do natywnego klienta trzeba dodać bezpieczne `claim`, związane z losowym sekretem zapisanym na telefonie przy rozpoczęciu parowania.

### 6.4. Idempotencja i kolejność

- `eventId` — globalnie unikalne, TTL np. 24 h;
- `sequence` — monotoniczne w ramach `runId`;
- relay akceptuje powtórzenie jako sukces bez ponownego pushu;
- zdarzenie z `sequence <= currentSequence` nie zmienia snapshotu;
- APNs `timestamp` powinien odzwierciedlać czas zdarzenia, aby system nie pokazał starszej aktualizacji;
- `completed`/`failed` blokuje dalsze zmiany danego `runId` poza idempotentnym ponowieniem końca.

### 6.5. Retencja

Rekomendacja MVP:

- snapshot aktywnej sesji: do zakończenia + 24 h;
- historia zmian faz: 7 dni, maksymalnie 100 wpisów na sesję;
- dedupe event IDs: 24 h;
- pairing pending: 10 minut jak dziś;
- rekord kanału i urządzenia: do odparowania lub wygaśnięcia tokenu;
- treści prezentowane w Live Activity: tylko aktualny stan, bez historii.

## 7. Parowanie i bezpieczeństwo

### 7.1. Docelowy przepływ

```mermaid
sequenceDiagram
    participant I as iPhone
    participant R as Relay
    participant D as Desktop

    I->>I: generuje device secret
    I->>R: start pairing + hash device secret
    R-->>I: pairingId + kod 8 znaków
    D->>R: kod parowania
    R-->>D: channelId + desktop write token
    I->>R: claim(pairingId, device secret)
    R-->>I: channelId + device read token
    I->>R: APNs token + push-to-start token + ustawienia
```

Wymagania bezpieczeństwa:

- TLS wszędzie; żadnego produkcyjnego HTTP;
- tokeny losowe co najmniej 256-bitowe, w bazie wyłącznie hash tokenu tam, gdzie nie trzeba odzyskać wartości;
- APNs/push-to-start tokens szyfrowane at rest, ponieważ relay musi je odczytać;
- APNs `.p8` wyłącznie jako sekret serwera, nigdy w repo lub aplikacji;
- osobny `machineId` i możliwość usunięcia sparowania z obu stron;
- rate limiting po IP, kanale, pairing ID i urządzeniu;
- stałoczasowe porównanie tokenów;
- walidacja długości pól i zamknięte enumy;
- logi bez tokenów, `sessionId` i wrażliwych payloadów;
- opcjonalne skrócenie/haszowanie `sessionId` przed zapisem w chmurze, jeśli nie jest potrzebna jego jawna wartość;
- brak pobierania czy parsowania transkryptu przez relay;
- dokument privacy policy opisujący projekt, stan, timestamps i identyfikatory urządzeń.

Kod 8 znaków z obecnego alfabetu ma wystarczającą entropię dla krótkiego, 10-minutowego okna pod warunkiem agresywnego rate limitingu i jednorazowego użycia. Nowy `claim` musi dodatkowo udowodnić, że odpowiada ten sam telefon, który rozpoczął parowanie.

## 8. Projekt aplikacji iOS

### 8.1. Stack

- Swift 6 / aktualny stabilny Xcode;
- SwiftUI;
- Observation (`@Observable`) lub spójny async store;
- ActivityKit + WidgetKit;
- UserNotifications;
- URLSession z `async/await`;
- Keychain Services dla tokenów;
- SwiftData dla lokalnego cache sesji, jeżeli potrzebna jest historia offline;
- OSLog z redakcją prywatnych wartości;
- XCTest + Swift Testing dla logiki; snapshot/UI tests dla kluczowych rozmiarów Live Activity.

Nie rekomenduję dodawania zewnętrznego SDK push ani rozbudowanej biblioteki networkingowej w MVP. Bezpośrednie APNs i URLSession wystarczą, zmniejszają powierzchnię prywatności i liczbę zależności.

### 8.2. Struktura projektu

```text
iOS/
  CCNotify.xcodeproj
  CCNotifyApp/
    App/
    Features/
      Pairing/
      Sessions/
      SessionDetail/
      Settings/
    Infrastructure/
      API/
      Keychain/
      Notifications/
      Persistence/
    Shared/
      Models/
      DesignSystem/
  CCNotifyWidgets/
    SessionLiveActivity.swift
    LiveActivityViews/
  CCNotifyShared/
    SessionActivityAttributes.swift
    SessionPhase.swift
  CCNotifyAppTests/
  CCNotifyAppUITests/
```

Shared models muszą należeć do targetu aplikacji i widget extension. App Group nie jest konieczne do samego przekazania `ActivityAttributes`, więc nie należy dodawać go bez konkretnej potrzeby.

### 8.3. UI/UX aplikacji

#### Ekran główny

- górny status połączenia: komputer online / ostatnio widziany / brak połączenia;
- sekcja „Aktywne” z dużymi kartami sesji;
- sekcja „Ostatnie” pogrupowana po projekcie lub dniu;
- na karcie: faza, projekt, nazwa komputera, czas trwania, ostatnia aktualizacja;
- kolor jest wsparciem, nie jedynym nośnikiem stanu;
- `needsAction` zawsze na początku listy;
- pull-to-refresh jako ręczne odtworzenie snapshotu.

#### Szczegół sesji

- bieżąca faza i czas od rozpoczęcia;
- prosta oś zmian: analiza → implementacja → weryfikacja → zakończenie;
- identyfikator sesji pokazany skrótowo z możliwością kopiowania;
- komputer i projekt;
- stan świeżości danych;
- przycisk „Wycisz tę sesję”;
- w przyszłości: akcja „Otwórz na Macu/PC” wymaga osobnego kanału zwrotnego i nie wchodzi do MVP.

#### Onboarding

1. krótko wyjaśnia, co aplikacja wysyła, a czego nie;
2. prosi o powiadomienia w kontekście, nie od razu na pierwszym ekranie;
3. generuje kod parowania;
4. pokazuje instrukcję dla macOS i Windows;
5. po sparowaniu wykonuje test stanu i opcjonalny test Live Activity;
6. wskazuje, gdzie w Ustawieniach iOS można ponownie włączyć Live Activities.

#### Stany błędów

- brak aktualizacji: po `staleDate` UI mówi „Brak aktualnych danych”, zamiast udawać aktywną pracę;
- token unieważniony: ponowna rejestracja automatyczna;
- komputer offline: nie zamyka od razu sesji, ale oznacza ją jako nieaktualną;
- wyłączone Live Activities: aplikacja nadal pokazuje listę i zwykłe powiadomienia;
- przekroczony limit czasu: Live Activity kończy się, ale sesja pozostaje aktywna w aplikacji; jeśli nadal trwa, kolejny przebieg może uruchomić nową aktywność.

### 8.4. Dostępność i lokalizacja

- polski i angielski od pierwszej wersji;
- Dynamic Type w aplikacji;
- `accessibilityLabel` i `accessibilityValue` dla fazy i czasu;
- kontrast sprawdzony także dla Always-On Display i `isLuminanceReduced`;
- ikona + tekst + kolor dla każdego stanu;
- formatowanie czasu przez systemowe formattery;
- bardzo krótki tekst w compact/minimal, bez ucinania kluczowego stanu.

## 9. Konto Apple i testowanie bez płatnego programu

### 9.1. Co można zrobić za darmo

Bezpłatne zarejestrowanie Apple Account jako Apple Developer pozwala użyć **Personal Team** w Xcode i instalować aplikację na własnym urządzeniu. Apple podaje obecnie następujące limity:

- do 10 App IDs, wygasających po 7 dniach;
- do 3 urządzeń, również okresowo reprovisionowanych;
- do 3 aplikacji na urządzenie;
- provisioning profile wygasa po 7 dniach, więc aplikację trzeba przebudować i zainstalować ponownie. [Developer account overview — Apple](https://developer.apple.com/help/account/basics/about-your-developer-account/)

Praktyczny workflow:

1. zainstalować Xcode z Mac App Store;
2. dodać Apple Account w Xcode;
3. wybrać Personal Team w Signing & Capabilities;
4. podłączyć iPhone przewodem, zaakceptować zaufanie i włączyć Developer Mode, jeśli system tego wymaga;
5. uruchomić target aplikacji na urządzeniu;
6. po początkowym sparowaniu Xcode może również instalować/debugować bezprzewodowo w tej samej sieci;
7. co najwyżej po 7 dniach ponownie zbudować i wgrać aplikację.

Telefon nie musi być stale podłączony do komputera, aby uruchomić już wgraną aplikację. Musi natomiast mieć ważny profil, a do debugowania/ponownej instalacji potrzebne jest połączenie z Xcode.

W bezpłatnym trybie można zweryfikować:

- całe UI SwiftUI;
- parowanie i REST API, gdy aplikacja jest aktywna;
- lokalny cache i listę sesji;
- widget extension oraz layouty Dynamic Island/Lock Screen;
- lokalne `Activity.request`, `update` i `end` wywołane przez aplikację;
- logikę mappera faz i payloady na symulatorze oraz urządzeniu;
- zwykłe lokalne notyfikacje utworzone przez działającą aplikację.

### 9.2. Czego nie da się sensownie domknąć bez płatnego programu

Oficjalna tabela capability Apple wskazuje, że Push Notifications nie są dostępne dla bezpłatnego typu „Apple Developer”; zaawansowane capabilities i certyfikaty są elementem płatnego programu. [Supported capabilities (iOS) — Apple](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)

W konsekwencji bez płatnego członkostwa nie należy zakładać działającego, docelowego testu:

- rejestracji i użycia APNs;
- zdalnego push-to-start;
- zdalnej aktualizacji i zakończenia Live Activity, gdy aplikacja jest zawieszona/zamknięta;
- standardowych zdalnych powiadomień;
- TestFlight;
- App Store, Ad Hoc i innych trwałych kanałów dystrybucji.

Najrozsądniejszy plan kosztowy:

1. wykonać bezpłatny spike UI + lokalne ActivityKit;
2. potwierdzić wygląd i model stanów na fizycznym iPhonie;
3. przed implementacją APNs wykupić Apple Developer Program;
4. dopiero wtedy integrować klucz `.p8`, środowisko sandbox i push-to-start.

Apple podaje cenę Apple Developer Program jako **99 USD rocznie** (lokalna cena i podatki mogą się różnić). Program daje dostęp do pełnych capabilities, TestFlight i dystrybucji. [Apple Developer Program](https://developer.apple.com/programs/)

### 9.3. Co z PWA w okresie przejściowym

PWA powinno pozostać działającym fallbackiem co najmniej do momentu potwierdzenia APNs na urządzeniu produkcyjnym. Możliwe są trzy tryby:

- PWA-only — obecny produkt;
- native dev bez APNs — aplikacja pokazuje stan, gdy jest otwarta, a PWA nadal dostarcza alerty Web Push;
- native full — APNs + Live Activities, PWA oznaczone jako legacy i później usunięte.

Nie należy jednocześnie wysyłać dwóch głośnych alertów na ten sam telefon. Relay powinien znać typ klienta kanału i po migracji wyłączyć Web Push.

## 10. Unijne alternatywne sklepy i Web Distribution

### 10.1. Co rzeczywiście zmieniły regulacje UE

W UE Apple umożliwia instalację aplikacji z alternatywnych marketplace'ów od iOS 17.4 oraz bezpośrednio ze strony dewelopera od iOS 17.5, ale są to nadal kontrolowane kanały z podpisywaniem, App Store Connect i Notarization. Nie jest to dowolne instalowanie niepodpisanego `.ipa` jak na części platform desktopowych.

### 10.2. Czy można dzięki temu ominąć płatne konto

**Nie.** Aplikacje dostarczane przez istniejący alternatywny marketplace nadal pochodzą od członków Apple Developer Program, wymagają odpowiednich umów, rekordu w App Store Connect i zatwierdzenia w App Review lub Notarization. [Manage distribution on an alternative app marketplace — Apple](https://developer.apple.com/help/app-store-connect/managing-alternative-distribution/manage-distribution-on-an-alternative-app-marketplace)

Bezpośrednia Web Distribution ma dodatkowo bardzo wysoki próg. Apple wymaga m.in.:

- członkostwa jako **organizacja** z siedzibą/rejestracją w UE;
- co najmniej dwóch ciągłych lat członkostwa w Apple Developer Program;
- aplikacji z ponad milionem first annual installs w UE w poprzednim roku;
- zaakceptowania Alternative Terms Addendum i obowiązków operacyjnych/prawnych. [Getting started with Web Distribution in the EU — Apple](https://developer.apple.com/support/web-distribution-eu/)

Prowadzenie własnego marketplace'u jest jeszcze cięższym przedsięwzięciem: oprócz statusu organizacji i obowiązków operatorskich wymagany jest m.in. standby letter of credit na 1 mln EUR albo spełnienie dwuletniego/milionowego progu. [Alternative app marketplace in the EU — Apple](https://developer.apple.com/support/alternative-app-marketplace-in-the-eu/)

### 10.3. Rekomendacja dla CCNotify

- do developmentu osobistego: darmowy Personal Team, ze świadomym limitem 7 dni;
- do pełnych testów APNs: płatne Apple Developer Program;
- do beta testów: TestFlight;
- do dystrybucji: zwykły App Store albo po akceptacji Apple tryb **unlisted**, jeżeli aplikacja ma być dostępna głównie przez bezpośredni link;
- alternatywny marketplace rozważać dopiero, gdy istnieje konkretny powód biznesowy i wybrany operator marketplace'u;
- nie planować Web Distribution jako ścieżki dla nowego, małego projektu.

Prawo i warunki Apple nadal się zmieniają. Powyższe odzwierciedla oficjalne materiały dostępne 7 lipca 2026 i powinno zostać ponownie zweryfikowane przed decyzją o dystrybucji.

## 11. Etapy implementacji

### Etap 0 — spike bez płatnego konta (3–5 dni)

- utworzyć projekt SwiftUI i widget extension;
- zaimplementować `SessionActivityAttributes`;
- przygotować wszystkie warianty Live Activity;
- dodać ekran listy na danych fixture;
- uruchamiać lokalnie start/update/end;
- sprawdzić fizyczne urządzenie i Dynamic Island;
- zatwierdzić deployment target i język wizualny.

**Warunek wyjścia:** UI jest czytelne na urządzeniu, działa wiele przykładowych sesji, a model mieści się z dużym zapasem w 4 KB.

### Etap 1 — model zdarzeń i hooki desktopowe (4–7 dni)

- rozszerzyć wspólny model hook event;
- bezpiecznie zainstalować dodatkowe hooki;
- dodać phase mapper, `runId`, `sequence`, debounce i dedupe;
- objąć testami macOS, Windows i WSL;
- zachować kompatybilność z obecnymi alertami.

**Warunek wyjścia:** identyczny strumień fixture daje identyczny stan na macOS i Windows; instalacja/deinstalacja nie usuwa cudzych hooków.

### Etap 2 — relay v1 i nowe parowanie (5–8 dni)

- wersjonowane schema i endpoint events;
- rozdzielone tokeny desktop/device;
- snapshots, historia, retencja i idempotencja;
- migracja istniejących kanałów albo jawne ponowne parowanie;
- endpointy sesji i preferencji;
- testy integracyjne, rate limit i scenariusze replay/out-of-order.

**Warunek wyjścia:** aplikacja otwarta pobiera poprawne stany wielu sesji, a stare zdarzenia nie cofają fazy.

### Etap 3 — płatne konto, APNs i zdalne ActivityKit (5–8 dni)

- App ID, Push Notifications capability i konfiguracja Live Activities;
- klucz APNs `.p8`, Team ID, Key ID i osobne środowiska;
- rejestracja/rotacja device oraz push-to-start tokens;
- start/update/end z APNs;
- priorytety 5/10, retry i obsługa błędów APNs;
- zwykłe push dla `needsAction`/`failed`;
- testy aplikacji zamkniętej, telefonu zablokowanego i czasowo offline.

APNs wymaga tokenowego lub certyfikatowego uwierzytelnienia providera; klucz tokenowy może obsługiwać wiele aplikacji i nie wygasa automatycznie, ale może zostać odwołany. [APNs authentication tokens — Apple](https://developer.apple.com/help/account/capabilities/communicate-with-apns-using-authentication-tokens)

**Warunek wyjścia:** nowa sesja na komputerze automatycznie tworzy Live Activity przy zamkniętej aplikacji, a kolejne fazy i zakończenie dochodzą w poprawnej kolejności.

### Etap 4 — produktowe UI, niezawodność i release (8–13 dni)

- onboarding, settings, offline/stale, deep links;
- historia i lokalny cache;
- dostępność, PL/EN, reduced luminance;
- obserwowalność i prywatne logowanie;
- polityka prywatności, demo mode dla App Review;
- TestFlight, testy regresji i przygotowanie release.

Łącznie realny MVP dla jednej doświadczonej osoby to około **25–41 dni roboczych**. To estymacja inżynierska, nie zobowiązanie; największa niepewność dotyczy zachowania APNs/ActivityKit na różnych wersjach iOS oraz spójnego instalowania nowych hooków na macOS, Windows i WSL.

## 12. Testy i kryteria akceptacji

### 12.1. Testy mappera

- nowy prompt tworzy dokładnie jeden `runId`;
- seria Read/Grep daje `analyzing` bez lawiny eventów;
- Edit/Write przełącza na `implementing`;
- test/build przełącza na `verifying`;
- permission zawsze przełącza na `needsAction`;
- wznowienie narzędzia po permission usuwa stan alarmowy;
- Stop kończy bieżący run, nie usuwa sesji;
- zdarzenia dwóch sesji tego samego projektu nie mieszają się;
- zdarzenia po wznowieniu zachowują `sessionId`, ale mają nowy `runId`.

### 12.2. Testy relayu

- zły token nie ujawnia istnienia kanału;
- read token nie może pisać, write token nie pobiera historii telefonu;
- powtórzony event nie tworzy drugiego pushu;
- out-of-order nie cofa snapshotu;
- terminalny run nie wraca do aktywnego;
- wygasły pairing i replay kodu są odrzucane;
- nieważny token APNs jest usuwany/oznaczany;
- payload powyżej limitu jest odrzucany przed APNs;
- dane wygasają według retencji.

### 12.3. Testy urządzenia

- aplikacja na pierwszym planie, w tle, ubita przez użytkownika i po restarcie telefonu;
- ekran zablokowany/odblokowany, Focus i wyłączone Live Activities;
- Wi-Fi, LTE, chwilowy brak sieci i spóźnione zdarzenia;
- jedna, dwie i kilka równoległych sesji;
- projekty o tych samych nazwach na różnych komputerach;
- rotacja tokenu;
- Always-On Display i reduced luminance;
- Dynamic Island compact/minimal/expanded;
- zakończenie natychmiastowe oraz pozostawienie finalnego stanu;
- przekroczenie 8 godzin;
- upgrade aplikacji z trwającą aktywnością.

### 12.4. Kryteria MVP

MVP jest gotowe, gdy:

1. telefon i komputer parują się bez ręcznego kopiowania sekretów;
2. `session_id` rozróżnia równoległe sesje, także w tym samym projekcie;
3. nowy run automatycznie uruchamia Live Activity przy zamkniętej aplikacji;
4. analiza, implementacja, weryfikacja, potrzebne działanie i koniec aktualizują się bez cofania stanu;
5. potrzebne działanie wywołuje wyraźny alert zgodnie z preferencjami;
6. aplikacja pokazuje wszystkie aktywne i ostatnie sesje oraz stan nieaktualnych danych;
7. relay nie otrzymuje promptu, transkryptu, treści plików ani surowych komend;
8. macOS, Windows i WSL mają testy instalacji hooków i wspólnych fixture;
9. PWA może pozostać fallbackiem bez podwójnych alertów;
10. pełny flow przechodzi na fizycznym urządzeniu w buildzie TestFlight.

## 13. Główne ryzyka i decyzje

| Ryzyko | Skutek | Redukcja |
|---|---|---|
| faza analiza/implementacja jest heurystyczna | mylący status | zamknięty mapper, testy fixture, spokojniejszy fallback „Claude pracuje” |
| throttling ActivityKit push | opóźnione zmiany | debounce, tylko zmiany faz, priorytet 5, priorytet 10 dla akcji |
| wiele równoległych sesji | system nie pokaże wszystkich w Island | relevance score + pełna lista w aplikacji + polityka limitu aktywności |
| aplikacja ubita/zrestartowana | utrata lokalnego mapowania | backend snapshot + `Activity.activities` + token update observers |
| spóźnione eventy | cofnięcie stanu | `runId`, `sequence`, timestamp, terminalność |
| wyłączone Live Activities | brak widoku systemowego | app inbox + zwykłe powiadomienia + diagnostyka ustawień |
| zmiany hook API Claude Code | błędne fazy | versioned parser, tolerant decoding, unknown event telemetry bez payloadu |
| wyciek APNs key | możliwość fałszywych pushy | secret manager, rotacja/revoke, brak klucza w klientach |
| App Review nie może sparować komputera | odrzucenie/opóźnienie | demo mode i kompletne review notes |
| darmowy provisioning utrudnia test | częste reinstalacje | krótki darmowy spike, potem płatne konto przed APNs |

### Decyzje rekomendowane do zatwierdzenia

1. **SwiftUI, nie React Native.**
2. **Minimum iOS 17.2**, chyba że istnieje konkretna potrzeba biznesowa wsparcia starszych urządzeń.
3. **Live Activity per run**, historia grupowana po Claude `session_id`.
4. **Relay + APNs jako podstawowy transport**, LAN tylko opcjonalnie.
5. **Faza wyliczana na desktopie**, bez wysyłania surowych danych narzędzi.
6. **Płatne Apple Developer Program przed etapem APNs.**
7. **PWA utrzymane podczas migracji**, potem wygaszone.
8. **App Store/TestFlight jako główny kanał**, bez planowania własnej dystrybucji webowej w UE.

## 14. Pierwszy backlog implementacyjny

1. Utworzyć `iOS/CCNotify.xcodeproj` z app target i widget extension.
2. Dodać shared `SessionPhase` i `SessionActivityAttributes`.
3. Zbudować fixture gallery dla wszystkich faz i prezentacji.
4. Uruchomić lokalne start/update/end na fizycznym iPhonie przez Personal Team.
5. Zdefiniować wspólny JSON `SessionEvent v1` i test fixtures dla Swift/C#.
6. Rozszerzyć parser hooków o `hook_event_name` i tolerant decoding.
7. Zaimplementować phase mapper w Swift i C# z tym samym zestawem testów.
8. Zmienić instalator hooków tak, by dodawał cykl życia bez duplikatów.
9. Zaprojektować migrację obecnych Web Push channels do `channel v2`.
10. Dodać dwustronne parowanie i osobne scopes tokenów.
11. Dodać snapshots/idempotencję/retencję do relayu.
12. Podłączyć listę sesji i offline cache w aplikacji.
13. Wykupić/skonfigurować Apple Developer Program i APNs sandbox.
14. Dodać push-to-start, update/end oraz obsługę rotacji tokenów.
15. Dodać standardowy push i preferencje alertów.
16. Przeprowadzić macOS/Windows/WSL + real-device matrix.
17. Przygotować demo mode, privacy policy i TestFlight.

## 15. Źródła

Źródła techniczne i regulacyjne zweryfikowane przy przygotowaniu dokumentu:

- [ActivityKit — Apple Developer Documentation](https://developer.apple.com/documentation/ActivityKit)
- [Displaying live data with Live Activities — Apple](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
- [Starting and updating Live Activities with ActivityKit push notifications — Apple](https://developer.apple.com/documentation/ActivityKit/starting-and-updating-live-activities-with-activitykit-push-notifications)
- [Live Activities Human Interface Guidelines — Apple](https://developer.apple.com/design/human-interface-guidelines/live-activities)
- [Developer account overview / Personal Team limits — Apple](https://developer.apple.com/help/account/basics/about-your-developer-account/)
- [Supported capabilities (iOS) — Apple](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)
- [Apple Developer Program — Apple](https://developer.apple.com/programs/)
- [Communicate with APNs using authentication tokens — Apple](https://developer.apple.com/help/account/capabilities/communicate-with-apns-using-authentication-tokens)
- [Getting started with Web Distribution in the EU — Apple](https://developer.apple.com/support/web-distribution-eu/)
- [Getting started as an alternative app marketplace in the EU — Apple](https://developer.apple.com/support/alternative-app-marketplace-in-the-eu/)
- [Manage distribution on an alternative app marketplace — Apple](https://developer.apple.com/help/app-store-connect/managing-alternative-distribution/manage-distribution-on-an-alternative-app-marketplace)
- [Submit for Notarization — Apple](https://developer.apple.com/help/app-store-connect/managing-alternative-distribution/submit-for-notarization)
- [Hooks reference — Claude Code](https://code.claude.com/docs/en/hooks)
