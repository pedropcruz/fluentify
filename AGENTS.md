# Fluentify

App pessoal de tradução PT↔EN em macOS, com modelos locais. Ver `CONTEXT.md` para o domínio e `docs/adr/` para decisões arquitecturais.

## Agent skills

### Issue tracker

Issues e tasks vivem num único `progress.txt` na raiz do repo, organizado em fases com checklist e STATUS por fase. Não há GitHub/GitLab. Ver `docs/agents/issue-tracker.md`.

### Triage labels

Mapping vago: as cinco roles canónicas de triage são adaptadas ao formato `progress.txt` (Inbox = needs-triage, secção Wontfix = wontfix, etc.). Ver `docs/agents/triage-labels.md`.

### Domain docs

Single-context: `CONTEXT.md` e `docs/adr/` ambos na raiz. Sem `CONTEXT-MAP.md`. Ver `docs/agents/domain.md`.
