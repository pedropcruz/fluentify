# Fluentify

App pessoal de tradução PT↔EN em macOS, com modelos locais, optimizada para o fluxo do utilizador (idêntico ao DeepL mas sem SaaS, sem quotas, sem necessidade de Internet).

## Language

### Core domain

**Translation**:
A operação de renderizar o significado de um texto da **Source Language** para a **Target Language**, preservando significado, registo e formatação. Implícito: produz output natural mas conservador.
_Avoid_: Tradução automática (genérico), MT (acrónimo opaco para utilizadores)

**Localization**:
Adaptação cultural/contextual além de tradução (mudança de registo, reescrita idiomática agressiva, substituição de referências). **Out of scope** deste produto — o Tower+ é capaz de o fazer, mas instruimo-lo explicitamente para não o fazer.
_Avoid_: Adaptação, regionalização (quando se quer dizer Translation)

**Translation Request**:
Uma única unidade de trabalho: tupla `(input text, source language, target language, output text, timestamp)`. **Disparada implicitamente** por qualquer mudança estável do input (typed, pasted, ou aterrado por Transcript), depois de um debounce de ~200ms. Não há trigger explícito tipo ⌘Enter. Uma nova mudança de input em flight **cancela** a Translation Request anterior antes de lançar nova.

**Translation Panel**:
A janela principal da app — a única UI que o utilizador interage com. Estado inicial ao abrir: input vazio com foco. Não lê selecção nem clipboard automaticamente. Output aparece em baixo via Streaming Output, **continuamente actualizado** à medida que o input muda (ver Translation Request). Nada é auto-copiado nem auto-fechado — utilizador é sempre explícito (⌘C para copiar, Esc/⌘W para fechar).
_Avoid_: "Janela" (genérico), "Popup" (sugere modal/notification)

**Live Streaming Translation**:
O modelo de tradução do produto: cada estado estável do input dispara nova Translation Request e re-stream do output. Comparável a Google Translate ou DeepL web. Implica cancelamento agressivo de requests obsoletas e debounce client-side para evitar carga absurda no Ollama. Único momento onde este regime é suspenso: durante **Cold Start** (ver Infrastructure).

**Source Language**:
A língua detectada no input. Sempre uma de `{PT-PT, EN}`. Inferida por heurística (ver **Source Language Detection**).

**Target Language**:
A língua para a qual se traduz. Determinada automaticamente: a outra do par PT↔EN. Sempre uma de `{PT-PT, EN}`.

**Source Language Detection**:
Heurística leve que classifica o input como PT ou EN baseada em caracteres acentuados (ã, ç, õ), função-palavras (o/a/de/que vs the/and/of) e ratio de comprimento de palavra. Não usa modelo ML — é regra-baseada e roda em <1ms.
_Avoid_: "Auto-detect" (ambíguo — detecta língua-fonte, não direcção da tradução)

### Português

**PT-PT** (European Portuguese):
A única variante de Português produzida como output. Inclui: "estás a fazer" (não "está fazendo"), "ecrã", "autocarro", "casa de banho", "telemóvel", "comboio". Forçado via instrução no system prompt do Tower-Plus-9B.
_Avoid_: "Portuguese" sem qualificação (Tower+ default para PT-BR)

**PT-BR** (Brazilian Portuguese):
Out of scope como output. **Aceite no input** (Source Language Detection não distingue), mas o output PT é sempre PT-PT.

### Input modes

**Text Input**:
Input via teclado (escrita directa ou cola). Modo primário. Cada keystroke é candidato a disparar nova Translation Request (sujeito a debounce, ver Live Streaming Translation).

**Voice Input**:
Input via microfone, transcrito localmente para texto antes de qualquer Translation Request. Só funciona com o **Translation Panel** focado (não há hotkey global de voz). Disparado por **Push-to-Talk**.

**Push-to-Talk** (PTT):
Modelo de captura de voz: utilizador mantém uma tecla pressionada enquanto fala, solta quando termina. Sem VAD, sem auto-stop, sem ambiguidade sobre "estou ainda a gravar?". Ao soltar, o **Transcript** aterra no input do painel — como qualquer outra mudança de input, isto dispara a Live Streaming Translation automaticamente. Utilizador pode editar o transcript depois (cada edição re-dispara). Tecla PTT é **configurável** nas preferências (default a definir; provavelmente Fn ou ⌥). Como PTT só funciona com painel focado, basta `NSEvent` local — sem necessidade de Accessibility/Input Monitoring. Permissão de microfone pedida na primeira utilização; se negada, painel mostra mensagem inline com link directo para `System Settings > Privacy > Microphone`.
_Avoid_: "Dictation" (sugere fluxo Apple nativo), "Streaming voice" (sugere tradução simultânea sobre áudio, fora de scope)

**Transcript**:
Texto produzido pelo whisper.cpp a partir do áudio capturado durante uma sessão de Push-to-Talk. Tratado exactamente como Text Input depois de aterrar no campo. Não é persistido separadamente do input final.

