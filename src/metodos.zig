//! Métodos de otimização numérica.
//!
//! Todos registram o histórico de valores de f (incluindo f(x0)) e devolvem
//! um `Resultado` com ponto, valor, iterações e convergência.

const std = @import("std");
const funcoes = @import("funcoes.zig");
const Funcao = funcoes.Funcao;

/// Resultado de uma minimização.
pub const Resultado = struct {
    /// Ponto encontrado (o chamador é dono).
    ponto: []f64,
    /// Valor de f no ponto.
    valor: f64,
    /// Número de iterações executadas.
    iteracoes: usize,
    /// Verdadeiro se o critério de parada por tolerância foi atingido.
    convergiu: bool,
    /// Histórico de valores de f, um por iteração (o primeiro é f(x0)).
    historico: []f64,
    /// Caminho percorrido (pontos visitados, achatado; pode ser vazio).
    /// O chamador é dono. Nem todo método preenche o caminho.
    caminho: []f64,
    /// Dimensão do problema (para interpretar `caminho`).
    dimensao: usize,

    pub fn deinit(self: *Resultado, alloc: std.mem.Allocator) void {
        alloc.free(self.ponto);
        alloc.free(self.historico);
        alloc.free(self.caminho);
        self.* = undefined;
    }
};

/// Métodos de minimização disponíveis.
pub const Metodo = enum {
    gradiente,
    newton,
    nelder_mead,
    secao_aurea,

    pub fn nome(m: Metodo) []const u8 {
        return switch (m) {
            .gradiente => "gradiente",
            .newton => "newton",
            .nelder_mead => "nelder-mead",
            .secao_aurea => "secao-aurea",
        };
    }

    pub fn deNome(texto: []const u8) ?Metodo {
        inline for (@typeInfo(Metodo).@"enum".field_values) |valor| {
            const m: Metodo = @enumFromInt(valor);
            if (std.mem.eql(u8, texto, m.nome())) return m;
        }
        return null;
    }
};

/// Executa o método pedido sobre a função, a partir de x0.
pub fn minimizar(
    f: Funcao,
    metodo: Metodo,
    x0: []const f64,
    tol: f64,
    maxiter: usize,
    alloc: std.mem.Allocator,
) !Resultado {
    return switch (metodo) {
        .gradiente => gradienteDescendente(f, x0, tol, maxiter, alloc),
        .newton => newton(f, x0, tol, maxiter, alloc),
        .nelder_mead => nelderMead(f, x0, tol, maxiter, alloc),
        .secao_aurea => secaoAurea(f, x0, -5, 5, tol, maxiter, alloc),
    };
}

const c_armijo: f64 = 1e-4;
const rho_backtracking: f64 = 0.5;

/// Busca linear de Armijo (backtracking) a partir de alpha = 1.
/// Devolve o passo aceito (0 se nenhum passo diminui f o suficiente).
fn armijo(f: Funcao, x: []const f64, direcao: []const f64, fx: f64, gx: []const f64, alloc: std.mem.Allocator) !f64 {
    var produto: f64 = 0;
    for (gx, direcao) |gi, di| produto += gi * di;
    var alpha: f64 = 1;
    var tentativa = try alloc.alloc(f64, x.len);
    defer alloc.free(tentativa);
    while (alpha > 1e-14) : (alpha *= rho_backtracking) {
        for (x, direcao, 0..) |xi, di, i| tentativa[i] = xi + alpha * di;
        if (funcoes.avaliar(f, tentativa) <= fx + c_armijo * alpha * produto) return alpha;
    }
    return 0;
}

