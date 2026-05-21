# PRD: Live Streaming Translation

**Status:** Draft
**Source:** [ADR 0001](../adr/0001-live-streaming-translation.md)
**Author:** Pedro Cruz
**Date:** 2026-05-20

---

## Problem Statement

Pedro paga DeepL para traduzir snippets curtos entre PT-PT e EN várias vezes por dia. As alternativas avaliadas (Easydict, LLML, Apple Translate) ou não traduzem com a naturalidade que ele quer, ou exigem que ele clique "Translate" / pressione `⌘Enter` a cada tradução. O fluxo *click → wait → read → adjust* introduz fricção em cada snippet, num cenário onde 95% das traduções são pequenos fragmentos de texto onde a tradução deve ser quase tão rápida como ler.

Pedro quer parar de pagar DeepL e quer um fluxo onde **escrever o texto** seja o único acto consciente — a tradução acontece sozinha à medida que ele escreve, conservadora e correctamente em PT-PT, executada localmente sem quotas, sem latência de rede, sem telemetria.

## Solution

O Fluentify abre como uma janela com dois painéis (input em cima, output em baixo). Pedro começa a escrever no input; depois de cerca de 200ms de inactividade do teclado, o Tower-Plus-9B (servido por Ollama localmente) começa a streamar a tradução para o painel de output. Se Pedro continuar a escrever, a Translation Request anterior é cancelada e uma nova é lançada com o novo input — em loop contínuo.

Não há botão "Translate". Não há `⌘Enter`. Cada estado estável do input é uma nova Translation Request. O output é continuamente reescrito à medida que o input evolui. O efeito é o de "tradução em tempo real" estilo Google Translate web, mas totalmente local.

A primeira tradução depois de abrir a app (ou após o modelo ter sido descarregado da RAM) requer 5-15 segundos para carregar o Tower-Plus-9B do disco — durante esse Cold Start, o campo de input é bloqueado com um indicador "A preparar modelo...". Depois, o regime de Live Streaming arranca normalmente.

## User Stories

1. Como utilizador, quero abrir o Fluentify e ver imediatamente um campo de input com foco, para que possa começar a escrever sem cliques intermédios.
2. Como utilizador, quero que ao escrever no campo de input a tradução apareça automaticamente em baixo após ~200ms de pausa, para que não precise de pressionar nada para a disparar.
3. Como utilizador, quero que continuar a escrever cancele a tradução em curso e lance uma nova, para que veja sempre a tradução mais recente do meu input completo.
4. Como utilizador, quero ver os tokens da tradução a aparecer um a um (streaming), para que perceba que está a acontecer e tenha feedback imediato.
5. Como utilizador, quando colo texto longo de uma vez (ex: ⌘V), quero que a tradução comece imediatamente, sem esperar ainda mais debounce, para que paste-translate seja rápido.
6. Como utilizador, quero que o sistema detecte automaticamente se o meu input está em PT ou EN e traduza para a outra língua, para que não precise de configurar direcção de tradução.
7. Como utilizador, quero que o output em PT seja sempre PT-PT (não PT-BR), com vocabulário e construções europeias, para que o resultado pareça escrito por um nativo.
8. Como utilizador, quando o input é PT-BR ("você está fazendo"), quero que o sistema detecte como PT e ainda assim traduza para EN (não me corrija o PT-BR), para que o produto seja útil para input misturado.
9. Como utilizador, quero que formato básico do input (quebras de linha, bullets, markdown simples) seja preservado no output, para que possa traduzir notas estruturadas sem perder layout.
10. Como utilizador, na primeira vez que abro a app após iniciar o Mac, quero ver um indicador claro "A preparar modelo..." durante o Cold Start, para que perceba que a espera de 5-15s é normal e não um bug.
11. Como utilizador, durante o Cold Start, quero que o campo de input fique bloqueado (não consigo escrever), para que não fique a digitar para o vazio e a cancelar requests sem fim.
12. Como utilizador, depois do Cold Start terminar (primeiro token recebido), quero que o input fique desbloqueado e o regime normal de Live Streaming arranque, para que o atraso só aconteça uma vez por sessão.
13. Como utilizador, quero conseguir pressionar `⌘C` para copiar a última tradução completa para o clipboard, para que possa colar onde precisar.
14. Como utilizador, quero conseguir fechar o painel com `Esc` ou `⌘W`, para que o saída seja idiomática macOS.
15. Como utilizador, quando fecho o painel a meio de uma tradução, quero que a request em flight seja cancelada (não fique a correr no Ollama), para que não desperdice recursos do meu Mac.
16. Como utilizador, quero que limpar o input (apagar tudo) limpe também o output, para que não fique a olhar para uma tradução desfasada do input vazio.
17. Como utilizador, quando o Ollama não está a correr (`localhost:11434` não responde), quero ver uma mensagem clara com o comando exacto para o iniciar (ex: `ollama serve`), para que saiba o que fazer sem ter de pesquisar.
18. Como utilizador, quando o modelo Tower-Plus-9B não está descarregado, quero ver uma mensagem com o comando `ollama pull unbabel/tower-plus-9b`, para que saiba como resolver.
19. Como utilizador, quando uma tradução crasha a meio do streaming, quero que o output parcial fique visível e apareça uma linha de erro inline em baixo, para que possa aproveitar o trabalho parcial e perceber que falhou.
20. Como utilizador, não quero retries automáticos — quero que falhas sejam visíveis e accionáveis, para que tenha controlo sobre o que acontece no meu Mac.
21. Como utilizador, quero que escrever input maior que 32k tokens (limite do contexto do Tower+) mostre uma mensagem clara "Texto demasiado longo, divide em partes", para que saiba o limite sem o sistema truncar silenciosamente.
22. Como utilizador, quero que a app abra via Raycast, Spotlight, ícone na barra de menus (MenuBarExtra), ou Dock, para que se integre na minha forma normal de abrir apps no macOS.
23. Como utilizador, clicar no ícone do MenuBarExtra deve trazer o painel para a frente (ou abri-lo se está fechado), para que seja o caminho mais rápido.
24. Como utilizador, quero ver a Source Language detectada (badge "PT" ou "EN" perto do input), para que perceba que direcção a tradução está a tomar.
25. Como utilizador, quero que mudar de input PT para input EN dispare nova detecção e nova tradução na direcção contrária, para que o produto se adapte sem eu mexer.
26. Como utilizador, quero que input ambíguo (poucas palavras, sem acentos nem function-words discriminantes) tenha um fallback razoável (ex: assumir EN ou usar última detecção válida), para que o produto não pare por causa de "Hi").
27. Como utilizador, quero que o output seja conservador em registo — formal se input é formal, casual se input é casual — sem "embellishment" do modelo, para que pareça uma tradução fiel e não uma reescrita.
28. Como utilizador, quero que o produto seja inteiramente local (sem chamadas de rede para SaaS), para que possa usar sem Internet e sem ceder dados a terceiros.

