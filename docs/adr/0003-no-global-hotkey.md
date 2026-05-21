# No global hotkey — MenuBarExtra-only invocation

O Fluentify não regista hotkey global de sistema. A app é aberta como qualquer outra macOS: via Raycast/Spotlight, click no ícone MenuBarExtra, ou Dock. Sem `KeyboardShortcuts` library, sem permissão `Input Monitoring`/`Accessibility`, sem callback de teclado a correr em background.

## Porquê

A versão inicial do plano previa hotkey global (ex: `⌘⇧T`) → janela flutuante summoned, à la DeepL desktop. Foi revertido durante grilling do design por duas razões:

1. **Raycast já resolve "abrir app rapidamente de qualquer lado"** — o utilizador é power-user de Raycast/Spotlight, e o overhead percebido de "Raycast → escrever fluen → Enter" é minúsculo vs "⌘⇧T".
2. **Eliminar a dependência de hotkey global remove `KeyboardShortcuts` (lib), Input Monitoring (permissão na primeira execução), e classes inteiras de bugs** (conflito com outras apps, perda de hotkey em modo full-screen, etc.).

## Trade-offs aceites

- Friction marginalmente maior para utilizadores sem Raycast (têm Spotlight, ainda funciona, mas hábito é diferente)
- Não é "summon-from-anywhere" instantâneo
- Outras apps macOS de tradução (DeepL, Easydict) têm hotkey global — Fluentify difere

## Consequência

`Translation Panel` é simplesmente a janela principal da app, não algo "invocado". A app vive no MenuBarExtra (ícone que abre o painel ao clicar) e é fechada com `⌘W`/`⌘Q` como qualquer outra. Se um dia a friction se mostrar real, adicionar hotkey global é editável — não é uma decisão arquitecturalmente travante.