/// Gradiente descendente com busca linear de Armijo.
pub fn gradienteDescendente(
    f: Funcao,
    x0: []const f64,
    tol: f64,
    maxiter: usize,
    alloc: std.mem.Allocator,
) !Resultado {
    const n = x0.len;
    const x = try alloc.dupe(f64, x0);
    errdefer alloc.free(x);
    var hist: std.ArrayList(f64) = .empty;
    errdefer hist.deinit(alloc);
    var caminho: std.ArrayList(f64) = .empty;
    errdefer caminho.deinit(alloc);
    try hist.append(alloc, funcoes.avaliar(f, x));
    try caminho.appendSlice(alloc, x);

    var convergiu = false;
    var iter: usize = 0;
    while (iter < maxiter) : (iter += 1) {
        const g = try funcoes.gradiente(f, x, alloc);
        defer alloc.free(g);
        if (funcoes.normaInf(g) < tol) {
            convergiu = true;
            break;
        }
        var direcao = try alloc.alloc(f64, n);
        defer alloc.free(direcao);
        for (g, 0..) |gi, i| direcao[i] = -gi;
        const fx = funcoes.avaliar(f, x);
        const alpha = try armijo(f, x, direcao, fx, g, alloc);
        if (alpha == 0) break; // não há mais progresso possível
        for (x, direcao, 0..) |*xi, di, i| {
            _ = i;
            xi.* += alpha * di;
        }
        try hist.append(alloc, funcoes.avaliar(f, x));
        try caminho.appendSlice(alloc, x);
    }
    return .{
        .ponto = x,
        .valor = funcoes.avaliar(f, x),
        .iteracoes = iter,
        .convergiu = convergiu,
        .historico = try hist.toOwnedSlice(alloc),
        .caminho = try caminho.toOwnedSlice(alloc),
        .dimensao = n,
    };
}

/// Decomposição de Cholesky de uma matriz simétrica (achatada, ordem de
/// linha). Devolve false se a matriz não for definida positiva.
/// O resultado L (triangular inferior) é escrito em `saida`.
fn cholesky(a: []const f64, n: usize, saida: []f64) bool {
    @memset(saida, 0);
    for (0..n) |i| {
        for (0..i + 1) |j| {
            var soma = a[i * n + j];
            for (0..j) |k| soma -= saida[i * n + k] * saida[j * n + k];
            if (i == j) {
                if (soma <= 0) return false;
                saida[i * n + j] = @sqrt(soma);
            } else {
                saida[i * n + j] = soma / saida[j * n + j];
            }
        }
    }
    return true;
}

/// Resolve L·Lᵀ·d = rhs (L triangular inferior achatada).
fn resolverCholesky(l: []const f64, n: usize, rhs: []const f64, saida: []f64) void {
    // Ly = rhs
    var y: [16]f64 = undefined;
    for (0..n) |i| {
        var soma = rhs[i];
        for (0..i) |k| soma -= l[i * n + k] * y[k];
        y[i] = soma / l[i * n + i];
    }
    // Lᵀ d = y
    var i = n;
    while (i > 0) {
        i -= 1;
        var soma = y[i];
        for (i + 1..n) |k| soma -= l[k * n + i] * saida[k];
        saida[i] = soma / l[i * n + i];
    }
}

