# ARA 327 — Otimização Numérica

![ARA 327](assets/logo.svg)

> **“Toda função tem um vale.”**

Agente de otimização numérica em **Zig 0.17.1** (primeiro ARA em Zig, zero dependências externas — só a stdlib). Encontra mínimos de funções-benchmark clássicas com quatro métodos — gradiente descendente, Newton, seção áurea e Nelder-Mead — e resolve programação linear com o método simplex. Tudo com histórico de iterações, CLI em pt-BR e servidor web local com curvas de nível.

## O que é

Otimizar é descer até o vale de uma função. O ARA 327 faz isso de quatro jeitos diferentes, para você comparar: seguindo o gradiente, usando a curvatura (Newton), estreitando um intervalo (seção áurea) ou andando com um simplex que encolhe e reflete (Nelder-Mead, sem derivadas). Para programação linear, ele monta o tableau e pivota até o vértice ótimo.

![Contorno de Rosenbrock com o caminho do Nelder-Mead](assets/print.png)

![Animação do Nelder-Mead em Rosenbrock](assets/demo.gif)

![Contorno gerado pelo servidor](assets/contorno.svg)

## Funções-benchmark

Todas com mínimo conhecido e gradiente analítico (Ackley usa diferenças centrais, por causa da singularidade em 0; o gradiente numérico por diferenças centrais existe como fallback).

| Função | Fórmula | Mínimo |
| --- | --- | --- |
| `esfera` | f(x) = Σx² | 0 em (0, …, 0) |
| `rosenbrock` | (1−x)² + 100(y−x²)² | 0 em (1, 1) |
| `beale` | (1.5−x+xy)² + (2.25−x+xy²)² + (2.625−x+xy³)² | 0 em (3, 0.5) |
| `himmelblau` | (x²+y−11)² + (x+y²−7)² | 0 em 4 pontos |
| `booth` | (x+2y−7)² + (2x+y−5)² | 0 em (1, 3) |
| `rastrigin` | 10n + Σ(x² − 10cos(2πx)) | 0 em (0, …, 0), multimodal |
| `ackley` | −20exp(−0.2√((x²+y²)/2)) − exp((cos 2πx + cos 2πy)/2) + 20 + e | 0 em (0, 0) |

Himmelblau tem quatro mínimos: (3, 2), (−2.805118, 3.131312), (−3.779310, −3.283186) e (3.584428, −1.848126).

## Métodos

- **gradiente** — gradiente descendente com busca linear de Armijo (backtracking).
- **newton** — método de Newton com Hessiana numérica (diferenças centrais do gradiente); se a Hessiana não for definida positiva, cai para o passo do gradiente.
- **secao-aurea** — busca da seção áurea em 1D: minimiza a função variando só a primeira coordenada num intervalo (as demais ficam fixas).
- **nelder-mead** — simplex descendente, sem derivadas; funciona em n dimensões.

Programação linear (**simplex**): maximiza cᵀx sujeito a Ax ≤ b, x ≥ 0 (tableau, regra de Bland contra ciclos).

## Instalação

