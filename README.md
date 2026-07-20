# Litoral — Rastreador de Preços (macOS nativo)

App SwiftUI nativo para macOS que rastreia evolução de preços e shrinkflation a
partir de XML de NF-e. Sem dependências de terceiros — apenas Foundation,
SwiftUI, Swift Charts e o libsqlite3 do sistema.

## Onde fica cada coisa

- `Sources/LitoralPriceTracker/` — código Swift (views, models, importador NF-e)
- `Sources/LitoralPriceTracker/Resources/litoral.sqlite` — snapshot de dados embutido no app
- `Package.swift` — definição do pacote Swift (abrir no Xcode)
- `docs/`, `data/`, `scripts/`, `tests/` — criados quando necessário; ver `AGENTS.md`

## Como rodar

1. Abra `Package.swift` no Xcode (Xcode 15+, macOS 13 Ventura ou superior).
2. Aguarde o Xcode resolver o pacote (não há dependências externas — é instantâneo).
3. No seletor de esquema, escolha `LitoralPriceTracker` e clique em ▶ (Run).

O app abre com os dados já processados (2020–2026, extraídos dos XML de
NOTAS_LITORAL) embutidos em `Sources/LitoralPriceTracker/Resources/litoral.sqlite`.

## Funcionalidades

- **Evolução de Preços**: gráfico de linha dos itens básicos (arroz, feijão,
  café, banana, pão, leite, óleo, açúcar) ano a ano, mais uma tabela com todos
  os 1.921 produtos rastreados, buscável, ordenada por maior variação.
- **Shrinkflation**: os 421 produtos identificados com redução de
  peso/volume, mostrando tamanho antes/depois, preço nominal e preço por
  unidade (R$/g ou R$/ml) — a métrica que realmente importa.
- **Reimportar pasta de NF-e…**: botão na barra lateral que abre um seletor
  de pasta, reprocessa todos os XML do zero (parser nativo com
  `Foundation.XMLParser`, sem bibliotecas externas) e regrava o banco local em
  `~/Library/Application Support/LitoralPriceTracker/litoral.sqlite`.
  O arquivo embutido no app nunca é alterado — cada reimportação apenas
  atualiza a cópia local.

## Limitações conhecidas (documentadas no próprio app)

- Cada "ano" na amostra original é um único dia (26/dez). Tendências são
  direcionais, não uma medição contínua.
- O lote de 2026-07-01 tem nomenclatura de produtos diferente dos anos
  anteriores e por isso não aparece nas comparações de preço.
- A detecção de shrinkflation depende do nome do produto conter um tamanho
  (ex: "250G", "1L"). Produtos sem essa informação no nome não são avaliados.

## Arquitetura (por que assim)

- **Zero dependências externas**: sem SPM packages de terceiros. SQLite via
  `libsqlite3` do sistema (API C direta), XML via `Foundation.XMLParser`.
  Menos superfície de manutenção, nada para atualizar.
- **Snapshot local + reimportação manual**: o app abre instantaneamente com
  dados prontos; reprocessar do zero é uma ação explícita do usuário, não um
  job em background.
- **SQLite como fonte única**: tanto o snapshot embutido quanto a
  reimportação escrevem no mesmo schema, então a UI não precisa saber a
  origem dos dados.