/// Método de Newton com Hessiana numérica e fallback para o gradiente
/// quando a Hessiana não é definida positiva.
pub fn newton(
    f: Funcao,
    x0: []const f64,
    tol: f64,
    maxiter: usize,
    alloc: std.mem.Allocator,
) !Resultado {
    const n = x0.len;
    const x = try alloc.dupe(f64, x0);
    errdefer alloc.free(x);
    var hist: std.ArrayList(f64) = .empty;
    errdefer hist.deinit(alloc);
    var caminho: std.ArrayList(f64) = .empty;
    errdefer caminho.deinit(alloc);
    try hist.append(alloc, funcoes.avaliar(f, x));
    try caminho.appendSlice(alloc, x);

    var convergiu = false;
    var iter: usize = 0;
    while (iter < maxiter) : (iter += 1) {
        const g = try funcoes.gradiente(f, x, alloc);
        defer alloc.free(g);
        if (funcoes.normaInf(g) < tol) {
            convergiu = true;
            break;
        }
        const hess = try funcoes.hessianaNumerica(f, x, alloc);
        defer alloc.free(hess);
        const l = try alloc.alloc(f64, n * n);
        defer alloc.free(l);
        const direcao = try alloc.alloc(f64, n);
        defer alloc.free(direcao);
        const rhs = try alloc.alloc(f64, n);
        defer alloc.free(rhs);
        for (g, 0..) |gi, i| rhs[i] = -gi;
        var usou_newton = false;
        if (cholesky(hess, n, l)) {
            resolverCholesky(l, n, rhs, direcao);
            // Verifica se é direção de descida.
            var produto: f64 = 0;
            for (g, direcao) |gi, di| produto += gi * di;
            if (produto < 0) usou_newton = true;
        }
        if (!usou_newton) {
            for (g, 0..) |gi, i| direcao[i] = -gi;
        }
        const fx = funcoes.avaliar(f, x);
        const alpha = try armijo(f, x, direcao, fx, g, alloc);
        if (alpha == 0) break;
        for (x, direcao, 0..) |*xi, di, i| {
            _ = i;
            xi.* += alpha * di;
        }
        try hist.append(alloc, funcoes.avaliar(f, x));
        try caminho.appendSlice(alloc, x);
    }
    return .{
        .ponto = x,
        .valor = funcoes.avaliar(f, x),
        .iteracoes = iter,
        .convergiu = convergiu,
        .historico = try hist.toOwnedSlice(alloc),
        .caminho = try caminho.toOwnedSlice(alloc),
        .dimensao = n,
    };
}

/// Busca da seção áurea em 1D: minimiza f variando apenas a coordenada 0
/// no intervalo [a, b]; as demais coordenadas ficam fixas em `base`.
pub fn secaoAurea(
    f: Funcao,
    base: []const f64,
    a: f64,
    b: f64,
    tol: f64,
    maxiter: usize,
    alloc: std.mem.Allocator,
) !Resultado {
    const n = base.len;
    const phi: f64 = (@sqrt(@as(f64, 5)) - 1) / 2;
    var lo = a;
    var hi = b;
    const ponto = try alloc.dupe(f64, base);
    errdefer alloc.free(ponto);
    var hist: std.ArrayList(f64) = .empty;
    errdefer hist.deinit(alloc);

    var c = hi - phi * (hi - lo);
    var d = lo + phi * (hi - lo);
    ponto[0] = c;
    var fc = funcoes.avaliar(f, ponto);
    ponto[0] = d;
    var fd = funcoes.avaliar(f, ponto);
    try hist.append(alloc, @min(fc, fd));

    var iter: usize = 0;
    while (iter < maxiter and (hi - lo) > tol) : (iter += 1) {
        if (fc < fd) {
            hi = d;
            d = c;
            fd = fc;
            c = hi - phi * (hi - lo);
            ponto[0] = c;
            fc = funcoes.avaliar(f, ponto);
        } else {
            lo = c;
            c = d;
            fc = fd;
            d = lo + phi * (hi - lo);
            ponto[0] = d;
            fd = funcoes.avaliar(f, ponto);
        }
        try hist.append(alloc, @min(fc, fd));
    }
    ponto[0] = (lo + hi) / 2;
    const valor = funcoes.avaliar(f, ponto);
    try hist.append(alloc, valor);
    return .{
        .ponto = ponto,
        .valor = valor,
        .iteracoes = iter,
        .convergiu = (hi - lo) <= tol,
        .historico = try hist.toOwnedSlice(alloc),
        .caminho = try alloc.alloc(f64, 0),
        .dimensao = n,
    };
}