## Implementation Decisions

### Módulos a construir

1. **TranslationStream** (coordinator) — o módulo central. Esconde toda a state machine `idle → debouncing → cold-start → streaming → complete | error` e o ciclo de cancelar-e-relançar. Interface estreita: `setInput(text)`, `cancel()`, e uma stream observable de eventos (`coldStarting`, `tokenReceived(String)`, `complete(String)`, `error(TranslationError)`).
2. **OllamaClient** (transport) — a única fronteira HTTP do produto. Interface: `translate(input, sourceLang, targetLang, signal) → AsyncSequence<Token>`. Internamente: monta o request HTTP para `localhost:11434`, parseia SSE, lida com cancellation via `AbortSignal`/`URLSessionTask.cancel()`. Mapeia falhas HTTP/socket para um pequeno enum `TranslationError` (`.ollamaUnreachable`, `.modelNotPulled`, `.midStreamCrash`, `.contextLimitExceeded`, `.unknown`).
3. **SourceLanguageDetector** (pure) — `detect(text) → .pt | .en`. Heurística baseada em caracteres acentuados (ã, ç, õ, etc.), function-words discriminantes (`o/a/de/que` vs `the/and/of`), e ratio de comprimento de palavra. Sem ML, sem I/O, sub-milisegundo.
4. **DebouncedInput** (state) — `update(text)`, callback `onStable(text)`. Encapsula o timer de ~200ms. Cada `update` reinicia o timer; quando o timer dispara sem ser interrompido, chama `onStable` com o texto mais recente. Suporta `flush()` para o caso paste-translate (forçar imediato sem esperar debounce).
5. **ColdStartGate** (state) — flag partilhada `isWarm: Bool` + `markRequestStarted()` + `markFirstTokenReceived()`. Consumida pela UI para bloquear/desbloquear o campo de input. Permanece warm para o resto da sessão depois do primeiro token.
6. **TranslationPanel** (SwiftUI view, shallow) — duas TextArea (input/output), Source Language badge, indicador de Cold Start, mensagem de erro inline. Bindings directos ao `TranslationStream`. Não testado unitariamente.

### Interacções entre módulos

