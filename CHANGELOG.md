# Changelog — ARA 327

## 1.0.0 — 2026-12-08

Primeira versão do ARA 327, agente de otimização numérica em Zig 0.17.1
(primeiro ARA em Zig, zero dependências externas — só a stdlib).

- 7 funções-benchmark com mínimo conhecido e gradiente analítico: esfera,
  Rosenbrock, Beale, Himmelblau, Booth, Rastrigin e Ackley; gradiente
  numérico por diferenças centrais como fallback (usado em Ackley).
- 4 métodos de minimização com histórico de iterações: gradiente
  descendente com busca linear de Armijo, Newton (Hessiana numérica com
  fallback para o gradiente), busca da seção áurea (1D) e Nelder-Mead.
- Simplex (tableau, regra de Bland) para programação linear:
  maximizar cᵀx sujeito a Ax ≤ b, x ≥ 0.
- CLI (`bin/ara327`): demo, minimizar, lp, serve, --version.
- Servidor web local (127.0.0.1:3270) com página em pt-BR e API JSON/SVG:
  /api/minimizar, /api/curva.svg, /api/contorno.svg, /api/lp.
- 79 testes (zig build test), todos passando, sem vazamentos.