/// Nelder-Mead (simplex descendente), sem derivadas.
pub fn nelderMead(
    f: Funcao,
    x0: []const f64,
    tol: f64,
    maxiter: usize,
    alloc: std.mem.Allocator,
) !Resultado {
    const n = x0.len;
    const m = n + 1; // vértices do simplex
    // Simplex inicial: x0 e x0 + passo em cada coordenada.
    const simplex = try alloc.alloc(f64, m * n);
    defer alloc.free(simplex);
    @memcpy(simplex[0..n], x0);
    for (0..n) |i| {
        const base = (i + 1) * n;
        @memcpy(simplex[base .. base + n], x0);
        const passo: f64 = if (x0[i] == 0) 0.05 else 0.05 * @abs(x0[i]);
        simplex[base + i] += passo;
    }
    const valores = try alloc.alloc(f64, m);
    defer alloc.free(valores);
    for (0..m) |i| valores[i] = funcoes.avaliar(f, simplex[i * n .. (i + 1) * n]);

    var hist: std.ArrayList(f64) = .empty;
    errdefer hist.deinit(alloc);
    var caminho: std.ArrayList(f64) = .empty;
    errdefer caminho.deinit(alloc);
    try hist.append(alloc, funcoes.avaliar(f, x0));
    try caminho.appendSlice(alloc, x0);

    const alpha: f64 = 1; // reflexão
    const gamma: f64 = 2; // expansão
    const rho: f64 = 0.5; // contração
    const sigma: f64 = 0.5; // encolhimento

    var melhor: usize = 0;
    var convergiu = false;
    var iter: usize = 0;
    while (iter < maxiter) : (iter += 1) {
        // Ordena os vértices por valor de f (ordem crescente) — ordenação
        // por seleção sobre os índices.
        var ordem: [16]usize = undefined;
        for (0..m) |i| ordem[i] = i;
        for (0..m) |i| {
            var menor = i;
            for (i + 1..m) |j| {
                if (valores[ordem[j]] < valores[ordem[menor]]) menor = j;
            }
            std.mem.swap(usize, &ordem[i], &ordem[menor]);
        }
        // Reordena simplex e valores segundo `ordem`.
        var simplex_ord = try alloc.alloc(f64, m * n);
        defer alloc.free(simplex_ord);
        var valores_ord = try alloc.alloc(f64, m);
        defer alloc.free(valores_ord);
        for (0..m) |i| {
            @memcpy(simplex_ord[i * n .. (i + 1) * n], simplex[ordem[i] * n .. (ordem[i] + 1) * n]);
            valores_ord[i] = valores[ordem[i]];
        }
        @memcpy(simplex, simplex_ord);
        @memcpy(valores, valores_ord);
        melhor = 0;

        // Critério de parada: simplex pequeno e valores próximos.
        var diametro: f64 = 0;
        for (1..m) |i| {
            for (0..n) |j| {
                diametro = @max(diametro, @abs(simplex[i * n + j] - simplex[j]));
            }
        }
        const espalhamento = @abs(valores[m - 1] - valores[0]);
        if (diametro < tol and espalhamento < tol) {
            convergiu = true;
            break;
        }

        // Centróide dos n melhores vértices.
        var centroide = try alloc.alloc(f64, n);
        defer alloc.free(centroide);
        @memset(centroide, 0);
        for (0..m - 1) |i| {
            for (0..n) |j| centroide[j] += simplex[i * n + j];
        }
        for (0..n) |j| centroide[j] /= @floatFromInt(n);

        var refletido = try alloc.alloc(f64, n);
        defer alloc.free(refletido);
        for (0..n) |j| refletido[j] = centroide[j] + alpha * (centroide[j] - simplex[(m - 1) * n + j]);
        const f_ref = funcoes.avaliar(f, refletido);

        if (f_ref < valores[0]) {
            // Expansão.
            var expandido = try alloc.alloc(f64, n);
            defer alloc.free(expandido);
            for (0..n) |j| expandido[j] = centroide[j] + gamma * (refletido[j] - centroide[j]);
            const f_exp = funcoes.avaliar(f, expandido);
            if (f_exp < f_ref) {
                @memcpy(simplex[(m - 1) * n ..], expandido);
                valores[m - 1] = f_exp;
            } else {
                @memcpy(simplex[(m - 1) * n ..], refletido);
                valores[m - 1] = f_ref;
            }
        } else if (f_ref < valores[m - 2]) {
            @memcpy(simplex[(m - 1) * n ..], refletido);
            valores[m - 1] = f_ref;
        } else {
            // Contração.
            var contraido = try alloc.alloc(f64, n);
            defer alloc.free(contraido);
            if (f_ref < valores[m - 1]) {
                // Contração externa.
                for (0..n) |j| contraido[j] = centroide[j] + rho * (refletido[j] - centroide[j]);
            } else {
                // Contração interna.
                for (0..n) |j| contraido[j] = centroide[j] + rho * (simplex[(m - 1) * n + j] - centroide[j]);
            }
            const f_con = funcoes.avaliar(f, contraido);
            if (f_con < @min(f_ref, valores[m - 1])) {
                @memcpy(simplex[(m - 1) * n ..], contraido);
                valores[m - 1] = f_con;
            } else {
                // Encolhimento em direção ao melhor vértice.
                for (1..m) |i| {
                    for (0..n) |j| {
                        simplex[i * n + j] = simplex[j] + sigma * (simplex[i * n + j] - simplex[j]);
                    }
                    valores[i] = funcoes.avaliar(f, simplex[i * n .. (i + 1) * n]);
                }
            }
        }
        // Melhor vértice atual (índice 0 após a ordenação da próxima volta;
        // aqui recalculamos o mínimo para o histórico).
        var melhor_valor = valores[0];
        var melhor_idx: usize = 0;
        for (valores, 0..) |v, i| {
            if (v < melhor_valor) {
                melhor_valor = v;
                melhor_idx = i;
            }
        }
        melhor = melhor_idx;
        try hist.append(alloc, melhor_valor);
        try caminho.appendSlice(alloc, simplex[melhor_idx * n .. (melhor_idx + 1) * n]);
    }

    const ponto = try alloc.dupe(f64, simplex[melhor * n .. (melhor + 1) * n]);
    return .{
        .ponto = ponto,
        .valor = funcoes.avaliar(f, ponto),
        .iteracoes = iter,
        .convergiu = convergiu,
        .historico = try hist.toOwnedSlice(alloc),
        .caminho = try caminho.toOwnedSlice(alloc),
        .dimensao = n,
    };
}