Pré-requisito: **Zig 0.17.1** (baixe em [ziglang.org/download](https://ziglang.org/download/) e coloque o `zig` no PATH, ou defina a variável `ZIG`).

```sh
git clone https://github.com/allyxzs/ara327.git
cd ara327
zig build
```

Ou use o Makefile:

```sh
make build   # zig build
make test    # zig build test
make demo    # roda o demo
```

## Uso da CLI

```sh
./zig-out/bin/ara327 --version
```

```text
ARA 327 1.0.0
```

```sh
bin/ara327 minimizar rosenbrock nelder-mead
```

```text
ARA 327 — minimizar rosenbrock (nelder-mead)
  ponto: (1.000000, 1.000000)
  valor: 0.0000000000
  iterações: 96
  convergiu: sim
```

```sh
bin/ara327 minimizar esfera secao-aurea --x0 -2,2
```

```text
ARA 327 — minimizar esfera (secao-aurea)
  ponto: (0.000000, 0.000000)
  valor: 0.0000000000
  iterações: 42
  convergiu: sim
```

```sh
bin/ara327 minimizar booth gradiente --x0 0,0
```

```text
ARA 327 — minimizar booth (gradiente)
  ponto: (1.000000, 3.000000)
  valor: 0.0000000000
  iterações: 51
  convergiu: sim
```

```sh
bin/ara327 lp
```

```text
ARA 327 — programação linear (simplex)
  max 3x + 2y, s.a. x + y ≤ 4, x + 2y ≤ 6, x, y ≥ 0
  ponto: (4.000000, 0.000000)
  valor: 12.0000000000
  status: otimo
```

Opções de `minimizar`: `--x0 0,0` (ponto inicial; para `secao-aurea`, `--x0 a,b` é o intervalo de busca), `--tol 1e-8` (tolerância), `--maxiter 1000` (máximo de iterações). Sem argumentos, o programa roda o demo. Comandos e opções inválidos saem com código não-zero e mensagem em pt-BR.

### Demo

```sh
bin/ara327 demo
```

```text
ARA 327 — Otimização Numérica
"Toda função tem um vale."

1) Rosenbrock + Nelder-Mead, de (0, 0):
  ponto: (1.000000, 1.000000)
  valor: 0.0000000000
  iterações: 96
  convergiu: sim

2) Esfera + gradiente descendente, de (1, 2):
  ponto: (0.000000, 0.000000)
  valor: 0.0000000000
  iterações: 1
  convergiu: sim

3) Esfera + Newton, de (3, -2) (quadrática: 1 passo):
  ponto: (0.000000, 0.000000)
  valor: 0.0000000000
  iterações: 1
  convergiu: sim

4) Esfera + seção áurea em [-2, 2]:
  ponto: (0.000000)
  valor: 0.0000000000
  iterações: 51
  convergiu: sim

5) Beale + Nelder-Mead, de (0, 0):
  ponto: (3.000000, 0.500000)
  valor: 0.0000000000
  iterações: 83
  convergiu: sim

6) Himmelblau + Nelder-Mead, de (0, 0):
  ponto: (3.000000, 2.000000)
  valor: 0.0000000000
  iterações: 83
  convergiu: sim

7) Rastrigin + gradiente descendente, de (0.5, 0.5):
  ponto: (0.000000, 0.000000)
  valor: 0.0000000000
  iterações: 1
  convergiu: sim

8) Ackley + Nelder-Mead, de (0.5, 0.5):
  ponto: (0.000000, 0.000000)
  valor: 0.0000000064
  iterações: 78
  convergiu: sim

9) Booth + Nelder-Mead, de (0, 0):
  ponto: (1.000000, 3.000000)
  valor: 0.0000000000
  iterações: 74
  convergiu: sim

10) Programação linear (simplex):
  max 3x + 2y, s.a. x + y ≤ 4, x + 2y ≤ 6, x, y ≥ 0
  ponto: (4.000000, 0.000000)
  valor: 12.0000000000
  status: otimo
```

> Por que o gradiente converge em 1 iteração na esfera e em Rastrigin? Na esfera, o gradiente aponta direto para o mínimo e a busca de Armijo aceita o passo exato (metade do gradiente). Em Rastrigin, de (0.5, 0.5), o primeiro passo também cai exatamente em (0, 0). Não é bug: é a geometria desses dois casos. Newton numa quadrática também resolve em 1 passo, por construção.

## API web

```sh
bin/ara327 serve            # http://127.0.0.1:3270/
bin/ara327 serve --port 3270
```

| Rota | Descrição |
| --- | --- |
| `GET /` | Página em pt-BR com formulário e gráficos |
| `GET /api/minimizar?f=rosenbrock&metodo=nelder-mead&x0=0,0` | JSON com ponto, valor, iterações, convergência e histórico |
| `GET /api/curva.svg?f=...&metodo=...&x0=...` | Curva de convergência em SVG (f por iteração, escala log) |
| `GET /api/contorno.svg?f=...&metodo=...&x0=...` | Curvas de nível com o caminho percorrido |
| `GET /api/lp` | JSON do simplex no exemplo |

Parâmetro ausente ou inválido → 400; rota desconhecida → 404; método diferente de GET → 405.

Exemplo:

```sh
curl "http://127.0.0.1:3270/api/minimizar?f=rosenbrock&metodo=nelder-mead&x0=0,0"
```

```json
{"funcao": "rosenbrock", "metodo": "nelder-mead", "ponto": [1.0000000020, 1.0000000041], "valor": 0.0000000000, "iteracoes": 96, "convergiu": true, "historico": [1.0000000000, 0.9031250000, 0.7569606018, 0.5863817031, 0.5234445268, 0.5027215520, 0.4409942548, 0.3274575901, 0.3251883530, 0.2677298169, 0.2293348517, 0.1962606883, 0.1824776380, 0.1535977481, 0.1293476592, 0.1104258313, 0.0346326396, 0.0272836990, 0.0171196220, 0.0118172037, 0.0116515623, 0.0070131975, 0.0029608345, 0.0000485840, 0.0000244639, 0.0000069364, 0.0000054881, 0.0000032513, 0.0000012502, 0.0000005304, 0.0000004895, 0.0000002450, 0.0000000501, 0.0000000156, 0.0000000148, 0.0000000040, 0.0000000037, 0.0000000035, 0.0000000001, 0.0000000000]}
```

(O histórico real tem 97 valores, um por iteração; acima ele foi encurtado, mostrando só os valores que mudam.)

## Estrutura do projeto

```text
ara327/
├── README.md
├── LICENSE
├── CHANGELOG.md
├── build.zig
├── build.zig.zon
├── Makefile
├── .gitignore
├── bin/
│   └── ara327            # script que compila (se preciso) e roda o binário
├── src/
│   ├── main.zig          # CLI (demo, minimizar, lp, serve, --version)
│   ├── funcoes.zig       # funções-benchmark e gradientes
│   ├── metodos.zig       # gradiente, Newton, seção áurea, Nelder-Mead
│   ├── lp.zig            # simplex (tableau, regra de Bland)
│   ├── svg.zig           # curva de convergência e contorno em SVG
│   ├── web.zig           # servidor HTTP (std.http.Server) e roteador
│   ├── json.zig          # construção de JSON das respostas
│   └── root.zig          # módulo biblioteca (reexporta os módulos)
├── tools/
│   └── make_gifs.py      # gera demo.gif e print.png (PIL)
├── assets/
│   ├── logo.svg
│   ├── contorno.svg      # gerado pelo próprio servidor (/api/contorno.svg)
│   ├── demo.gif
│   └── print.png
└── .github/workflows/ci.yml
```

Os testes vivem em blocos `test` dentro dos arquivos de `src/` (convenção Zig) e rodam com `zig build test`: **79 testes** (48 no módulo biblioteca + 31 no executável), todos passando, sem vazamentos.

## Licença

MIT — veja [LICENSE](LICENSE).

Projeto da família ARA, por **allyxzs**.
