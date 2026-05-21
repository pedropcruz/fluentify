# Triage labels

Este repo **não tem labels** no sentido tradicional (não usa GitHub/GitLab). As cinco roles canónicas do estado de triage são mapeadas para **secções e prefixos** dentro de `progress.txt`.

## Mapping

| Role canónica | Mapping em `progress.txt` |
|---|---|
| `needs-triage` | Task numa secção `## Inbox` no topo do ficheiro, **antes** de qualquer `## Phase N` |
| `needs-info` | Task com prefixo `[needs-info]` no início da descrição, ex: `- [ ] [needs-info] Confirmar tecla PTT default` |
| `ready-for-agent` | Task com prefixo `[agent]`, ex: `- [ ] [agent] Implement OllamaClient` |
| `ready-for-human` | Task numa fase sem prefixo especial — é o default |
| `wontfix` | Task numa secção `## Wontfix` no fim do ficheiro |

## Esquema visual

```
# Fluentify — Progress

## Inbox
- [ ] Decidir cor do background do painel       ← needs-triage

## Phase 1: Foundation
STATUS: INCOMPLETE
- [ ] [agent] Setup SwiftUI project             ← ready-for-agent
- [ ] Implement Translation Panel skeleton      ← ready-for-human (default)
- [ ] [needs-info] Confirmar tecla PTT default  ← needs-info

## Wontfix
- [ ] Document mode (PDF/.docx/.srt)            ← wontfix (out of scope per CONTEXT.md)
```

## Como a skill `triage` deve operar

Quando processar a "fila" de triage:

1. Lê tasks na secção `## Inbox`.
2. Para cada uma, decide o destino:
   - Mover para uma fase com prefixo `[agent]` ou sem prefixo → ready-for-agent/human
   - Adicionar prefixo `[needs-info]` (mantém no Inbox ou move para fase) → needs-info
   - Mover para `## Wontfix` → wontfix
3. Não inventes "labels" — manipula o ficheiro directamente.

## Limitações conhecidas

- Não há histórico de transições (apareceu no Inbox em X, foi triaged em Y) — se isto for importante, escreve um comentário inline na task ou no PRD que a originou.
- Não há "assignee" — projecto solo.
- A skill `triage` foi desenhada para fluxo multi-utilizador. Para projecto solo, é largamente decorativa. Usá-la é opcional.