// ---------------------------------------------------------------------------
// Testes
// ---------------------------------------------------------------------------

const expect = std.testing.expect;
const expectApprox = std.testing.expectApproxEqAbs;

test "nomes dos métodos" {
    try expect(Metodo.deNome("nelder-mead") == .nelder_mead);
    try expect(Metodo.deNome("secao-aurea") == .secao_aurea);
    try expect(Metodo.deNome("inexistente") == null);
}

test "gradiente na esfera converge para 0" {
    var r = try gradienteDescendente(.esfera, &[_]f64{ 1, 2 }, 1e-8, 1000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expect(r.convergiu);
    try expectApprox(r.valor, 0, 1e-10);
    try expectApprox(r.ponto[0], 0, 1e-6);
    try expectApprox(r.ponto[1], 0, 1e-6);
    try expect(r.historico.len > 1);
    try expect(r.historico[0] > r.historico[r.historico.len - 1]);
}

test "Newton numa quadrática converge em 1 passo" {
    var r = try newton(.esfera, &[_]f64{ 3, -2 }, 1e-8, 100, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expect(r.convergiu);
    try expect(r.iteracoes == 1);
    try expectApprox(r.valor, 0, 1e-12);
}

test "Newton em Rosenbrock a partir de (0, 0)" {
    var r = try newton(.rosenbrock, &[_]f64{ 0, 0 }, 1e-6, 100, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expectApprox(r.valor, 0, 1e-6);
    try expectApprox(r.ponto[0], 1, 1e-3);
    try expectApprox(r.ponto[1], 1, 1e-3);
}

test "seção áurea em x² converge para 0" {
    var r = try secaoAurea(.esfera, &[_]f64{0}, -2, 2, 1e-10, 100, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expect(r.convergiu);
    try expectApprox(r.ponto[0], 0, 1e-8);
    try expectApprox(r.valor, 0, 1e-12);
}

test "Nelder-Mead em Rosenbrock de (0,0) vai para (1,1)" {
    var r = try nelderMead(.rosenbrock, &[_]f64{ 0, 0 }, 1e-8, 1000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expectApprox(r.valor, 0, 1e-6);
    try expectApprox(r.ponto[0], 1, 1e-3);
    try expectApprox(r.ponto[1], 1, 1e-3);
}

test "Nelder-Mead em Beale vai para (3, 0.5)" {
    var r = try nelderMead(.beale, &[_]f64{ 0, 0 }, 1e-8, 1000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expectApprox(r.valor, 0, 1e-6);
    try expectApprox(r.ponto[0], 3, 1e-2);
    try expectApprox(r.ponto[1], 0.5, 1e-2);
}

test "Nelder-Mead em Himmelblau encontra um dos 4 mínimos" {
    var r = try nelderMead(.himmelblau, &[_]f64{ 0, 0 }, 1e-8, 1000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expectApprox(r.valor, 0, 1e-6);
    const minimos = [4][2]f64{
        .{ 3, 2 },
        .{ -2.805118, 3.131312 },
        .{ -3.779310, -3.283186 },
        .{ 3.584428, -1.848126 },
    };
    var achou = false;
    for (minimos) |m| {
        if (@abs(r.ponto[0] - m[0]) < 1e-2 and @abs(r.ponto[1] - m[1]) < 1e-2) achou = true;
    }
    try expect(achou);
}

test "Nelder-Mead em Booth vai para (1, 3)" {
    var r = try nelderMead(.booth, &[_]f64{ 0, 0 }, 1e-8, 1000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expectApprox(r.valor, 0, 1e-6);
    try expectApprox(r.ponto[0], 1, 1e-3);
    try expectApprox(r.ponto[1], 3, 1e-3);
}

test "gradiente em Rastrigin de (0.5, 0.5) vai para 0" {
    // Rastrigin é multimodal: o gradiente com Armijo desce do ponto (0.5, 0.5)
    // em direção ao mínimo global (0, 0); o Nelder-Mead pode cair num mínimo
    // local (1, 0) ou (1, 1) a partir daí.
    var r = try gradienteDescendente(.rastrigin, &[_]f64{ 0.5, 0.5 }, 1e-8, 2000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expectApprox(r.valor, 0, 1e-6);
    try expectApprox(r.ponto[0], 0, 1e-3);
    try expectApprox(r.ponto[1], 0, 1e-3);
}

test "Nelder-Mead em Ackley de (0.5, 0.5) vai para 0" {
    var r = try nelderMead(.ackley, &[_]f64{ 0.5, 0.5 }, 1e-8, 1000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expectApprox(r.valor, 0, 1e-6);
    try expectApprox(r.ponto[0], 0, 1e-3);
    try expectApprox(r.ponto[1], 0, 1e-3);
}

test "minimizar despacha por nome de método" {
    var r = try minimizar(.rosenbrock, .nelder_mead, &[_]f64{ 0, 0 }, 1e-8, 1000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expectApprox(r.valor, 0, 1e-6);
}

test "histórico registra f decrescente no gradiente" {
    var r = try gradienteDescendente(.booth, &[_]f64{ 0, 0 }, 1e-8, 1000, std.testing.allocator);
    defer r.deinit(std.testing.allocator);
    try expect(r.convergiu);
    for (r.historico[0 .. r.historico.len - 1], r.historico[1..]) |antes, depois| {
        try expect(depois <= antes + 1e-12);
    }
}