- **UI input → DebouncedInput**: cada keystroke faz `update(text)`. Paste faz `update(text) + flush()`.
- **DebouncedInput → TranslationStream**: quando dispara `onStable(text)`, chama `translationStream.setInput(text)`.
- **TranslationStream**: chama `SourceLanguageDetector.detect(text)` (síncrono), depois `OllamaClient.translate(...)` (assíncrono streaming). Se já há request em flight, cancela-o (via signal) antes de iniciar o novo.
- **TranslationStream → ColdStartGate**: ao iniciar primeira request, marca `requestStarted`; quando recebe primeiro token, marca `firstTokenReceived`.
- **ColdStartGate → UI**: a UI observa `isWarm` para bloquear/desbloquear o campo de input.
- **OllamaClient → TranslationStream**: emite tokens em streaming; tokens propagam para a UI via observable do TranslationStream.

### Tower-Plus-9B / Ollama

- Modelo: `unbabel/tower-plus-9b` quantizado Q4 (~5-6GB RAM).
- Endpoint: `localhost:11434/api/chat` (Ollama default).
- System prompt instrui PT-PT estrito como output PT, preserva formato markdown/bullets/quebras de linha, não faz Localization (apenas Translation conservadora).
- BYO: utilizador instala Ollama e faz `ollama pull` antes da primeira utilização. Sem auto-install, sem auto-start.

### State machine do TranslationStream

```
idle ─── setInput(text) ──> debouncing
debouncing ─── stable ──> [first request? → cold-start | else → streaming]
cold-start ─── first token ──> streaming
streaming ─── token ──> streaming  (emit token)
streaming ─── complete ──> idle  (emit complete)
streaming ─── error ──> idle  (emit error, retain partial output in UI)
[any state] ─── setInput(newText) ──> cancel current → debouncing
[any state] ─── cancel() ──> cancel current → idle
```

### Falhas e UX correspondente

| Falha | UX | Origem |
|---|---|---|
| Ollama não responde (`connection refused`) | Mensagem inline: "Ollama não está a correr. Inicia com `ollama serve` num terminal." | OllamaClient |
| Modelo não pulled (`model not found`) | Mensagem inline: "Modelo Tower-Plus-9B não está instalado. Corre `ollama pull unbabel/tower-plus-9b`." | OllamaClient |
| Stream cai a meio (`connection lost`) | Output parcial fica visível; mensagem inline em baixo "Tradução interrompida". | OllamaClient + UI |
| Cold Start > razoável | Sem timeout — spinner indefinido. Utilizador pode fechar com `Esc` (cancela). | TranslationStream |
| Input > 32k tokens | Antes de enviar: mensagem "Texto demasiado longo, divide em partes." | OllamaClient (pre-flight) |

### Cancellation

- Cada Translation Request transporta um `signal` (Swift `Task` cancellation / `URLSessionTask.cancel()`).
- `TranslationStream.setInput()` quando há request em flight: cancela o signal anterior antes de criar novo.
- `Esc` / `⌘W`: chama `TranslationStream.cancel()` que cancela o signal e marca estado `idle`.

## Testing Decisions

### O que faz um bom teste neste projecto

- **Testa o comportamento externo** do módulo, não a implementação interna. Ex: o teste de `TranslationStream` valida "se eu fizer setInput rapidamente N vezes, só uma Translation Request termina e os outros são cancelados" — não valida nomes de métodos privados nem ordem exacta de chamadas.
- **Usa virtual clock** sempre que houver timer (debounce, timeout). Evita `Thread.sleep` ou esperas reais.
- **Mocks ao nível da fronteira do módulo**, não no meio. `OllamaClient` mockado para testes de `TranslationStream`; servidor HTTP mock para testes do próprio `OllamaClient`.
- **Arrange-Act-Assert** explícito, com nomes de teste em forma de storytelling ("when input is stable for 200ms, a translation request is dispatched").
- **Cobre casos limite explicitamente**: input vazio, input só whitespace, cancelamento durante cold start, mid-stream crash, input que muda durante streaming.

### Módulos com cobertura de testes

1. **SourceLanguageDetector** — cobertura exaustiva via tabela:
   - PT-PT claro ("Olá, estás a fazer o quê?") → `.pt`
   - PT-BR ("Você está fazendo o quê?") → `.pt`
   - EN claro ("Hey, how are you doing?") → `.en`
   - Ambíguo curto ("Hi") → fallback documentado (provavelmente `.en` ou estado mantido)
   - Misto code-switching ("OK então let's go") → comportamento documentado
   - Apenas pontuação / vazio → fallback documentado

2. **OllamaClient** — contra mock HTTP server (ex: `swift-nio` HTTP test server) que serve respostas SSE pré-gravadas:
   - Resposta SSE válida com N tokens → AsyncSequence emite N tokens e termina
   - Connection refused → erro `.ollamaUnreachable`
   - HTTP 404 com "model not found" → erro `.modelNotPulled`
   - SSE corta a meio → erro `.midStreamCrash` com tokens parciais já emitidos preservados pelo consumer
   - Cancellation via signal → `URLSessionTask.cancel()` chamado e AsyncSequence termina sem mais tokens
   - Input >32k tokens → erro `.contextLimitExceeded` (pre-flight, sem chamar HTTP)

