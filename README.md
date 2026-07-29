# Litoral — Rastreador de Preços (macOS nativo)

App SwiftUI nativo para macOS que rastreia evolução de preços e shrinkflation a
partir de XML/TXT de NF-e. Sem dependências de terceiros — apenas Foundation,
SwiftUI, Swift Charts e o libsqlite3 do sistema.

## Onde fica cada coisa

- `Sources/LitoralCore/` — biblioteca compartilhada (parser, schema, writer)
- `Sources/LitoralPriceTracker/` — app SwiftUI + snapshot embutido
- `Sources/litoral-build/` — CLI headless para regenerar o SQLite
- `Sources/LitoralPriceTracker/Resources/litoral.sqlite` — artifact gerado
- `data/raw/NOTAS_LITORAL/` — recibos brutos (gitignored; ver `data/raw/README.md`)
- `scripts/rebuild-db.sh` — rebuild do snapshot a partir dos recibos
- `Package.swift` — pacote Swift (abrir no Xcode)
- `docs/` — design notes e planos

## Como rodar o app

1. Abra `Package.swift` no Xcode (Xcode 15+, macOS 14 Sonoma ou superior).
2. No seletor de esquema, escolha `LitoralPriceTracker` e clique em ▶ (Run).

O app abre com os dados já processados (2020–2026) embutidos em
`Resources/litoral.sqlite` (~3021 produtos com tendência, ~520 shrinkflation).
Na primeira execução (ou quando o snapshot embutido for mais novo que a cópia
local e esta não for um reimport da UI), o arquivo é copiado para
`~/Library/Application Support/LitoralPriceTracker/litoral.sqlite`.

Para forçar re-seed a partir do bundle após um rebuild: apague esse arquivo em
Application Support e rode o app de novo.

## Rebuild do banco (pipeline)

Com os XMLs/TXTs em `data/raw/NOTAS_LITORAL/`:

```bash
./scripts/rebuild-db.sh
# ou: ./scripts/rebuild-db.sh /caminho/para/NOTAS_LITORAL
```

Isso compila `litoral-build` em release, processa XML + SEFAZ TXT e grava
atomicamente `Sources/LitoralPriceTracker/Resources/litoral.sqlite` (com
`.bak` do snapshot anterior).

Testes do parser/store:

```bash
# Use a scratch path outside ~/Documents if codesign fails (macOS provenance)
swift test --filter LitoralCoreTests --scratch-path /tmp/litoral-spm-build
```

Guard against committing raw dumps (CPF / large XML):

```bash
./scripts/check-no-raw-receipts.sh
# optional local hook:
# ln -sf ../../scripts/check-no-raw-receipts.sh .git/hooks/pre-commit
```

## Funcionalidades

- **Evolução de Preços**: gráfico dos itens básicos + tabela buscável.
- **Shrinkflation**: redução de peso/volume com preço por unidade.
- **Reimportar pasta de NF-e…**: na barra lateral; mesma lógica do CLI
  (XML + TXT), atualiza só a cópia em Application Support.

## Limitações conhecidas

- Cada "ano" na amostra original é tipicamente um único dia. Tendências são
  direcionais, não uma medição contínua.
- Lotes com nomenclatura diferente (ex.: 2026) podem não cruzar com anos
  anteriores nas comparações de preço (≥4 anos). Nomes são normalizados
  (maiúsculas) na agregação para reduzir divergências de caixa.
- Shrinkflation depende do tamanho no nome do produto (ex.: "250G", "1L").
- Recibos brutos em `data/raw/` podem conter CPF do consumidor — não commitar.

## Arquitetura

- **Zero deps externas**: SQLite via `libsqlite3`, XML via `Foundation.XMLParser`.
- **Raw → artifact**: recibos em `data/raw/`; o app consome só o SQLite gerado.
- **LitoralCore compartilhado**: UI e `litoral-build` usam o mesmo parser/writer.