### Format & content

**Format Preservation**:
Preservação de markdown, bullets, quebras de linha e estrutura visual entre input e output. Implementado via instrução no system prompt, single-pass. Sem segmentação automática.

**User Glossary**:
Vocabulário pessoal definido pelo utilizador: lista de pares `(source term, preferred translation)`. Injectado no system prompt da Translation Request quando o termo aparece no input. Ex: forçar "merge request" → "pedido de merge". Fase 3.
_Avoid_: Dicionário (sugere lookup, não enforcement), Termbase (jargão de indústria de localização)

**Translation Mode**:
Conceptualmente, o produto distingue dois modos: **Literal** (tradução fiel, próxima do texto-fonte) e **Natural** (idiomática, sem "AI-isms", registo adaptado). No MVP **só existe um pipeline** — single-pass com Tower-Plus-9B prompted para produzir "Natural" via instrução. Tower+ tem capacidade nativa de "AI localization" via system prompt, segundo a Unbabel. Se a qualidade ficar plana, fase futura introduz **Two-Pass Pipeline** (Tower+ → LLM generalista para polish de registo) exposto como toggle Literal/Natural.
_Avoid_: "Style" (vago), "Tone" (apenas uma dimensão dentro de Natural)

**Two-Pass Pipeline** (fase futura, não MVP):
Arquitectura opcional onde o output do Tower+ é re-escrito por um segundo modelo (ex: Gemma 3 4B) para naturalidade. Custo: +1 inferência (~2× latência), +~3GB RAM. Risco: drift de significado pelo segundo modelo. Decisão de implementar fica condicionada à observação empírica de "flatness" no single-pass.

**Translation History**:
Log local das últimas N Translation Requests (par input/output + timestamp). Baixa prioridade — fase 4 ou nunca. Distinta do User Glossary.

### Infrastructure

**Tower-Plus-9B**:
Open-weight Multilingual LLM da Unbabel (2025), 9B parameters, fine-tune do Gemma 2 9B, specialized para Translation. **Contexto: 8192 tokens** (não 32k — research/draft inicial estava errado). Quantizado Q5_K_M (~6.6 GB em disco, ~8 GB em RAM). Suporta PT-PT vs PT-BR como targets distintos. Espera **prompt format específico**: single user message no formato `"Translate the following <source> source text to <target>:\n<source>: <input>\n<target>:"` — **não** aceita system prompt como `role:"system"` (Gemma 2 não tem system role nativo).

**Ollama**:
Runtime que serve o Tower-Plus-9B via HTTP em `localhost:11434`. Daemon que corre em background. Dependência externa do produto (não é empacotado).

**Streaming Output**:
Modo de entrega do Tower+ via Ollama NDJSON streaming (newline-delimited JSON, não SSE) — tokens chegam à UI conforme são gerados. Latência observada (modelo já warm): primeiro token ~190ms; tradução completa de snippet ~500-700ms. Latência observada cold start: ~5s primeiro token.

**Cold Start**:
A primeira Translation Request após o Ollama ter sido iniciado (ou após o modelo ter sido descarregado da RAM) requer carregar o Tower-Plus-9B do disco para RAM — tipicamente 5-15s. Durante este período, o input do **Translation Panel** está **visualmente bloqueado** com indicador "A preparar modelo..." para evitar a race condition do Live Streaming (utilizador escreve, cada keystroke cancela e re-lança, nunca sai do cold start). Quando o primeiro token chega, input é desbloqueado e regime normal de Live Streaming reactiva.

**whisper.cpp**:
Engine de Speech-to-Text usada para Voice Input. Modelo `medium` quantizado (~1.5GB), acelerado via Core ML sobre o Neural Engine. **Embutida no `.app`** (não é dependência externa como Ollama) — escolha justificada por o binário ser pequeno e raramente já instalado nos Macs dos utilizadores. Inferência sub-segundo para frases típicas.

## Relationships

- Uma **Translation Request** tem exactamente uma **Source Language** e uma **Target Language**
- **Source Language** é detectada via **Source Language Detection**; **Target Language** é a outra língua do par PT↔EN
- O **User Glossary** modifica o system prompt de uma **Translation Request** quando há matches no input
- **Tower-Plus-9B** é servido por **Ollama**; a UI envia Translation Requests via HTTP local
- **PT-PT** é forçada como output via system prompt; **PT-BR** é tolerada no input mas nunca produzida
- O **Translation Panel** é a janela principal da app; **Text Input** e **Voice Input** convergem ambos para o mesmo campo, e qualquer mudança aí dispara **Live Streaming Translation**
- **Voice Input** depende de **Push-to-Talk** dentro do painel focado; **Transcript** alimenta o input e dispara Translation Request automaticamente (não há passo manual)
- **Ollama** é dependência externa (BYO); **whisper.cpp** é embutido no `.app` — regra: BYO quando o componente é grande e popular, embutido quando é pequeno e raro
- Durante **Cold Start** o input do painel está bloqueado; o regime de Live Streaming só inicia quando o modelo está warm

