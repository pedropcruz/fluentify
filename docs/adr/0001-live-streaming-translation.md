# Live Streaming Translation — sem trigger explícito

O Fluentify dispara Translation Requests implicitamente sempre que o input do **Translation Panel** muda (após debounce de ~200ms). Não existe `⌘Enter`, botão "Translate", ou qualquer outro trigger manual. O input ainda mid-fragmento dispara tradução parcial; quando o utilizador continua a escrever, a Translation Request anterior é cancelada e nova é lançada. Output streama continuamente.

## Porquê

A alternativa óbvia (e mais comum em apps de tradução: DeepL desktop, Easydict, LLML) é o utilizador fazer `⌘Enter` ou clicar "Translate". Escolhemos contra ela porque o *feel* live-as-you-type (estilo Google Translate web) é dramaticamente mais responsivo para snippets curtos — que é 95%+ do uso pessoal alvo. O custo aceite: ver traduções de fragmentos incompletos ("Hel" → "Inferno") antes do estado estável.

## Trade-offs aceites

- Carga pesada no Ollama (muitas Translation Requests canceladas)
- Tradução intermédia pode ser embaraçosa em screenshots
- Cold Start torna-se mais complicado de UX (resolvido bloqueando o input — ver `CONTEXT.md`)
- Cancelamento agressivo requer suporte de `context cancellation` no cliente Ollama

## Consequência

`⌘Enter` deixa de existir no domínio. Se um dia precisarmos de um trigger explícito (ex: para um modo "tradução final" de qualidade superior), terá de ser conceptualizado como um modo separado, não como o trigger padrão.
