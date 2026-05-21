# Domain docs

## Layout

**Single-context.** Este repo tem um único domínio.

```
/
├── CONTEXT.md          ← glossário do domínio (Translation, Translation Panel, etc.)
├── docs/
│   ├── adr/            ← decisões arquitecturais (0001+, sequencial)
│   ├── prds/           ← PRDs (criados por `to-prd`; podem não existir ainda)
│   ├── research/       ← research docs (criados por `research`)
│   └── agents/         ← config das skills (este ficheiro)
└── ...
```

Não há `CONTEXT-MAP.md` — não é um monorepo nem tem sub-contextos.

## Para skills que lêem documentação de domínio

- **Glossário canónico:** `CONTEXT.md` na raiz. Usa os termos exactos (Translation, Translation Panel, Translation Request, Live Streaming Translation, Source Language Detection, Push-to-Talk, Transcript, Tower-Plus-9B, Ollama, whisper.cpp, Cold Start, etc.). Se introduzires um termo novo, actualiza `CONTEXT.md` no mesmo passo.
- **Decisões prévias:** `docs/adr/` na raiz. Numeração sequencial. Antes de propor uma alteração arquitectural significativa, verifica se algum ADR existente já a tomou (ou rejeitou).
- **Pesquisa prévia:** `docs/research/` — útil para contexto sobre alternativas consideradas e estado da arte (não é vinculativo).

## Para skills que escrevem documentação

- Novos ADRs: `docs/adr/NNNN-slug.md` com numeração sequencial. Formato curto (1-3 parágrafos), apenas para decisões hard-to-reverse + surprising + real-trade-off.
- Novos PRDs: `docs/prds/<slug>.md`. Quando uma skill cria um PRD, **também** adiciona fase correspondente a `progress.txt` (ver `docs/agents/issue-tracker.md`).
- Novos research docs: `docs/research/<slug>.md`. Já existe `local-translation-app.md` como exemplo.

## Linguagem

PT-PT no `CONTEXT.md`, ADRs, PRDs, e research docs (alinhado com a língua de output do produto). Código e identifiers em inglês (convenção macOS/Swift).
