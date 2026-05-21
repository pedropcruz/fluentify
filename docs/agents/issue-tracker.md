# Issue tracker — `progress.txt`

Este repo **não** usa GitHub/GitLab issues nem `.scratch/` markdown. Toda a unidade de trabalho vive num único ficheiro `progress.txt` na raiz do repo.

## Formato

```
# Fluentify — Progress

## Phase 1: <name>
STATUS: INCOMPLETE

- [ ] Task description
- [x] Task que já foi completada
- [ ] Outra task

## Phase 2: <name>
STATUS: INCOMPLETE

- [ ] ...
```

## Regras

1. **Um único ficheiro** `progress.txt` na raiz do repo. Não há sub-pastas por feature.
2. **Cada fase** começa com `## Phase N: <name>` e tem uma linha imediata `STATUS: INCOMPLETE` (ou `COMPLETE` quando todas as tasks dessa fase estão `[x]`).
3. **Tasks** são checkboxes markdown: `- [ ]` para incompleta, `- [x]` para completa.
4. **STATUS de uma fase muda para COMPLETE** apenas quando todas as tasks dessa fase estão `[x]`. Caso contrário fica `INCOMPLETE`.
5. **Ordem das fases é significativa** — Phase 1 precede Phase 2. Phases reflectem dependências de trabalho.
6. **Nada de IDs, números de issue, ou labels formais** — uma task é descrita pela sua linha.

## Operações esperadas pelas skills

Quando uma skill (ex: `to-prd`, `to-issues`, `qa`, `triage`) precisar de "criar um issue", "publicar uma PRD" ou "abrir uma task", deve traduzir essa intenção para uma operação sobre `progress.txt`:

- **`to-prd`**: o PRD em si é escrito como ficheiro markdown em `docs/prds/<slug>.md`. A skill **também** adiciona uma nova fase a `progress.txt` (`## Phase N: <PRD title>`) com tasks derivadas das implementation decisions do PRD. Tasks começam todas `[ ]`. STATUS começa `INCOMPLETE`.
- **`to-issues`**: adiciona tasks (`- [ ]`) à fase apropriada. Se não há fase apropriada, cria-a no fim.
- **`triage`**: ver `docs/agents/triage-labels.md` — mapeia secções e prefixos em vez de labels.
- **Marcar trabalho como feito**: muda `[ ]` para `[x]`. Quando todas as tasks de uma fase ficam `[x]`, actualiza o STATUS dessa fase para `COMPLETE`.

## O que **não** fazer

- Não criar `.scratch/<feature>/` — não é o workflow deste repo.
- Não chamar `gh issue create`, `glab issue create`, ou qualquer CLI de tracker externo.
- Não criar múltiplos ficheiros de progresso. Há **um** `progress.txt`.
- Não inventar IDs numéricos para tasks.

## Quando `progress.txt` ainda não existe

Cria-o vazio com cabeçalho mínimo na primeira vez que uma skill precisar dele:

```
# Fluentify — Progress
```

Depois adiciona as fases necessárias.
