# Uniwersalne powiadomienia dla agentów CLI — analiza i plan

Stan analizy: **13 lipca 2026**  
Robocza rekomendowana nazwa: **PromptChime**  
Zakres platform: **macOS, Windows 10/11, WSL 2 na Windows**

## Decyzja w skrócie

Warto rozwijać CCNotify, ale **nie jako kolejne narzędzie, które tylko odtwarza dźwięk lub pokazuje systemowy toast po zakończeniu zadania**. Ten segment jest już zajęty przez bezpłatny, wieloplatformowy projekt [Code-Notify](https://github.com/mylee04/code-notify), który obsługuje Claude Code, Codex, Gemini CLI i Oh My Pi, ma instalację przez Homebrew/npm/skrypty oraz kanały Slack/Discord.

Najbardziej obiecujący kierunek to:

> **lokalny, natywny „attention router” dla wielu agentów CLI: jedno miejsce na zdarzenia wymagające reakcji, bez wrappera terminala, z kliknięciem prowadzącym z powrotem do właściwego okna/sesji oraz z pierwszorzędną obsługą WSL.**

To jest rozszerzenie istniejących przewag CCNotify, a nie budowa od zera. Obecny kod ma już natywne aplikacje Swift i .NET, IPC, obsługę okna źródłowego na Windows, WSL bridge, instalację hooków i opcjonalny relay mobilny.

Rekomendacja inwestycyjna: **warunkowe GO**. Najpierw 6–8 tygodni na uniwersalny desktop MVP i walidację. Większy budżet dopiero po potwierdzeniu, że użytkownicy płacą za dokładny powrót do sesji, inbox zdarzeń i niezawodność — a nie za sam toast.

## Co już istnieje na rynku

### Bezpośredni konkurent: Code-Notify

[Code-Notify](https://github.com/mylee04/code-notify) jest już publicznym, aktywnie rozwijanym produktem o bardzo zbliżonej obietnicy bazowej:

- powiadomienia dla Claude Code, Codex, Gemini CLI i Oh My Pi;
- macOS, Linux i Windows;
- toast, dźwięk, voice, Slack i Discord;
- konfiguracja alertów i ustawienia per projekt;
- instalacja przez Homebrew, npm albo skrypt;
- 271 gwiazdek i 33 wydania widoczne 13 lipca 2026; ostatnie wydanie było z 12 czerwca 2026.

W publicznej dokumentacji Code-Notify integracja z Codex opiera się na `notify`, więc otrzymuje zakończenie tury, ale nie prośby o akceptację. Dokumentacja mówi też o macOS click-through do wybranej aplikacji, lecz nie przedstawia natywnego inboxu ani konsekwentnego przywracania dokładnego okna/sesji na macOS, Windows i WSL.

Wniosek: **„powiadomienia dla wielu CLI” nie są już pustym rynkiem**. Samo dodanie OpenCode do CCNotify nie wystarczy jako trwała przewaga.

### Produkty sąsiednie

| Produkt | Co oferuje | Jak się odróżnić |
|---|---|---|
| [ADHDev](https://adhf.dev/) | Zdalny monitoring i kontrola agentów, mobilne approvale, wiele CLI i IDE | Nie wchodzić w zdalne sterowanie w MVP; postawić na lokalność, prywatność i dokładny powrót do sesji |
| [CliDeck](https://www.clideck.dev/) | Dashboard uruchamiający wiele agentów we własnych PTY | Nie wymagać wrappera ani zmiany sposobu uruchamiania narzędzi |
| [Code-Notify](https://github.com/mylee04/code-notify) | Uniwersalne skrypty powiadomień i kanały webhook | Natywny attention inbox, routing do właściwego okna, bogatsza normalizacja zdarzeń i WSL jako funkcja główna |

### Luka, na której można zbudować produkt

1. **Dokładny powrót do pracy** — kliknięcie ma aktywować właściwą aplikację, okno i, gdzie API terminala na to pozwala, kartę/panel.
2. **Inbox wymagających reakcji** — kilka równoległych agentów tworzy kolejkę; toast znika, inbox pozostaje.
3. **Jednolity model zdarzeń** — `needs_action`, `completed`, `failed`, `status` niezależnie od nazw eventów dostawcy.
4. **WSL bez osobnego demona linuksowego** — hook działa w dystrybucji, ale odpowiedzialność za UI, routing i relay zostaje w natywnej aplikacji Windows.
5. **Integracja bez wrappera** — użytkownik nadal uruchamia `claude`, `codex`, `opencode` lub `gemini` dokładnie tak jak wcześniej.
6. **Privacy by default** — bez treści promptów, transkryptów i plików; tylko minimalne metadane zdarzenia.

## Zakres produktu

### Cel MVP

Jedna aplikacja tray/menu bar, która:

- wykrywa zainstalowane CLI i proponuje bezpieczną instalację adaptera;
- odbiera zdarzenia z Claude Code, OpenCode, Gemini CLI i Codex;
- pokazuje natywny banner oraz zachowuje zdarzenie w lekkim inboxie;
- grupuje i deduplikuje alerty;
- po kliknięciu wraca do najlepszego dostępnego celu terminalowego;
- działa natywnie na macOS i Windows oraz odbiera eventy z każdej wybranej dystrybucji WSL;
- działa lokalnie bez konta; forwarding na telefon pozostaje opcjonalny.

### Poza MVP

- zdalne zatwierdzanie komend i uprawnień;
- pełny podgląd konwersacji lub terminala;
- własny terminal/PTY i uruchamianie agentów jako wrapper;
- synchronizacja promptów, kodu lub transkryptów;
- Linux desktop poza WSL;
- rozwiązania zespołowe i administracja enterprise.

Te funkcje zwiększają ryzyko bezpieczeństwa, wchodzą w zatłoczony segment remote-control i odciągają od przewagi istniejącej aplikacji.

## Możliwości integracyjne poszczególnych CLI

| CLI | Oficjalny mechanizm | Zdarzenia istotne dla MVP | Ocena adaptera |
|---|---|---|---|
| Claude Code | Hooki komend/HTTP z JSON-em na stdin | `Notification`, `PermissionRequest`, `Stop`, `StopFailure`, opcjonalnie subagenci | **A — bogaty i stabilny** |
| OpenCode | Plugin JS/TS z event bus | `permission.asked`, `session.idle`, `session.error`, `session.status` | **A — bogaty i stabilny** |
| Gemini CLI | Hooki komend z JSON-em na stdin | `Notification`, `AfterAgent`, `SessionEnd`, błędy hooków/modelu | **A/B — bogaty** |
| Codex CLI | stabilny `notify` dla końca tury; dodatkowe lifecycle hooks należy wykrywać wersją | `agent-turn-complete`; approval tylko tam, gdzie dana wersja/surface faktycznie wystawia hook | **B — completion stabilny, action degraded** |

Źródła oficjalne:

- [Claude Code hooks reference](https://code.claude.com/docs/en/hooks)
- [OpenCode plugins](https://opencode.ai/docs/plugins/)
- [Gemini CLI hooks reference](https://geminicli.com/docs/hooks/reference/)
- [Gemini CLI notifications](https://geminicli.com/docs/cli/notifications/)
- [Codex config schema](https://github.com/openai/codex/blob/main/codex-rs/core/config.schema.json)
- [Codex CLI README](https://github.com/openai/codex/blob/main/codex-rs/README.md)

### Ważna zasada dla Codex

Nie wolno obiecywać identycznej funkcjonalności każdego adaptera. W interfejsie należy pokazywać poziom możliwości:

- **Rich** — akcja, zakończenie i błąd;
- **Completion only** — tylko zakończenie tury;
- **Experimental** — dodatkowe zdarzenia po wykryciu kompatybilnej wersji;
- **Unavailable** — brak oficjalnego mechanizmu.

Adapter Codex w pierwszym wydaniu powinien instalować stabilne `notify`. Bogatsze lifecycle hooks można dodać za feature detection, z testami kompatybilności i bez polegania na parsowaniu terminala lub logów.

## Docelowa architektura

```mermaid
flowchart LR
    A[Claude Code hook] --> E[Provider adapter]
    B[OpenCode plugin] --> E
    C[Gemini hook] --> E
    D[Codex notify / hooks] --> E
    W[WSL shim] --> F[Windows local ingress]
    E --> G[Local ingress]
    F --> H[Normalize + dedupe + policy]
    G --> H
    H --> M[macOS menu bar + inbox]
    H --> N[Windows tray + inbox]
    H --> P[Optional encrypted phone relay]
    M --> T[Focus terminal target]
    N --> T
```

### Warstwy

1. **Provider adapters**
   - instalują tylko własne, oznaczone fragmenty konfiguracji;
   - tłumaczą natywne payloady na wspólny protokół;
   - nigdy nie blokują działania CLI przy awarii aplikacji.
2. **Local ingress**
   - macOS: Unix domain socket albo krótko żyjące wywołanie binarki + lokalny IPC;
   - Windows: named pipe, jak w obecnym kodzie;
   - WSL: bezpośrednie wywołanie Windows `.exe` przez interop, bez demona w dystrybucji.
3. **Normalization engine**
   - walidacja schematu, klasyfikacja zdarzenia, deduplikacja, throttling, reguły per projekt;
   - przypisanie targetu terminalowego i poziomu pewności routingu.
4. **Attention surfaces**
   - natywny banner/toast;
   - mały inbox ostatnich zdarzeń;
   - opcjonalny relay mobilny dopiero po lokalnym policy engine.
5. **Focus router**
   - aktywuje najlepszy znany target;
   - jawnie rozróżnia `exact pane`, `exact window`, `terminal app only`.

### Wspólny kontrakt zdarzenia

Nie należy przepisywać całego produktu do wspólnego runtime. Swift i C# mogą pozostać natywne. Współdzielone powinny być:

- wersjonowany JSON Schema;
- golden fixtures dla każdego dostawcy i systemu;
- słownik mapowania eventów;
- testy zgodności instalatorów;
- zasady prywatności i redakcji.

Przykład znormalizowanego eventu:

```json
{
  "schemaVersion": 1,
  "eventId": "019abc...",
  "provider": "opencode",
  "eventType": "needs_action",
  "severity": "attention",
  "sessionId": "ses_123",
  "projectPath": "/home/alex/src/shop",
  "projectName": "shop",
  "occurredAt": "2026-07-13T14:15:00Z",
  "source": { "environment": "wsl", "distribution": "Ubuntu" },
  "target": {
    "terminal": "windows-terminal",
    "windowToken": "...",
    "routingConfidence": "window"
  },
  "message": "OpenCode needs permission"
}
```

Do MVP wystarczą cztery typy:

- `needs_action` — użytkownik musi odpowiedzieć, zatwierdzić albo wybrać opcję;
- `completed` — agent zakończył turę/zadanie;
- `failed` — błąd API, autoryzacji lub wykonania;
- `status` — zdarzenie informacyjne, domyślnie bez głośnego alertu.

## Integracja per platforma

### macOS

Obecny kod Swift jest dobrym fundamentem. Należy:

1. oddzielić `ClaudeHookEvent` od neutralnego `AgentEvent`;
2. zamienić pojedynczy `HookInstaller` na rejestr `ProviderAdapter`;
3. rozszerzyć focus router poza Terminal.app:
   - Terminal.app — TTY i AppleScript;
   - iTerm2 — session ID/TTY przez AppleScript;
   - Warp i Ghostty — best effort zależny od dostępnych publicznych interfejsów;
4. dodać inbox w panelu menu bar;
5. podpisać/notaryzować aplikację przed publiczną dystrybucją.

Docelowy routing powinien pokazywać użytkownikowi poziom gwarancji. Nie każdy terminal udostępnia API wyboru dokładnej karty, dlatego fallback musi być przewidywalny.

### Windows

Obecna aplikacja .NET, named pipe i przechwytywanie `HWND` ograniczają zakres zmian. Należy:

1. uogólnić `HookEvent` i `HookCommand` na `provider` oraz `eventType`;
2. przechowywać target z procesu/okna i metadane terminala;
3. wspierać Windows Terminal, PowerShell, Command Prompt i terminale IDE;
4. rozróżniać aktywację dokładnego okna od best-effort aktywacji aplikacji;
5. zachować per-user installer i dodać wybór adapterów w setup/helperze;
6. podpisać binaria Authenticode przed szeroką dystrybucją.

### WSL 2

WSL powinien pozostać mostem, nie trzecią aplikacją desktopową:

1. instalator Windows wykrywa dystrybucje i narzędzia w każdej z nich;
2. provider-specific shim czyta JSON ze stdin i wywołuje Windows executable przez WSL interop;
3. przekazuje nazwę dystrybucji, Linux cwd, `WT_SESSION` i dostępne identyfikatory terminala;
4. Windows app tłumaczy ścieżki tylko do prezentacji/akcji, zachowując oryginalny Linux path;
5. awaria lub brak aplikacji Windows zawsze kończy hook kodem `0` i nie drukuje nic na stdout;
6. uninstall usuwa wyłącznie wpisy oznaczone jako należące do produktu.

Nie należy wymagać Pythona ani uruchomionego procesu w każdej dystrybucji.

## Instalacja adapterów

Proponowany interfejs wewnętrzny:

```text
ProviderAdapter
├── id
├── detect()
├── capabilities(version)
├── install(scope)
├── uninstall(scope)
├── validate()
└── repair()
```

Adaptery:

| Adapter | Lokalizacja konfiguracji | Sposób integracji |
|---|---|---|
| Claude Code | `~/.claude/settings.json` | Command hooks: Notification, PermissionRequest, Stop, StopFailure |
| OpenCode | `~/.config/opencode/plugins/` | Zarządzany plugin JS/TS emitujący event do lokalnego ingress |
| Gemini CLI | `~/.gemini/settings.json` | Command hooks dla Notification/AfterAgent/SessionEnd |
| Codex | `~/.codex/config.toml` | Stabilne `notify`; dodatkowe hooks tylko po wykryciu wsparcia |

Wymagania instalatora:

- idempotencja;
- backup przed pierwszą zmianą;
- zapis atomowy;
- zachowanie cudzych hooków i pluginów;
- marker właściciela oraz wersji adaptera;
- `validate` i `repair` bez kasowania konfiguracji użytkownika;
- osobne scope global/project, jeśli wspiera je dostawca;
- test eventu bez uruchamiania agenta.

## UX i reguły powiadomień

### Domyślna polityka

- `needs_action`: natychmiast, wysoki priorytet, pozostaje w inboxie;
- `failed`: natychmiast, ale grupowane przy powtarzającym się błędzie;
- `completed`: po krótkim progu czasu pracy, aby nie spamować przy szybkich turach;
- `status`: tylko inbox, bez bannera;
- jeśli właściwe okno/sesja jest aktywna, banner desktopowy może być wyciszony;
- forwarding na telefon dopiero po wykryciu bezczynności komputera.

### Inbox

Minimalny rekord powinien pokazywać:

- dostawcę i projekt;
- typ zdarzenia;
- czas;
- skróconą wiadomość bez treści promptu;
- stan `unread/resolved`;
- jakość targetu: sesja, okno albo aplikacja.

Kliknięcie jest główną akcją. Nie dodawać zdalnych przycisków „Approve/Reject” w MVP.

## Prywatność i bezpieczeństwo

1. Domyślnie nie przesyłać promptu, odpowiedzi, transkryptu, nazw plików ani komend.
2. Whitelistować pola przychodzące z każdego adaptera zamiast redagować cały payload po fakcie.
3. Lokalny ingress musi być dostępny wyłącznie dla bieżącego użytkownika:
   - Unix socket z prawami użytkownika na macOS;
   - named pipe z ACL bieżącego SID na Windows.
4. Payload traktować jak niezaufane dane: limit rozmiaru, limit długości tekstu, kontrola znaków i wersja schematu.
5. Hook ma krótki timeout i nie może wpływać na kod wyjścia CLI.
6. Relay mobilny otrzymuje dopiero znormalizowany, minimalny event; token pozostaje w Keychain/DPAPI.
7. Telemetria produktu tylko opt-in i bez ścieżek projektów.

## Niezawodność i budżet wydajności

- lokalne potwierdzenie przyjęcia eventu: cel **< 50 ms**;
- maksymalny czas oczekiwania adaptera na IPC: **250 ms**;
- deduplikacja eventów przez `eventId` lub klucz `provider + session + type + time bucket`;
- kolejka in-memory plus mały, limitowany magazyn inboxu;
- brak nieograniczonych logów;
- adapter zawsze fail-open wobec procesu agenta;
- testy fixture dla zmian formatów payloadów;
- macOS/Windows/WSL smoke tests w CI oraz macierz wersji CLI.

## Plan realizacji

### Faza 0 — kontrakt i walidacja (1 tydzień)

- zamrozić pozycjonowanie: „native attention router”, nie „notification script”;
- przeprowadzić 10–15 rozmów z osobami używającymi co najmniej dwóch agentów;
- zweryfikować trzy problemy: zgubione approvale, wiele równoległych sesji, powrót do właściwego terminala;
- zdefiniować JSON Schema v1 i fixture dla 4 dostawców;
- przygotować szybki landing page oraz listę oczekujących pod nową nazwą.

**Gate:** co najmniej 5 osób deklaruje regularne użycie, a 3 akceptują cenę testową lub preorder.

### Faza 1 — neutralny core na istniejącym CCNotify (2 tygodnie)

- `HookEvent` → `AgentEvent` w Swift i C#;
- neutralne tytuły, ikony, deduplikacja i policy engine;
- rejestr adapterów zamiast jednego `HookInstaller`;
- zachować kompatybilność z obecnym hookiem Claude;
- dodać wspólne golden fixtures i testy obu implementacji.

### Faza 2 — adaptery rich events (2 tygodnie)

- zaktualizować Claude Code do `PermissionRequest`, `Stop` i `StopFailure`;
- dodać OpenCode plugin;
- dodać Gemini CLI hooks;
- pokazać macierz możliwości w Helper/Settings;
- sprawdzić awarie, timeouty, upgrade i uninstall.

### Faza 3 — Codex i routing (1–2 tygodnie)

- stabilne `notify` jako obowiązkowy fallback;
- feature detection nowszych lifecycle hooks;
- etykieta „completion only”, jeśli approval nie jest dostępny;
- rozszerzyć macOS focus router o iTerm2;
- ustandaryzować routing confidence na obu platformach.

### Faza 4 — WSL i packaging (1–2 tygodnie)

- adaptery wszystkich dostawców w wykrytych dystrybucjach;
- jeden bezpieczny WSL bridge z parametrem provider/event;
- testy Ubuntu i Debian na Windows 11;
- podpisywanie, migracja konfiguracji, repair/uninstall;
- dokumentacja prywatności i ograniczeń terminali.

### Faza 5 — publiczna beta i decyzja o dalszej inwestycji (2 tygodnie)

- 30–50 aktywnych testerów;
- pomiar aktywacji adapterów, liczby kliknięć „return to session” i retencji 7/14 dni;
- ręczny feedback o fałszywych/zgubionych eventach;
- test ceny: **19–29 USD jednorazowo** albo darmowy local core + płatny mobile relay;
- dopiero potem decyzja o inbox sync, team features lub Linux desktop.

## Kryteria sukcesu bety

Kontynuować większą inwestycję, jeśli po becie:

- ≥ 60% użytkowników instaluje co najmniej dwa adaptery;
- ≥ 40% aktywnych użytkowników korzysta z kliknięcia powrotu do sesji kilka razy w tygodniu;
- ≥ 30% testerów wraca po 14 dniach;
- < 1% eventów ginie w scenariuszach testowych;
- co najmniej 10 użytkowników realnie płaci lub składa preorder.

Jeśli użytkownicy wybierają produkt tylko dla dźwięku/toasta, lepiej nie inwestować dalej: darmowy Code-Notify rozwiązuje ten problem wystarczająco dobrze.

## Ryzyka

| Ryzyko | Skutek | Ograniczenie |
|---|---|---|
| Zmiany payloadów i hooków dostawców | zepsute adaptery | capability detection, fixture, CI z wersjami CLI, fail-open |
| Brak approval event w Codex | nierówna funkcjonalność | jawna macierz możliwości i stabilny completion fallback |
| Ograniczone API terminali | brak dokładnego powrotu do karty | poziom pewności targetu i best-effort fallback |
| Darmowa konkurencja | niski willingness-to-pay | sprzedawać workflow i niezawodność, nie sam toast |
| Scope creep do remote control | ryzyko security i długi development | odłożyć approvale mobilne poza MVP |
| Podpisywanie aplikacji | koszt i tarcie instalacyjne | zaplanować Apple Developer ID i Authenticode przed betą publiczną |

## Propozycje nowej nazwy

Sprawdzenie wykonano 13 lipca 2026 przez:

1. wyszukiwanie dokładnej nazwy jako produktu, aplikacji, narzędzia developerskiego i znaku;
2. wyszukiwanie GitHub/npm/PyPI dla najlepszych kandydatów;
3. zapytanie do oficjalnego RDAP Verisign dla `.com` — odpowiedź HTTP `404` oznaczała brak rekordu domeny w chwili sprawdzenia.

| Nazwa | Domena `.com` | Kolizja produktowa w publicznym wyszukiwaniu | Ocena |
|---|---|---|---|
| **PromptChime** | `promptchime.com` — brak rekordu RDAP | nie znaleziono dokładnej nazwy produktu | **Rekomendowana**: łatwa do wymówienia, opisuje sygnał od agenta i nie ogranicza do jednego CLI |
| **CLIBeacon** | `clibeacon.com` — brak rekordu RDAP | nie znaleziono dokładnej nazwy; istnieje inne narzędzie „CodeBeacon” | Bardzo czytelna funkcja, ale słabsza fonetycznie przez skojarzenie z iBeacon |
| **CLIChime** | `clichime.com` — brak rekordu RDAP | nie znaleziono dokładnej nazwy produktu | Najbardziej dosłowna; mniej elastyczna, jeśli produkt wyjdzie poza CLI |
| **TermChime** | `termchime.com` — brak rekordu RDAP | nie znaleziono dokładnej nazwy produktu | Dobra dla terminala, słabsza dla IDE i przyszłych surface’ów |
| **CLINudge** | `clinudge.com` — brak rekordu RDAP | nie znaleziono dokładnej nazwy produktu | Dobrze komunikuje „needs action”, słabiej zakończenie zadania |

### Rekomendacja nazwy: PromptChime

`PromptChime` ma najlepszy balans między marką a opisem funkcji:

- nie jest przywiązana do Claude/Codex ani samego terminala;
- brzmi jak produkt, a nie nazwa biblioteki;
- daje naturalne hasło: **“Hear when your agent needs you.”**;
- domena `promptchime.com` nie miała rekordu w rejestrze `.com` w chwili sprawdzenia;
- publiczne wyszukiwanie nie ujawniło produktu o dokładnej nazwie.

Drugim wyborem jest `CLIBeacon`, jeśli priorytetem jest natychmiastowa czytelność dla developerów.

**Ważne:** domena może zostać zarejestrowana w każdej chwili. Brak wyników wyszukiwania nie jest badaniem prawnym. Przed komunikacją publiczną należy najpierw zarejestrować domenę i sprawdzić znaki w EUIPO, USPTO oraz kluczowych sklepach z aplikacjami.

## Migracja marki z CCNotify

Nie zmieniać identyfikatorów i ścieżek technicznych w pierwszym refaktorze. Bezpieczna kolejność:

1. zbudować neutralny model i adaptery pod dotychczasowym bundle/package ID;
2. zarejestrować domenę i wykonać clearance nazwy;
3. dodać migrację ustawień, hooków, Keychain/DPAPI oraz pairingów;
4. przez jedno wydanie rozpoznawać stare komendy/markery `ccnotify`;
5. dopiero potem zmienić bundle IDs, nazwy instalatorów i adres relay;
6. zachować automatyczny uninstall starych hooków bez dotykania wpisów użytkownika.

## Najbliższe zadania implementacyjne

1. Dodać `docs/event-schema-v1.json` i zestaw fixture per provider.
2. Wprowadzić neutralny `AgentEvent` w `CCNotifyCore` i `CCNotify.Core`.
3. Zaimplementować `ProviderAdapter` i przenieść obecny Claude installer do adaptera.
4. Rozszerzyć Claude o `PermissionRequest`, `Stop` i `StopFailure`.
5. Dodać globalny OpenCode plugin i test round-trip do IPC.
6. Dodać Gemini hook installer i fixture.
7. Dodać Codex `notify` installer z jawną capability `completionOnly`.
8. Uogólnić WSL installer na provider + dystrybucja.
9. Dodać routing confidence i iTerm2 do macOS focus routera.
10. Zbudować prosty inbox oraz beta telemetry opt-in.

## Konkluzja

Rynek potwierdza potrzebę, ale także pokazuje, że proste powiadomienia są już towarem. Projekt ma sens, jeśli wykorzysta to, czego CCNotify ma więcej niż skrypt: natywny lifecycle aplikacji, routing do właściwego miejsca pracy, WSL i bezpieczny kanał mobilny. Najlepszym eksperymentem nie jest pełny rewrite, lecz krótka beta **PromptChime** oparta na istniejącym kodzie, z OpenCode/Gemini/Codex, inboxem i mierzalnym „return to session”.