## Example dialogue

> **Eu:** "Como é que disparo uma tradução — clico num botão? ⌘Enter?"
>
> **Eu, mais alerta:** "Não há trigger. Abro o painel (Raycast, MenuBarExtra, ou Dock), começo a escrever, e o output aparece a streaming à medida que escrevo. Cada estado estável do input (após ~200ms de debounce) é uma nova Translation Request; a anterior é cancelada. É Live Streaming Translation, estilo Google Translate."
>
> **Eu:** "E se traduz coisas erradas enquanto ainda estou a meio de escrever?"
>
> **Eu:** "Sim, vais ver traduções de fragmentos incompletos antes do fragmento final. Acceptable trade-off para o feel responsivo. Quando paro de escrever, a última Translation Request fica e completa-se."
>
> **Eu:** "E se eu quiser forçar um termo específico, tipo 'merge request' → 'pedido de merge'?"
>
> **Eu:** "Isso é o User Glossary. Adiciono o par à minha glossary, e o system prompt das Translation Requests onde 'merge request' aparece no input inclui a regra. Fase 3."
>
> **Eu:** "E se o input estiver em PT-BR?"
>
> **Eu:** "A Source Language Detection classifica como PT (sem distinguir BR/PT). A Target Language vira EN. O output em EN é EN normal — irrelevante. Se traduzires de EN para PT, o output é sempre PT-PT, independentemente da variante do input."
>
> **Eu:** "Primeira tradução depois de abrir a app demora muito — porquê?"
>
> **Eu:** "Cold Start. Modelo a carregar do disco para RAM, 5-15s. O input fica bloqueado com indicador. Depois vai tudo a velocidade normal."

## Flagged ambiguities

- **"Tradução"** vs Translation vs Localization — resolvido: usamos **Translation** (fiel + natural), **Localization** está out of scope
- **"Auto-detect"** — resolvido: **Source Language Detection** (não detecção de direcção)
- **"PT"** — resolvido: **PT-PT** estrito como target; PT-BR aceite no input mas nunca como output
- **"Histórico"/"Glossário"** — resolvido: são conceitos distintos. **User Glossary** prioritário, **Translation History** baixa prioridade
- **"Snippet" vs "texto longo"** — resolvido: não são modos distintos. Tower+ tem 8192 tokens de contexto. Tratamento idêntico até hit ao limite.
- **Shell da app** — resolvido: SwiftUI nativo com `MenuBarExtra` (não Nuxt, não Tauri, não Electron). **Sem hotkey global** — app é aberta via Raycast/Spotlight/Dock/MenuBarExtra como qualquer outra macOS.
- **Trigger de tradução** — resolvido: **Live Streaming Translation** input-driven. Sem ⌘Enter, sem botão "Translate". Cada estado estável do input dispara nova Translation Request; anteriores são canceladas.
- **First-run setup** — resolvido: BYO Ollama. Se `localhost:11434` não responde ou o modelo não está pulled, erro guiado com link e comando exacto. Sem auto-install, sem auto-start.
- **STT runtime** — resolvido: whisper.cpp `medium` + Core ML, embutido no `.app`. Não Apple Speech (qualidade PT-PT insuficiente), não Lightning Whisper MLX (Python).
- **Retry / falhas Ollama** — resolvido: zero retry automático, falha visível com mensagem accionável. Excepção: **Cold Start** mostra spinner indefinido enquanto modelo carrega.
- **Mid-stream crash** — resolvido: output parcial mantido visível + erro inline em baixo. Nada é apagado automaticamente.
- **Esc durante streaming/cold-start** — resolvido: fecha painel e cancela request em flight.
- **Oversize input (>32k tokens)** — resolvido: erro claro ao utilizador ("Texto demasiado longo, divide em partes"). Sem segmentação automática — cenário demasiado raro em personal-use-com-snippets para justificar complexidade.
- **Document formats (PDF/.docx/.srt)** — resolvido: out of scope **definitivamente**. Fluentify é uma app de snippets via Translation Panel. Para documentos, utilizador copia o conteúdo e cola. Sem drop zone, sem fluxo separado de documentos.
- **Pares de língua** — em aberto fora do MVP: PT↔EN estrito agora, arquitectura preparada para mais línguas (Tower+ suporta ~25). Quando adicionarmos, **Source Language Detection** terá de evoluir além de heurística binária.
- **MenuBarExtra UX** — resolvido: só ícone, click esquerdo abre/foca Translation Panel. Sem menu dropdown. Comando de saída via menu padrão do app ou ⌘Q.
- **Persistência (Glossary, History)** — em aberto, deferido até fase 3 (Glossary). Decisão entre JSON simples em `~/Library/Application Support/Fluentify/`, SQLite ou Core Data acontece quando o Glossary for desenhado.
- **Tecla PTT default** — em aberto: configurável pelo utilizador, mas default por escolher (provavelmente Fn ou ⌥; depende de viabilidade técnica de captura via NSEvent local).
