# Asymmetric packaging — BYO Ollama, embed whisper.cpp

O Fluentify trata as suas duas dependências de inferência local de forma **assimétrica**: Ollama (mais o modelo Tower-Plus-9B) é dependência externa que o utilizador instala (BYO — "Bring Your Own"); whisper.cpp + modelo `medium` quantizado é **embutido no `.app`** distribuído.

## Porquê

Não é inconsistência — é uma regra: **BYO quando o componente é grande e popular; embutido quando é pequeno e raro.**

| Componente | Tamanho | Popularidade pré-instalada | Decisão |
|---|---|---|---|
| Ollama daemon | ~200MB | Cresce rápido; muitos devs já têm | BYO |
| Tower-Plus-9B Q4 | ~5-6 GB | Específico do produto | BYO (via `ollama pull`) |
| whisper.cpp binário | <10MB | Raro fora de devs ML | Embutido |
| Whisper `medium` quantizado | ~1.5GB | Raro pré-instalado | Embutido |

Embutir Ollama+modelo no `.app` significaria 6GB+ de download inicial, lock-in à versão do binário, e duplicação para utilizadores que já o têm. BYO whisper.cpp significaria pedir ao utilizador para `brew install whisper-cpp` e descarregar modelo manualmente, friction excessiva para um componente pequeno e raro.

## Trade-offs aceites

- `.app` distribuído tem ~1.5GB+ devido ao Whisper model — não é "leve"
- Cold-start handling difere entre os dois (Ollama pode crashar, requer error UX; Whisper é confiável uma vez carregado)
- Utilizador novo tem dois sítios para "configurar": Ollama (uma vez) e... só isso, na verdade — Whisper "just works" sem touchpoint

## Consequência

A regra é o que devemos aplicar a futuras dependências de inferência (ex: se o **Two-Pass Pipeline** se materializar e exigir Gemma 3, é BYO via Ollama). Não embutir modelos LLM grandes; embutir engines pequenas necessárias para a UX core (STT).