3. **TranslationStream** — integration-style com fake `OllamaClient` + virtual clock:
   - `setInput("Olá")` → após 200ms de virtual clock, dispatch para OllamaClient com sourceLang=`.pt`, targetLang=`.en`
   - Múltiplos `setInput` em rápida sucessão → apenas o último resulta em request real; intermédios são cancelados antes de dispatch
   - `setInput` durante streaming → cancela o anterior (via signal), inicia novo
   - Primeira request → emite `coldStarting`; ao receber primeiro token → emite `tokenReceived` e nunca mais emite `coldStarting`
   - OllamaClient erro `.ollamaUnreachable` → TranslationStream propaga via `error(.ollamaUnreachable)`, estado volta a `idle`
   - `cancel()` durante streaming → OllamaClient signal é cancelado, stream termina, estado `idle`

4. **DebouncedInput** — virtual clock:
   - `update("a")`, espera 200ms (virtual) → `onStable("a")` chamado uma vez
   - `update("a")`, `update("ab")` ao ms 100, espera mais 200ms → `onStable("ab")` chamado uma vez (não "a")
   - `update("a")`, espera 199ms (virtual) → `onStable` ainda não chamado
   - `flush()` após `update("a")` → `onStable("a")` imediato sem esperar debounce
   - `update("")` (vazio) → `onStable("")` ainda dispara (cabe ao consumer decidir tratar como "limpar")

### Prior art para os testes

Não há prior art no repo — é greenfield. Convenção a estabelecer:
- Framework: **Swift Testing** (novo framework, sintaxe `@Test`) ou XCTest se Swift Testing ainda não estiver disponível para a versão de macOS-alvo.
- Nomes em estilo storytelling: `@Test("when input is stable for 200ms, a translation request is dispatched")` (em inglês — convenção macOS/Swift).
- Virtual clock: `Clock.Continuous` mockada ou biblioteca como `swift-clocks` (point-free).

## Out of Scope

Explicitamente fora deste PRD:

- **Voice Input / Push-to-Talk** — terá PRD próprio. Vai mudar `TranslationStream`? Marginalmente — o transcript do whisper.cpp aterra no input como qualquer outra mudança e dispara o mesmo pipeline. Mas o tooling (whisper.cpp + Core ML + mic permission) é uma feature independente.
- **User Glossary** — fase 3. Quando chegar, vai injectar matches no system prompt do `OllamaClient.translate`; é uma extensão pequena, não um redesign.
- **Translation History** — fase 4 ou nunca. Persistência on-disk fica deferida.
- **Two-Pass Pipeline** — modo opcional futuro com toggle Literal/Natural. Não no MVP. Quando chegar, será um decorator/wrapper sobre `TranslationStream` ou um segundo coordinator.
- **Document formats** (PDF/.docx/.srt) — out of scope definitivo. Utilizador copia conteúdo manualmente.
- **Múltiplos pares de língua** além de PT↔EN — arquitectura preparada (`SourceLanguageDetector` é trocável), mas implementação fica para depois do MVP.
- **Segmentação automática** para input >32k tokens — out of scope, mostra erro.
- **Hotkey global** — out of scope per ADR 0003.
- **Auto-install / auto-start do Ollama** — out of scope per ADR (BYO).
- **Read clipboard, replace selection, auto-paste output** — out of scope (anti-magia).

## Further Notes

### Por que Live Streaming e não ⌘Enter

A decisão está documentada em [ADR 0001](../adr/0001-live-streaming-translation.md). Trade-off principal aceite: o utilizador vai ver traduções de fragmentos incompletos (ex: ao escrever "Hel" pode aparecer "Inferno" antes de completar "Hello"). É aceitável porque o feel responsivo importa mais que a estética intermédia.

### Dependências externas

- `Ollama` instalado e a correr (`localhost:11434`).
- Modelo `unbabel/tower-plus-9b` pulled localmente.
- Detalhes em [`docs/agents/issue-tracker.md`](../agents/issue-tracker.md) sobre como o trabalho desta PRD é tracked em `progress.txt`.

### Sequência sugerida de implementação

1. `SourceLanguageDetector` puro (sem dependências, fácil de fazer TDD).
2. `OllamaClient` com mock HTTP server.
3. `DebouncedInput` com virtual clock.
4. `TranslationStream` integrando os três anteriores.
5. `ColdStartGate` simples.
6. `TranslationPanel` SwiftUI view, binding a `TranslationStream`.
7. Polish: error UX, badge de Source Language, MenuBarExtra para abrir.
